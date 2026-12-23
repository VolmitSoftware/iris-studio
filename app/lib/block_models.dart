part of 'atlas.dart';

/// The client stores block states separately from the geometry. Keep the
/// original JSON strings until a block is actually used by the editor.
class _BlockModels {
  final Map<String, String> files;
  final _parsed = <String, Json>{};
  final _resolved = <String, Json>{};
  _BlockModels(this.files);

  Json _file(String path) => _parsed.putIfAbsent(path, () {
    final text = files['assets/minecraft/$path.json'];
    return text == null ? const {} : jsonDecode(text) as Json;
  });

  Json _model(String name, Set<String> ancestors) {
    final path = name.split(':').last;
    if (!ancestors.add(path)) throw const FormatException('Cyclic parent');
    return _resolved.putIfAbsent(path, () {
      final own = _file('models/$path');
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

  static const _defaults = {
    'axis': 'y',
    'facing': 'north',
    'half': 'bottom',
    'shape': 'straight',
    'type': 'bottom',
    'face': 'floor',
    'hinge': 'left',
    'age': '0',
    'layers': '1',
    'level': '0',
    'rotation': '0',
    'power': '0',
    'lit': 'true',
    'part': 'foot',
    'attachment': 'floor',
  };

  static String? _default(String block, String key) => key == 'up' && (block.endsWith('_wall') || block.contains('mushroom_'))
      ? 'true'
      : _defaults[key];

  static bool _matches(String block, Json condition, Map<String, String> state) {
    for (final entry in condition.entries) {
      final value = entry.value;
      if (entry.key == 'OR' || entry.key == 'AND') {
        bool matches(dynamic rule) => _matches(block, rule, state);
        if (entry.key == 'OR'
            ? !(value as List).any(matches)
            : !(value as List).every(matches)) {
          return false;
        }
      } else {
        final choices = value.toString().split('|');
        final prop =
            state[entry.key] ??
            _default(block, entry.key) ??
            (choices.contains('none') ? 'none' : 'false');
        if (!choices.contains(prop)) return false;
      }
    }
    return true;
  }

  // A preview has no random placement seed. Pick the first alternate so
  // every camera and the block browser agree on the same appearance.
  static Json _first(dynamic spec) =>
      (spec is List ? spec.first : spec) as Json;

  Iterable<Json> _specs(String block, Json rules, Map<String, String> state) sync* {
    if (rules['variants'] case final Json variants) {
      Json? selected;
      var best = -1;
      for (final entry in variants.entries) {
        var score = 0;
        for (final pair in entry.key.split(',')) {
          if (pair.isEmpty) continue;
          final parts = pair.split('=');
          final key = parts.first, value = parts.last;
          if (state.containsKey(key) && state[key] != value) {
            score = -1;
            break;
          }
          if ((_default(block, key) ?? 'false') == value) {
            score += 2;
          } else if (value == 'lower' ||
              value == 'north_south' ||
              value == 'single') {
            score++;
          }
        }
        if (score > best) {
          selected = _first(entry.value);
          best = score;
        }
      }
      if (selected != null) yield selected;
    } else if (rules['multipart'] case final List parts) {
      for (final part in parts) {
        if (part['when'] == null || _matches(block, part['when'], state)) {
          yield _first(part['apply']);
        }
      }
    }
  }

  Iterable<(Json, Json)> elements(
    String name,
    Map<String, String> state,
  ) sync* {
    // Prefer an explicit resource-pack rule over the other spelling.
    if ((name == 'chain' || name == 'iron_chain') &&
        !files.containsKey('assets/minecraft/blockstates/$name.json')) {
      name = name == 'chain' ? 'iron_chain' : 'chain';
    }
    final rules = _file('blockstates/$name');
    for (final spec in _specs(name, rules, state)) {
      final model = _model(spec['model'], {});
      final textures = model['textures'] as Json?;
      String? resolve(String key) {
        final seen = <String>{};
        while (key.startsWith('#')) {
          if (!seen.add(key)) return null;
          final next = textures?[key.substring(1)];
          if (next is! String) return null;
          key = next;
        }
        return key.split(':').last;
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
}

class _Geometry {
  final List<_Surface> planes;
  final VoxelShape? shape;
  late final _Rays rays = shape?._rays ?? _Rays(planes);
  _Geometry(this.planes, this.shape);
}

extension _ModelBuilder on Atlas {
  _Geometry? _geometry(String block, Map<String, String> state) {
    if (!_hasGeometry ||
        const {'water', 'bubble_column', 'lava'}.contains(block)) {
      return null;
    }
    if (_built.length > 512) _built.clear();
    return _built.putIfAbsent('$block$state', () {
      try {
        return _build(block, state);
      } on FormatException {
        return null;
      } on TypeError {
        return null;
      }
    });
  }

  _Geometry? _build(String block, Map<String, String> state) {
    final planes = <_Surface>[], boxes = <VoxelBox>[];
    bool full = true;
    Iterable<_Element> elements() sync* {
      var authored = false;
      for (final element in _library.elements(block, state)) {
        authored = true;
        yield element;
      }
      if (!authored) yield* _entityElements(block, state);
    }
    for (final (spec, element) in elements()) {
      final a = _Point.read(element['from']), b = _Point.read(element['to']);
      final turnX = -(spec['x'] ?? 0), turnY = -(spec['y'] ?? 0);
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
        return p.rotate('x', turnX).rotate('y', turnY);
      }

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
        if (!_images.containsKey(
          'assets/minecraft/textures/${face['texture']}.png',
        )) {
          continue;
        }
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
            face['color'] ?? Atlas._tint(block, state, face['tintindex']),
            element['shade'] != false &&
                element['shade_direction_override'] != 'up',
            uv,
            turns & 3,
          ),
        );
      }
    }
    if (planes.isEmpty) return null;
    return _Geometry(
      planes,
      full
          ? null
          : VoxelShape._(
              boxes,
              boxes.isEmpty,
              Atlas.containsWater(block, state['waterlogged']),
              planes,
            ),
    );
  }
}

const _sides = ['up', 'down', 'east', 'west', 'south', 'north'];

int _side(_Point n) {
  if (n.y.abs() >= math.max(n.x.abs(), n.z.abs())) return n.y >= 0 ? 0 : 1;
  if (n.x.abs() >= n.z.abs()) return n.x >= 0 ? 2 : 3;
  return n.z >= 0 ? 4 : 5;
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
      _sides[i] = plane.shade ? plane.side : 0;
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
