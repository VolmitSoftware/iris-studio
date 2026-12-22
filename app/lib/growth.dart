part of 'recipes.dart';

typedef _BlockPoint = (int, int, int);
typedef _Cell = ({String role, String part, double along});

const List<(int, int)> _sides = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

class _Vector {
  final double x, y, z;
  const _Vector(this.x, this.y, this.z);
  _Vector operator +(_Vector v) => _Vector(x + v.x, y + v.y, z + v.z);
  _Vector times(double n) => _Vector(x * n, y * n, z * n);
  static _Vector heading(double pitch, double azimuth) {
    final a = azimuth * math.pi / 180, p = pitch * math.pi / 180;
    return _Vector(
      math.cos(a) * math.cos(p),
      math.sin(p),
      math.sin(a) * math.cos(p),
    );
  }

  _BlockPoint get key => (x.round(), y.round(), z.round());
}

class _Axis {
  final List<_Vector> points;
  final double pitch, yaw, length;
  const _Axis(this.points, this.pitch, this.yaw, this.length);
  _Vector at(double t) => points[(t.clamp(0, 1) * (points.length - 1)).round()];
}

/// Interactive construction sketch. The exact gallery comes from Iris.
/// Geometry and material roles are kept separately for subtree highlighting.
class Growth {
  final Pack pack;
  final Recipe recipe;
  final math.Random _random;
  final _blocks = <_BlockPoint, ({String block, String role, String part})>{};
  final _materials = <String, Json>{};
  final Map<_BlockPoint, _Cell> _cells = <_BlockPoint, _Cell>{};
  final List<(_BlockPoint, _Vector, String)> _tips = <(_BlockPoint, _Vector, String)>[];
  int _ground = 0;
  int _remaining = PackLimits.MAX_PROCEDURAL_PARTS, _samples = 0;
  bool clipped = false;
  Growth(this.pack, this.recipe, int seed, int variant)
    : _random = math.Random(seed + variant * 65537) {
    for (final m in recipe.materials.whereType<Json>()) {
      if (m['role'] is String) _materials[m['role']] = m;
    }
    if (recipe.issues.isNotEmpty) return;
    const origin = _Axis([_Vector(0, 0, 0)], 90, 0, 0);
    for (final root in recipe.nodes.where((n) => n.parent == null)) {
      _grow(root.data, root.key, origin, _materials.keys.first, 0);
    }
    _paint();
    _decorate();
  }
  double _v(dynamic n, num fallback, [double t = 0]) =>
      recipeValue(n, t, random: _random, fallback: fallback);
  String _material(Json item, String usual) {
    final palette = resolveMaterial(pack, item['palette']);
    if (palette != null && palette['palette'] is List) {
      final choices = (palette['palette'] as List).whereType<Json>().toList();
      final sum = choices.fold<int>(0, (n, e) => n + weightOf(e));
      if (sum > 0) {
        var n = _random.nextInt(sum);
        for (final choice in choices) {
          n -= weightOf(choice);
          if (n < 0) return blockWithState(choice);
        }
      }
    }
    return blockWithState(item, usual: usual);
  }

  void _place(
    _Vector point,
    Json part,
    String role,
    String key,
    double along,
    double edge,
  ) {
    final loc = point.key;
    if (part['mode'] == 'CARVE') {
      _cells.remove(loc);
      return;
    }
    if (part['mode'] == 'FILL' && _cells.containsKey(loc)) return;
    double chance = _v(part['density'], ProceduralPart.density);
    final double falloff = _v(part['falloff'], ProceduralPart.falloff);
    if (falloff > 0) chance *= math.pow(math.max(0, 1 - edge), falloff);
    if (!_passes(part, chance, loc)) return;
    _cells[loc] = (role: role, part: key, along: along);
  }

  bool _passes(Json item, double chance, _BlockPoint at) {
    if (chance >= 1) return true;
    if (chance <= 0) return false;
    return switch (item['pattern']) {
          'PATCHES' => _patches(
            at,
            math.max(1, _v(item['scale'], ProceduralPart.scale)),
          ),
          _ => _random.nextDouble(),
        } <
        chance;
  }

  double _patches(_BlockPoint at, double scale) {
    final (int x, int y, int z) = at;
    double corner(int x, int y, int z) {
      final double v = math.sin(x * 12.9898 + y * 78.233 + z * 37.719) * 43758.5453;
      return v - v.floorToDouble();
    }

    (int, double) split(int n) {
      final double at = n / scale, t = at - at.floorToDouble();
      return (at.floor(), t * t * (3 - 2 * t));
    }

    double blend(double a, double b, double t) => a + (b - a) * t;
    final (int x0, double u) = split(x);
    final (int y0, double v) = split(y);
    final (int z0, double w) = split(z);
    double plane(int z) => blend(
      blend(corner(x0, y0, z), corner(x0 + 1, y0, z), u),
      blend(corner(x0, y0 + 1, z), corner(x0 + 1, y0 + 1, z), u),
      v,
    );
    return ((blend(plane(z0), plane(z0 + 1), w) - .5) * 1.8 + .5).clamp(0, 1);
  }

  bool _open(Object? face, _BlockPoint at) {
    final (int x, int y, int z) = at;
    bool side() => _sides.any(
      ((int, int) step) => !_cells.containsKey((x + step.$1, y, z + step.$2)),
    );
    bool up() => !_cells.containsKey((x, y + 1, z));
    bool down() => !_cells.containsKey((x, y - 1, z));
    return switch (face) {
      'UP' => up(),
      'DOWN' => down(),
      'SIDE' => side(),
      'ANY' => side() || up() || down(),
      _ => true,
    };
  }

  /// A stretch from 0 to 1.
  bool _within(Object? span, double at) {
    if (span is! Json) return true;
    final double from = _v(span['from'], ProceduralSpan.from),
        to = _v(span['to'], ProceduralSpan.to);
    return at >= math.min(from, to) - 1e-9 && at <= math.max(from, to) + 1e-9;
  }

  void _paint() {
    if (_cells.isEmpty) return;
    int low = _cells.keys.first.$2, high = low;
    for (final (int _, int y, int _) in _cells.keys) {
      low = math.min(low, y);
      high = math.max(high, y);
    }
    for (final MapEntry<_BlockPoint, _Cell> entry in _cells.entries) {
      final Json material =
          _materials[entry.value.role] ?? _materials.values.first;
      final double height = (entry.key.$2 - low) / math.max(1, high - low);
      Json chosen = material;
      for (final Json rule in material['rules'] is List
          ? (material['rules'] as List).whereType<Json>()
          : const <Json>[]) {
        if (_within(rule['height'], height) &&
            _within(rule['along'], entry.value.along) &&
            _open(rule['face'], entry.key) &&
            _passes(rule, _v(rule['chance'], MaterialRule.chance, height), entry.key)) {
          chosen = rule;
          break;
        }
      }
      final String block = _material(chosen, identical(chosen, material) ? ProceduralMaterial.block : missingBlock);
      if (!isAir(block)) {
        _blocks[entry.key] = (
          block: block,
          role: entry.value.role,
          part: entry.value.part,
        );
      }
    }
    if (_blocks.isEmpty) return;
    low = _blocks.keys.first.$2;
    high = low;
    for (final (int _, int y, int _) in _blocks.keys) {
      low = math.min(low, y);
      high = math.max(high, y);
    }
    _ground =
        (_v(recipe.doc['sink'], ProceduralObject.sink).clamp(0, 1) *
                (high - low + 1))
            .round();
  }

  bool get _full {
    if (_samples > 1250000 || _remaining <= 0 ||
        math.max(_cells.length, _blocks.length) > 130000) {
      clipped = true;
    }
    return clipped;
  }

  void _grow(
    Json part,
    String key,
    _Axis parent,
    String inherited,
    int depth, {
    _Vector? origin,
    double? heading,
    double? bearing,
    double? at,
    Json? repeat,
    int remaining = 0,
  }) {
    if (_full || depth > PackLimits.MAX_PROCEDURAL_PART_DEPTH) return;
    _remaining--;
    final role = part['role'] is String ? part['role'] as String : inherited;
    final t = at ?? _v(part['at'], 1);
    var start = origin ?? parent.at(t);
    final shift = part['offset'];
    if (shift is Map) {
      start = start + _Vector(_v(shift['x'], 0), _v(shift['y'], 0), _v(shift['z'], 0));
    }
    final kind = partKinds.firstWhere(part.containsKey, orElse: () => '');
    if (part[kind] is! Json) return;
    final shape = part[kind] as Json;
    double read(String name, num fallback) => _v(shape[name], fallback, t);
    final double radius = switch (kind) {
      'stem' => read('radius', PartStem.radius),
      'cluster' => read('radius', PartCluster.radius),
      _ => read('radius', PartBlob.radius).clamp(0.0, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS.toDouble()),
    }.clamp(.05, double.infinity);
    final randomYaw = _random.nextDouble() * 360;
    final yaw = read('azimuth', bearing ?? parent.yaw);
    final pitch = read('pitch', heading ?? parent.pitch);
    final facing = read('facing', bearing ?? randomYaw);
    var axis = parent;
    final rough = read('roughness', kind == 'stem' ? PartStem.roughness : PartBlob.roughness).clamp(0, 1);
    final jitter = read('jitter', kind == 'stem' ? PartStem.jitter : PartBlob.jitter).clamp(0, 1);
    void section(
      _Vector center,
      double r,
      double position, {
      bool blob = false,
      double shell = 0,
    }) {
      if (_full) return;
      final double reach = PackLimits.MAX_PROCEDURAL_REACH.toDouble();
      final rx = (r * read('stretchX', PartBlob.stretchX)).abs().clamp(.05, reach);
      final rz = (r * read('stretchZ', PartBlob.stretchZ)).abs().clamp(.05, reach);
      for (var x = -rx.floor(); x <= rx.floor(); x++) {
        for (var z = -rz.floor(); z <= rz.floor(); z++) {
          _samples++;
          final a = (x / rx).abs(), b = (z / rz).abs();
          final edge = switch (shape['section']) {
            'SQUARE' => math.max(a, b),
            'DIAMOND' => a + b,
            'HEX' => math.max(a * .866 + b * .5, b),
            'ROUND' || _ => math.sqrt(a * a + b * b),
          };
          if (edge > 1 - rough * _random.nextDouble() * .23) continue;
          if (shell > 0 &&
              edge < 1 - shell / r &&
              position > .03 &&
              position < .97) {
            continue;
          }
          if (jitter > 0 && _random.nextDouble() < jitter) continue;
          _place(
            center + _Vector(x.toDouble(), 0, z.toDouble()),
            part,
            role,
            key,
            position,
            edge,
          );
        }
      }
    }

    switch (kind) {
      case 'stem':
        final fraction = read('lengthScale', PartStem.lengthScale);
        final length =
            (fraction > 0 && parent.length > 0
                    ? parent.length * fraction
                    : read('length', PartStem.length))
                .clamp(1.0, PackLimits.MAX_PROCEDURAL_STEM_LENGTH.toDouble());
        final n = (length * 1.6).ceil();
        final lean = read('lean', PartStem.lean),
            bend = read('bend', PartStem.bend),
            droop = read('droop', PartStem.droop),
            wave = read('wave', PartStem.wave),
            sway = read('sway', PartStem.sway);
        final points = <_Vector>[];
        var center = start;
        for (int i = 0; i <= n && !_full; i++) {
          final progress = i / n;
          final tilt =
              lean * _v(shape['leanCurve'], progress, progress) +
              bend * _v(shape['bendCurve'], progress, progress);
          final headingYaw = (pitch.abs() > 89) ? facing : yaw;
          final slope = pitch - tilt;
          if (i > 0) {
            center =
                center + _Vector.heading(slope, headingYaw).times(length / n);
          }
          final lateral =
              wave * math.sin(2 * math.pi * read('wavePeriods', PartStem.wavePeriods) * progress) +
              sway * math.sin(math.pi * progress);
          final point =
              center +
              _Vector(0, -droop * length * progress * progress, 0) +
              _Vector.heading(0, headingYaw + 90).times(lateral) +
              _Vector.heading(
                0,
                facing + 360 * progress * read('helixTurns', PartStem.helixTurns),
              ).times(_v(shape['helixRadius'], PartStem.helixRadius, progress));
          points.add(point);
          final r = math.max(.05, radius * _v(shape['taper'], 1, progress));
          section(point, r, progress);
        }
        if (points.isNotEmpty) {
          axis = _Axis(points, pitch - bend - lean, yaw, length);
          final _Vector end = points.last;
          final _Vector step = points.length > 1
              ? end + points[points.length - 2].times(-1)
              : _Vector.heading(pitch, yaw);
          final double size = math.sqrt(
            step.x * step.x + step.y * step.y + step.z * step.z,
          );
          _tips.add((end.key, step.times(size == 0 ? 0 : 1 / size), role));
        }
      case 'blob':
        final double most = PackLimits.MAX_PROCEDURAL_BLOB_RADIUS.toDouble();
        final double up = read('height', radius).clamp(0.0, most), down = read('depth', up).clamp(0.0, most);
        final shell = read('shell', PartBlob.shell);
        final centers = <_Vector>[];
        for (var y = -down.floor(); y <= up.floor() && !_full; y++) {
          final p = (y + down) / math.max(.01, up + down);
          final k = y == 0 ? 0 : y / (y < 0 ? down : up);
          final r =
              radius *
              _v(shape['profile'], math.sqrt(math.max(0, 1 - k * k)), p);
          final point = start + _Vector(0, y.toDouble(), 0);
          centers.add(point);
          section(point, r, p, blob: true, shell: shell);
        }
        if (centers.isNotEmpty) axis = _Axis(centers, pitch, yaw, up + down);
      case 'branches':
        _branch(
          shape,
          key,
          parent,
          role,
          depth,
          read('depth', PartBranches.depth)
              .round()
              .clamp(PartBranches.depthRange.min.toInt(), PartBranches.depthRange.max.toInt()),
        );
      case 'cluster':
        final count = read('count', PartCluster.count).round().clamp(0, PackLimits.MAX_PROCEDURAL_COPIES);
        for (int i = 0; i < count && !_full; i++) {
          final u = (i + .5) / count;
          final a = switch (shape['layout']) {
            'RING' => 360.0 * i / count,
            'LINE' => i < count / 2 ? 180.0 : 0.0,
            'GOLDEN' => 137.507764 * i,
            'RANDOM' || _ => _random.nextDouble() * 360,
          };
          final r =
              radius *
              switch (shape['layout']) {
                'RING' => 1.0,
                'LINE' => (2 * u - 1).abs(),
                'GOLDEN' => math.sqrt(u),
                'RANDOM' || _ => math.sqrt(_random.nextDouble()),
              };
          _grow(
            shape['part'],
            '$key.cluster.part',
            parent,
            role,
            depth + 1,
            origin: start + _Vector.heading(0, a).times(r),
            at: u,
            heading: 90 - _v(shape['tilt'], PartCluster.tilt, u),
            bearing: a,
          );
        }
    }
    if (part['children'] is List) {
      for (final (i, child) in (part['children'] as List).indexed) {
        if (child is Json) {
          _grow(child, '$key.children.$i', axis, role, depth + 1);
        }
      }
    }
    if (repeat != null && remaining > 0) {
      _branch(repeat, key, axis, role, depth, remaining);
    }
  }

  void _branch(
    Json shape,
    String key,
    _Axis parent,
    String role,
    int depth,
    int remaining,
  ) {
    final along = shape['along'];
    final from = along is Map ? _v(along['from'], ProceduralSpan.from) : ProceduralSpan.from,
        to = along is Map ? _v(along['to'], ProceduralSpan.to) : ProceduralSpan.to;
    final count =
        (shape['chance'] == null ? _v(shape['count'], PartBranches.count) : parent.length)
            .round()
            .clamp(0, PackLimits.MAX_PROCEDURAL_COPIES);
    for (int i = 0; i < count && !_full; i++) {
      final t = from + (to - from) * ((i + .5) / count);
      if (shape['chance'] != null &&
          _random.nextDouble() > _v(shape['chance'], 1, t)) {
        continue;
      }
      final a =
          _v(shape['azimuthOffset'], PartBranches.azimuthOffset) +
          switch (shape['azimuth']) {
            'GOLDEN' => 137.507764 * i,
            'EVEN' => 360.0 * i / count,
            'ALTERNATE' => 180.0 * i,
            'WHORL' => 360.0 * i / math.max(1, _v(shape['whorl'], PartBranches.whorl)),
            'FAN' => (_v(shape['fan'], PartBranches.fan)) * (i - (count - 1) / 2),
            'RANDOM' || _ => _random.nextDouble() * 360,
          };
      final pitch =
          _v(shape['pitch'], PartBranches.pitch, t) +
          (flagOr(shape['relative'], PartBranches.relative) ? parent.pitch : 0);
      _grow(
        shape['part'],
        '$key.branches.part',
        parent,
        role,
        depth + 1,
        at: t,
        origin: parent.at(t),
        heading: pitch,
        bearing: a,
        repeat: shape,
        remaining: remaining - 1,
      );
    }
  }

  /// The open blocks a decoration may go in, each with the block it rests on.
  Map<_BlockPoint, _BlockPoint> _spots(Json decoration) {
    final Object? on = decoration['on'];
    bool wanted(String role) => on is! List || on.isEmpty || on.contains(role);
    final List<_BlockPoint> bases = <_BlockPoint>[
      for (final _BlockPoint at in _blocks.keys)
        if (_cells[at] case final _Cell cell when wanted(cell.role)) at,
    ];
    final Map<_BlockPoint, _BlockPoint> spots = <_BlockPoint, _BlockPoint>{};
    void add(_BlockPoint at, _BlockPoint base) {
      if (!_blocks.containsKey(at)) spots.putIfAbsent(at, () => base);
    }

    void ends(int step) {
      final Map<(int, int), int> columns = <(int, int), int>{};
      for (final (int x, int y, int z) in bases) {
        final int? end = columns[(x, z)];
        if (end == null || (y - end) * step > 0) columns[(x, z)] = y;
      }
      for (final MapEntry<(int, int), int> column in columns.entries) {
        final (int x, int z) = column.key;
        add((x, column.value + step, z), (x, column.value, z));
      }
    }

    switch (decoration['at'] ?? ProceduralDecoration.at) {
      case 'ABOVE':
        for (final (int x, int y, int z) in bases) {
          add((x, y + 1, z), (x, y, z));
        }
      case 'BELOW':
        for (final (int x, int y, int z) in bases) {
          add((x, y - 1, z), (x, y, z));
        }
      case 'SIDE':
        for (final (int x, int y, int z) in bases) {
          for (final (int dx, int dz) in _sides) {
            add((x + dx, y, z + dz), (x, y, z));
          }
        }
      case 'TOP':
        ends(1);
      case 'BOTTOM':
        ends(-1);
      case 'TIPS':
        for (final (_BlockPoint at, _Vector heading, String role) in _tips) {
          final (int dx, int dy, int dz) = heading.key;
          if (!wanted(role)) continue;
          final (int x, int y, int z) = (at.$1 + dx, at.$2 + dy, at.$3 + dz);
          add(
            (x, y, z),
            dy != 0
                ? (x, y - dy.sign, z)
                : dx.abs() >= dz.abs()
                ? (x - dx.sign, y, z)
                : (x, y, z - dz.sign),
          );
        }
      case 'GROUND':
        final double radius = _v(
          decoration['radius'],
          ProceduralDecoration.radius,
        ).clamp(0, PackLimits.MAX_PROCEDURAL_GROUND_RADIUS).toDouble();
        final int reach = radius.ceil();
        final Set<(int, int)> feet = <(int, int)>{
          for (final (int x, int y, int z) in _blocks.keys)
            if (y == _ground) (x, z),
        };
        if (feet.isEmpty) feet.add((0, 0));
        for (final (int x, int z) in feet) {
          for (int dx = -reach; dx <= reach; dx++) {
            for (int dz = -reach; dz <= reach; dz++) {
              final _BlockPoint at = (x + dx, _ground, z + dz);
              if (dx * dx + dz * dz <= radius * radius &&
                  !_blocks.containsKey((at.$1, _ground + 1, at.$3))) {
                add(at, at);
              }
            }
          }
        }
    }
    return spots;
  }

  void _decorate() {
    if (recipe.doc['decorations'] is! List) return;
    for (final (int index, Object? decoration)
        in (recipe.doc['decorations'] as List).indexed) {
      if (decoration is! Json) continue;
      final Object? at = decoration['at'];
      for (final MapEntry<_BlockPoint, _BlockPoint> spot in _spots(
        decoration,
      ).entries) {
        if (_full) return;
        final (int x, int y, int z) = spot.key;
        if (at != 'GROUND' && !_blocks.containsKey(spot.value) ||
            !_passes(
              decoration,
              _v(decoration['chance'], ProceduralDecoration.chance),
              spot.key,
            )) {
          continue;
        }
        final int length = at == 'BELOW' || at == 'BOTTOM'
            ? math.max(
                1,
                _v(decoration['length'], ProceduralDecoration.length).round(),
              )
            : 1;
        for (int i = 0; i < length; i++) {
          final _BlockPoint p = (x, y - i, z);
          if (p.$2 < _ground || _blocks.containsKey(p)) break;
          _blocks[p] = (
            block: _material(decoration, ProceduralDecoration.block),
            role: '',
            part: 'decorations.$index',
          );
        }
      }
    }
  }

  Model model([String? subtree]) {
    final model = Model();
    for (final e in _blocks.entries) {
      if (subtree != null &&
          e.value.part != subtree &&
          !e.value.part.startsWith('$subtree.')) {
        continue;
      }
      final (x, y, z) = e.key;
      model.voxels.add((x: x, y: y, z: z, block: e.value.block));
    }
    return model;
  }
}
