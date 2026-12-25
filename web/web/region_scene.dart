import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/mesh_server.dart' show MeshSection;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_mesh.dart';
import 'package:iris_studio/sight.dart' show Point;
import 'package:web/web.dart' as web;

import 'region_gl.dart';

class _Section {
  final int x, z, size;
  final MeshPart part;
  final bool half;
  final web.WebGLTexture texture;
  final Int32List ranges;
  _Section(this.x, this.z, this.size, this.part, this.half, this.texture, this.ranges);
}

/// The buffers of one volume.
class RegionScene {
  final RegionGl host;
  final RegionLooks info;
  Gl get gl => host.gl;
  RegionVolume get area => info.area;
  final Map<(int, int, MeshPart, bool), _Section> _sections = <(int, int, MeshPart, bool), _Section>{};
  late final web.WebGLTexture _tiles, _looks, _planes;
  final List<web.WebGLTexture?> _cuts = List<web.WebGLTexture?>.filled(6, null);
  final List<int?> _cutAt = List<int?>.filled(6, null);
  int _revision = -1, _meshBytes = 0;

  /// Cut images come from the runs on this thread, so a cut follows the pointer.
  late final RegionMesher _cutter = RegionMesher(info.columns, info.mesh, info.blends);

  /// Rows of 2048 quads and of 1024 table entries.
  static const int _rowBytes = 16384;

  /// Set by [put] until the next frame, which also pays for the upload.
  bool fresh = true;

  RegionScene(this.host, this.info) {
    _tiles = gl.createTexture()!;
    _looks = gl.createTexture()!;
    _planes = gl.createTexture()!;
    _uploadTiles();
    _uploadPlanes();
    _uploadLooks();
  }

  int get bytes => _meshBytes + info.tiles.length * 1024 + area.width * area.width * 2 +
      (_rows(info.table.length) + _rows(info.planes.length)) * _rowBytes;

  static int _rows(int length) => math.max(1, (length + 4095) >> 12);

  void _uploadLooks() {
    if (_revision == info.revision) return;
    _revision = info.revision;
    final int rows = _rows(info.table.length);
    final Uint32List data = Uint32List(rows * 4096)..setAll(0, info.table);
    gl.activeTexture(Gl.TEXTURE1);
    gl.bindTexture(Gl.TEXTURE_2D, _looks);
    gl.texImage2D(Gl.TEXTURE_2D, 0, Gl.RGBA32UI, 1024.toJS, rows.toJS, 0.toJS, Gl.RGBA_INTEGER, Gl.UNSIGNED_INT, data.toJS);
    _nearest(Gl.TEXTURE_2D);
  }

  void _uploadPlanes() {
    final int rows = _rows(info.planes.length);
    final Float32List data = Float32List(rows * 4096)..setAll(0, info.planes);
    gl.activeTexture(Gl.TEXTURE2);
    gl.bindTexture(Gl.TEXTURE_2D, _planes);
    gl.texImage2D(Gl.TEXTURE_2D, 0, Gl.RGBA32F, 1024.toJS, rows.toJS, 0.toJS, Gl.RGBA, Gl.FLOAT, data.toJS);
    _nearest(Gl.TEXTURE_2D);
  }

  /// The shaders drop holes at half alpha. Other texels are opaque to a ray,
  /// however faint, so they stay above it.
  void _uploadTiles() {
    final int depth = math.max(1, info.tiles.length);
    final Uint32List data = Uint32List(256 * depth);
    for (final (int i, Uint32List tile) in info.tiles.indexed) {
      for (int k = 0; k < 256; k++) {
        final int texel = tile[k];
        data[i * 256 + k] = texel >>> 24 == 0 ? 0 : texel >>> 24 < 128 ? texel & 0xffffff | 0x80000000 : texel;
      }
    }
    gl.activeTexture(Gl.TEXTURE0);
    gl.bindTexture(Gl.TEXTURE_2D_ARRAY, _tiles);
    gl.texImage3D(Gl.TEXTURE_2D_ARRAY, 0, Gl.RGBA8, 16, 16, depth, 0, Gl.RGBA,
        Gl.UNSIGNED_BYTE, data.buffer.asUint8List().toJS);
    _nearest(Gl.TEXTURE_2D_ARRAY, wrap: Gl.REPEAT);
  }

  void _nearest(int target, {int wrap = Gl.CLAMP_TO_EDGE}) {
    gl.texParameteri(target, Gl.TEXTURE_MIN_FILTER, Gl.NEAREST);
    gl.texParameteri(target, Gl.TEXTURE_MAG_FILTER, Gl.NEAREST);
    gl.texParameteri(target, Gl.TEXTURE_WRAP_S, wrap);
    gl.texParameteri(target, Gl.TEXTURE_WRAP_T, wrap);
  }

  void put(MeshSection section, {required bool half}) {
    if (section.blends.isNotEmpty) info.blend(section.blends);
    final SectionMesh mesh = section.mesh;
    if (mesh.length == 0) return;
    fresh = true;
    final web.WebGLTexture texture = gl.createTexture()!;
    final int rows = (mesh.length + 2047) >> 11, whole = mesh.length >> 11, rest = mesh.length & 2047;
    _meshBytes += rows * _rowBytes;
    gl.activeTexture(Gl.TEXTURE4);
    gl.bindTexture(Gl.TEXTURE_2D, texture);
    gl.texStorage2D(Gl.TEXTURE_2D, 1, Gl.RG32UI, 2048, rows);
    _nearest(Gl.TEXTURE_2D);
    final JSUint32Array quads = mesh.quads.toJS;
    if (whole > 0) {
      gl.texSubImage2D(Gl.TEXTURE_2D, 0, 0, 0, 2048.toJS, whole.toJS, Gl.RG_INTEGER.toJS, Gl.UNSIGNED_INT, quads, 0);
    }
    if (rest > 0) {
      gl.texSubImage2D(Gl.TEXTURE_2D, 0, 0, whole, rest.toJS, 1.toJS, Gl.RG_INTEGER.toJS, Gl.UNSIGNED_INT, quads, whole * 4096);
    }
    final int size = half ? RegionMesher.size * 2 : RegionMesher.size;
    _sections[(section.x, section.z, section.part, half)] =
        _Section(section.x * size, section.z * size, size, section.part, half, texture, mesh.ranges);
  }

  void dispose() {
    for (final _Section s in _sections.values) {
      gl.deleteTexture(s.texture);
    }
    _sections.clear();
    for (final web.WebGLTexture? t in <web.WebGLTexture?>[_tiles, _looks, _planes, ..._cuts]) {
      gl.deleteTexture(t);
    }
  }

  /// Binds the image of one side of the box. False where it shows only air.
  bool _cut(int side, SliceBox box) {
    final int at = switch (side) {
      0 => box.y.$2, 1 => box.y.$1, 2 => box.x.$2, 3 => box.x.$1, 4 => box.z.$2, _ => box.z.$1,
    };
    gl.activeTexture(Gl.TEXTURE3);
    if (_cutAt[side] == at) {
      gl.bindTexture(Gl.TEXTURE_2D, _cuts[side]);
      return _cuts[side] != null;
    }
    _cutAt[side] = at;
    final CutImage? image = _cutter.cut(side, at);
    if (image == null) {
      gl.deleteTexture(_cuts[side]);
      _cuts[side] = null;
      return false;
    }
    info.blend(info.blends.take());
    gl.bindTexture(Gl.TEXTURE_2D, _cuts[side] ??= gl.createTexture()!);
    gl.pixelStorei(Gl.UNPACK_ALIGNMENT, 2);
    gl.texImage2D(Gl.TEXTURE_2D, 0, Gl.R16UI, image.width.toJS, image.height.toJS, 0.toJS, Gl.RED_INTEGER, Gl.UNSIGNED_SHORT, image.looks.toJS);
    gl.pixelStorei(Gl.UNPACK_ALIGNMENT, 4);
    _nearest(Gl.TEXTURE_2D);
    return true;
  }

  void _frame(int w, int h) {
    fresh = false;
    host.resize(w, h);
    // Views copy the top left corner.
    gl.viewport(0, host.canvas.height - h, w, h);
    gl.enable(Gl.DEPTH_TEST);
    gl.depthFunc(Gl.LEQUAL);
    gl.disable(Gl.BLEND);
    gl.clearColor(0, 0, 0, 0);
  }

  void _tables() {
    _uploadLooks();
    gl.activeTexture(Gl.TEXTURE0);
    gl.bindTexture(Gl.TEXTURE_2D_ARRAY, _tiles);
    gl.activeTexture(Gl.TEXTURE1);
    gl.bindTexture(Gl.TEXTURE_2D, _looks);
    gl.activeTexture(Gl.TEXTURE2);
    gl.bindTexture(Gl.TEXTURE_2D, _planes);
  }

  void _units(GlProgram p) {
    gl.uniform1i(p['uTiles'], 0);
    gl.uniform1i(p['uLooks'], 1);
    gl.uniform1i(p['uPlanes'], 2);
    gl.uniform1i(p['uCut'], 3);
    gl.uniform1i(p['uQuads'], 4);
  }

  /// Draws the orbit camera, [scale] pixels per lens unit with the lens origin
  /// at ([dx], [dy]). [over] keeps the last picture under this one.
  void orbit(OrbitLens lens, int w, int h, double scale, double dx, double dy,
      {double dim = 1, bool over = false, bool half = false, required bool textured}) {
    _frame(w, h);
    gl.clear(over ? Gl.DEPTH_BUFFER_BIT : Gl.COLOR_BUFFER_BIT | Gl.DEPTH_BUFFER_BIT);
    final (matrix: Float32List view, eye: Point? eye) = lens.view(scale, dx, dy, w, h);
    final double pixels = lens.unit * scale;
    final Set<String> flags = info.flat ? const <String>{'CAVES'} : textured ? const <String>{} : const <String>{'FLAT'};
    final double n = area.width.toDouble();
    final Float32List near = Float32List.fromList(<double>[
      -lens.sx / n, 0, -lens.sz / n, (lens.centerX * lens.sx + lens.centerZ * lens.sz) / n + .71]);
    final SliceBox box = lens.box, full = area.local(area.limits);
    void common(GlProgram p, [bool half = false]) {
      if (half) {
        // Cells that a cut would split stay behind the image of the cut.
        gl.uniformMatrix4fv(p['uView'], false, _doubled(view).toJS);
        gl.uniform3i(p['uMin'], (box.x.$1 + 1) >> 1, (box.y.$1 + 1) >> 1, (box.z.$1 + 1) >> 1);
        gl.uniform3i(p['uMax'], ((box.x.$2 + 1) >> 1) - 1, ((box.y.$2 + 1) >> 1) - 1, ((box.z.$2 + 1) >> 1) - 1);
      } else {
        gl.uniformMatrix4fv(p['uView'], false, view.toJS);
        gl.uniform3i(p['uMin'], box.x.$1, box.y.$1, box.z.$1);
        gl.uniform3i(p['uMax'], box.x.$2, box.y.$2, box.z.$2);
      }
      _units(p);
      gl.uniform1iv(p['uLight'], _orbitLight);
      gl.uniform1i(p['uJitter'], info.flat ? 0 : 7);
      gl.uniform1f(p['uDim'], dim);
      gl.uniform4fv(p['uNear'], near.toJS);
    }

    // The images add looks, so they come before the tables.
    final List<int> cuts = <int>[
      for (final (int side, int at) in <(int, int)>[
        (0, box.y.$2 + 1), (1, box.y.$1), (2, box.x.$2 + 1), (3, box.x.$1), (4, box.z.$2 + 1), (5, box.z.$1),
      ])
        if (lens.faces(side, at, at) && _cut(side, box)) side,
    ];
    _tables();
    // The box sides are nearest and hide the most.
    gl.disable(Gl.CULL_FACE);
    if (cuts.isNotEmpty) {
      final GlProgram p = host.use('cut', flags);
      gl.bindVertexArray(host.empty);
      common(p);
      for (final int side in cuts) {
        _cut(side, box);
        gl.uniform1i(p['uSide'], side);
        gl.drawArrays(Gl.TRIANGLE_STRIP, 0, 4);
      }
    }
    gl.enable(Gl.CULL_FACE);
    gl.bindVertexArray(host.corners);
    gl.activeTexture(Gl.TEXTURE4);
    // Nothing dark can show from above until a cut opens it.
    final bool dark = box != full || lens.rising;
    final List<_Section> visible = _visible(lens, view, half, dark);
    final double bleed = .02 / pixels * _farthest(view, box);
    void faces(Set<String> flags, int from, int to) {
      final GlProgram p = host.use('quad', flags);
      common(p, half);
      // Neighbors overlap by a fiftieth of a pixel, or gaps show through.
      gl.uniform1f(p['uBleed'], bleed);
      for (final _Section s in visible) {
        gl.bindTexture(Gl.TEXTURE_2D, s.texture);
        for (int side = 0; side < 6; side++) {
          final int low = side < 2 ? 0 : side < 4 ? s.x : s.z;
          if (!lens.faces(side, low, low + (side < 2 ? area.height : s.size))) continue;
          _draw(p, s, SectionMesh.range(side, from), SectionMesh.range(side, to) + 1);
        }
      }
    }

    if (!textured) return faces(flags, FaceBucket.plantCube, FaceBucket.cutout);
    faces(flags, FaceBucket.opaque, FaceBucket.opaque);
    faces(const <String>{'CUTOUT'}, FaceBucket.cutout, FaceBucket.inner);
    gl.disable(Gl.CULL_FACE);
    for (final int range in <int>[SectionMesh.shapes, SectionMesh.wetShapes, if (dark) ...<int>[SectionMesh.buried, SectionMesh.wetBuried]]) {
      final Iterable<_Section> filled = visible.where((_Section s) => s.ranges[range + 1] > s.ranges[range]);
      if (filled.isEmpty) continue;
      final bool wet = range == SectionMesh.wetShapes || range == SectionMesh.wetBuried;
      final GlProgram p = host.use('shape', wet ? const <String>{'WET'} : const <String>{});
      common(p);
      gl.uniform1i(p['uBuried'], range >= SectionMesh.buried ? 1 : 0);
      eye == null
          ? gl.uniform4f(p['uToward'], lens.sx * lens.up, lens.tilt, lens.sz * lens.up, 0)
          : gl.uniform4f(p['uToward'], eye.x, eye.y, eye.z, 1);
      gl.uniform1i(p['uFluid'], info.fluidLayer);
      int b(bool v) => v ? 1 : 0;
      gl.uniform3i(p['uLowCut'], b(box.x.$1 > full.x.$1), b(box.y.$1 > full.y.$1), b(box.z.$1 > full.z.$1));
      gl.uniform3i(p['uHighCut'], b(box.x.$2 < full.x.$2), b(box.y.$2 < full.y.$2), b(box.z.$2 < full.z.$2));
      for (final _Section s in filled) {
        gl.bindTexture(Gl.TEXTURE_2D, s.texture);
        _draw(p, s, range, range + 1);
      }
    }
  }

  void _draw(GlProgram p, _Section s, int from, int to) {
    final int first = s.ranges[from], count = s.ranges[to] - first;
    if (count == 0) return;
    gl.uniform2i(p['uAt'], s.half ? s.x >> 1 : s.x, s.half ? s.z >> 1 : s.z);
    for (int at = 0; at < count; at += RegionGl.batch) {
      gl.uniform1i(p['uBase'], first + at);
      gl.drawElements(Gl.TRIANGLES, math.min(RegionGl.batch, count - at) * 6, Gl.UNSIGNED_SHORT, 0);
    }
  }

  static Float32List _doubled(Float32List view) => Float32List.fromList(<double>[
    for (int i = 0; i < 16; i++) i < 12 ? view[i] * 2 : view[i],
  ]);

  static final JSInt32Array _orbitLight = Int32List.fromList(const <int>[255, 130, 170, 215, 198, 182]).toJS;
  static final JSInt32Array _walkLight = Int32List.fromList(const <int>[255, 132, 178, 215, 198, 182]).toJS;

  /// How many times smaller than at the pivot the farthest corner of the box is.
  static double _farthest(Float32List view, SliceBox box) =>
      math.max(view[3] * box.x.$1, view[3] * (box.x.$2 + 1)) + math.max(view[7] * box.y.$1, view[7] * (box.y.$2 + 1)) +
      math.max(view[11] * box.z.$1, view[11] * (box.z.$2 + 1)) + view[15];

  /// Whether a part of a box can be in the picture.
  static bool _seen(Float32List view, double x, double y, double z, double wide, double tall) {
    int outside = 15;
    for (int i = 0; i < 8 && outside != 0; i++) {
      final double px = i & 1 == 0 ? x : x + wide, py = i & 2 == 0 ? y : y + tall, pz = i & 4 == 0 ? z : z + wide;
      double row(int r) => view[r] * px + view[r + 4] * py + view[r + 8] * pz + view[r + 12];
      final double u = row(0), v = row(1), w = row(3);
      outside &= (u < -w ? 1 : 0) | (u > w ? 2 : 0) | (v < -w ? 4 : 0) | (v > w ? 8 : 0);
    }
    return outside == 0;
  }

  /// Sections inside the picture and the cut box, nearest first.
  List<_Section> _visible(OrbitLens lens, Float32List view, bool half, bool dark) {
    final Point? eye = lens.eye;
    final List<(double, _Section)> found = <(double, _Section)>[];
    final double low = lens.box.y.$1 - 1, high = lens.box.y.$2 + 2;
    for (final _Section s in _sections.values) {
      if (s.half != half || s.part == MeshPart.dark && !dark) continue;
      if (s.x > lens.box.x.$2 || s.x + s.size <= lens.box.x.$1 ||
          s.z > lens.box.z.$2 || s.z + s.size <= lens.box.z.$1) {
        continue;
      }
      final double middle = s.size / 2, x = s.x + middle, z = s.z + middle;
      if (!_seen(view, s.x - 1, low, s.z - 1, s.size + 2, high - low)) continue;
      found.add((
        eye == null ? -(x * lens.sx + z * lens.sz) : (x - eye.x) * (x - eye.x) + (z - eye.z) * (z - eye.z),
        s,
      ));
    }
    found.sort(((double, _Section) a, (double, _Section) b) => a.$1.compareTo(b.$1));
    return <_Section>[for (final (double, _Section) f in found) f.$2];
  }

  /// First-person camera with the lights and fog of [RegionWalk].
  void walk(RegionWalk player, int w, int h) {
    _frame(w, h);
    // The sky covers every pixel.
    gl.clear(Gl.DEPTH_BUFFER_BIT);
    final double wide = math.tan(player.fov * math.pi / 360), tall = wide * h / w;
    final double sy = math.sin(player.yaw), cy = math.cos(player.yaw);
    final double sp = math.sin(player.pitch), cp = math.cos(player.pitch);
    final double ex = player.x, ey = player.y + 1.62, ez = player.z;
    final (double fx, double fy, double fz) = (sy * cp, sp, -cy * cp);
    const double near = .04, far = 60;
    const double a = (far + near) / (far - near), b = -2 * far * near / (far - near);
    final double rx = cy / wide, rz = sy / wide;
    final double ux = -sy * sp / tall, uy = cp / tall, uz = cy * sp / tall;
    final Float32List view = Float32List.fromList(<double>[
      rx, ux, fx * a, fx,
      0, uy, fy * a, fy,
      rz, uz, fz * a, fz,
      -(rx * ex + rz * ez), -(ux * ex + uy * ey + uz * ez),
      -(fx * ex + fy * ey + fz * ez) * a + b, -(fx * ex + fy * ey + fz * ez),
    ]);
    final GlProgram sky = host.use('sky', const <String>{});
    gl.bindVertexArray(host.empty);
    gl.disable(Gl.CULL_FACE);
    gl.depthMask(false);
    gl.uniform3f(sky['uTilt'], sp, cp, tall);
    gl.drawArrays(Gl.TRIANGLES, 0, 3);
    gl.depthMask(true);
    gl.bindVertexArray(host.corners);
    _tables();
    final List<(double, _Section)> found = <(double, _Section)>[];
    for (final _Section s in _sections.values) {
      if (s.half) continue;
      final double dx = ex - ex.clamp(s.x - 1, s.x + s.size + 1), dz = ez - ez.clamp(s.z - 1, s.z + s.size + 1);
      if (dx * dx + dz * dz > 51 * 51) continue;
      // Behind the camera when every corner of the column is.
      final double middle = s.size / 2, cx = s.x + middle - ex, cz = s.z + middle - ez;
      if (cx * fx + cz * fz + (middle + 1) * (fx.abs() + fz.abs()) + 51 * fy.abs() < 0) continue;
      found.add((dx * dx + dz * dz, s));
    }
    found.sort(((double, _Section) a, (double, _Section) b) => a.$1.compareTo(b.$1));
    final SliceBox box = player.box;
    void common(GlProgram p) {
      gl.uniformMatrix4fv(p['uView'], false, view.toJS);
      gl.uniform3i(p['uMin'], box.x.$1, box.y.$1, box.z.$1);
      gl.uniform3i(p['uMax'], box.x.$2, box.y.$2, box.z.$2);
      _units(p);
      gl.uniform1iv(p['uLight'], _walkLight);
      gl.uniform1i(p['uJitter'], 0);
      gl.uniform1f(p['uDim'], 1);
      gl.uniform1f(p['uBleed'], .0004);
      gl.uniform3f(p['uEye'], ex, ey, ez);
      gl.uniform3f(p['uForward'], fx, fy, fz);
      gl.uniform1i(p['uFluid'], info.fluidLayer);
      gl.uniform1i(p['uBuried'], 0);
      gl.uniform3i(p['uLowCut'], 1, 1, 1);
      gl.uniform3i(p['uHighCut'], 1, 1, 1);
    }

    gl.enable(Gl.CULL_FACE);
    gl.activeTexture(Gl.TEXTURE4);
    for (final bool cutout in <bool>[false, true]) {
      final GlProgram p = host.use('quad', cutout ? const <String>{'WALK', 'CUTOUT'} : const <String>{'WALK'});
      common(p);
      final int from = cutout ? FaceBucket.cutout : FaceBucket.opaque, to = cutout ? FaceBucket.stacked : FaceBucket.opaque;
      for (final (double, _Section) f in found) {
        final _Section s = f.$2;
        gl.bindTexture(Gl.TEXTURE_2D, s.texture);
        for (int side = 0; side < 6; side++) {
          // A side can only face the eye from its own half space.
          if (side == 2 && ex < s.x || side == 3 && ex > s.x + s.size ||
              side == 4 && ez < s.z || side == 5 && ez > s.z + s.size) {
            continue;
          }
          _draw(p, s, SectionMesh.range(side, from), SectionMesh.range(side, to) + 1);
        }
      }
    }
    gl.disable(Gl.CULL_FACE);
    for (final (int range, Set<String> flags) in const <(int, Set<String>)>[
      (SectionMesh.shapes, <String>{'WALK'}), (SectionMesh.wetShapes, <String>{'WALK', 'WET'}),
    ]) {
      final Iterable<(double, _Section)> filled =
          found.where(((double, _Section) f) => f.$2.ranges[range + 1] > f.$2.ranges[range]);
      if (filled.isEmpty) continue;
      final GlProgram p = host.use('shape', flags);
      common(p);
      for (final (double, _Section) f in filled) {
        gl.bindTexture(Gl.TEXTURE_2D, f.$2.texture);
        _draw(p, f.$2, range, range + 1);
      }
    }
  }
}
