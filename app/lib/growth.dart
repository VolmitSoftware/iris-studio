part of 'recipes.dart';

typedef _BlockPoint = (int, int, int);

/// [block] is set for what an embedded object brings along. The blocks of built
/// parts and objects are [fixed], and [cut] shapes one of a piece. Those of
/// joined parts know the point on the [middle] of their part that they were
/// drawn from.
typedef _Cell = ({String role, String part, double along, String? block, bool fixed, _Vector? middle, _Cut? cut});

/// What a part takes over from the one it grows on.
typedef _Handed = ({String role, bool joined});

/// What a part covers, for a roof on it.
typedef _Footing = ({int minX, int minZ, int maxX, int maxZ, int top});

/// What a setting is worth along a part, from its base (0) to its tip (1).
typedef _Curve = double Function(double t);

/// Degrees from one copy to the next, so that none of them line up.
const double _golden = 137.50776405003785;

/// How many blocks a sketch looks at before it stops.
const int _mostSamples = 6000000;

/// How many seeds there are for the noise of a part.
const int _seeds = 1 << 16;

/// The block that a point is in, as Iris rounds it.
int _nearest(double n) => (n + .5).floor();

const List<(int, int)> _sides = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

class _Vector {
  final double x, y, z;
  const _Vector(this.x, this.y, this.z);
  _Vector operator +(_Vector v) => _Vector(x + v.x, y + v.y, z + v.z);
  _Vector operator -(_Vector v) => _Vector(x - v.x, y - v.y, z - v.z);
  _Vector times(double n) => _Vector(x * n, y * n, z * n);
  double dot(_Vector v) => x * v.x + y * v.y + z * v.z;
  _Vector cross(_Vector v) => _Vector(y * v.z - z * v.y, z * v.x - x * v.z, x * v.y - y * v.x);
  double get length => math.sqrt(dot(this));

  /// The same way with a length of 1, or [usual] when it goes nowhere.
  _Vector unitOr(_Vector usual) => length < 1e-9 ? usual : times(1 / length);

  /// An azimuth of 0 is south and one of 90 east.
  static _Vector heading(double pitch, double azimuth) {
    final a = azimuth * math.pi / 180, p = pitch * math.pi / 180;
    return _Vector(
      math.sin(a) * math.cos(p),
      math.sin(p),
      math.cos(a) * math.cos(p),
    );
  }

  double get azimuth => math.atan2(x, z) * 180 / math.pi;
  double get pitch => math.asin(y.clamp(-1, 1)) * 180 / math.pi;
  bool get isUpright => y.abs() > .999;

  /// The way at a right angle to this one that is nearest to [way]. Any, when the two are in line.
  _Vector across(_Vector way) {
    final _Vector flat = way - times(way.dot(this));
    if (flat.length > 1e-6) return flat.unitOr(_up);
    final _Vector other = x.abs() < .9 ? const _Vector(1, 0, 0) : const _Vector(0, 0, 1);
    return (other - times(other.dot(this))).unitOr(_up);
  }

  _Vector tilted(double azimuth, double degrees) {
    final double angle = degrees * math.pi / 180;
    return (times(math.cos(angle)) + across(heading(0, azimuth)).times(math.sin(angle))).unitOr(this);
  }

  _BlockPoint get key => (_nearest(x), _nearest(y), _nearest(z));
}

const _Vector _up = _Vector(0, 1, 0);

/// A place on a part and the way it goes on from there.
class _Spot {
  final _Vector at, heading;

  /// The azimuth away from the middle, if there is a middle.
  final double? outward;

  /// How far along the part it is, and how long that is.
  final double t, length;
  const _Spot(this.at, this.heading, {this.outward, this.t = 0, this.length = 0});
  _Spot movedBy(_Vector step) => _Spot(at + step, heading, outward: outward, t: t, length: length);
}

/// What others can grow from.
class _Host {
  final _Spot Function(double t) spotAt;
  final double length;

  /// Where others sit when they do not say.
  final double usual;
  final _Footing? footing;
  const _Host(this.spotAt, this.length, [this.footing]) : usual = ProceduralPart.at;
  _Host.spot(_Spot spot) : spotAt = ((_) => spot), length = 0, usual = 0, footing = null;
}

/// Where a part grows: on [parent], at a [spot] that was [picked] along [host].
class _Place {
  final _Host parent, host;
  final _Spot spot, picked;

  /// Whether what grows on the part stays at the spot when the part has no shape.
  final bool isOwn;
  const _Place(this.parent, this.spot, this.host, this.picked, {this.isOwn = true});
  _Place.on(this.host, this.spot) : parent = _Host.spot(spot), picked = spot, isOwn = true;

  _Place movedBy(_Vector step) => _Place(parent, spot.movedBy(step), host, picked);

  /// The same place elsewhere on the host, as far off it and with any heading it was given.
  _Place slidTo(double at) {
    final _Spot next = host.spotAt(at);
    final bool turned = (spot.heading - picked.heading).length > 0;
    final _Spot slid = _Spot(
      next.at + spot.at - picked.at,
      turned ? spot.heading : next.heading,
      outward: turned ? spot.outward : next.outward,
      t: next.t,
      length: next.length,
    );
    return _Place(identical(parent, host) ? host : _Host.spot(slid), slid, host, next);
  }
}

/// One of [choices] by their weights, or null without any.
Json? drawnByWeight(List<Json> choices, math.Random random) {
  if (choices.isEmpty) return null;
  int left = random.nextInt(choices.fold<int>(0, (int sum, Json e) => sum + math.max(1, weightOf(e))));
  return choices.firstWhere((Json choice) => (left -= math.max(1, weightOf(choice))) < 0);
}

/// Interactive construction sketch. The exact gallery comes from Iris.
/// Geometry and material roles are kept separately for subtree highlighting.
class Growth {
  final Pack pack;
  final Recipe recipe;
  final WarpField? warpField;
  math.Random _random;
  final _blocks = <_BlockPoint, ({String block, String role, String part})>{};
  final _materials = <String, Json>{};
  final Map<String, Json> _themed = <String, Json>{};
  final Map<_BlockPoint, _Cell> _cells = <_BlockPoint, _Cell>{};
  final List<(_BlockPoint, _Vector, String)> _tips = <(_BlockPoint, _Vector, String)>[];

  /// Attachment points travel with the part until a modifier protects them.
  final Set<_BlockPoint> _anchors = <_BlockPoint>{};

  /// Where built parts keep the space open.
  final Set<_BlockPoint> _cleared = <_BlockPoint>{};

  /// The open space in the rooms of buildings.
  final Set<_BlockPoint> _rooms = <_BlockPoint>{};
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

  /// Where the patterns of materials and decorations start.
  late final int _grain;
  late final int _fieldSeed;
  final (int, int, int)? inspect;
  final decisions = <String>[];
  bool _showSelection = false;
  Set<(int, int, int)> selection = {};

  /// Coordinates are the same as the voxels in model(), including after a warp.
  ({String block, String role, String part})? sourceAt((int, int, int) at) => _blocks[at];

  bool Function(_BlockPoint) _skyColumns() {
    _samples += _cells.length;
    final tops = <(int, int), int>{};
    for (final (x, y, z) in _cells.keys) {
      tops[(x, z)] = math.max(y, tops[(x, z)] ?? y);
    }
    return (p) => p.$2 >= (tops[(p.$1, p.$3)] ?? p.$2);
  }

  /// [theme] stands in for the themes of the recipe and [decay] for its decay.
  Growth(
    this.pack,
    this.recipe,
    int seed,
    int variant, {
    this.theme,
    this.warpField,
    this.inspect,
    bool showSelection = false,
    int? roots,
    Map<String, double> inputs = const {},
    int? through,
    double? decay,
    this._owners = const <String>[],
  }) : _random = math.Random(seed + variant * 65537) {
    _materials.addAll(_byRole(recipe.materials));
    if (recipe.issues.isNotEmpty) return;
    final valueSeed = seed + variant * 65537;
    _fieldSeed = seed;
    params = recipe.rollParams(math.Random(valueSeed), null, inputs);
    theme ??= drawnByWeight(<Json>[
      for (final Object? entry in recipe.doc['themes'] as List<dynamic>? ?? const <dynamic>[])
        ..._entries('snippet/procedural-theme', entry),
    ], _random);
    if (theme?['params'] case [_, ...]) params = recipe.rollParams(math.Random(valueSeed), theme, inputs);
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
    _grain = _random.nextInt(_seeds);
    final _Host origin = _Host.spot(const _Spot(_Vector(0, 0, 0), _up));
    final _Handed usual = (role: _materials.keys.first, joined: flagOr(recipe.doc['joined'], ProceduralObject.joined));
    for (final root in recipe.nodes.where((n) => n.parent == null).take(roots ?? recipe.nodes.length)) {
      for (final Json part in _parts(root.entry)) {
        _growChild(part, root.key, origin, usual, 0);
      }
    }
    for (final (i, warp) in recipe.warps.take(through ?? PackLimits.MAX_PROCEDURAL_WARPS).indexed) {
      final int salt = warp['salt'] as int? ?? ProceduralWarp.salt;
      _withSeed(seed + variant * 65537 + i + salt * 65537, () => _warp(warp, seed + salt));
    }
    if (showSelection && through != null && through >= 0 && through < recipe.warps.length) {
      _showSelection = true;
      final warp = recipe.warps[through];
      final salt = warp['salt'] as int? ?? ProceduralWarp.salt;
      _withSeed(seed + variant * 65537 + through + salt * 65537, () => _warp(warp, seed + salt));
    }
    if (_cells.values.any((_Cell cell) => cell.middle != null)) {
      _paintJoined(_random.nextInt(1 << 30));
    } else {
      _paint();
    }
    // A prefix shows the selected stage before finishing and decoration.
    if (through != null) return;
    if (_worn > 0) _wear(wear is Json ? wear : const <String, dynamic>{}, _worn);
    _decorate(recipe.doc['decorations'], 'decorations');
  }
  double _v(dynamic n, num fallback, [double t = 0]) =>
      recipeValue(n, t, random: _random, fallback: fallback, params: params);

  /// A setting that Iris takes the middle of when it is a range.
  double _middleOf(Object n, double t) => recipeValue(n, t, fallback: 0, params: params);

  /// The value of a setting that stands for something else when it is left out.
  double? _given(Object? n, double t) => n == null ? null : _v(n, 0, t);

  List<Json> _entries(String type, Object? entry) => entry is Json
      ? <Json>[entry]
      : _files.putIfAbsent((type, entry), () => snippetEntries(pack, type, entry));
  List<Json> _parts(Object? entry) => _entries('snippet/procedural-part', entry);

  /// The part at a place that takes only one.
  Json? _part(Object? entry) =>
      entry is Json ? entry : _alone.putIfAbsent(entry, () => snippetEntry(pack, 'snippet/procedural-part', entry));

  /// The settings of a shape that a file of the pack holds.
  Json _shapeOf(RecipePart node) =>
      _alone.putIfAbsent(
        (node.kind, node.data[node.kind]),
        () => snippetEntry(pack, 'snippet/procedural-${node.kind}', node.data[node.kind]),
      ) ??
      const <String, dynamic>{};

  Map<String, Json> _byRole(List<dynamic> materials) => <String, Json>{
    for (final Object? entry in materials)
      for (final Json material in _entries('snippet/procedural-material', entry))
        if (material['role'] case final String role) role: material,
  };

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
    _BlockPoint at,
    double along,
    double edge, {
    _Vector? middle,
    String? as,
    String? block,
    _Cut? cut,
  }) {
    final double chance = brush.falloff > 0
        ? brush.density * math.pow(math.max(0, 1 - edge), brush.falloff)
        : brush.density;
    if (!_passes(brush.part['pattern'], chance, brush.scale, at, brush.seed)) return;
    if (brush.part['mode'] == 'CARVE') {
      _cells.remove(at);
      return;
    }
    if (brush.part['mode'] == 'FILL' && _cells.containsKey(at)) return;
    _cells[at] = (
      role: as ?? brush.handed.role,
      part: brush.key,
      along: along,
      block: block,
      fixed: block != null || brush.node.isBuilt,
      middle: brush.handed.joined ? middle : null,
      cut: cut,
    );
    _cleared.remove(at);
  }

  /// A spot turned clockwise by quarters, seen from above.
  static (T, T) _turned<T extends num>(T x, T z, int quarters) => switch (quarters % 4) {
    1 => (-z as T, x),
    2 => (-x as T, -z as T),
    3 => (z, -x as T),
    _ => (x, z),
  };

  bool _passes(Object? pattern, double chance, double scale, _BlockPoint at, int seed) {
    if (chance >= 1) return true;
    if (chance <= 0) return false;
    final (int x, int y, int z) = at;
    return (pattern == 'PATCHES' ? _patches(x, y, z, math.max(1, scale), seed) : _hash(x, y, z, seed)) < chance;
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
    decisions.clear();
    final samples = <Json, WarpSample?>{};
    late final lit = _skyColumns();
    bool matches(Json rule, _BlockPoint p) {
      final site = MaterialSite.values.byName(rule['site'] ?? MaterialRule.site);
      if (site == MaterialSite.ANY) return true;
      final (x, y, z) = p;
      return FormRules.site(
        site,
        !_cells.containsKey((x - 1, y, z)) || !_cells.containsKey((x + 1, y, z)),
        !_cells.containsKey((x, y, z - 1)) || !_cells.containsKey((x, y, z + 1)),
        !_cells.containsKey((x, y + 1, z)),
        !_cells.containsKey((x, y - 1, z)),
        (site == MaterialSite.SKY || site == MaterialSite.SHELTER) && lit(p),
        y == low,
      );
    }

    bool passesField(Json rule, _BlockPoint p, double height) {
      final source = rule['field'];
      if (source == null) return true;
      final Json field = source is Json ? source : _aloneStyle(source);
      final sample = samples.putIfAbsent(rule, () => warpField?.call(field, _fieldSeed));
      final zoom = (field['zoom'] as num? ?? IrisGeneratorStyle.zoom).toDouble();
      final reading = sample?.call(p.$1, p.$3) ?? _smooth(p.$1, 0, p.$3, zoom * 32, _fieldSeed);
      return reading >= recipeValue(rule['threshold'], height, params: params, fallback: MaterialRule.threshold);
    }

    String? rejection(Json rule, int index, _BlockPoint at, double along, double height) {
      if (!flagOr(rule['enabled'], MaterialRule.enabled)) return 'bypassed';
      if (!_within(rule['height'], height)) return 'outside height';
      if (!_within(rule['along'], along)) return 'outside part range';
      if (!_open(rule['face'], at)) return 'face covered';
      if (!matches(rule, at)) return 'outside ${rule['site']}';
      if (!passesField(rule, at, height)) return 'below field threshold';
      final chance = _v(rule['chance'], MaterialRule.chance, height);
      final scale = _v(rule['scale'], MaterialRule.scale);
      return _passes(rule['pattern'], chance, scale, at, _grain + index) ? null : 'chance missed';
    }

    final Map<String, (Json?, String?)> paints = <String, (Json?, String?)>{};
    for (final MapEntry<_BlockPoint, _Cell> entry in _cells.entries) {
      if (seed != null) {
        final (int x, int y, int z) = entry.key;
        _random = math.Random(seed + x * 73856093 + y * 19349663 + z * 83492791);
      }
      final (Json? material, String? stand) = paints[entry.value.role] ??= _paintOf(entry.value.role);
      final _Cut? cut = entry.value.cut;
      if (entry.value.block ?? stand case final String block) {
        if (entry.key == inspect) decisions.add(stand != null ? 'Built-in role material' : 'Fixed block supplied by the part');
        _blocks[entry.key] = (block: cut?.of(block) ?? block, role: entry.value.role, part: entry.value.part);
        continue;
      }
      final double height = (entry.key.$2 - low) / math.max(1, high - low);
      Json chosen = material!;
      for (final (int i, Json rule) in (material['rules'] is List
          ? (material['rules'] as List).whereType<Json>()
          : const <Json>[]).indexed) {
        final reason = rejection(rule, i, entry.key, entry.value.along, height);
        if (entry.key == inspect) decisions.add('Rule ${i + 1} · ${reason ?? "matched"}');
        if (reason == null) {
          chosen = rule;
          break;
        }
      }
      if (entry.key == inspect && identical(chosen, material)) decisions.add('Base material · ${material['role']}');
      final String block = _material(chosen, identical(chosen, material) ? ProceduralMaterial.block : missingBlock);
      if (!isAir(block)) {
        _blocks[entry.key] = (
          block: cut?.of(block) ?? block,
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
    if (_samples > _mostSamples || _remaining <= 0 ||
        math.max(_cells.length, _blocks.length) > 400000) {
      clipped = true;
    }
    return clipped;
  }

  _Vector _step(Object? offset) => offset is Json
      ? _Vector(_v(offset['x'], PartOffset.x), _v(offset['y'], PartOffset.y), _v(offset['z'], PartOffset.z))
      : const _Vector(0, 0, 0);

  T _withSeed<T>(int seed, T Function() run) {
    final parent = _random;
    _random = math.Random(seed);
    try {
      return run();
    } finally {
      _random = parent;
    }
  }

  T _seededPart<T>(Json part, T Function() run) =>
      _withSeed(_random.nextInt(1 << 30) + (part['salt'] as int? ?? ProceduralPart.salt) * 65537, run);

  /// Grows a part where its own 'at' and 'offset' say.
  void _growChild(Json part, String key, _Host host, _Handed handed, int depth) => _seededPart(part, () {
    final Object? at = part['at'], offset = part['offset'];
    final _Spot picked = host.spotAt(at == null ? host.usual : _v(at, ProceduralPart.at));
    final _Place place =
        _Place(host, picked.movedBy(_step(offset)), host, picked, isOwn: at != null || offset != null);
    _grow(part, key, place, handed, depth);
  });

  /// Grows a copy or an option at a place that was picked for it, moved by its own 'at' and 'offset'.
  _Host? _growPlaced(Json part, String key, _Place place, _Handed handed, int depth, {Json? repeat, int remaining = 0}) => _seededPart(part, () {
    final Object? at = part['at'], offset = part['offset'];
    _Place own = at == null ? place : place.slidTo(_v(at, ProceduralPart.at));
    if (offset != null) own = own.movedBy(_step(offset));
    return _grow(part, key, own, handed, depth, repeat: repeat, remaining: remaining);
  });

  /// Grows a part with all that is on it, and gives what others can grow from.
  _Host? _grow(
    Json part,
    String key,
    _Place place,
    _Handed inherited,
    int depth, {
    Json? repeat,
    int remaining = 0,
  }) {
    if (_full || depth > PackLimits.MAX_PROCEDURAL_PART_DEPTH || !flagOr(part['enabled'], ProceduralPart.enabled) || !_holds(part['when'])) return null;
    _remaining--;
    final _Spot spot = place.spot;
    final double chance = _v(part['chance'], ProceduralPart.chance, spot.t);
    if (chance < 1 && _random.nextDouble() >= chance) return null;
    if (part['anchor'] case final String name when name.trim().isNotEmpty) {
      _anchors.add(spot.at.key);
    }
    final _Handed handed = (
      role: part['role'] is String ? part['role'] as String : inherited.role,
      joined: flagOr(part['joined'], inherited.joined),
    );
    final RecipePart node = RecipePart(part, const <dynamic>[], null, depth);
    final int quarters = node.isBuilt ? (_v(part['turn'], ProceduralPart.turn) / 90).round() % 4 : 0;
    final bool isMirrored = node.isBuilt && flagOr(part['mirror'], ProceduralPart.mirror);
    final _Brush brush = _Brush(this, node, handed, key, spot, quarters, isMirrored: isMirrored);
    _Host? host = place.isOwn ? _Host.spot(spot) : place.parent;
    switch (node.kind) {
      case 'stem':
        host = _stem(brush);
      case 'blob':
        host = _blob(brush);
      case 'colony':
        host = _colony(brush, depth);
      case 'hand':
        host = _hand(brush, depth);
      case 'field':
        host = _field(brush);
      case 'object':
        host = _embed(brush);
      case 'box':
        host = _box(brush);
      case 'wall':
        host = _wall(brush);
      case 'roof':
        host = _roof(brush, place.parent.footing);
      case 'steps':
        host = _steps(brush);
      case 'building':
        host = _building(brush);
      case 'blocks':
        host = _single(brush);
      case 'drawing':
        host = _drawing(brush);
      case 'branches':
        final int times = brush.read('depth', PartBranches.depth).round();
        _branch(
          node.shape,
          key,
          place.parent,
          handed,
          depth,
          times.clamp(PartBranches.depthRange.min.toInt(), PartBranches.depthRange.max.toInt()),
        );
      case 'cluster':
        final Json? copy = _part(node.shape['part']);
        if (copy == null) break;
        for (final _Spot at in _copies(brush)) {
          if (_full) break;
          final _Place own = _Place(_Host.spot(at), at, place.host, place.picked);
          _growPlaced(copy, '$key.cluster.part', own, handed, depth + 1);
        }
      case 'choose':
        final List<(int, Json, Json)> open = <(int, Json, Json)>[
          for (final (int i, Object? option) in node.options.indexed)
            if (option is Json)
              if (_part(option['part']) case final Json inner when flagOr(inner['enabled'], ProceduralPart.enabled) && _holds(inner['when'])) (i, option, inner),
        ];
        final Json? chosen = drawnByWeight(<Json>[for (final (int _, Json option, Json _) in open) option], _random);
        host = null;
        for (final (int i, Json option, Json inner) in open) {
          if (!identical(option, chosen)) continue;
          // Without a shape or children it leaves the spot empty.
          if (inner['children'] == null && RecipePart(inner, const <dynamic>[], null, depth).shapes.isEmpty) break;
          host = _growPlaced(inner, '$key.choose.$i.part', place, handed, depth + 1);
        }
    }
    if (host == null) return null;
    if (part['children'] is List) {
      for (final (i, child) in (part['children'] as List).indexed) {
        for (final Json part in _parts(child)) {
          _growChild(part, '$key.children.$i', host, handed, depth + 1);
        }
      }
    }
    if (repeat != null && remaining > 0) {
      _branch(repeat, key, host, handed, depth, remaining);
    }
    return host;
  }

  /// Where the copies of a branching sit along what they grow on.
  List<double> _positions(Json shape, double length) {
    final Object? along = shape['along'];
    double end(String name, num usual) => along is Json ? _v(along[name], usual) : usual.toDouble();
    final double from = end('from', ProceduralSpan.from), to = end('to', ProceduralSpan.to);
    final double low = math.min(from, to), high = math.max(from, to);
    const int most = PackLimits.MAX_PROCEDURAL_COPIES;
    if (shape['chance'] != null) {
      final double blocks = math.max(1, length);
      return <double>[
        for (int block = (math.max(0, low) * blocks).ceil(); block <= (math.min(1, high) * blocks).floor(); block++)
          if (_random.nextDouble() < _middleOf(shape['chance'], math.min(1, block / blocks))) math.min(1, block / blocks),
      ].take(most).toList();
    }
    final int count = _nearest(_v(shape['count'], PartBranches.count)).clamp(0, most);
    return <double>[
      for (int i = 0; i < count; i++)
        high - low < 1e-9 ? low : low + (high - low) * (i + .25 + _random.nextDouble() / 2) / count,
    ];
  }

  void _branch(Json shape, String key, _Host host, _Handed handed, int depth, int remaining) {
    final Json? branch = _part(shape['part']);
    if (branch == null) return;
    final List<double> positions = _positions(shape, host.length);
    final double offset = _v(shape['azimuthOffset'], PartBranches.azimuthOffset);
    final bool relative = flagOr(shape['relative'], PartBranches.relative);
    for (final (int i, double t) in positions.indexed) {
      if (_full) break;
      final _Spot on = host.spotAt(t);
      final double around = on.heading.isUpright ? on.outward ?? on.heading.azimuth : on.heading.azimuth;
      final double azimuth = offset +
          (relative || shape['azimuth'] == 'FAN' ? around : 0) +
          switch (shape['azimuth']) {
            'GOLDEN' => _golden * i,
            'EVEN' => 360.0 * i / positions.length,
            'ALTERNATE' => 180.0 * i,
            'WHORL' => 360.0 * i / math.max(1, _v(shape['whorl'], PartBranches.whorl)),
            'FAN' => _middleOf(shape['fan'] ?? PartBranches.fan, t) * (i - (positions.length - 1) / 2),
            'RANDOM' || _ => _random.nextDouble() * 360,
          };
      final double pitch = _v(shape['pitch'], PartBranches.pitch, t) + (relative ? on.heading.pitch : 0);
      final _Spot spot = _Spot(
        on.at,
        _Vector.heading(pitch.clamp(-90, 90), azimuth),
        outward: azimuth,
        t: t,
        length: host.length,
      );
      _growPlaced(branch, '$key.branches.part', _Place(host, spot, host, on), handed, depth + 1,
          repeat: shape, remaining: remaining - 1);
    }
  }

  /// Fit a new brush grid to whole voxels. A saved mask keeps its own grid
  /// across variants so the same painted cells continue to mean the same area.
  ({int columns, int rows, Set<(int,int)> cells}) silhouette(bool overhead, int width, int height) {
    if (_cells.isEmpty) return (columns:width == 0 ? 32 : width, rows:height == 0 ? 32 : height, cells:<(int,int)>{});
    final view = _MaskProjection(_cells.keys, overhead, width, height);
    if (width == 0) view.width = math.min(32, view.right! - view.left! + 1);
    if (height == 0) view.height = math.min(32, view.bottom! - view.top! + 1);
    return (columns:view.width, rows:view.height, cells:{for (final p in _cells.keys) (view.column(p), view.row(p))});
  }

  /// Toggle one projected cell on the incoming geometry, exactly as in the 2D brush.
  List<String> paintCell(Json mask, (int, int, int) point, {required bool erase}) {
    final lines = (mask['stencil'] as List?)?.cast<String>() ?? const <String>[];
    final overhead = flagOr(mask['overhead'], WarpMask.overhead);
    final shape = silhouette(overhead, lines.isEmpty ? 0 : lines.first.length, lines.length);
    final view = _MaskProjection(_cells.keys, overhead, shape.columns, shape.rows);
    final col = view.column(point), row = view.row(point);
    final result = lines.isEmpty ? List.filled(shape.rows, (erase ? '1' : '0') * shape.columns) : lines.toList();
    result[row] = result[row].replaceRange(col, col + 1, erase ? '0' : '1');
    return result;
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
