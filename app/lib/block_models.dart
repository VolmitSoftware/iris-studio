part of 'atlas.dart';

/// One box of a model, and how the blockstate turns that model.
typedef _Element = (Json, Json);

/// The blockstates and models of a resource pack. Nothing is parsed before
/// the editor draws the block.
class _BlockModels {
  final String? Function(String path) _text;
  final Map<String, Json> _parsed = <String, Json>{}, _resolved = <String, Json>{};
  _BlockModels(this._text);

  Json _file(String folder, String id) => _parsed.putIfAbsent('$folder/$id', () {
    final String? text = _text(_assetPath(folder, id, 'json'));
    return text == null ? const <String, dynamic>{} : jsonDecode(text) as Json;
  });

  Json _model(String name, Set<String> ancestors) {
    final id = _plain(name);
    if (!ancestors.add(id)) throw const FormatException('Cyclic parent');
    return _resolved.putIfAbsent(id, () {
      final own = _file('models', id);
      if (own['parent'] == null) return own;
      final parent = _model(own['parent'], ancestors);
      return {
        ...parent,
        ...own,
        'textures': <String, dynamic>{
          ...?parent['textures'],
          ...?own['textures'],
        },
      };
    });
  }

  /// Whether [state] has every value of a list such as `facing=east,half=top`.
  static bool _holds(String values, Map<String, String> state) => values.isEmpty ||
      values.split(',').every((String pair) => state[pair.split('=').first] == pair.split('=').last);

  static bool _matches(Json condition, Map<String, String> state) {
    bool matches(dynamic rule) => _matches(rule as Json, state);
    return condition.entries.every((MapEntry<String, dynamic> entry) => switch (entry.key) {
      'OR' => (entry.value as List).any(matches),
      'AND' => (entry.value as List).every(matches),
      _ => entry.value.toString().split('|').contains(state[entry.key] ?? 'false'),
    });
  }

  // A preview has no random placement seed. Pick the first alternate so
  // every camera and the block browser agree on the same appearance.
  static Json _first(dynamic spec) =>
      (spec is List ? spec.first : spec) as Json;

  static Iterable<Json> _specs(Json rules, Map<String, String> state) sync* {
    if (rules['variants'] case final Json variants) {
      for (final MapEntry<String, dynamic> variant in variants.entries) {
        if (!_holds(variant.key, state)) continue;
        yield _first(variant.value);
        break;
      }
    }
    if (rules['multipart'] case final List parts) {
      for (final part in parts) {
        if (part['when'] == null || _matches(part['when'], state)) {
          yield _first(part['apply']);
        }
      }
    }
  }

  Iterable<_Element> elements(String block, Map<String, String> state) =>
      _specs(_file('blockstates', block), state).expand(parts);

  /// The boxes of the model that [spec] names.
  Iterable<_Element> parts(Json spec) sync* {
    final model = _model(spec['model'], {});
    final textures = model['textures'] as Json?;
    final modded = (spec['model'] as String).contains(':') && !(spec['model'] as String).startsWith('minecraft:');
    String? resolve(String key) {
      final seen = <String>{};
      while (key.startsWith('#')) {
        if (!seen.add(key)) return null;
        Object? next = textures?[key.substring(1)];
        if (modded && next is Json) next = next['sprite'];
        if (next is! String) return null;
        key = next;
      }
      return _plain(key);
    }

    for (final element in model['elements'] ?? const []) {
      final faces = <String, dynamic>{};
      for (final face in (element['faces'] as Json).entries) {
        final path = resolve(face.value['texture']);
        if (path != null) {
          faces[face.key] = <String, dynamic>{...face.value, 'texture': path};
        }
      }
      yield (spec, <String, dynamic>{...element, 'faces': faces});
    }
  }
}

/// How Iris draws blocks. Atlases that differ only in their images share it.
class _IrisShapes {
  final Map<String, Uint8List> files;
  late final _BlockModels models = _BlockModels(_text);
  late final Json _states = _json('states.json'), _tints = _json('tints.json');
  late final List<String> blocks = <String>[
    for (final String name in files.keys)
      if (name.startsWith(_folder)) name.substring(_folder.length, name.length - '.json'.length),
  ]..sort();
  _IrisShapes(this.files);

  static const String _folder = 'assets/minecraft/blockstates/';

  bool knows(String block) => files.containsKey('$_folder$block.json');

  String? _text(String path) => switch (files[path]) {
    final Uint8List file => utf8.decode(file),
    _ => null,
  };

  Json _json(String path) => switch (_text(path)) {
    final String text => jsonDecode(text) as Json,
    _ => const <String, dynamic>{},
  };

  /// [given] with the usual value of every property that it leaves out.
  Map<String, String> state(String block, Map<String, String> given) =>
      <String, String>{...?(_states[block] as Json?)?.cast<String, String>(), ...given};

  /// Models of the game that mods build on: the block that Iris draws with the same shape, and the texture of the
  /// bottom, the top and each side.
  static const Map<String, (String, String)> _parents = <String, (String, String)>{
    'cube': ('stone', 'down up north south west east'),
    'cube_all': ('stone', 'all all all all all all'),
    'cube_mirrored_all': ('stone', 'all all all all all all'),
    'cube_column': ('stone', 'end end side side side side'),
    'cube_column_horizontal': ('stone', 'end end side side side side'),
    'cube_column_mirrored': ('stone', 'end end side side side side'),
    'cube_bottom_top': ('stone', 'bottom top side side side side'),
    'orientable': ('stone', 'top top front side side side'),
    'orientable_with_bottom': ('stone', 'bottom top front side side side'),
    'leaves': ('oak_leaves', 'all all all all all all'),
    'slab': ('oak_slab', 'bottom top side side side side'),
    'slab_top': ('oak_slab_high', 'bottom top side side side side'),
    'cross': ('shape_cross', ''),
    'tinted_cross': ('shape_cross_tinted', ''),
    'crop': ('shape_crop', ''),
  };

  /// One of [_parents] as the game writes it, for when its files are not here.
  String? common(String path) {
    const String folder = 'assets/minecraft/models/block/', ending = '.json';
    if (!path.startsWith(folder)) return null;
    final (String, String)? known = _parents[path.substring(folder.length, path.length - ending.length)];
    if (known == null) return null;
    final (String shape, String names) = known;
    final Json model = models._file('models', 'block/studio/$shape');
    if (names.isEmpty) return jsonEncode(model);
    final List<String> textures = names.split(' ');
    return jsonEncode(<String, dynamic>{
      'elements': <Json>[
        for (final dynamic element in model['elements'] as List<dynamic>)
          <String, dynamic>{
            ...element as Json,
            'faces': <String, dynamic>{
              for (final (int i, String side) in const <String>['down', 'up', 'north', 'south', 'west', 'east'].indexed)
                side: <String, dynamic>{...(element['faces'] as Json)[side] as Json, 'texture': '#${textures[i]}'},
            },
          },
      ],
    });
  }

  int tint(String block, Map<String, String> state, int? index) {
    final Json colors = (_tints[block] as Json?)?['${index ?? -1}'] as Json? ?? const <String, dynamic>{};
    for (final MapEntry<String, dynamic> color in colors.entries) {
      if (_BlockModels._holds(color.key, state)) return color.value as int;
    }
    return 0xffffff;
  }
}

class _Geometry {
  final List<_Surface> planes;
  final VoxelShape? shape;
  late final _Rays rays = shape?._rays ?? _Rays(planes);
  _Geometry(this.planes, this.shape);
}

extension _ModelBuilder on Atlas {
  _Geometry _geometry(String block, Map<String, String> state) {
    if (_built.length > 512) _built.clear();
    final bool modded = block.contains(':');
    return _built.putIfAbsent(
      '$block$state',
      () => modded ? _buildModded(block, _modded.state(block, state)) : _build(block, _iris.state(block, state)),
    );
  }

  /// Nothing when the shape is in the code of the mod.
  _Geometry _buildModded(String block, Map<String, String> state) {
    try {
      return _assemble(block, state, _modded.models.elements(block, state));
    } on FormatException {
      return _Geometry(const <_Surface>[], null);
    } on TypeError {
      return _Geometry(const <_Surface>[], null);
    }
  }

  bool _hasImage(String id) => id.contains(':')
      ? _modded.files.containsKey(_assetPath('textures', id, 'png'))
      : _images.containsKey(_assetPath('textures', id, 'png'));

  int _tint(String block, Map<String, String> state, Object? index, String texture) => !block.contains(':')
      ? _iris.tint(block, state, index as int?)
      : index is int && index >= 0 && _ModArt.grey(this.texture(texture))
      ? _iris.tint('oak_leaves', const <String, String>{}, 0)
      : 0xffffff;

  /// The model of the game, else the entity that the game draws, else the shape
  /// that Iris draws. That shape knows the size of a block without its images.
  _Geometry _build(String block, Map<String, String> state) {
    for (final Iterable<_Element> elements in <Iterable<_Element>>[
      _game.elements(block, state),
      _entityElements(block, state),
    ]) {
      try {
        final _Geometry built = _assemble(block, state, elements);
        if (built.planes.isNotEmpty) return built;
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return _assemble(block, state, _iris.models.elements(block, state));
  }

  _Geometry _assemble(String block, Map<String, String> state, Iterable<_Element> elements) {
    final planes = <_Surface>[], boxes = <VoxelBox>[];
    bool any = false, full = true;
    for (final (spec, element) in elements) {
      any = true;
      final a = _Point.read(element['from']), b = _Point.read(element['to']);
      _Point transform(_Point p) {
        if (element['rotation'] case final Json r) {
          final pivot = _Point.read(r['origin']);
          p = p - pivot;
          if (r['axis'] case final String axis) {
            p = p.rotate(axis, r['angle'], r['rescale'] == true);
          } else {
            for (final axis in const ['x', 'y', 'z']) {
              p = p.rotate(axis, r[axis] ?? 0);
            }
          }
          p = p + pivot;
        }
        return p.rotate('x', -(spec['x'] ?? 0)).rotate('y', -(spec['y'] ?? 0)).rotate('z', -(spec['z'] ?? 0));
      }

      // The game does not turn this side with the block.
      final int? light = element['shade'] == false
          ? 0
          : switch (element['shade_direction_override']) {
              final String side when _sides.contains(side) => _sides.indexOf(side),
              _ => null,
            };
      if (a.x != -8 ||
          a.y != -8 ||
          a.z != -8 ||
          b.x != 8 ||
          b.y != 8 ||
          b.z != 8 ||
          element['rotation'] != null) {
        full = false;
      }
      if (a.x < b.x && a.y < b.y && a.z < b.z) {
        final corners = [
          for (final x in [a.x, b.x])
            for (final y in [a.y, b.y])
              for (final z in [a.z, b.z]) transform(_Point(x, y, z)),
        ];
        double unit(double n) =>
            ((n + 8) * 1e6).round().clamp(0, 16000000) / 16000000;
        final xs = corners.map((p) => p.x),
            ys = corners.map((p) => p.y),
            zs = corners.map((p) => p.z);
        boxes.add(
          VoxelBox(
            unit(xs.reduce(math.min)),
            unit(ys.reduce(math.min)),
            unit(zs.reduce(math.min)),
            unit(xs.reduce(math.max)),
            unit(ys.reduce(math.max)),
            unit(zs.reduce(math.max)),
          ),
        );
      }
      for (final entry in (element['faces'] as Json).entries) {
        final face = entry.value as Json;
        if (!_hasImage(face['texture'])) continue;
        final (o, r, d) = _corners(entry.key, a, b);
        final origin = transform(o),
            right = transform(r),
            bottom = transform(d);
        final u = right - origin, v = bottom - origin;
        if (u.dot(u) < 1e-10 || v.dot(v) < 1e-10) continue;
        final uv = List<num>.from(face['uv'] ?? _uvBounds(entry.key, a, b));
        var turns = (face['rotation'] as int? ?? 0) ~/ 90;
        if (spec['uvlock'] == true) {
          final side = _side(v.cross(u));
          final (p, q, _) = _corners(
            _sides[side],
            const _Point(-8, -8, -8),
            const _Point(8, 8, 8),
          );
          final horizontal = q - p;
          final du = u.dot(horizontal), dv = v.dot(horizontal);
          final lock = du.abs() > dv.abs()
              ? (du > 0 ? 0 : 2)
              : (dv > 0 ? 1 : 3);
          turns += lock;
          // Rotate the subrectangle about the block center as well.
          // Off-center fence rails otherwise sample the wrong wood grain.
          for (int i = 0; i < lock; i++) {
            final x = uv[0], y = uv[1], x1 = uv[2], y1 = uv[3];
            uv.setAll(0, [y, 16 - x1, y1, 16 - x]);
          }
        }
        planes.add(
          _Surface(
            origin,
            right,
            bottom,
            face['texture'] == _portalTexture
                ? _textures.putIfAbsent('studio/end_surface',
                    () => _portalSurface(texture(_portalTexture)))
                : texture(face['texture']),
            face['color'] ?? _tint(block, state, face['tintindex'], face['texture']),
            light,
            uv,
            turns & 3,
          ),
        );
      }
    }
    return _Geometry(
      planes,
      any && full
          ? null
          : VoxelShape._(
              boxes,
              any && boxes.isEmpty,
              Atlas.containsWater(block, state['waterlogged']),
              planes,
            ),
    );
  }
}

const _sides = ['up', 'down', 'east', 'west', 'south', 'north'];

/// The nearest side. Between two of them the game takes up and down first, then south and north.
int _side(_Point n) {
  const double even = 1 - 1e-9;
  if (n.y.abs() >= math.max(n.x.abs(), n.z.abs()) * even) return n.y >= 0 ? 0 : 1;
  if (n.z.abs() >= n.x.abs() * even) return n.z >= 0 ? 4 : 5;
  return n.x >= 0 ? 2 : 3;
}

List<num> _uvBounds(String side, _Point a, _Point b) => switch (side) {
  'up' => [8 + a.x, 8 + a.z, 8 + b.x, 8 + b.z],
  'down' => [8 + a.x, 8 - b.z, 8 + b.x, 8 - a.z],
  'east' => [8 - b.z, 8 - b.y, 8 - a.z, 8 - a.y],
  'west' => [8 + a.z, 8 - b.y, 8 + b.z, 8 - a.y],
  'south' => [8 + a.x, 8 - b.y, 8 + b.x, 8 - a.y],
  _ => [8 - b.x, 8 - b.y, 8 - a.x, 8 - a.y],
};

(_Point, _Point, _Point) _corners(String side, _Point a, _Point b) =>
    switch (side) {
      'up' => (
        _Point(a.x, b.y, a.z),
        _Point(b.x, b.y, a.z),
        _Point(a.x, b.y, b.z),
      ),
      'down' => (
        _Point(a.x, a.y, b.z),
        _Point(b.x, a.y, b.z),
        _Point(a.x, a.y, a.z),
      ),
      'east' => (b, _Point(b.x, b.y, a.z), _Point(b.x, a.y, b.z)),
      'west' => (_Point(a.x, b.y, a.z), _Point(a.x, b.y, b.z), a),
      'south' => (_Point(a.x, b.y, b.z), b, _Point(a.x, a.y, b.z)),
      'north' => (
        _Point(b.x, b.y, a.z),
        _Point(a.x, b.y, a.z),
        _Point(b.x, a.y, a.z),
      ),
      _ => throw FormatException(side),
    };

/// The nearest face along a ray. The caller owns it, so a frame can test
/// millions of rays without allocating a result for each.
class VoxelHit {
  double t = 0;
  int side = 0, color = 0, id = 0;
}

/// Textured faces in flat arrays. A ray list holds the origin, the direction,
/// and the near and far distance, in blocks.
class _Rays {
  // Normal, origin, horizontal and vertical of each face, then where its
  // texture starts in u and v and how far it reaches.
  static const int _stride = 16;
  static final Expando<Map<int, Uint32List>> _tints = Expando<Map<int, Uint32List>>();
  final int length;
  final Float64List _faces;
  final List<Uint32List> _texels;
  final Int32List _widths, _heights, _turns, _sides;

  _Rays(List<_Surface> planes)
    : length = planes.length,
      _faces = Float64List(planes.length * _stride),
      _texels = <Uint32List>[
        for (final _Surface plane in planes) _tinted(plane.texture, plane.tint),
      ],
      _widths = Int32List(planes.length),
      _heights = Int32List(planes.length),
      _turns = Int32List(planes.length),
      _sides = Int32List(planes.length) {
    for (final (int i, _Surface plane) in planes.indexed) {
      int k = i * _stride;
      for (final _Point p in <_Point>[
        plane.normal,
        plane.origin,
        plane.horizontal,
        plane.vertical,
      ]) {
        _faces[k++] = p.x;
        _faces[k++] = p.y;
        _faces[k++] = p.z;
      }
      _faces[k++] = plane.uv[0].toDouble();
      _faces[k++] = plane.uv[1].toDouble();
      _faces[k++] = (plane.uv[2] - plane.uv[0]).toDouble();
      _faces[k++] = (plane.uv[3] - plane.uv[1]).toDouble();
      _widths[i] = plane.texture.width;
      _heights[i] = plane.texture.height;
      _turns[i] = plane.turns;
      // The ray consumer uses this index for directional lighting. Flowers,
      // torches and other unshaded elements keep their top light at any angle.
      _sides[i] = plane.light;
    }
  }

  static Uint32List _tinted(Pixels texture, int tint) => tint == 0xffffff
      ? texture.rgba
      : (_tints[texture] ??= <int, Uint32List>{})[tint] ??= () {
          final int red = tint >> 16, green = (tint >> 8) & 255, blue = tint & 255;
          final Uint32List result = Uint32List(texture.rgba.length);
          for (int i = 0; i < result.length; i++) {
            final int p = texture.rgba[i];
            result[i] =
                (p & 0xff000000) |
                ((p & 255) * red ~/ 255) |
                (((p >> 8 & 255) * green ~/ 255) << 8) |
                (((p >> 16 & 255) * blue ~/ 255) << 16);
          }
          return result;
        }();

  /// The first face from [face] up to [end] that the ray meets, or -1.
  @pragma('dart2js:index-bounds:trust')
  int next(int face, int end, Float64List ray, VoxelHit into) {
    final Float64List f = _faces;
    final double dx = ray[3], dy = ray[4], dz = ray[5];
    for (; face < end; face++) {
      final int k = face * _stride;
      final double nx = f[k], ny = f[k + 1], nz = f[k + 2];
      final double d = dx * nx + dy * ny + dz * nz;
      if (d >= -1e-10) continue;
      double x = ray[0] - f[k + 3];
      double y = ray[1] - f[k + 4];
      double z = ray[2] - f[k + 5];
      final double t = -(x * nx + y * ny + z * nz) / d;
      if (t < ray[6] - 1e-7 || t > ray[7] + 1e-7) continue;
      x += t * dx;
      y += t * dy;
      z += t * dz;
      final double u = x * f[k + 6] + y * f[k + 7] + z * f[k + 8];
      if (u < -1e-7 || u > 1.0000001) continue;
      final double v = x * f[k + 9] + y * f[k + 10] + z * f[k + 11];
      if (v < -1e-7 || v > 1.0000001) continue;
      final int turns = _turns[face], width = _widths[face];
      final double across = turns == 0 ? u : turns == 1 ? v : turns == 2 ? 1 - u : 1 - v;
      final double down = turns == 0 ? v : turns == 1 ? 1 - u : turns == 2 ? 1 - v : u;
      final int column = _texel((f[k + 12] + f[k + 14] * across) * width / 16, width - 1);
      final int row = _texel((f[k + 13] + f[k + 15] * down) * width / 16, _heights[face] - 1);
      final int color = _texels[face][row * width + column];
      if (color < 0x1000000) continue;
      into.t = t;
      into.side = _sides[face];
      into.color = color;
      return face;
    }
    return -1;
  }
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _texel(double value, int last) => value <= 0
    ? 0
    : value >= last
    ? last
    : value.toInt();

int _over(int top, int bottom) {
  final alpha = top >>> 24;
  if (alpha == 255 || bottom == 0) return top;
  final behind = (bottom >>> 24) * (255 - alpha) ~/ 255;
  int mix(int i) =>
      (((top >> i) & 255) * alpha + ((bottom >> i) & 255) * behind) ~/
      (alpha + behind);
  return ((alpha + behind) << 24) | mix(0) | (mix(8) << 8) | (mix(16) << 16);
}

extension _Projection on _Geometry {
  // Cube tiles are cached by the orbit camera in world-axis order. Project
  // once per material and side, preserving coplanar overlays such as grass.
  void project(int side, Uint32List pixels) {
    final dx = side == 2
        ? -1.0
        : side == 3
        ? 1.0
        : 0.0;
    final dy = side == 0
        ? -1.0
        : side == 1
        ? 1.0
        : 0.0;
    final dz = side == 4
        ? -1.0
        : side == 5
        ? 1.0
        : 0.0;
    final VoxelHit hit = VoxelHit();
    final Float64List ray = Float64List(8);
    final int end = rays.length;
    ray[3] = dx;
    ray[4] = dy;
    ray[5] = dz;
    for (int i = 0; i < 256; i++) {
      final u = ((i & 15) + .5) / 16, v = ((i >> 4) + .5) / 16;
      ray[0] = dx == 0 ? u : .5 - dx * .5;
      ray[1] = dy == 0 ? 1 - v : .5 - dy * .5;
      ray[2] = dz == 0 ? (dy == 0 ? u : v) : .5 - dz * .5;
      ray[7] = 1;
      for (int face = rays.next(0, end, ray, hit); face >= 0; face = rays.next(face + 1, end, ray, hit)) {
        ray[7] = hit.t;
        pixels[i] = _over(hit.color, pixels[i]);
      }
    }
  }
}
