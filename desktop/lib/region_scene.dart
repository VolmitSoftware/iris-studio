import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:iris_studio/mesh_server.dart' show MeshSection;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_mesh.dart';

import 'region_eye.dart';
import 'region_gpu.dart';

class _Section {
  /// Which place of the uniform buffer, and the corner in blocks.
  final int index, x, z;
  final MeshPart part;
  final gpu.DeviceBuffer quads;

  /// Where the records of this section start in [quads].
  final int first;
  final Int32List ranges;
  _Section(this.index, this.x, this.z, this.part, this.quads, this.first, this.ranges);
}

/// Three images take turns, since the card may still read the last two.
class _Cut {
  final RegionImage kind;
  final List<gpu.Texture> images = <gpu.Texture>[];
  int? at;
  int turn = 0;
  bool filled = false;
  _Cut(this.kind);
}

/// The buffers of one volume.
class RegionScene {
  static const int size = RegionMesher.size;
  final RegionGpu host;
  final RegionLooks info;
  RegionVolume get area => info.area;
  final List<_Section> _sections = <_Section>[];
  final List<gpu.DeviceBuffer> _chunks = <gpu.DeviceBuffer>[];
  late final gpu.DeviceBuffer _places;
  late final gpu.Texture _tiles, _planes;
  late final RegionImage _tileKind, _planeKind;
  RegionImage? _lookKind;
  late gpu.Texture _looks;
  late final List<_Cut> _cuts = <_Cut>[
    for (int side = 0; side < 6; side++)
      _Cut(RegionImage(gpu.PixelFormat.r8g8UNormInt, area.width, side < 2 ? area.width : area.height)),
  ];
  int _revision = -1, _used = 0;

  /// Cut images come from the runs on this isolate, so a cut follows the pointer.
  late final RegionMesher _cutter = RegionMesher(info.columns, info.mesh, info.blends);

  RegionScene(this.host, this.info) {
    final int across = _cutter.across;
    final Float32List places = Float32List(across * across * 64);
    for (int i = 0; i < across * across; i++) {
      places[i * 64] = i ~/ across * size.toDouble();
      places[i * 64 + 2] = i % across * size.toDouble();
    }
    _places = host.buffer(places.lengthInBytes)..overwrite(ByteData.sublistView(places));
    _uploadTiles();
    final Float32List planes = Float32List.fromList(info.planes);
    _planeKind = RegionImage(gpu.PixelFormat.r32g32b32a32Float, 1024, _rows(planes.length, 4096));
    _planes = _filled(_planeKind, planes);
    _uploadLooks();
  }

  int get bytes => _places.sizeInBytes + _tileKind.bytes + _planeKind.bytes + _lookKind!.bytes +
      _chunks.fold<int>(0, (int sum, gpu.DeviceBuffer c) => sum + c.sizeInBytes) +
      _cuts.fold<int>(0, (int sum, _Cut c) => sum + c.images.length * c.kind.bytes);

  static int _rows(int length, int row) {
    int rows = 1;
    while (rows * row < length) {
      rows <<= 1;
    }
    return rows;
  }

  gpu.Texture _filled(RegionImage kind, Float32List values) =>
      host.image(kind)..overwrite(ByteData.sublistView(Float32List(kind.width * kind.height * 4)..setAll(0, values)));

  /// Rows are only added. A picture on its way finds its own ones unchanged.
  void _uploadLooks() {
    if (_revision == info.revision) return;
    _revision = info.revision;
    final int count = info.table.length ~/ 4;
    final Float32List data = Float32List(count * 8);
    for (int i = 0; i < count; i++) {
      for (int pair = 0; pair < 3; pair++) {
        data[i * 8 + pair * 2] = (info.table[i * 4 + pair] & 0xffff).toDouble();
        data[i * 8 + pair * 2 + 1] = (info.table[i * 4 + pair] >>> 16).toDouble();
      }
      data[i * 8 + 6] = info.table[i * 4 + 3].toDouble();
    }
    final RegionImage kind = RegionImage(gpu.PixelFormat.r32g32b32a32Float, 1024, _rows(data.length, 4096));
    if (kind != _lookKind) {
      if (_lookKind case final RegionImage old?) host.freeImage(old, _looks);
      _lookKind = kind;
      _looks = host.image(kind);
    }
    _looks.overwrite(ByteData.sublistView(Float32List(kind.width * kind.height * 4)..setAll(0, data)));
  }

  /// All faces in one image, 64 to a row, with four smaller levels of every face.
  void _uploadTiles() {
    final int rows = math.max(32, _rows(info.tiles.length, 64) * 16);
    _tileKind = RegionImage(gpu.PixelFormat.r8g8b8a8UNormInt, 1024, rows, levels: 5);
    _tiles = host.image(_tileKind);
    for (int level = 0; level < 5; level++) {
      final int face = 16 >> level, width = 1024 >> level, step = 1 << level;
      final Uint32List image = Uint32List(width * (rows >> level));
      for (final (int i, Uint32List tile) in info.tiles.indexed) {
        final int corner = (i >> 6) * face * width + (i & 63) * face;
        for (int y = 0; y < face; y++) {
          for (int x = 0; x < face; x++) {
            image[corner + y * width + x] = _mean(tile, x * step, y * step, step);
          }
        }
      }
      _tiles.overwrite(ByteData.sublistView(image), mipLevel: level);
    }
  }

  /// The average of the texels that are there. The shaders drop holes at half
  /// alpha, and a ray takes everything else as solid, however faint.
  static int _mean(Uint32List tile, int x, int y, int step) {
    if (step == 1) {
      final int texel = tile[y * 16 + x];
      return texel >>> 24 == 0 ? 0 : texel >>> 24 < 128 ? texel & 0xffffff | 0x80000000 : texel;
    }
    int r = 0, g = 0, b = 0, count = 0;
    for (int v = y; v < y + step; v++) {
      for (int u = x; u < x + step; u++) {
        final int texel = tile[v * 16 + u];
        if (texel >>> 24 == 0) continue;
        r += texel & 255;
        g += (texel >> 8) & 255;
        b += (texel >> 16) & 255;
        count++;
      }
    }
    if (count == 0) return 0;
    int channel(int sum) => (sum + count ~/ 2) ~/ count;
    return 0xff000000 | channel(b) << 16 | channel(g) << 8 | channel(r);
  }

  void put(MeshSection section) {
    if (section.blends.isNotEmpty) info.blend(section.blends);
    final SectionMesh mesh = section.mesh;
    if (mesh.length == 0) return;
    if (_chunks.isEmpty || _used + mesh.length * 8 > _chunks.last.sizeInBytes) {
      // Small models get small buffers, and large regions few of them.
      final int next = _chunks.isEmpty ? 0 : math.min(4 << 20, _chunks.last.sizeInBytes * 4);
      _chunks.add(host.buffer(math.max(next, mesh.length * 8)));
      _used = 0;
    }
    _chunks.last.overwrite(ByteData.sublistView(mesh.quads, 0, mesh.length * 2), destinationOffsetInBytes: _used);
    _sections.add(_Section(section.x * _cutter.across + section.z, section.x * size, section.z * size, section.part,
        _chunks.last, _used >> 3, mesh.ranges));
    _used += mesh.length * 8;
  }

  void dispose() {
    _sections.clear();
    <gpu.DeviceBuffer>[_places, ..._chunks].forEach(host.freeBuffer);
    host
      ..freeImage(_tileKind, _tiles)
      ..freeImage(_planeKind, _planes)
      ..freeImage(_lookKind!, _looks);
    for (final _Cut cut in _cuts) {
      for (final gpu.Texture image in cut.images) {
        host.freeImage(cut.kind, image);
      }
    }
  }

  /// The image of one side of the box, or null where it shows only air.
  gpu.Texture? _cut(int side, SliceBox box) {
    final int at = switch (side) {
      0 => box.y.$2, 1 => box.y.$1, 2 => box.x.$2, 3 => box.x.$1, 4 => box.z.$2, _ => box.z.$1,
    };
    final _Cut cut = _cuts[side];
    if (cut.at != at) {
      cut.at = at;
      final CutImage? image = _cutter.cut(side, at);
      cut.filled = image != null;
      if (image != null) {
        info.blend(info.blends.take());
        cut.turn = (cut.turn + 1) % 3;
        while (cut.images.length <= cut.turn) {
          cut.images.add(host.image(cut.kind));
        }
        cut.images[cut.turn].overwrite(ByteData.sublistView(image.looks, 0, image.width * image.height));
      }
    }
    return cut.filled ? cut.images[cut.turn] : null;
  }

  static const List<double> _orbitLight = <double>[255, 130, 170, 215, 198, 182];
  static const List<double> _walkLight = <double>[255, 132, 178, 215, 198, 182];

  // Words of the block Frame in shaders/frame.glsl.
  static const int _mode = 23, _jitter = 42, _near = 44, _forward = 48, _side = 56, _buried = 57, _overlap = 58, _samples = 59;

  Float32List _values(RegionEye eye, SliceBox box, List<double> light, {double opacity = 1}) {
    double b(bool cut) => cut ? 1 : 0;
    final SliceBox full = area.local(area.limits);
    return Float32List(RegionFrame.words)
      ..setAll(0, eye.clip)
      ..setAll(16, <double>[
        eye.x, eye.y, eye.z, eye.w,
        box.x.$1 + 0.0, box.y.$1 + 0.0, box.z.$1 + 0.0, 0,
        box.x.$2 + 0.0, box.y.$2 + 0.0, box.z.$2 + 0.0, opacity,
        b(box.x.$1 > full.x.$1), b(box.y.$1 > full.y.$1), b(box.z.$1 > full.z.$1), 0,
        b(box.x.$2 < full.x.$2), b(box.y.$2 < full.y.$2), b(box.z.$2 < full.z.$2), 0,
        ...light, 0, info.fluidLayer + 0.0,
      ]);
  }

  /// Draws the orbit camera. [dark] adds the faces that no uncut volume shows
  /// from above. With a [layer], every block of 0 lies in front of those of 1.
  void orbit(RegionFrame frame, OrbitLens lens, RegionEye eye, {required bool dark, double opacity = 1, int? layer}) {
    final bool textured = eye.pixels >= 3 && !info.flat;
    final double n = area.width.toDouble();
    final Float32List values = _values(eye, lens.box, _orbitLight, opacity: opacity)
      ..[_mode] = info.flat ? 2 : textured ? 0 : 1
      ..[_jitter] = info.flat ? 0 : 7
      ..setAll(_near, <double>[-lens.sx / n, 0, -lens.sz / n, (lens.centerX * lens.sx + lens.centerZ * lens.sz) / n + .71])
      // Cards may move a corner by a sixteenth of a pixel, which opens the seams between faces.
      ..[_overlap] = .07 / eye.pixels * eye.farthest(lens.box)
      ..[_samples] = frame.smooth ? 4 : 1;
    if (layer != null) {
      for (int i = 2; i < 16; i += 4) {
        values[i] = (values[i] + layer * values[i + 1]) / 2;
      }
    }
    _cutFaces(frame, eye, lens.box, values);
    final List<_Section> visible = _visible(eye, lens.box, dark: dark);
    if (!textured) return _faces(frame, RegionPass.quads, visible, eye, values, FaceBucket.plantCube, FaceBucket.cutout);
    _faces(frame, RegionPass.quads, visible, eye, values, FaceBucket.opaque, FaceBucket.opaque);
    _faces(frame, RegionPass.holes, visible, eye, values, FaceBucket.cutout, FaceBucket.inner);
    _shapes(frame, visible, values, buried: dark);
  }

  /// First-person camera with the lights and fog of [RegionWalk].
  void walk(RegionFrame frame, RegionWalk player, RegionEye eye) {
    const double fog = 51;
    final double sp = math.sin(player.pitch), cp = math.cos(player.pitch);
    final Float32List values = _values(eye, player.box, _walkLight)
      ..setAll(28, const <double>[1, 1, 1, 0, 1, 1, 1, 0])
      ..setAll(_forward, <double>[
        math.sin(player.yaw) * cp, sp, -math.cos(player.yaw) * cp, fog,
        sp, cp, math.tan(player.fov * math.pi / 360) * eye.height / eye.width, 0,
      ])
      ..[_overlap] = .0004;
    frame
      ..use(RegionPass.sky)
      ..block(values)
      ..square();
    _uploadLooks();
    final List<_Section> visible = _visible(eye, player.box, dark: true, reach: fog);
    _faces(frame, RegionPass.quads, visible, eye, values, FaceBucket.opaque, FaceBucket.opaque);
    _faces(frame, RegionPass.holes, visible, eye, values, FaceBucket.cutout, FaceBucket.stacked);
    _shapes(frame, visible, values, buried: false);
  }

  /// The sides of the box are nearest and hide the most.
  void _cutFaces(RegionFrame frame, RegionEye eye, SliceBox box, Float32List values) {
    final List<(int, gpu.Texture)> cuts = <(int, gpu.Texture)>[
      for (int side = 0; side < 6; side++)
        if (eye.faces(side, _edge(side, box), _edge(side, box)))
          if (_cut(side, box) case final gpu.Texture image?) (side, image),
    ];
    // The images add looks.
    _uploadLooks();
    for (final (int side, gpu.Texture image) in cuts) {
      frame
        ..use(RegionPass.cut, looks: _looks, tiles: _tiles, cut: image)
        ..block(values..[_side] = side.toDouble())
        ..square();
    }
  }

  static double _edge(int side, SliceBox box) => switch (side) {
    0 => box.y.$2 + 1, 1 => box.y.$1, 2 => box.x.$2 + 1, 3 => box.x.$1, 4 => box.z.$2 + 1, _ => box.z.$1,
  }.toDouble();

  void _faces(RegionFrame frame, RegionPass pass, List<_Section> visible, RegionEye eye, Float32List values, int from, int to) {
    frame
      ..use(pass, looks: _looks, tiles: _tiles)
      ..block(values);
    for (final _Section s in visible) {
      bool placed = false;
      for (int side = 0; side < 6; side++) {
        final int first = s.ranges[SectionMesh.range(side, from)], count = s.ranges[SectionMesh.range(side, to) + 1] - first;
        if (count == 0) continue;
        final double low = side < 2 ? 0 : side < 4 ? s.x.toDouble() : s.z.toDouble();
        if (!eye.faces(side, low, low + (side < 2 ? area.height : size))) continue;
        if (!placed) frame.section(_places, s.index);
        placed = true;
        frame.records(s.quads, s.first + first, count);
      }
    }
  }

  void _shapes(RegionFrame frame, List<_Section> visible, Float32List values, {required bool buried}) {
    for (final int range in <int>[
      SectionMesh.shapes, SectionMesh.wetShapes, if (buried) ...<int>[SectionMesh.buried, SectionMesh.wetBuried],
    ]) {
      final Iterable<_Section> filled = visible.where((_Section s) => s.ranges[range + 1] > s.ranges[range]);
      if (filled.isEmpty) continue;
      final bool wet = range == SectionMesh.wetShapes || range == SectionMesh.wetBuried;
      frame
        ..use(wet ? RegionPass.wetShapes : RegionPass.shapes, planes: _planes, tiles: _tiles)
        ..block(values..[_buried] = range >= SectionMesh.buried ? 1 : 0);
      for (final _Section s in filled) {
        frame
          ..section(_places, s.index)
          ..records(s.quads, s.first + s.ranges[range], s.ranges[range + 1] - s.ranges[range]);
      }
    }
  }

  /// Sections inside the picture and the cut box, nearest first.
  List<_Section> _visible(RegionEye eye, SliceBox box, {required bool dark, double? reach}) {
    final List<(double, _Section)> found = <(double, _Section)>[];
    final double low = box.y.$1 - 1, high = box.y.$2 + 2, middle = (low + high) / 2;
    for (final _Section s in _sections) {
      if (s.part == MeshPart.dark && !dark) continue;
      if (s.x > box.x.$2 || s.x + size <= box.x.$1 || s.z > box.z.$2 || s.z + size <= box.z.$1) continue;
      if (reach != null) {
        final double dx = eye.x - eye.x.clamp(s.x - 1, s.x + size + 1), dz = eye.z - eye.z.clamp(s.z - 1, s.z + size + 1);
        if (dx * dx + dz * dz > reach * reach) continue;
      }
      if (!eye.sees(s.x - 1, low, s.z - 1, s.x + size + 1, high, s.z + size + 1)) continue;
      found.add((eye.distance(s.x + size / 2, middle, s.z + size / 2), s));
    }
    found.sort(((double, _Section) a, (double, _Section) b) => a.$1.compareTo(b.$1));
    return <_Section>[for (final (double, _Section) f in found) f.$2];
  }
}
