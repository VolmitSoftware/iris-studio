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

typedef Json = Map<String, dynamic>;

/// Studio preview geometry with vanilla block images from Mojang or a resource pack.
class Atlas {
  static const String _blocks = 'assets/minecraft/textures/block/';
  final Map<String, Uint8List> _shapes;
  final Map<String, Uint8List> _images;
  final String sourceLabel;
  final Map<String, Json> _json;
  final Map<String, Pixels> _textures = <String, Pixels>{};
  final Map<String, Pixels> _sprites = <String, Pixels>{};
  late final List<String> blocks = <String>[
    for (final String name in _shapes.keys)
      if (name.startsWith('studio/blockstates/') && name.endsWith('.json'))
        name.split('/').last.split('.').first,
  ]..sort();

  /// Whether [blocks] has this name.
  bool knows(String block) => _shapes.containsKey('studio/blockstates/$block.json');

  final _BlockModels _library;
  late final bool _hasGeometry = _library.files.isNotEmpty ||
      entityFiles.any(_images.containsKey);
  final _built = <String, _Geometry?>{};
  Atlas(
    this._shapes,
    this._images, {
    required this.sourceLabel,
    Map<String, String> modelFiles = const <String, String>{},
  }) : _json = <String, Json>{},
       _library = _BlockModels(modelFiles);

  Atlas._from(
    Atlas other,
    this._images,
    this.sourceLabel,
    Map<String, String> modelFiles,
  ) : _shapes = other._shapes,
      _json = other._json,
      _library = _BlockModels(modelFiles);

  /// The same geometry with other block images. Anything drawn with this
  /// atlas stays as it is, so views replace their atlas and draw again.
  Atlas withImages(
    Map<String, Uint8List> images, {
    required String sourceLabel,
    Map<String, String> modelFiles = const <String, String>{},
  }) => Atlas._from(this, images, sourceLabel, modelFiles);

  /// The same files with nothing decoded and their bytes where [place] says, to
  /// send to another thread. It gets the same blocks in the same order each time.
  Atlas sealed(Uint8List Function(Uint8List block) place) {
    Map<String, V> move<V>(Map<String, V> files) =>
        switch (files) { final Blocks<V> blocks => blocks.placed(place), _ => files };
    return Atlas(move(_shapes), move(_images), sourceLabel: sourceLabel, modelFiles: move(_library.files));
  }

  /// Usable block images from Mojang's client or a resource pack, keyed by
  /// their vanilla path. Old `blocks/` folders and renamed blocks are aliased.
  static Map<String, Uint8List> blockImages(Map<String, Uint8List> files) {
    final RegExp pattern = RegExp(r'^assets/minecraft/textures/blocks?/([a-z0-9_]+)\.png$');
    final Map<String, Uint8List> images = <String, Uint8List>{};
    int remaining = 64 * 1024 * 1024;
    for (final MapEntry<String, Uint8List> file in files.entries) {
      final RegExpMatch? match = pattern.firstMatch(file.key);
      final int size = file.value.length;
      final entity = entityFiles.contains(file.key);
      if ((!entity && match == null) || size < 24 || size > 4 * 1024 * 1024) continue;
      remaining -= size;
      if (remaining < 0) throw const FormatException('Block images exceed 64 MiB.');
      if (_visible(file.value, sheet: entity ? file.key : null)) {
        images[entity ? file.key : '$_blocks${match![1]}.png'] = file.value;
      }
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

  Json _read(String path) => _json.putIfAbsent(
    path,
    () =>
        jsonDecode(utf8.decode(_shapes['studio/$path.json']!)) as Json,
  );

  Pixels texture(String id) => _textures.putIfAbsent(id, () {
    final String name = id.split(':').last;
    final Uint8List? image = _images['assets/minecraft/textures/$name.png'];
    // A missing image leaves the face transparent instead of failing the preview.
    return image == null ? Pixels(16, 16) : Pixels.decode(image);
  });

  Json _state(String block) => _read('blockstates/$block');

  Map<String, Set<String>> properties(String block) {
    final options = <String, Set<String>>{};
    for (final (condition, _) in _rules(block)) {
      condition.forEach(
        (key, value) => options.putIfAbsent(key, () => {}).add(value),
      );
    }
    return options;
  }

  Iterable<(Map<String, String>, Json)> _rules(String block) sync* {
    final state = _state(block);
    if (state['variants'] case final Json variants) {
      for (final rule in variants.entries) {
        yield (
          {
            for (final pair in rule.key.split(','))
              if (pair.isNotEmpty) pair.split('=').first: pair.split('=').last,
          },
          rule.value as Json,
        );
      }
    } else {
      for (final part in state['multipart']) {
        yield (
          Map<String, String>.from(part['when'] ?? {}),
          part['apply'] as Json,
        );
      }
    }
  }

  Iterable<Json> models(String block, Map<String, String> state) sync* {
    for (final (condition, spec) in _rules(block)) {
      if (condition.entries.every((e) => state[e.key] == e.value)) {
        yield spec;
        if (_state(block).containsKey('variants')) return;
      }
    }
  }

  Pixels icon(String block, [Map<String, String> state = const {}]) =>
      _images.isEmpty ? Model.diagramBlock(block) : render(block, state);

  /// The [icon] when nothing is left to draw for it.
  Pixels? drawnIcon(String block, [Map<String, String> state = const {}]) =>
      _images.isEmpty ? Model.diagramBlock(block) : _sprites['$block$state'];

  // Match the map's default biome colours and MinecraftBlockTints. Fluid
  // models use their own tint even when the model omits the face tint index.
  static int _tint(String block, Map<String, String> state, int? index) {
    if (block == 'water' || block == 'bubble_column') return 0x3f76e4;
    if (block == 'pink_petals' || block == 'wildflowers') {
      return index == 1 ? 0x91bd59 : 0xffffff;
    }
    if (index != 0) return 0xffffff;
    if (block == 'melon_stem' || block == 'pumpkin_stem') {
      final age = (int.tryParse(state['age'] ?? '') ?? 0).clamp(0, 7);
      return (age * 32 << 16) | ((255 - age * 8) << 8) | (age * 4);
    }
    return switch (block) {
      'grass_block' ||
      'short_grass' ||
      'fern' ||
      'potted_fern' ||
      'bush' ||
      'tall_grass' ||
      'large_fern' ||
      'sugar_cane' => 0x91bd59,
      'oak_leaves' ||
      'jungle_leaves' ||
      'acacia_leaves' ||
      'dark_oak_leaves' ||
      'vine' ||
      'mangrove_leaves' => 0x77ab2f,
      'spruce_leaves' => 0x619961,
      'birch_leaves' => 0x80a755,
      'lily_pad' => 0x208030,
      'water_cauldron' => 0x3f76e4,
      'attached_melon_stem' || 'attached_pumpkin_stem' => 0xe0c71c,
      'leaf_litter' => 0x5c3c32,
      _ => 0xffffff,
    };
  }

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

  Pixels _render(String block, Map<String, String> state, int density, [_IconFrame? frame]) {
    final int edge = 68 * density;
    if (_images.isEmpty) return Pixels(edge, edge);
    final wet = block != 'water' && block != 'bubble_column' &&
        containsWater(block, state['waterlogged']);
    final authored = _geometry(block, state);
    final surfaces = <_Surface>[
      if (authored != null)
        for (final plane in authored.planes)
          if (plane.det > 0.00001) plane,
    ];
    if (surfaces.isEmpty) {
      for (final spec in models(block, state)) {
        final model = _read('models/${spec["model"].split(":").last}');
        for (final element in model['elements']) {
          final a = _Point.read(element['from']), b = _Point.read(element['to']);
          _Point transform(_Point p) {
            if (element['rotation'] case final Json rotation) {
              p = p.rotate(rotation['axis'], rotation['angle']);
            }
            return p
                .rotate('x', -(spec['x'] ?? 0))
                .rotate('y', -(spec['y'] ?? 0));
          }

          for (final face in (element['faces'] as Json).entries) {
            final (origin, right, bottom) = _corners(face.key, a, b);
            final plane = _Surface(
              transform(origin),
              transform(right),
              transform(bottom),
              texture(face.value['texture']),
              _tint(block, state, face.value['tintindex']),
              element['shade'] != false,
            );
            if (plane.det > 0.00001) surfaces.add(plane);
          }
        }
      }
    }
    // Fit oversized models in screen space. Water and solid share the
    // same camera, and submerged faces keep their original coordinates.
    if (authored != null && (block.endsWith('_banner') ||
        block.endsWith('copper_golem_statue') ||
        block == 'dragon_head' || block == 'dragon_wall_head')) {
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
        : _render('water', const {}, density, frame);
    final Pixels target = Pixels(edge, edge);
    if (water != null) target.rgba.setAll(0, water.rgba);
    surfaces.sort((a, b) => a.depth.compareTo(b.depth));
    // A tilted handle can cross in front of its base. Sorting the centers
    // alone puts the entire handle on one side of that surface.
    final depths = authored?.shape != null && surfaces.length > 1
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
    if(_images.isEmpty || !knows(block)) return pixels;
    if(fillWater && block!='water' && containsWater(block,state['waterlogged'])) {
      pixels.setAll(0,face('water',const {},direction));
    }
    final geometry = _geometry(block, state);
    if (geometry != null) {
      geometry.project(_sides.indexOf(direction), pixels);
      return pixels;
    }
    for(final spec in models(block,state)) {
      final model=_read('models/${spec["model"].split(":").last}');
      for(final element in model['elements']) {
        final faces=element['faces'] as Json;
        final face=faces[direction]??faces['north']??faces.values.firstOrNull;
        if(face==null) continue;
        final tile=texture(face['texture']);
        final tint=_tint(block,state,face['tintindex']);
        for(int i=0;i<256;i++){
          final int p=tile.rgba[(i~/16)*tile.width~/16*tile.width+(i%16)*tile.width~/16];
          final int alpha=p>>>24,old=pixels[i];
          if(alpha==0) continue;
          final weight=(old>>>24)*(255-alpha)~/255;
          int blend(int value,int t,int shift)=>(
            value*(t&255)*alpha/255+((old>>shift)&255)*weight)~/(weight+alpha);
          pixels[i]=((alpha+weight)<<24)|blend(p&255,tint>>16,0)|
            (blend(p>>8&255,tint>>8,8)<<8)|(blend(p>>16&255,tint,16)<<16);
        }
      }
    }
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
    final c = math.cos(angle * math.pi / 180),
        s = math.sin(angle * math.pi / 180);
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
  final bool shade;
  final List<num> uv;
  final int turns;
  _Surface(this.a, this.b, this.c, this.texture, this.tint, this.shade,
      [this.uv = const [0, 0, 16, 16], this.turns = 0]);

  late final _Point origin = (a + const _Point(8,8,8)) * (1 / 16);
  late final _Point horizontal = (b - a).inverse * 16;
  late final _Point vertical = (c - a).inverse * 16;
  late final _Point normal = vertical.cross(horizontal);
  late final int side = _side(normal);

  double get depth => (b.depth + c.depth) / 2;
  double get det => (b.u - a.u) * (c.v - a.v) - (c.u - a.u) * (b.v - a.v);

  @pragma('dart2js:index-bounds:trust')
  void draw(Pixels target, Pixels? water, int density, Float32List? depths, _IconFrame? frame) {
    final double light = shade ? const <double>[1.0, .51, .67, .84, .78, .71][side] : 1.0;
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
