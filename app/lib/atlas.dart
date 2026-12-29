import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'bundle.dart' show Blocks;
import 'entity_textures.dart';
import 'pixels.dart';
import 'preview.dart' show Model;

part 'voxel_shape.dart';
part 'shape_plane.dart';
part 'entity_models.dart';
part 'block_models.dart';
part 'item_models.dart';
part 'mod_art.dart';

typedef Json = Map<String, dynamic>;

/// Blocks as the game draws them, with images from Mojang or a resource pack.
/// Iris' own shapes stand in for whatever neither of them has.
class Atlas {
  static const String _blocks = 'assets/minecraft/textures/block/', _itemSprites = 'assets/minecraft/textures/item/';
  final _IrisShapes _iris;
  final Map<String, Uint8List> _images;
  final Map<String, String> _modelFiles;
  final _ModArt _modded;
  final String sourceLabel;
  final Map<String, Pixels> _textures = <String, Pixels>{};
  final Map<String, Pixels> _sprites = <String, Pixels>{};
  final Map<ItemFace, Pixels?> _items = <ItemFace, Pixels?>{};
  final Map<String, bool> _drawable = <String, bool>{};
  late final _BlockModels _game = _BlockModels((String path) => _modelFiles[path]);
  final Map<String, _Geometry> _built = <String, _Geometry>{};

  Atlas(
    Map<String, Uint8List> shapes,
    Map<String, Uint8List> images, {
    required String sourceLabel,
    Map<String, String> modelFiles = const <String, String>{},
    Map<String, Uint8List> mods = const <String, Uint8List>{},
  }) : this._(_IrisShapes(shapes), images, sourceLabel, modelFiles, mods);

  Atlas._(this._iris, this._images, this.sourceLabel, this._modelFiles, Map<String, Uint8List> mods)
    : _modded = _ModArt(mods, _modelFiles, _iris);

  List<String> get blocks => _iris.blocks;

  /// Whether there is a shape for the block that has this [atlasName].
  bool knows(String block) => !block.contains(':')
      ? _iris.knows(block)
      : _drawable[block] ??= _modded.has(block) && _geometry(block, const <String, String>{}).planes.isNotEmpty;

  /// The same geometry with other block images, and the files of [mods] by their path in the jar. Anything drawn with
  /// this atlas stays as it is, so views replace their atlas and draw again.
  Atlas withImages(
    Map<String, Uint8List> images, {
    required String sourceLabel,
    Map<String, String> modelFiles = const <String, String>{},
    Map<String, Uint8List> mods = const <String, Uint8List>{},
  }) => Atlas._(_iris, images, sourceLabel, modelFiles, mods);

  /// The same files with nothing decoded and their bytes where [place] says, to
  /// send to another thread. It gets the same blocks in the same order each time.
  Atlas sealed(Uint8List Function(Uint8List block) place) {
    Map<String, V> move<V>(Map<String, V> files) =>
        switch (files) { final Blocks<V> blocks => blocks.placed(place), _ => files };
    return Atlas(move(_iris.files), move(_images),
        sourceLabel: sourceLabel, modelFiles: move(_modelFiles), mods: move(_modded.files));
  }

  /// What this atlas was made from.
  ({Map<String, Uint8List> shapes, Map<String, Uint8List> images, Map<String, String> models, Map<String, Uint8List> mods})
  get sources => (shapes: _iris.files, images: _images, models: _modelFiles, mods: _modded.files);

  /// Usable block and item images from Mojang's client or a resource pack, keyed by
  /// their vanilla path. Renamed blocks are aliased.
  static Map<String, Uint8List> gameImages(Map<String, Uint8List> files) {
    final RegExp pattern = RegExp('^($_blocks|$_itemSprites)[a-z0-9_]+\\.png\$');
    final Map<String, Uint8List> images = <String, Uint8List>{};
    int remaining = 64 * 1024 * 1024;
    for (final MapEntry<String, Uint8List> file in files.entries) {
      final int size = file.value.length;
      final bool entity = entityFiles.contains(file.key);
      if (!entity && !pattern.hasMatch(file.key) || size < 24 || size > 4 * 1024 * 1024) continue;
      remaining -= size;
      if (remaining < 0) throw const FormatException('Block and item images exceed 64 MiB.');
      if (_visible(file.value, sheet: entity ? file.key : null)) images[file.key] = file.value;
    }
    if (images.isEmpty) {
      throw const FormatException('No usable Minecraft block textures found.');
    }
    void alias(String name, String other) {
      final Uint8List? image = images['$_blocks$other.png'];
      if (image != null) images['$_blocks$name.png'] ??= image;
    }

    alias('purpur_pillar', 'purpur_pillar_side');
    alias('quartz_pillar', 'quartz_pillar_side');
    alias('chain', 'iron_chain');
    alias('iron_chain', 'chain');
    return images;
  }

  static bool _visible(Uint8List data, {required String? sheet}) {
    final ByteData header = ByteData.sublistView(data);
    final int w = header.getUint32(16), h = header.getUint32(20);
    if (w == 0 || h == 0 || w * h > 4194304) return false;
    if (sheet == null) {
      if (h < w || h % w != 0) return false;
    } else if (w != h * (wideEntityFiles.contains(sheet) ? 2 : 1)) {
      return false;
    }
    try {
      return Pixels.decode(data).rgba.take(w * w).any((int p) => p >>> 24 > 0);
    } catch (_) {
      return false;
    }
  }

  Pixels texture(String id) => _textures.putIfAbsent(id, () {
    final String name = _plain(id);
    if (name.contains(':')) return _modded.texture(name);
    final Uint8List? image = _images[_assetPath('textures', name, 'png')];
    // A missing image leaves the face transparent instead of failing the preview.
    return image == null ? Pixels(16, 16) : Pixels.decode(image);
  });

  /// Whether the images of the game are missing. A mod has its own in its jar.
  bool get bare => _images.isEmpty;

  bool _unseen(String block) => bare && !(block.contains(':') && knows(block));

  Pixels icon(String block, [Map<String, String> state = const {}]) =>
      _unseen(block) ? Model.diagramBlock(block) : render(block, state);

  /// The [icon] when nothing is left to draw for it.
  Pixels? drawnIcon(String block, [Map<String, String> state = const {}]) =>
      _unseen(block) ? Model.diagramBlock(block) : _sprites['$block$state'];

  // Intrinsic water plants have no waterlogged property in Minecraft. Iris
  // can also omit a property whose value is the block's default.
  static bool containsWater(String block, String? waterlogged) {
    if (const {
      'water', 'bubble_column', 'kelp', 'kelp_plant', 'seagrass', 'tall_seagrass',
    }.contains(block)) {
      return true;
    }
    if (waterlogged != null) return waterlogged == 'true';
    return block == 'sea_pickle' || block.endsWith('_coral') ||
        block.endsWith('_coral_fan') || block.endsWith('_coral_wall_fan');
  }

  /// Orthographic block view. Each face's basis rotates with the model so
  /// partial elements, crossed foliage and directional grain keep their UVs.
  /// Icons, thumbnails and maps share the result, so nobody may draw on it.
  Pixels render(String block, [Map<String, String> state = const {}, int density = 1]) {
    if(density<1 || density>8) throw RangeError.range(density,1,8);
    if (density > 1) return _render(block, state, density);
    final String key = '$block$state';
    if (_sprites[key] case final Pixels ready?) return ready;
    // 19 KB each.
    if (_sprites.length >= 512) _sprites.remove(_sprites.keys.first);
    return _sprites[key] = _render(block, state, 1);
  }

  Pixels _render(String block, Map<String, String> state, int density, {_IconFrame? frame, _Geometry? geometry}) {
    final int edge = 68 * density;
    if (geometry == null && _unseen(block)) return Pixels(edge, edge);
    final wet = block != 'water' && block != 'bubble_column' &&
        containsWater(block, state['waterlogged']);
    geometry ??= _geometry(block, state);
    final List<_Surface> surfaces = <_Surface>[
      for (final _Surface plane in geometry.planes)
        if (plane.det > 0.00001) plane,
    ];
    // Fit oversized models in screen space. Water and solid share the
    // same camera, and submerged faces keep their original coordinates.
    if (block.endsWith('_banner') ||
        block.endsWith('copper_golem_statue') ||
        block == 'dragon_head' || block == 'dragon_wall_head') {
      final corners = [
        for (final f in surfaces) ...[f.a, f.b, f.c, f.b + f.c - f.a],
        if (wet) ...[const _Point(-8, 0, 8), const _Point(8, 0, -8),
          const _Point(-8, 8, -8), const _Point(8, -8, 8)],
      ];
      if (corners.isNotEmpty) {
        final us = corners.map((p) => p.u), vs = corners.map((p) => p.v);
        final left = us.reduce(math.min), right = us.reduce(math.max);
        final top = vs.reduce(math.min), bottom = vs.reduce(math.max);
        frame = (u: (left + right) / 2, v: (top + bottom) / 2,
            scale: math.min(1.0, 64 / math.max(right - left, bottom - top)));
      }
    }
    final water = !wet ? null : frame == null
        ? _water.putIfAbsent(density, () => render('water', const {}, density))
        : _render('water', const {}, density, frame: frame);
    final Pixels target = Pixels(edge, edge);
    if (water != null) target.rgba.setAll(0, water.rgba);
    surfaces.sort((a, b) => a.depth.compareTo(b.depth));
    // A tilted handle can cross in front of its base. Sorting the centers
    // alone puts the entire handle on one side of that surface.
    final depths = geometry.shape != null && surfaces.length > 1
        ? Float32List(target.width * target.height)
        : null;
    for (final surface in surfaces) {
      surface.draw(target, water, density, depths, frame);
    }
    return target;
  }

  late final _water = <int,Pixels>{};

  /// Resolve a voxel face from the same model and private texture cache used
  /// by the sprite renderer. Overlay tints (including grass sides) compose
  /// over the base layer. Cutout texels stay open to the ray behind them.
  Uint32List face(String block, Map<String,String> state, String direction) =>
      _face(block, state, direction, true);

  Uint32List _face(String block, Map<String,String> state, String direction, bool fillWater) {
    final pixels=Uint32List(256);
    if(_unseen(block) || !knows(block)) return pixels;
    if(fillWater && block!='water' && containsWater(block,state['waterlogged'])) {
      pixels.setAll(0,face('water',const {},direction));
    }
    _geometry(block, state).project(_sides.indexOf(direction), pixels);
    return pixels;
  }
}

class _Point {
  final double x, y, z;
  const _Point(this.x, this.y, this.z);
  factory _Point.read(List v) =>
      _Point(v[0].toDouble() - 8, v[1].toDouble() - 8, v[2].toDouble() - 8);
  double get u => 34 + (x - z) * 2;
  double get v => 34 + (x + z) - y * 2;
  double get depth => x + y + z;
  _Point operator +(_Point p) => _Point(x + p.x, y + p.y, z + p.z);
  _Point operator -(_Point p) => _Point(x - p.x, y - p.y, z - p.z);
  _Point operator *(double n) => _Point(x * n, y * n, z * n);
  double dot(_Point p) => x * p.x + y * p.y + z * p.z;
  _Point cross(_Point p) => _Point(y*p.z-z*p.y, z*p.x-x*p.z, x*p.y-y*p.x);
  _Point get inverse => this * (1 / dot(this));

  _Point rotate(String axis, num angle, [bool rescale = false]) {
    if (angle == 0) return this;
    // Crossed plant models turn every vertex by 45 degrees. Use the rounded
    // cosine and sine of double-precision pi/4 directly. A one-bit difference
    // between system math libraries can move a texel across a face boundary.
    const double sin45 = 1 / math.sqrt2;
    final bool diagonal = angle == 45 || angle == -45;
    final c = diagonal ? math.sqrt1_2 : math.cos(angle * math.pi / 180),
        s = diagonal ? (angle < 0 ? -sin45 : sin45) : math.sin(angle * math.pi / 180);
    final scale = rescale ? 1 / c.abs() : 1.0;
    return switch (axis) {
      'x' => _Point(x, (y*c-z*s)*scale, (y*s+z*c)*scale),
      'y' => _Point((x*c+z*s)*scale, y, (z*c-x*s)*scale),
      'z' => _Point((x*c-y*s)*scale, (x*s+y*c)*scale, z),
      _ => throw FormatException(axis),
    };
  }
}

typedef _IconFrame = ({double u, double v, double scale});

class _Surface {
  final _Point a, b, c;
  final Pixels texture;
  final int tint;
  final int? _light;
  final List<num> uv;
  final int turns;
  _Surface(this.a, this.b, this.c, this.texture, this.tint, this._light, this.uv, this.turns);

  late final _Point origin = (a + const _Point(8,8,8)) * (1 / 16);
  late final _Point horizontal = (b - a).inverse * 16;
  late final _Point vertical = (c - a).inverse * 16;
  late final _Point normal = vertical.cross(horizontal);
  late final int side = _side(normal);

  /// The side whose light the face gets.
  int get light => _light ?? side;

  double get depth => (b.depth + c.depth) / 2;
  double get det => (b.u - a.u) * (c.v - a.v) - (c.u - a.u) * (b.v - a.v);

  @pragma('dart2js:index-bounds:trust')
  void draw(Pixels target, Pixels? water, int density, Float32List? depths, _IconFrame? frame) {
    final double light = const <double>[1.0, .51, .67, .84, .78, .71][this.light];
    final d = det;
    final red = (tint >> 16) / 255,
        green = ((tint >> 8) & 255) / 255,
        blue = (tint & 255) / 255;
    final scale = frame?.scale ?? 1.0;
    final du = (frame?.u ?? 34) - 34 / scale - a.u;
    final dv = (frame?.v ?? 34) - 34 / scale - a.v;
    final resolution = scale * density;
    final double bu = b.u - a.u, bv = b.v - a.v, cu = c.u - a.u, cv = c.v - a.v;
    // Each face covers only part of the sprite, especially on articulated
    // models. Visit its projected rectangle instead of scanning every pixel.
    (int, int) span(double offset, double ab, double ac, int limit) {
      final lo = (math.min(0.0, ab) + math.min(0.0, ac) - offset) * resolution;
      final hi = (math.max(0.0, ab) + math.max(0.0, ac) - offset) * resolution;
      return (lo.floor().clamp(0, limit), hi.ceil().clamp(0, limit));
    }
    final (x0, x1) = span(du, bu, cu, target.width);
    final (y0, y1) = span(dv, bv, cv, target.height);
    if (x1 <= x0 || y1 <= y0) return;
    final int width = target.width;
    final Uint32List pixels = target.rgba;
    final Uint32List? fluid = water?.rgba;
    final Uint32List texels = texture.rgba;
    final int columns = texture.width, rows = texture.height;
    final double u0 = uv[0].toDouble(), v0 = uv[1].toDouble();
    final double us = uv[2] - u0, vs = uv[3] - v0;
    for (int py = y0; py < y1; py++) {
      final double y = (py + 0.5) / resolution + dv;
      for (int px = x0; px < x1; px++) {
        final double x = (px + 0.5) / resolution + du;
        final double u = (x * cv - y * cu) / d;
        if (u < 0 || u >= 1) continue;
        final double v = (y * bu - x * bv) / d;
        if (v < 0 || v >= 1) continue;
        final double across = turns == 0 ? u : turns == 1 ? v : turns == 2 ? 1-u : 1-v;
        final double down = turns == 0 ? v : turns == 1 ? 1-u : turns == 2 ? 1-v : u;
        final int texel = texels[
            _texel((v0 + vs * down) * columns / 16, rows - 1) * columns +
            _texel((u0 + us * across) * columns / 16, columns - 1)];
        final int opacity = texel >>> 24;
        if (opacity == 0) continue;
        final int at = py * width + px;
        if (depths != null) {
          final depth = 128 + a.depth + u * (b.depth - a.depth) + v * (c.depth - a.depth);
          if (depth < depths[at] - .0001) continue;
          if (opacity == 255) depths[at] = depth;
        }
        double wet = 0;
        if (fluid != null) {
          // The icon ray follows (1,1,1). Only the distance from the first
          // water face to the model is submerged. Flush faces stay dry.
          final double entry = math.max(a.x + u * (b.x - a.x) + v * (c.x - a.x),
              math.max(a.y + u * (b.y - a.y) + v * (c.y - a.y),
                  a.z + u * (b.z - a.z) + v * (c.z - a.z)));
          if (entry < 7.999) {
            wet = (fluid[at] >>> 24) / 255 * math.min(1.0, (8 - entry) * math.sqrt(3) / 16);
          }
        }
        double cr = (texel & 255) * light * red;
        double cg = (texel >> 8 & 255) * light * green;
        double cb = (texel >> 16 & 255) * light * blue;
        if (wet != 0) {
          final int under = fluid![at];
          cr = cr * (1 - wet) + (under & 255) * wet;
          cg = cg * (1 - wet) + (under >> 8 & 255) * wet;
          cb = cb * (1 - wet) + (under >> 16 & 255) * wet;
        }
        if (opacity == 255) {
          pixels[at] = 0xff000000 | _texel(cb, 255) << 16 | _texel(cg, 255) << 8 | _texel(cr, 255);
          continue;
        }
        final double alpha = opacity / 255;
        final int behind = pixels[at];
        final double back = (behind >>> 24) / 255 * (1 - alpha), out = alpha + back;
        pixels[at] = _texel(255 * out, 255) << 24 |
            _texel((cb * alpha + (behind >> 16 & 255) * back) / out, 255) << 16 |
            _texel((cg * alpha + (behind >> 8 & 255) * back) / out, 255) << 8 |
            _texel((cr * alpha + (behind & 255) * back) / out, 255);
      }
    }
  }
}
