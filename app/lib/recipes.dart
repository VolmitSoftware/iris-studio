import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'assembly_templates.dart';
import 'atlas.dart';
import 'creation.dart';
import 'drawings.dart';
import 'iob.dart';
import 'iris_data.dart' show BuildRole, HandPose, PartShape, PartlyWhole, RestingBlocks;
import 'iris_options.dart';
import 'iris_engine.dart'
    show FormRules, MaterialSite, CrownInfluence, WarpStep, WarpMode, WarpRegion, ModifierMath, ParamMath, ParamOperation;
import 'iris_values.dart';
import 'layout_objects.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'resources.dart' show targetPath;
import 'schema.dart';
import 'setting_options.dart' show Setting;
import 'structure_replay.dart';
import 'water_config.dart' show flagOr;
import 'zip.dart' show crc32;

part 'basin_sketch.dart';
part 'building_templates.dart';
part 'generation_templates.dart';
part 'dungeon_route.dart';
part 'growth.dart';
part 'growth_warps.dart';
part 'gallery_sketch.dart';
part 'growth_buildings.dart';
part 'growth_chimneys.dart';
part 'growth_colony.dart';
part 'growth_decorations.dart';
part 'growth_drawings.dart';
part 'growth_facades.dart';
part 'growth_field.dart';
part 'growth_furniture.dart';
part 'growth_hand.dart';
part 'growth_hand_drawing.dart';
part 'growth_hand_pool.dart';
part 'growth_hand_reach.dart';
part 'growth_joins.dart';
part 'growth_noise.dart';
part 'growth_openings.dart';
part 'growth_roofs.dart';
part 'growth_shapes.dart';
part 'growth_solids.dart';
part 'growth_spires.dart';
part 'hand_templates.dart';
part 'layout_sketches.dart';
part 'layout_templates.dart';
part 'snippet_samples.dart';
part 'storybook_templates.dart';

/// The shapes by their name. A part has one of them at most.
final Map<String, PartShape> shapesByName = <String, PartShape>{for (final PartShape shape in partShapes) shape.id: shape};
final Map<String, BuildRole> _buildRoles = <String, BuildRole>{for (final BuildRole role in buildRoles) role.id: role};

/// The kind of a part without a shape, which only holds its children.
const String partGroup = 'group';

/// The kind of a part that a snippet file holds.
const String partFile = 'file';

/// Where a new part goes in its parent.
enum PartSlot { child, option, copy }

/// Preview a constant, roll a range once, or interpolate the procedural curve.
/// Named functions follow Iris ProceduralValue.CurveShape. A param stands for
/// its number in [params], and for the fallback when it is not there.
double recipeValue(
  dynamic value,
  double position, {
  required num fallback,
  math.Random? random,
  Map<String, double> params = const <String, double>{},
}) {
  double scalar(dynamic n, num defaultValue) => n is Json && n.containsKey('param')
      ? recipeValue(n, position, fallback: defaultValue, random: random, params: params)
      : (n is num && n.isFinite ? n : defaultValue).toDouble();
  final t = position.clamp(0.0, 1.0);
  if (value is num) return scalar(value, fallback);
  if (value is Json && value.containsKey('param')) {
    final double? param = params[value['param']];
    if (param == null) return fallback.toDouble();
    double part(String key, num usual) => value.containsKey(key)
        ? recipeValue(value[key], position, fallback: usual, random: random, params: params)
        : usual.toDouble();
    return param * part('times', 1) + part('plus', 0);
  }
  if (value is Json && value['shape'] is String) {
    double p(String key, num base) => scalar(value[key], base);
    final from = p('from', CurveValue.from), to = p('to', CurveValue.to);
    final f = switch ((value['shape'] as String).toLowerCase()) {
      'smooth' => t * t * (3 - 2 * t),
      'power' => math.pow(t, p('exponent', CurvePower.exponent)),
      'sigmoid' =>
        1 /
            (1 +
                math.exp(
                  -p('steepness', CurveSigmoid.steepness) *
                      (t - p('mid', CurveSigmoid.mid)),
                )),
      'bell' => math.exp(
        -.5 *
            math.pow(
              (t - p('mid', CurveBell.mid)) /
                  math.max(1e-6, p('width', CurveBell.width)),
              2,
            ),
      ),
      'periodic' => math.pow(
        math.max(
          0.0,
          math.sin(2 * math.pi * t * p('periods', CurvePeriodic.periods)),
        ),
        p('sharpness', CurvePeriodic.sharpness),
      ),
      'sine' =>
        .5 + .5 * math.sin(2 * math.pi * t * p('periods', CurveSine.periods)),
      'linear' || _ => t,
    };
    return scalar(from + (to - from) * f, fallback);
  }
  if (value is Json && value.containsKey('min') && value.containsKey('max')) {
    value = [value['min'], value['max']];
  }
  if (value is List && value.isNotEmpty) {
    if (value.length == 2 && value.every((Object? end) => end is num || end is Json)) {
      final a = scalar(value.first, fallback), b = scalar(value.last, fallback);
      return a + (b - a) * (random?.nextDouble() ?? .5);
    }
    final points =
        value
            .whereType<List>()
            .where((e) => e.length == 2 && e.first is num && (e.last is num || e.last is Json))
            .toList()
          ..sort((a, b) => (a.first as num).compareTo(b.first as num));
    if (points.isNotEmpty) {
      if (t <= points.first.first) return scalar(points.first.last, fallback);
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        if (t <= b.first && a.first != b.first) {
          final double from = scalar(a.last, fallback), to = scalar(b.last, fallback);
          return from + (to - from) * ((t - a.first) / (b.first - a.first));
        }
      }
      return scalar(points.last.last, fallback);
    }
  }
  return fallback.toDouble();
}

/// The ends of a range with its params filled in, or null for a number or a curve.
(double, double)? _endsOf(Object? value, Map<String, double> params) {
  double number(Object? end, double usual) => recipeValue(end, 0, fallback: usual, params: params);
  if (value is Json && value.containsKey('min') && value.containsKey('max')) return (number(value['min'], 0), number(value['max'], 0));
  if (value is List && value.length == 2 && value.first is! List) return (number(value.first, 0), number(value.last, 0));
  if (value is! Json) return null;
  final double? param = params[value['param']];
  if (param == null) return null;
  final (double, double)? times = _endsOf(value['times'], params), plus = _endsOf(value['plus'], params);
  if (times == null && plus == null) return null;
  final double by = number(value['times'], 1), more = number(value['plus'], 0);
  return (param * (times?.$1 ?? by) + (plus?.$1 ?? more), param * (times?.$2 ?? by) + (plus?.$2 ?? more));
}

bool _isCurve(Object? value) =>
    value is List && value.firstOrNull is List || value is Json && (value['shape'] is String || _isCurve(value['times']) || _isCurve(value['plus']));

/// The number of a param as Iris draws it: a roll goes that far along a range or a curve, and whole numbers are all as likely.
double _drawn(Object? value, Map<String, double> params, {math.Random? random, required bool whole}) {
  double roll() => random?.nextDouble() ?? .5;
  if (_endsOf(value, params) case (final double from, final double to)) {
    if (!whole) return from + (to - from) * roll();
    final double least = math.min(from, to).ceilToDouble(), most = math.max(least, math.max(from, to).floorToDouble());
    return math.min(most, least + (roll() * (most - least + 1)).floorToDouble());
  }
  final double number = recipeValue(value, _isCurve(value) ? roll() : 0, fallback: ProceduralParam.value, params: params);
  return whole ? (number + .5).floorToDouble() : number;
}

class RecipePart {
  final Json data;
  final List<dynamic> trail;
  final RecipePart? parent;
  final int depth;

  /// The snippet that holds the part, which has no [data] here then.
  final String? file;
  RecipePart(this.data, this.trail, this.parent, this.depth) : file = null;
  RecipePart.held(String this.file, this.trail, this.parent, this.depth) : data = const <String, dynamic>{};

  /// The part as it is written in the recipe.
  Object get entry => file ?? data;
  String get key => trail.join('.');

  /// The shapes that are set. An empty list of alternatives is none.
  List<String> get shapes => <String>[
    for (final String kind in shapesByName.keys)
      if (data[kind] case final Object value when value is! List || value.isNotEmpty) kind,
  ];
  String get kind => file == null ? shapes.firstOrNull ?? partGroup : partFile;
  Json get shape => data[kind] is Json ? data[kind] as Json : {};
  bool get isBuilt => shapesByName[kind]?.built ?? false;

  /// Whether it places copies of a part of its own, and is nothing without one.
  bool get holdsCopy => shapesByName[kind]?.copies ?? false;
  bool get needsCopy => shapesByName[kind]?.needsCopy ?? false;
  List<dynamic> get options =>
      kind == 'choose' && data['choose'] is List ? data['choose'] as List<dynamic> : const <dynamic>[];

  /// The place among the alternatives of its parent.
  int? get option => trail.length > 2 && trail[trail.length - 3] == 'choose' ? trail[trail.length - 2] as int : null;
  bool get isCopy => trail.last == 'part' && option == null;
  String get name => switch (data['anchor']) {
    _ when file != null => file!.split('/').last,
    final String anchor when anchor.isNotEmpty && kind == partGroup => anchor,
    _ => partName(kind),
  };
  String get title {
    final String place = switch (option) {
      final int option => 'Option ${option + 1}',
      _ => isCopy ? 'Copy' : '${(trail.last as int) + 1}',
    };
    return '$place  $name${data["role"] == null ? "" : " · ${data["role"]}"}';
  }

  bool contains(RecipePart? other) =>
      other != null && (other.key == key || other.key.startsWith('$key.'));
}

String partName(String kind) => switch (kind) {
  'choose' => 'Alternatives',
  _ => '${kind[0].toUpperCase()}${kind.substring(1)}',
};

/// Mutate a decoded document without rebuilding it from a reduced view model.
/// Unrecognized properties on edited subtrees survive moves and templates.
class Recipe {
  final Json doc;
  final nodes = <RecipePart>[];
  final issues = <String>[];
  final roles = <String>{};
  static int variantsOf(Json doc) => switch (doc['variants']) {
    final int count =>
      count
          .clamp(
            ProceduralObject.variantsRange.min,
            ProceduralObject.variantsRange.max,
          )
          .toInt(),
    _ => ProceduralObject.variants,
  };
  int get variants => variantsOf(doc);
  int get seed => switch (doc['seed']) {
    final int seed => seed,
    _ => ProceduralObject.seed,
  };
  Recipe(this.doc) {
    for (final item in materials) {
      if (_isFile(item)) continue;
      if (item is! Json ||
          item['role'] is! String ||
          (item['role'] as String).trim().isEmpty ||
          !roles.add(item['role'])) {
        issues.add('Each material needs a unique role.');
      }
    }
    if (materials.isEmpty) issues.add('Add at least one material.');
    if (doc['variants'] != null &&
        (doc['variants'] is! int ||
            doc['variants'] < ProceduralObject.variantsRange.min ||
            doc['variants'] > ProceduralObject.variantsRange.max)) {
      issues.add(
        'Choose ${ProceduralObject.variantsRange.min} to '
        '${ProceduralObject.variantsRange.max} variants.',
      );
    }
    _list(doc['parts'], ['parts'], null, 0);
    if (nodes.isEmpty) issues.add('Add at least one root part.');
    if (doc['warps'] != null && (doc['warps'] is! List || (doc['warps'] as List).length != warps.length)) {
      issues.add('Each warp needs a group of settings.');
    } else if (warps.length > PackLimits.MAX_PROCEDURAL_WARPS) {
      issues.add('At most ${PackLimits.MAX_PROCEDURAL_WARPS} warps fit on an object.');
    }
    _check();
  }
  static bool _isFile(Object? entry) => entry is String && entry.startsWith('snippet/');

  /// Whether a file holds materials, whose roles are not known here.
  bool get _hasOtherRoles => materials.any(_isFile);
  List get materials =>
      doc['materials'] is List ? doc['materials'] as List : const [];
  List<Json> get params => _objects('params');

  /// The nearest editable part, including a snippet or a repeated copy.
  RecipePart? ownerOf(String source) => nodes.reversed.where((p) => p.key == source || source.startsWith("${p.key}.")).firstOrNull;

  /// Only offer the house presets on recipes wired like the building templates.
  /// A param called "layout" in an unrelated recipe could mean anything.
  bool get hasHouseControls =>
      nodes.any((part) => switch (part.data) {
        {'building': {'lean': {'param': 'crookedness'}, 'roomSize': {'param': 'room_size'}}} => true,
        _ => false,
      }) &&
      params.where((p) => p['whole'] == true).map((p) => p['name']).toSet().containsAll(
        const ['crookedness', 'layout', 'decor', 'room_size', 'roof_bend'],
      );

  /// Everything that grows on the finished model, and on what wear leaves of it.
  List<Object?> get decorations => <Object?>[
    ...?doc['decorations'] as List<dynamic>?,
    if (doc['wear'] case {'overgrowth': final List<dynamic> overgrowth}) ...overgrowth,
  ];

  /// The themes written in the recipe. Those from a file are not among them.
  List<Json> get themes => _objects('themes');
  List<Json> _objects(String key) => <Json>[
    if (doc[key] case final List<dynamic> list) ...list.whereType<Json>(),
  ];

  static bool validStencil(Object? raw) {
    if (raw == null) return true;
    if (raw is! List || raw.length > PackLimits.MAX_PROCEDURAL_REACH) return false;
    return raw.every((r) => r is String && r.length <= PackLimits.MAX_PROCEDURAL_REACH &&
        r.length == raw.first.length && RegExp(r'^[01]+$').hasMatch(r));
  }

  List<Json> get warps => _objects('warps');

  /// Each param in the middle of what it can be.
  Map<String, double> get usualParams => rollParams();

  /// Each param for one variant. Later params can use earlier ones, and [theme] can set any.
  Map<String, double> rollParams([math.Random? random, Json? theme, Map<String, double> inputs = const {}]) {
    final Map<Object?, Json> themed = <Object?, Json>{
      if (theme?['params'] case final List<dynamic> list)
        for (final Json param in list.whereType<Json>()) param['name']: param,
    };
    final Map<String, double> rolled = <String, double>{};
    final draw = random?.nextInt(1 << 30);
    for (final Json param in params) {
      final name = '${param['name']}';
      final Json source = themed[name] ?? param;
      final bool whole = flagOr(param['whole'], ProceduralParam.whole);
      if (inputs[name] case final given?) {
        rolled[name] = whole ? _nearest(given).toDouble() : given;
        continue;
      }
      // A range, a constant and a formula occupy the same named slot.
      // Adding a value cannot reroll a later one or the rest of the sketch.
      final int salt = source['formula']?['salt'] as int? ?? ProceduralFormula.salt;
      final stream = draw == null ? null : math.Random((draw ^ crc32(utf8.encode(name)) ^ salt) & 0x7fffffff);
      if (source['formula'] case final Json f) {
        final op = ParamOperation.values.byName('${f['operation'] ?? ProceduralFormula.operation}');
        final active = flagOr(f['enabled'], ProceduralFormula.enabled) && op != ParamOperation.VALUE;
        final a = _drawn(source['value'], rolled, random: stream, whole: whole && !active);
        if (!active) {
          rolled[name] = a;
          continue;
        }
        final b = op == ParamOperation.CURVE
            ? recipeValue(f['b'], a, fallback: ProceduralFormula.b, params: rolled)
            : _drawn(f['b'] ?? ProceduralFormula.b, rolled, random: stream, whole: false);
        final c = _drawn(f['c'] ?? ProceduralFormula.c, rolled, random: stream, whole: false);
        final value = ParamMath.combine(op, a, b, c,
            (f['low'] as num?)?.toDouble() ?? ProceduralFormula.low,
            (f['high'] as num?)?.toDouble() ?? ProceduralFormula.high, stream?.nextDouble() ?? .5);
        if (!value.isFinite) throw ArgumentError('Non-finite result for $name');
        rolled[name] = whole ? _nearest(value).toDouble() : value;
      } else {
        rolled[name] = _drawn(source['value'], rolled, random: stream, whole: whole);
      }
    }
    return rolled;
  }

  /// The roles that the built parts paint with, in the order of Iris.
  Set<String> get builtRoles {
    final Set<String> painted = <String>{
      for (final RecipePart part in nodes) ...?shapesByName[part.kind]?.roles,
    };
    return <String>{for (final BuildRole role in buildRoles) if (painted.contains(role.id)) role.id};
  }

  late final bool _hasBuiltParts = nodes.any((RecipePart part) => part.isBuilt);

  /// Whether [role] is one that built parts here can paint with, with a material for it or not.
  bool isBuildRole(String role) => _hasBuiltParts && _buildRoles.containsKey(role);

  void _check() {
    final Set<String> known = <String>{
      ...roles,
      if (_hasBuiltParts) ..._buildRoles.keys,
      for (final RecipePart part in nodes)
        if (part.kind == 'object' && part.data['role'] is String) part.data['role'] as String,
    };
    for (final String key in const <String>['rootRole', 'canopyRole']) {
      if (doc[key] != null && !_hasOtherRoles && !known.contains(doc[key])) issues.add('Unknown $key · ${doc[key]}');
    }
    for (final RecipePart part in nodes) {
      if (part.file != null) continue;
      final List<String> shapes = part.shapes;
      if (shapes.length > 1) {
        issues.add('${part.key} · set only one of ${shapes.join(", ")}.');
      } else if (shapes.isEmpty) {
        final bool empty = (part.data['children'] as List<dynamic>? ?? const <dynamic>[]).isEmpty;
        if (part.option == null && empty && '${part.data['anchor'] ?? ProceduralPart.anchor}'.isEmpty) {
          issues.add('${part.key} · add a shape or a child.');
        }
      } else if (part.data[part.kind] is! Json && part.data[part.kind] is! List && !_isFile(part.data[part.kind])) {
        issues.add('${part.key} · ${part.kind} is not an object.');
      }
      if (part.kind == 'drawing') {
        for (final String character in Drawing(part.shape).strangers) {
          issues.add('${part.key} · the legend has no $character.');
        }
      }
      if (part.kind == 'object' && (part.shape['place'] as List<dynamic>? ?? const <dynamic>[]).isEmpty) {
        issues.add('${part.key} · choose an object to place.');
      }
      if (part.data['role'] != null && !_hasOtherRoles && !known.contains(part.data['role'])) {
        issues.add('${part.key} · unknown role ${part.data["role"]}');
      }
    }
    final Set<String> names = <String>{};
    for (final Json param in params) {
      final Object? name = param['name'];
      if (name is! String || name.trim().isEmpty) {
        issues.add('Each param needs a name.');
        continue;
      }
      for (final String used in paramsIn(param)) {
        if (!names.contains(used)) issues.add('$name uses $used, which is not listed before it.');
      }
      if (param['formula'] case final Json f when f['operation'] == ParamOperation.PICK.name) {
        final low = f['low'] as num? ?? ProceduralFormula.low;
        final high = f['high'] as num? ?? ProceduralFormula.high;
        if (low < 0 || low > high || high > 1) issues.add('$name · Pick needs 0 ≤ low ≤ high ≤ 1.');
      }
      if (!names.add(name)) issues.add('Two params are named $name.');
    }
    for (final (i, warp) in warps.indexed) {
      if (warp['mask'] case final Json mask) {
        if ((mask['bottom'] as num? ?? WarpMask.bottom) > (mask['top'] as num? ?? WarpMask.top)) {
          issues.add('Warp ${i + 1} · bottom must be at or below top.');
        }
        if (!validStencil(mask['stencil'])) {
          issues.add('Use equally wide rows of zeros and ones up to ${PackLimits.MAX_PROCEDURAL_REACH} by ${PackLimits.MAX_PROCEDURAL_REACH} for the painted mask.');
        }
        if (mask['on'] case final List<dynamic> roles when !_hasOtherRoles) {
          for (final role in roles) {
            if (!known.contains(role)) issues.add('Warp ${i + 1} · unknown role $role');
          }
        }
      }
    }
    for (final String key in ['parts', 'sink', 'wear', 'warps', 'decorations']) {
      for (final String name in paramsIn(doc[key]).difference(names)) {
        issues.add('Unknown param $name');
      }
    }
    final Set<String> themeNames = <String>{};
    for (final Json theme in themes) {
      final Object? name = theme['name'];
      if (name is String && name.isNotEmpty && !themeNames.add(name)) issues.add('Two themes are named $name.');
      if (theme['materials'] is! List || (theme['materials'] as List<dynamic>).isEmpty) {
        issues.add(name == null ? 'A theme needs a material.' : 'Theme $name needs a material.');
      }
    }
    if (doc['themes'] is! List || themes.length == (doc['themes'] as List<dynamic>).length) {
      for (final RecipePart part in nodes) {
        if (part.data['when'] case {'theme': final String theme} when theme.isNotEmpty && !themeNames.contains(theme)) {
          issues.add('${part.key} · unknown theme $theme');
        }
      }
    }
  }

  /// The params that [value] names, in its numbers and in its conditions.
  static Set<String> paramsIn(Object? value) => switch (value) {
    final Json object => <String>{
      for (final MapEntry<String, dynamic> entry in object.entries)
        if (entry case MapEntry<String, dynamic>(key: 'param', value: final String name) when name.isNotEmpty)
          name
        else
          ...paramsIn(entry.value),
    },
    final List<dynamic> list => <String>{for (final Object? child in list) ...paramsIn(child)},
    _ => <String>{},
  };

  void _list(dynamic list, List<dynamic> trail, RecipePart? parent, int depth) {
    if (list is! List) return;
    for (final (i, child) in list.indexed) {
      _visit(child, [...trail, i], parent, depth);
    }
  }

  void _visit(
    dynamic child,
    List<dynamic> trail,
    RecipePart? parent,
    int depth,
  ) {
    if (_isFile(child) && depth <= PackLimits.MAX_PROCEDURAL_PART_DEPTH) {
      nodes.add(RecipePart.held(child as String, trail, parent, depth));
      return;
    }
    if (child is! Json || depth > PackLimits.MAX_PROCEDURAL_PART_DEPTH) {
      issues.add(
        '${trail.join(".")} · invalid part or nesting beyond ${PackLimits.MAX_PROCEDURAL_PART_DEPTH} levels',
      );
      return;
    }
    final part = RecipePart(child, trail, parent, depth);
    nodes.add(part);
    for (final (int i, Object? option) in part.options.indexed) {
      _visit(option is Json ? option['part'] : option, [...trail, 'choose', i, 'part'], part, depth + 1);
    }
    if (part.needsCopy || part.holdsCopy && part.shape['part'] != null) {
      _visit(
        part.shape['part'],
        [...trail, part.kind, 'part'],
        part,
        depth + 1,
      );
    }
    _list(child['children'], [...trail, 'children'], part, depth + 1);
  }

  RecipePart byKey(String key) => nodes.firstWhere(
    (node) => node.key == key,
    orElse: () => throw StateError('The selected part has changed.'),
  );
  static Json newPart(String kind) => switch (kind) {
    'stem' => {
      'stem': {'length': 5, 'radius': .5},
    },
    'blob' => {
      'blob': {'radius': 2},
    },
    'branches' => {
      'branches': {
        'count': 4,
        'pitch': 25,
        'along': {'from': .45, 'to': 1},
        'azimuth': 'GOLDEN',
        'part': newPart('stem'),
      },
    },
    'cluster' => {
      'cluster': {'count': 4, 'radius': 3, 'part': newPart('blob')},
    },
    'colony' => {
      'colony': {'part': newPart('blob')},
    },
    'object' => {
      'object': {'place': <dynamic>[]},
    },
    'hand' => {
      'hand': {'size': 16},
    },
    'building' => {
      'building': {
        'windows': <dynamic>[<String, dynamic>{}],
        'doors': <dynamic>[<String, dynamic>{}],
      },
    },
    'blocks' => {
      'blocks': <dynamic>[<String, dynamic>{}],
    },
    'drawing' => {
      'drawing': {
        'legend': <dynamic>[
          <String, dynamic>{'symbol': '#'},
        ],
        'layers': <dynamic>[
          <String, dynamic>{'rows': <dynamic>['###', '# #', '###']},
        ],
      },
    },
    'choose' => {
      'choose': <dynamic>[
        for (final String option in ['stem', 'blob']) {'part': newPart(option)},
      ],
    },
    partGroup => {},
    _ when shapesByName.containsKey(kind) => {kind: <String, dynamic>{}},
    _ => throw const FormatException('Unknown shape'),
  };

  /// Adds a part, or the snippet that holds one, and gives its key.
  String append(RecipePart? parent, Object part, {PartSlot slot = PartSlot.child}) {
    int add(Json owner, String name, Object entry) {
      final List<dynamic> list = owner.putIfAbsent(name, () => <dynamic>[]) as List<dynamic>;
      list.add(entry);
      return list.length - 1;
    }

    // The parent itself may have moved up by now.
    final List<dynamic> trail = parent == null
        ? const <dynamic>[]
        : Recipe(doc).nodes.firstWhere((RecipePart node) => identical(node.data, parent.data)).trail;
    switch (slot) {
      case PartSlot.child:
        final String name = parent == null ? 'parts' : 'children';
        return <dynamic>[...trail, name, add(parent?.data ?? doc, name, part)].join('.');
      case PartSlot.option:
        return <dynamic>[...trail, 'choose', add(parent!.data, 'choose', <String, dynamic>{'part': part}), 'part'].join('.');
      case PartSlot.copy:
        parent!.shape['part'] = part;
        return <dynamic>[...trail, parent.kind, 'part'].join('.');
    }
  }

  /// The key of [part] at another place in its list.
  static String _keyAt(RecipePart part, int place) {
    final List<dynamic> trail = <dynamic>[...part.trail];
    trail[trail.length - (part.option == null ? 1 : 2)] = place;
    return trail.join('.');
  }

  /// The list that holds [part], and where it is in there. A copy has none.
  (List<dynamic>, int)? _place(RecipePart part) => switch (part.option) {
    final int option => (part.parent!.options, option),
    _ when part.isCopy => null,
    _ => ((part.parent?.data ?? doc)[part.parent == null ? 'parts' : 'children'] as List<dynamic>, part.trail.last as int),
  };

  bool removable(RecipePart part) => switch (_place(part)) {
    null => !part.parent!.needsCopy,
    (final List<dynamic> list, _) => list.length > 1 || part.option == null,
  };

  void remove(RecipePart part) {
    if (!removable(part)) {
      throw StateError(part.isCopy ? 'A group needs its copy.' : 'Keep one part here.');
    }
    if (_place(part) case (final List<dynamic> list, final int i)) {
      list.removeAt(i);
      if (list.isEmpty) part.parent?.data.remove('children');
    } else {
      part.parent!.shape.remove('part');
    }
  }

  /// Moves [part] to the end of what [parent] holds.
  String move(RecipePart part, RecipePart? parent, {PartSlot slot = PartSlot.child}) {
    if (part.contains(parent)) {
      throw StateError('A part cannot contain itself.');
    }
    remove(part);
    return append(parent, part.entry, slot: slot);
  }

  /// Whether [part] can trade places with the one [by] places on.
  bool canShift(RecipePart part, int by) => switch (_place(part)) {
    null => false,
    (final List<dynamic> list, final int i) => i + by >= 0 && i + by < list.length,
  };

  String shift(RecipePart part, int by) {
    final (List<dynamic> list, int i) = _place(part)!;
    list.insert(i + by, list.removeAt(i));
    return _keyAt(part, i + by);
  }

  String duplicate(RecipePart part) {
    final (List<dynamic> list, int i) = _place(part)!;
    list.add(Schemas.copy(list[i]));
    return _keyAt(part, list.length - 1);
  }

  static void _replaceRoles(dynamic node, Map<String, String> names) {
    if (node is List) {
      for (final value in node) {
        _replaceRoles(value, names);
      }
    }
    if (node is! Json) return;
    for (final key in ['role', 'rootRole', 'canopyRole', 'on', 'keep']) {
      if (node[key] case final List<dynamic> list) {
        node[key] = [for (final role in list) names[role] ?? role];
      } else if (names.containsKey(node[key])) {
        node[key] = names[node[key]];
      }
    }
    for (final value in node.values) {
      _replaceRoles(value, names);
    }
  }

  void renameRole(String from, String to) {
    if (to.trim().isEmpty || roles.contains(to)) {
      throw StateError('Use a unique role name.');
    }
    _replaceRoles(doc, {from: to});
  }

  /// Names the numbers and conditions that use a param or a theme anew.
  static void _replaceNames(dynamic node, String key, String from, String to) {
    if (node is List) {
      for (final Object? value in node) {
        _replaceNames(value, key, from, to);
      }
    }
    if (node is! Json) return;
    if (node[key] == from) node[key] = to;
    for (final Object? value in node.values) {
      _replaceNames(value, key, from, to);
    }
  }

  void _rename(List<Json> owners, String key, String from, String to) {
    if (to.trim().isEmpty || owners.any((Json owner) => owner['name'] == to)) {
      throw StateError('Use a unique name.');
    }
    owners.firstWhere((Json owner) => owner['name'] == from)['name'] = to;
    if (from.isNotEmpty) _replaceNames(doc, key, from, to);
  }

  void renameParam(String from, String to) {
    _rename(params, 'param', from, to);
    for (final theme in themes) {
      if (theme['params'] case final List<dynamic> overrides) {
        for (final override in overrides.whereType<Json>()) {
          if (override['name'] == from) override['name'] = to;
        }
      }
    }
  }
  void renameTheme(String from, String to) => _rename(themes, 'theme', from, to);

  /// A name that is not among [taken], starting from [base].
  static String unusedName(Iterable<Object?> taken, String base) {
    if (!taken.contains(base)) return base;
    int suffix = 2;
    while (taken.contains('$base-$suffix')) {
      suffix++;
    }
    return '$base-$suffix';
  }

  /// A part with its materials and the params it uses.
  Json template(RecipePart part) {
    final Set<String> used = {...paramsIn(part.data), ...paramsIn(materials)};
    for (final Json param in params.reversed) {
      if (used.contains(param['name'])) used.addAll(paramsIn(param));
    }
    return {
      'materials': Schemas.copy(materials),
      if (used.isNotEmpty)
        'params': <dynamic>[
          for (final Json param in params)
            if (used.contains(param['name'])) Schemas.copy(param),
        ],
      'parts': [Schemas.copy(part.entry)],
    };
  }

  String graft(RecipePart? parent, Json template) {
    final incoming = Recipe(Schemas.copy(template));
    if (incoming.issues.isNotEmpty) {
      throw FormatException(incoming.issues.first);
    }
    final names = <String, String>{};
    for (final Object? material in incoming.materials) {
      if (material is! Json) {
        if (!materials.contains(material)) {
          (doc.putIfAbsent('materials', () => <dynamic>[]) as List<dynamic>).add(material);
        }
        continue;
      }
      final original = material['role'] as String;
      var name = original;
      if (roles.contains(name)) {
        final current = materials.whereType<Json>().firstWhere((Json own) => own['role'] == name);
        if (_same(current, material)) continue;
        var suffix = 2;
        while (roles.contains('$original-$suffix') ||
            incoming.roles.contains('$original-$suffix')) {
          suffix++;
        }
        name = '$original-$suffix';
        names[original] = name;
        material['role'] = name;
      }
      (doc.putIfAbsent('materials', () => []) as List).add(material);
      roles.add(name);
    }
    _replaceRoles(incoming.doc['parts'], names);
    for (final Json param in incoming.params) {
      final String name = param['name'] as String;
      final Json? current = params.where((Json own) => own['name'] == name).firstOrNull;
      if (current != null && _same(current, param)) continue;
      if (current != null) {
        final Iterable<Object?> taken = <Json>[...params, ...incoming.params].map((Json param) => param['name']);
        incoming.renameParam(name, unusedName(taken, name));
      }
      (doc.putIfAbsent('params', () => <dynamic>[]) as List<dynamic>).add(param);
    }
    String last = '';
    for (final Object part in incoming.doc['parts']) {
      last = append(parent, part);
    }
    return last;
  }

  static bool _same(Json a, Json b) => a.toString() == b.toString();

  /// The settings of the parts that hold amounts, by the names that [vary] locks.
  Set<String> amounts(Schemas schemas) => <String>{
    for (final _Amount amount in _amounts(schemas)) amount.setting,
  };

  List<_Amount> _amounts(Schemas schemas) {
    final String? nested = schemas.forms(schemas.at('procedural', null, const <dynamic>['parts', 0])).first.definition;
    Iterable<_Amount> within(RecipePart part, Json schema, Object? value, [String? setting]) sync* {
      final Setting form = schemas.resolve(schema, value);
      if (value is List) {
        for (final Object? item in value) {
          final Json entry = schemas.property(form, 0);
          if (schemas.resolve(entry, item).definition != nested) yield* within(part, entry, item, setting);
        }
      } else if (value is Json) {
        for (final MapEntry<String, dynamic> own in value.entries) {
          final Json child = schemas.property(form, own.key);
          final Setting found = schemas.resolve(child, own.value);
          if (found.definition == 'procedural-value') {
            yield (setting: setting ?? own.key, holder: value, key: own.key, form: found);
          } else if (found.definition != nested) {
            final bool shape = identical(value, part.data) && own.key == part.kind;
            yield* within(part, child, own.value, setting ?? (shape ? null : own.key));
          }
        }
      }
    }

    return <_Amount>[
      for (final RecipePart part in nodes)
        if (part.file == null) ...within(part, schemas.at('procedural', doc, part.trail), part.data),
    ];
  }

  /// Changes the amounts of the parts by up to [strength] of what they are.
  /// Everything else and the times of curves stay. A lock is for every amount
  /// of that name.
  void vary(Schemas schemas, int seed, Set<String> locked, {double strength = .2}) {
    final math.Random random = math.Random(seed);
    Object? scaled(Object? value, double factor, num Function(double value) kept) => switch (value) {
      final num n => kept(n * factor),
      final List<dynamic> points => <dynamic>[
        for (final Object? point in points)
          if (point case [final num time, final Object? amount])
            <dynamic>[time, scaled(amount, factor, kept)]
          else
            scaled(point, factor, kept),
      ],
      {'param': _} => <String, dynamic>{
        ...value as Json,
        'times': scaled(value['times'] ?? 1, factor, _rounded),
        if (value.containsKey('plus')) 'plus': scaled(value['plus'], factor, _rounded),
      },
      final Json curve => <String, dynamic>{
        for (final MapEntry<String, dynamic> own in curve.entries)
          own.key: const <String>{'min', 'max', 'from', 'to'}.contains(own.key) ? scaled(own.value, factor, kept) : own.value,
      },
      _ => value,
    };

    for (final _Amount amount in _amounts(schemas)) {
      final double factor = 1 + strength * (2 * random.nextDouble() - 1);
      if (locked.contains(amount.setting)) continue;
      final num low = amount.form['minimum'] as num? ?? double.negativeInfinity;
      final num high = amount.form['maximum'] as num? ?? double.infinity;
      amount.holder[amount.key] = scaled(amount.holder[amount.key], factor, (double value) {
        final num within = _rounded(value).clamp(low, high);
        return amount.key == 'count' ? within.round() : within;
      });
    }
  }

  static double _rounded(double value) => double.parse(value.toStringAsFixed(3));
}

/// An amount in a part, and the setting of the part or its shape that it belongs to.
typedef _Amount = ({String setting, Json holder, String key, Setting form});

const recipeTemplates = [
  'Branching oak',
  'Tall spruce',
  'Willow',
  'Palm',
  'Mangrove',
  'Jungle giant',
  'Umbrella tree',
  'Balloon tree',
  'Bush',
  'Boulder',
  'Crystal fan',
  'Stalactite',
  'Stone arch',
  'Fitted gallery',
  'Basalt spires',
  'Giant mushroom',
  'Giant hand',
  'Cupped hand',
  'Almost touching hands',
];

/// The ones of [recipeTemplates] that grow or lie on the ground and are no trees.
const Set<String> plantTemplates = <String>{
  'Bush',
  'Boulder',
  'Crystal fan',
  'Stalactite',
  'Stone arch',
  'Basalt spires',
  'Giant mushroom',
};

/// The recipe of a name in [recipeTemplates] or [buildingTemplates].
Json recipeTemplate(String name) {
  final draft = Creation(Foundation.overworld);
  if (name == 'Tall spruce') {
    draft.trunk = 'spruce_log';
    draft.foliage = 'spruce_leaves';
    draft.treeHeight = 14;
    draft.branches = 9;
  }
  if (name == 'Willow') {
    draft.trunk = 'dark_oak_log';
    draft.treeHeight = 10;
    draft.branches = 7;
  }
  if (name == 'Mangrove') {
    draft.trunk = 'mangrove_log';
    draft.foliage = 'mangrove_leaves';
    draft.branches = 8;
  }
  if (name == 'Palm' || name == 'Jungle giant') {
    draft.trunk = 'jungle_log';
    draft.foliage = 'jungle_leaves';
    draft.treeHeight = name == 'Palm' ? 11 : 19;
  }
  final tree = Schemas.copy(draft.tree()) as Json;
  final trunk = tree['parts'][0] as Json;
  final branches = trunk['children'][0]['branches'] as Json;
  switch (name) {
    case 'Willow':
      branches['part']['stem']['droop'] = .6;
      tree['decorations'] = [
        {
          'on': ['crown'],
          'at': 'BOTTOM',
          'chance': .3,
          'block': 'minecraft:vine',
          'length': [2, 6],
        },
      ];
    case 'Palm':
      trunk['stem']['bend'] = [10, 24];
      branches['along'] = {'from': 1, 'to': 1};
      branches['part'] = {
        'role': 'crown',
        'stem': {
          'length': [4, 6],
          'droop': .45,
          'radius': .7,
        },
      };
      branches['pitch'] = 20;
    case 'Mangrove':
      trunk['children'].add({
        'role': 'wood',
        'branches': {
          'count': 6,
          'pitch': -45,
          'along': {'from': .2, 'to': .35},
          'part': {
            'stem': {'length': 5, 'radius': .5},
          },
        },
      });
    case 'Jungle giant':
      trunk['stem']['radius'] = 1.8;
      trunk['children'][1]['blob']['radius'] = 5;
    case 'Tall spruce':
      trunk['children'][1]['blob'] = {
        'radius': 4,
        'height': 3,
        'depth': 10,
        'profile': [
          [0, 1],
          [1, 0],
        ],
      };
  }
  Json single(String block, Json part) => {
    'seed': 310,
    'variants': 6,
    'materials': [
      {'role': 'main', 'block': 'minecraft:$block'},
    ],
    'parts': [
      {'role': 'main', ...part},
    ],
  };
  return switch (name) {
    'Fitted gallery' => _fittedGallery(),
    'Umbrella tree' => _umbrellaTree(),
    'Balloon tree' => _balloonTree(),
    'Branching manor' => _branchingManor(),
    'Disassembling house' => _disassemblingHouse(),
    'Cottage' => _cottage(),
    'Crooked house' => _crookedHouse(),
    'Domed tower' => _domedTower(),
    'Mushroom house' => _mushroomHouse(),
    'Pagoda' => _pagoda(),
    'Stone tower' => _tower(),
    'Ruined house' => _ruin(),
    'Giant hand' => _giantHand(),
    'Cupped hand' => _cuppedHand(),
    'Almost touching hands' => _almostTouchingHands(),
    'Bush' => single('azalea_leaves', {
      'blob': {
        'radius': [1.5, 3],
        'height': 2,
        'depth': 1,
        'roughness': .4,
      },
    }),
    'Boulder' => single('andesite', {
      'blob': {
        'radius': [2, 4],
        'height': 2,
        'roughness': .5,
        'stretchZ': .8,
      },
    }),
    'Crystal fan' => single('amethyst_block', {
      'cluster': {
        'count': 6,
        'radius': 2,
        'layout': 'GOLDEN',
        'tilt': [0, 50],
        'part': {
          'stem': {
            'section': 'HEX',
            'length': [4, 9],
            'radius': [.5, 1.2],
            'taper': [
              [0, 1],
              [.8, .95],
              [1, 0],
            ],
          },
        },
      },
    }),
    'Stalactite' => single('dripstone_block', {
      'stem': {
        'pitch': -90,
        'length': [4, 13],
        'radius': [1, 3],
        'taper': [
          [0, 1],
          [1, .05],
        ],
      },
    }),
    'Stone arch' => single('stone', {
      'stem': {
        'pitch': 90,
        'length': [16, 23],
        'radius': 1.5,
        'bend': 180,
        'roughness': .2,
      },
    }),
    'Basalt spires' => single('basalt', {
      'cluster': {
        'count': 7,
        'radius': 3,
        'layout': 'GOLDEN',
        'part': {
          'stem': {
            'length': [3, 10],
            'radius': 1.4,
            'section': 'HEX',
          },
        },
      },
    }),
    'Giant mushroom' => {
      'variants': 6,
      'materials': [
        {'role': 'main', 'block': 'minecraft:mushroom_stem'},
        {'role': 'cap', 'block': 'minecraft:red_mushroom_block'},
      ],
      'parts': [
        {
          'role': 'main',
          'stem': {
            'length': [5, 8],
          },
          'children': [
            {
              'role': 'cap',
              'blob': {
                'radius': 4,
                'height': 3,
                'depth': 0,
                'shell': 1,
                'open': true,
              },
            },
          ],
        },
      ],
    },
    _ => tree,
  };
}

/// A linked generator must never include its host, even through a third recipe.
bool recipeReaches(Pack pack, String file, String target) {
  final seen = <String>{};
  final pending = [file];
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    if (next == target) return true;
    if (!seen.add(next) || !pack.files.containsKey(next)) continue;
    for (final node in Recipe(pack.read(next)).nodes.where((n) => n.kind == 'object')) {
      for (final key in (node.shape['place'] as List? ?? const []).whereType<String>()) {
        if (key.startsWith('procedural/')) pending.add('${key.split('#').first}.json');
      }
    }
  }
  return false;
}
