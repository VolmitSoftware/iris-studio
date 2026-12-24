part of 'recipes.dart';

typedef _BlockPoint = (int, int, int);

/// [block] is set for what an embedded object brings along. The blocks of built
/// parts and objects are [fixed]. Those of joined parts know the point on the
/// [middle] of their part that they were drawn from.
typedef _Cell = ({String role, String part, double along, String? block, bool fixed, _Vector? middle});

/// What a part takes over from the one it grows on.
typedef _Handed = ({String role, bool joined});

/// What a part covers, for a roof on it.
typedef _Footing = ({int minX, int minZ, int maxX, int maxZ, int top});

const List<(int, int)> _sides = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

class _Vector {
  final double x, y, z;
  const _Vector(this.x, this.y, this.z);
  _Vector operator +(_Vector v) => _Vector(x + v.x, y + v.y, z + v.z);
  _Vector times(double n) => _Vector(x * n, y * n, z * n);
  double dot(_Vector v) => x * v.x + y * v.y + z * v.z;
  static _Vector heading(double pitch, double azimuth) {
    final a = azimuth * math.pi / 180, p = pitch * math.pi / 180;
    return _Vector(
      math.cos(a) * math.cos(p),
      math.sin(p),
      math.sin(a) * math.cos(p),
    );
  }

  _BlockPoint get key => (x.round(), y.round(), z.round());

  /// The same point at the height of its block.
  _Vector get level => _Vector(x, y.roundToDouble(), z);
}

class _Axis {
  final List<_Vector> points;
  final double pitch, yaw, length;
  final _Footing? footing;
  const _Axis(this.points, this.pitch, this.yaw, this.length, [this.footing]);
  _Vector at(double t) => points[(t.clamp(0, 1) * (points.length - 1)).round()];
}

/// Interactive construction sketch. The exact gallery comes from Iris.
/// Geometry and material roles are kept separately for subtree highlighting.
class Growth {
  final Pack pack;
  final Recipe recipe;
  math.Random _random;
  final _blocks = <_BlockPoint, ({String block, String role, String part})>{};
  final _materials = <String, Json>{};
  final Map<String, Json> _themed = <String, Json>{};
  final Map<_BlockPoint, _Cell> _cells = <_BlockPoint, _Cell>{};
  final List<(_BlockPoint, _Vector, String)> _tips = <(_BlockPoint, _Vector, String)>[];

  /// Where built parts keep the space open.
  final Set<_BlockPoint> _cleared = <_BlockPoint>{};
  int _ground = 0;
  int _remaining = PackLimits.MAX_PROCEDURAL_PARTS, _samples = 0;
  bool clipped = false;

  /// The recipes this one is an object of, from the outside in.
  final List<String> _owners;
  final Map<String, List<Model>> _objects = <String, List<Model>>{};
  final Map<(String, Object?), List<Json>> _files = <(String, Object?), List<Json>>{};
  final Map<Object?, Json?> _alone = <Object?, Json?>{};

  /// What this variant drew.
  Map<String, double> params = const <String, double>{};
  Json? theme;
  double _worn = 0;

  /// [decay] stands in for the decay of the recipe.
  Growth(this.pack, this.recipe, int seed, int variant, {double? decay, this._owners = const <String>[]})
    : _random = math.Random(seed + variant * 65537) {
    _materials.addAll(_byRole(recipe.materials));
    if (recipe.issues.isNotEmpty) return;
    params = recipe.rollParams(_random);
    theme = _weighted(<Json>[
      for (final Object? entry in recipe.doc['themes'] as List<dynamic>? ?? const <dynamic>[])
        ..._entries('snippet/procedural-theme', entry),
    ]);
    if (theme?['materials'] case final List<dynamic> materials) _themed.addAll(_byRole(materials));
    final Map<String, Json> own = <String, Json>{..._materials};
    _materials.addAll(_themed);
    own.forEach((String role, Json material) {
      final String takes = '${material['takes'] ?? ProceduralMaterial.takes}';
      if (takes.isNotEmpty) _materials[role] = _themed[takes] ?? material;
    });
    if (_materials.isEmpty) return;
    final Object? wear = recipe.doc['wear'];
    _worn = (decay ?? (wear is Json ? _v(wear['decay'], ProceduralWear.decay) : 0)).clamp(0, 1).toDouble();
    const origin = _Axis([_Vector(0, 0, 0)], 90, 0, 0);
    final _Handed usual = (role: _materials.keys.first, joined: flagOr(recipe.doc['joined'], ProceduralObject.joined));
    for (final root in recipe.nodes.where((n) => n.parent == null)) {
      for (final Json part in _parts(root.entry)) {
        _grow(part, root.key, origin, usual, 0);
      }
    }
    if (_cells.values.any((_Cell cell) => cell.middle != null)) {
      _paintJoined(_random.nextInt(1 << 30));
    } else {
      _paint();
    }
    if (_worn > 0) _wear(wear is Json ? wear : const <String, dynamic>{}, _worn);
    _decorate(recipe.doc['decorations'], 'decorations');
  }
  double _v(dynamic n, num fallback, [double t = 0]) =>
      recipeValue(n, t, random: _random, fallback: fallback, params: params);

  /// The value of a setting that stands for something else when it is left out.
  double? _given(Object? n, double t) => n == null ? null : _v(n, 0, t);

  List<Json> _entries(String type, Object? entry) => entry is Json
      ? <Json>[entry]
      : _files.putIfAbsent((type, entry), () => snippetEntries(pack, type, entry));
  List<Json> _parts(Object? entry) => _entries('snippet/procedural-part', entry);

  /// The part at a place that takes only one.
  Json? _part(Object? entry) =>
      entry is Json ? entry : _alone.putIfAbsent(entry, () => snippetEntry(pack, 'snippet/procedural-part', entry));

  Map<String, Json> _byRole(List<dynamic> materials) => <String, Json>{
    for (final Object? entry in materials)
      for (final Json material in _entries('snippet/procedural-material', entry))
        if (material['role'] case final String role) role: material,
  };

  Json? _weighted(List<Json> choices) {
    if (choices.isEmpty) return null;
    int left = _random.nextInt(choices.fold<int>(0, (int sum, Json e) => sum + math.max(1, weightOf(e))));
    return choices.firstWhere((Json choice) => (left -= math.max(1, weightOf(choice))) < 0);
  }

  /// Whether the param, the theme and the wear that a part asks for are there.
  bool _holds(Object? when) {
    if (when is! Json) return true;
    if (when['theme'] case final String name when name.isNotEmpty && name != theme?['name']) return false;
    if (!_within(when['decay'], _worn)) return false;
    final double? value = params[when['param']];
    return value == null ||
        value >= (when['min'] as num? ?? double.negativeInfinity) &&
            value <= (when['max'] as num? ?? double.infinity);
  }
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

  /// [middle] is the point on the middle of the part that the block is drawn from.
  void _place(
    _Brush brush,
    _Vector point,
    double along,
    double edge, {
    _Vector? middle,
    String? as,
    String? block,
  }) {
    final Json part = brush.part;
    final _BlockPoint loc = point.key;
    if (part['mode'] == 'CARVE') {
      _cells.remove(loc);
      return;
    }
    if (part['mode'] == 'FILL' && _cells.containsKey(loc)) return;
    double chance = _v(part['density'], ProceduralPart.density);
    final double falloff = _v(part['falloff'], ProceduralPart.falloff);
    if (falloff > 0) chance *= math.pow(math.max(0, 1 - edge), falloff);
    if (!_passes(part, chance, loc)) return;
    _cells[loc] = (
      role: as ?? brush.handed.role,
      part: brush.key,
      along: along,
      block: block,
      fixed: block != null || brush.node.isBuilt,
      middle: brush.handed.joined ? middle : null,
    );
    _cleared.remove(loc);
  }

  /// A spot turned clockwise by quarters, seen from above.
  static (T, T) _turned<T extends num>(T x, T z, int quarters) => switch (quarters % 4) {
    1 => (-z as T, x),
    2 => (-x as T, -z as T),
    3 => (z, -x as T),
    _ => (x, z),
  };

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

  /// What paints [role]: a material, or the block of a building role that has none.
  (Json?, String?) _paintOf(String role) {
    if (_materials[role] case final Json own) return (own, null);
    BuildRole? stand = _buildRoles[role];
    while (stand != null && stand.block == null) {
      if (_materials[stand.id] case final Json material) return (material, null);
      stand = _buildRoles[stand.next];
    }
    return stand == null ? (_materials.values.first, null) : (null, stand.block);
  }

  /// With a [seed] every block has its own numbers, so that it comes out the same when it is painted again.
  void _paint([int? seed]) {
    if (_cells.isEmpty) return;
    final math.Random usual = _random;
    int low = _cells.keys.first.$2, high = low;
    for (final (int _, int y, int _) in _cells.keys) {
      low = math.min(low, y);
      high = math.max(high, y);
    }
    final Map<String, (Json?, String?)> paints = <String, (Json?, String?)>{};
    for (final MapEntry<_BlockPoint, _Cell> entry in _cells.entries) {
      if (seed != null) {
        final (int x, int y, int z) = entry.key;
        _random = math.Random(seed + x * 73856093 + y * 19349663 + z * 83492791);
      }
      final (Json? material, String? stand) = paints[entry.value.role] ??= _paintOf(entry.value.role);
      if (entry.value.block ?? stand case final String block) {
        _blocks[entry.key] = (block: block, role: entry.value.role, part: entry.value.part);
        continue;
      }
      final double height = (entry.key.$2 - low) / math.max(1, high - low);
      Json chosen = material!;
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
    _random = usual;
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

  /// Grows a part with all that is on it, and gives what others can grow from.
  _Axis? _grow(
    Json part,
    String key,
    _Axis parent,
    _Handed inherited,
    int depth, {
    _Vector? origin,
    double? heading,
    double? bearing,
    double? at,
    Json? repeat,
    int remaining = 0,
  }) {
    if (_full || depth > PackLimits.MAX_PROCEDURAL_PART_DEPTH || !_holds(part['when'])) return null;
    _remaining--;
    if (part.containsKey('chance') && _random.nextDouble() >= _v(part['chance'], ProceduralPart.chance, at ?? 0)) {
      return null;
    }
    final _Handed handed = (
      role: part['role'] is String ? part['role'] as String : inherited.role,
      joined: flagOr(part['joined'], inherited.joined),
    );
    final double end = parent.points.length == 1 ? 0 : ProceduralPart.at;
    final t = at ?? _v(part['at'], end);
    var start = origin ?? parent.at(t);
    final shift = part['offset'];
    if (shift is Map) {
      start = start + _Vector(_v(shift['x'], PartOffset.x), _v(shift['y'], PartOffset.y), _v(shift['z'], PartOffset.z));
    }
    final RecipePart node = RecipePart(part, const <dynamic>[], null, depth);
    final String kind = node.kind;
    final Json shape = node.shape;
    double read(String name, num fallback) => _v(shape[name], fallback, t);
    final double radius = switch (kind) {
      'stem' => read('radius', PartStem.radius),
      'blob' => read('radius', PartBlob.radius).clamp(0.0, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS.toDouble()),
      _ => 0.0,
    }.clamp(.05, double.infinity);
    final randomYaw = _random.nextDouble() * 360;
    final yaw = read('azimuth', bearing ?? parent.yaw);
    final pitch = read('pitch', heading ?? parent.pitch);
    final facing = read('facing', bearing ?? randomYaw);
    final bool ownSpot = origin != null || part['at'] != null || shift != null;
    _Axis? axis = ownSpot ? _Axis(<_Vector>[start], parent.pitch, bearing ?? parent.yaw, 0, parent.footing) : parent;
    final int quarters = node.isBuilt ? (_v(part['turn'], ProceduralPart.turn) / 90).round() % 4 : 0;
    final _Brush brush = _Brush(this, node, handed, key, start, t, quarters);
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
            brush,
            center + _Vector(x.toDouble(), 0, z.toDouble()),
            position,
            edge,
            middle: blob ? center.level : center,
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
              lean * _given(shape['leanCurve'] ?? PartStem.leanCurve, progress)! +
              bend * _given(shape['bendCurve'] ?? PartStem.bendCurve, progress)!;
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
          final r = math.max(.05, radius * _v(shape['taper'], PartStem.taper, progress));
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
          _tips.add((end.key, step.times(size == 0 ? 0 : 1 / size), handed.role));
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
          handed,
          depth,
          read('depth', PartBranches.depth)
              .round()
              .clamp(PartBranches.depthRange.min.toInt(), PartBranches.depthRange.max.toInt()),
        );
      case 'cluster':
        final Json? copy = _part(shape['part']);
        for (final (_Vector spot, double u, double pitch, double bearing) in _copies(brush, start)) {
          if (copy == null || _full) break;
          _grow(copy, '$key.cluster.part', parent, handed, depth + 1,
              origin: spot, at: u, heading: pitch, bearing: bearing);
        }
      case 'colony':
        final (_Axis grown, List<(_Vector, double)> tips) = _colony(brush, start, pitch, yaw, facing);
        axis = grown;
        final Json? tip = _part(shape['part']);
        for (final (_Vector spot, double u) in tips) {
          if (tip == null || _full) break;
          _grow(tip, '$key.colony.part', axis, handed, depth + 1, origin: spot, at: u, heading: 90, bearing: yaw);
        }
      case 'field':
        axis = _field(brush, start, facing);
      case 'object':
        axis = _embed(brush, start, bearing == null && shape['facing'] == null ? 0 : read('facing', bearing ?? 0));
      case 'box':
        axis = _box(brush, start);
      case 'wall':
        axis = _wall(brush, start);
      case 'roof':
        axis = _roof(brush, start, parent.footing);
      case 'steps':
        axis = _steps(brush, start);
      case 'building':
        axis = _building(brush, start);
      case 'blocks':
        axis = _single(brush, start);
      case 'choose':
        final List<(int, Json, Json)> open = <(int, Json, Json)>[
          for (final (int i, Object? option) in node.options.indexed)
            if (option is Json)
              if (_part(option['part']) case final Json inner when _holds(inner['when'])) (i, option, inner),
        ];
        final Json? chosen = _weighted(<Json>[for (final (int _, Json option, Json _) in open) option]);
        axis = null;
        for (final (int i, Json option, Json inner) in open) {
          if (!identical(option, chosen)) continue;
          // Without a shape or children it leaves the spot empty.
          if (inner['children'] == null && RecipePart(inner, const <dynamic>[], null, depth).shapes.isEmpty) break;
          axis = _grow(inner, '$key.choose.$i.part', parent, handed, depth + 1,
              origin: start, heading: heading, bearing: bearing, at: t);
        }
    }
    if (axis == null) return null;
    if (part['children'] is List) {
      for (final (i, child) in (part['children'] as List).indexed) {
        for (final Json part in _parts(child)) {
          _grow(part, '$key.children.$i', axis, handed, depth + 1);
        }
      }
    }
    if (repeat != null && remaining > 0) {
      _branch(repeat, key, axis, handed, depth, remaining);
    }
    return axis;
  }

  void _branch(
    Json shape,
    String key,
    _Axis parent,
    _Handed handed,
    int depth,
    int remaining,
  ) {
    final Json? branch = _part(shape['part']);
    if (branch == null) return;
    final along = shape['along'];
    final from = along is Map ? _v(along['from'], ProceduralSpan.from) : ProceduralSpan.from,
        to = along is Map ? _v(along['to'], ProceduralSpan.to) : ProceduralSpan.to;
    final count =
        (shape['chance'] == null ? _v(shape['count'], PartBranches.count) : parent.length)
            .round()
            .clamp(0, PackLimits.MAX_PROCEDURAL_COPIES);
    for (int i = 0; i < count && !_full; i++) {
      final t = from + (to - from) * ((i + .5) / count);
      if (_given(shape['chance'], t) case final double chance when _random.nextDouble() > chance) continue;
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
        branch,
        '$key.branches.part',
        parent,
        handed,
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
