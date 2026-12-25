/// Takes a feature apart into where it stands and what is built there.
library;

import 'atlas.dart' show Json;
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_columns.dart' show pillarsOf;
import 'mod_shape_features.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

/// Where a type of shape belongs, whatever its placement says.
enum ShapeHome {
  /// Where its placement puts it.
  any,

  rock, sky, sea, under,

  /// On the floor and at the ceiling of a cave, at one of them, or hanging down to the floor.
  cave, floor, ceiling, pillar,

  /// Beside a cave, and open to it.
  room,
}

const Map<String, ShapeHome> _homes = <String, ShapeHome>{
  'geode': ShapeHome.rock, 'netherrack_replace_blobs': ShapeHome.rock, 'end_island': ShapeHome.sky, 'iceberg': ShapeHome.sea, 'blue_ice': ShapeHome.sea,
  'underwater_magma': ShapeHome.under, 'speleothem': ShapeHome.cave, 'pointed_dripstone': ShapeHome.cave, 'speleothem_cluster': ShapeHome.cave,
  'dripstone_cluster': ShapeHome.cave, 'large_speleothem': ShapeHome.cave, 'large_dripstone': ShapeHome.cave, 'lithostitched:large_dripstone': ShapeHome.cave,
  'sculk_patch': ShapeHome.floor, 'crevasse': ShapeHome.floor, 'stepped_column_cluster': ShapeHome.floor, 'basalt_columns': ShapeHome.floor, 'glowstone_blob': ShapeHome.ceiling,
  'random_neighbor_spread': ShapeHome.ceiling, 'basalt_pillar': ShapeHome.pillar, 'single_block_pillar': ShapeHome.pillar, 'monster_room': ShapeHome.room,
};

/// Types that look for the floor and the ceiling from anywhere in a cave. The others have to begin at one.
const Set<String> _searching = <String>{'speleothem_cluster', 'dripstone_cluster', 'large_speleothem', 'large_dripstone', 'lithostitched:large_dripstone'};

const String _game = 'The game places it for itself', edges = 'It looks for an edge or a wall';
const Map<String, String> _refused = <String, String>{
  'bonus_chest': _game, 'end_gateway': _game, 'end_platform': _game, 'end_podium': _game, 'no_op': 'It places nothing',
  'freeze_top_layer': 'It changes blocks that are there already', 'fill_layer': 'It fills a whole layer of the world',
};

/// Types that are only a part of a shape. Alone they are plants, ores, disks and patches, or a single block.
const Set<String> _pieces = <String>{
  'simple_block', 'block_column', 'disk', 'vegetation_patch', 'waterlogged_vegetation_patch', 'single_block_pillar', 'replace_single_block', 'random_patch', 'flower',
  'no_bonemeal_flower', 'ore', 'scattered_ore',
};
const Set<String> _bodies = <String>{'overlay', 'sequence'};

/// So far over the sea there is more air than rock.
const int inTheSky = 60;

/// One place of a feature with what stands there.
class ShapePart {
  final ModPlacement place;

  /// What runs around the shape itself, such as the blocks of a cuboid.
  final List<Json> inside;
  final Json shape;
  final ShapeHome home;

  /// The same without its search from the ground, for when that finds nothing on plain land.
  final ShapePart? plain;

  /// Whether it searches for something beside it, which plain land never has.
  final bool aside;
  const ShapePart(this.place, this.inside, this.shape, this.home, {this.plain, this.aside = false});
}

/// The parts of a choice with their chances, or null when [json] is none.
List<(Object? holder, double chance)>? choicesOf(Json json) {
  final Json config = configOf(json);
  final List<Object?> parts = asList(config['features']);
  List<(Object?, double)> even(List<Object?> all) => <(Object?, double)>[for (final Object? each in all) (each, 1 / all.length)];
  switch (typeOf(json)) {
    case 'simple_random_selector':
      return even(parts);
    case 'random_boolean_selector':
      return even(<Object?>[config['feature_true'], config['feature_false']]);
    case 'weighted_random_selector' || 'lithostitched:weighted_selector':
      final List<Json> all = <Json>[for (final Object? each in parts) ?asJson(each)];
      final double sum = all.fold(0, (double sum, Json each) => sum + numberOf(each['weight'], 1));
      return <(Object?, double)>[for (final Json each in all) (each['data'] ?? each, sum <= 0 ? 0 : numberOf(each['weight'], 1) / sum)];
    case 'random_selector':
      double left = 1;
      return <(Object?, double)>[
        for (final Object? each in parts)
          if (numberOf(asJson(each)?['chance'], 0).clamp(0, 1) case final num chance) (asJson(each)?['feature'], (left - (left *= 1 - chance)).toDouble()),
        (config['default'], left),
      ];
    default:
      return null;
  }
}

/// Every feature inside [json] that holds no others.
Iterable<Json> _leaves(Json json, [int depth = 0]) sync* {
  if (depth > 24) throw const Refusal('It has too many parts');
  final List<Object?> parts = <Object?>[
    if (choicesOf(json) case final List<(Object?, double)> choices)
      for (final (Object? holder, double chance) in choices)
        if (chance > 0) holder else null
    else if (_bodies.contains(typeOf(json)))
      ...asList(configOf(json)['features']),
  ];
  if (parts.isEmpty) {
    yield json;
    return;
  }
  for (final Object? part in parts) {
    if (part != null) yield* _leaves(openPlaced(part).$2, depth + 1);
  }
}

/// Why a feature of [json]'s own type cannot become a shape, or null when it can.
String? _reason(Json json) {
  final String type = typeOf(json);
  if (_refused[type] case final String reason) return reason;
  final Object? target = configOf(json)['target'];
  if (type == 'netherrack_replace_blobs' && target != null && !isSolid(stateText(target))) return _refused['freeze_top_layer'];
  if (type == 'end_spike' && pillarsOf(configOf(json)).isEmpty) return 'The seed of the game decides its pillars';
  return shapeFeatures.containsKey(type) ? null : unknown(type);
}

String unknown(String type) => type.contains(':') ? 'Only its mod knows how to build ${titleOfShape(type)}' : 'It is not a shape: ${titleOfShape(type)}';

/// The feature as one JSON object with its type.
Json shapeJson(ModFeature feature) => <String, dynamic>{...feature.config, 'type': feature.type};

/// Whether [feature] is a body of several blocks, or a choice or list that holds only such bodies.
bool shapeTakes(ModFeature feature) {
  bool body(Json json, List<Json> placement) {
    final String type = typeOf(json);
    if (choicesOf(json) case final List<(Object?, double)> choices) {
      final Iterable<Json> some = _leaves(json).where((Json leaf) => typeOf(leaf) != 'no_op');
      return some.isNotEmpty &&
          choices.every(((Object?, double) choice) {
            if (choice.$2 <= 0) return true;
            final (List<Json> own, Json inner) = openPlaced(choice.$1);
            return typeOf(inner) == 'no_op' || body(inner, own);
          });
    }
    if (_bodies.contains(type)) return _leaves(json).every((Json leaf) => shapeFeatures.containsKey(typeOf(leaf)));
    if (type == 'single_block_pillar' && configOf(json)['cap_feature'] != null) return true;
    if (_pieces.contains(type)) return placement.any((Json each) => typeOf(each) == 'cuboid');
    return type != 'no_op' && shapeFeatures.containsKey(type);
  }

  try {
    return body(shapeJson(feature), feature.placement);
  } on Refusal {
    return false;
  }
}

/// Whether the modifier [each] can move a place sideways.
bool _moves(Json each) {
  final Spread x = spreadOf(each['x'] ?? each['xz_spread'] ?? 0), z = spreadOf(each['z'] ?? each['xz_spread'] ?? 0);
  return x.least != 0 || x.most != 0 || z.least != 0 || z.most != 0;
}

/// Up to where [placement] says the spot. The rest repeats and moves blocks around that spot, or asks
/// for something that only the simulated ground can answer.
int _cut(List<Json> placement) {
  int end = 0;
  bool found = false, ground = false;

  /// Where the copies begin that a later modifier moves apart. Without one they only say how often.
  int? copies;
  for (int i = 0; i < placement.length; i++) {
    final Json each = placement[i];
    final String type = typeOf(each);
    if (ground && (type == 'environment_scan' || type == 'block_predicate_filter' && asksAside(each))) return copies ?? i;
    ground = const <String>{'heightmap', 'count_on_every_layer'}.contains(type) || ground && type != 'height_range';
    switch (type) {
      case 'heightmap' || 'height_range' || 'environment_scan' || 'count_on_every_layer' || 'in_square':
        found = true;
        copies = null;
        end = i + 1;
      case 'count' || 'noise_threshold_count' || 'noise_based_count':
        if (found) copies ??= i;
      case 'cuboid' || 'randomly_selected' || 'random_offset':
        if (found) return _lastFinder(placement, i) ?? copies ?? i;
      case 'offset' || 'lithostitched:offset':
        if (found && _moves(each)) return _lastFinder(placement, i) ?? copies ?? i;
    }
    end = i + 1;
  }
  return end;
}

/// The end of the last modifier behind [from] that finds the ground anew, which makes what is before it part of the spot.
int? _lastFinder(List<Json> placement, int from) {
  const Set<String> ground = <String>{'heightmap', 'count_on_every_layer'};
  for (int i = placement.length - 1; i > from; i--) {
    final String type = typeOf(placement[i]);
    if (type == 'height_range' || type == 'in_square' || ground.contains(type)) return i + 1;
    // From a height in the air a search meets another floor or ceiling, from the ground it only looks around.
    if (type != 'environment_scan' || asksAside(placement[i])) continue;
    final String? before = placement.take(i).map(typeOf).where((String each) => each == 'height_range' || ground.contains(each)).lastOrNull;
    if (before == 'height_range') return i + 1;
  }
  return null;
}

ShapeHome _homeOf(Json json) {
  for (final Json leaf in _leaves(json)) {
    if (_homes[typeOf(leaf)] case final ShapeHome home) return home;
  }
  return ShapeHome.any;
}

bool _searches(Json json) => _leaves(json).any((Json leaf) => _searching.contains(typeOf(leaf)));

bool isBlueIce(Json json) => _leaves(json).any((Json leaf) => typeOf(leaf) == 'blue_ice');

const Json _onTop = <String, dynamic>{'type': 'heightmap', 'heightmap': 'WORLD_SURFACE'};

/// How deep blue ice begins at the sides of the icebergs, and how seldom a try meets one.
const Json _alongIce = <String, dynamic>{
  'type': 'offset', 'x': 0, 'y': <String, dynamic>{'type': 'uniform', 'min_inclusive': -12, 'max_inclusive': -3}, 'z': 0,
};
const double _meetsIce = 0.004;

/// From any height to the last free block before the floor or the ceiling of a cave.
List<Json> _toCave(int way) => <Json>[
  <String, dynamic>{
    'type': 'environment_scan', 'direction_of_search': way < 0 ? 'down' : 'up', 'max_steps': 32, 'target_condition': const <String, dynamic>{'type': 'solid'},
  },
  <String, dynamic>{'type': 'offset', 'x': 0, 'y': -way, 'z': 0},
];

/// Whether a part of the choice [json] says itself where it stands, whatever is said around it.
bool _placesItself(Json json) => (choicesOf(json) ?? const <(Object?, double)>[]).any(
  ((Object?, double) choice) =>
      choice.$2 > 0 &&
      openPlaced(choice.$1).$1.any((Json each) => const <String>{'in_square', 'height_range', 'rarity_filter', 'count_on_every_layer'}.contains(typeOf(each))),
);

/// Takes [feature] apart, which another one picks with the chance [share]. Throws a [Refusal] when
/// nothing of it can be built.
List<ShapePart> partsOf(ModFeature feature, ModLand land, HeightLimits limits, {double share = 1}) {
  final List<ShapePart> parts = <ShapePart>[];
  Refusal? first;

  void read(List<Json> placement, Json json, double share, int depth) {
    if (share <= 0) return;
    if (depth > 16) throw const Refusal('It has too many parts');
    ShapeHome home = _homeOf(json);
    final int cut = _cut(placement);
    final List<Json> where = placement.sublist(0, cut), inside = placement.sublist(cut);
    void add(List<Json> where, ShapeHome home, [double share = 1]) =>
        parts.add(ShapePart(ModPlacement.read(where, limits, blockTags: land.blockTags, share: share), inside, json, home));
    try {
      if (_placesItself(json)) throw const Refusal('Its height is not known');
      if (home == ShapeHome.sea) {
        final bool blue = isBlueIce(json);
        return add(<Json>[...where, _onTop, if (blue) _alongIce], home, blue ? share * _meetsIce : share);
      }
      final ModPlacement place = ModPlacement.read(where, limits, blockTags: land.blockTags, share: share);
      // Water here and a ground below it, at any height, is the floor of a flooded cave.
      if (home == ShapeHome.any && place.spot == ModSpot.anywhere && place.water == ModWater.under && place.allowed.isNotEmpty) home = ShapeHome.under;
      final int end = switch (place.spot) { ModSpot.floor => -1, ModSpot.ceiling => 1, _ => 0 };
      if (end > 0 && (place.band?.least ?? 0) > limits.sea + inTheSky) throw const Refusal('It hangs from islands in the sky');
      if (home == ShapeHome.cave && end != 0) {
        parts.add(ShapePart(place, inside, json, end < 0 ? ShapeHome.floor : ShapeHome.ceiling));
        if (_searches(json)) add(<Json>[...where, ..._toCave(-end)], end < 0 ? ShapeHome.ceiling : ShapeHome.floor, share);
        return;
      }
      if (home == ShapeHome.any && place.spot == ModSpot.anywhere && asksAside(where)) throw const Refusal(edges);
      if (place.spot != ModSpot.anywhere || home.index < ShapeHome.under.index) {
        final bool stops = place.spot == ModSpot.ground && inside.isNotEmpty, aside = stops && asksAside(inside.first);
        final bool searches = stops && typeOf(inside.first) == 'environment_scan';
        parts.add(ShapePart(
          place, inside, json, home, aside: aside,
          plain: searches && !aside ? ShapePart(ModPlacement.read(placement, limits, blockTags: land.blockTags, share: share), const <Json>[], json, home) : null,
        ));
        return;
      }
      // From a random height a cave has to be met first, and by most types its floor or ceiling exactly.
      final double range = place.heights;
      final double hit = share * (home == ShapeHome.room ? 0.1 : _searches(json) ? 1 : ((home == ShapeHome.under ? 100 : 20) / range).clamp(0, 1));
      final bool hangs = home == ShapeHome.ceiling || home == ShapeHome.pillar;
      if (!hangs) add(<Json>[...where, ..._toCave(-1)], home == ShapeHome.cave ? ShapeHome.floor : home, hit);
      if (hangs || home == ShapeHome.cave) add(<Json>[...where, ..._toCave(1)], hangs ? home : ShapeHome.ceiling, hit);
    } on Refusal catch (refusal) {
      first ??= refusal;
      // The parts of a choice can say for themselves where they stand.
      final List<(Object?, double)> inner = choicesOf(json) ?? <(Object?, double)>[
        if (_bodies.contains(typeOf(json))) for (final Object? each in asList(configOf(json)['features'])) (each, 1),
      ];
      for (final (Object? holder, double chance) in inner) {
        if (chance <= 0) continue;
        try {
          final (List<Json> own, Json next) = openPlaced(holder);
          read(<Json>[...placement, ...own], next, share * chance, depth + 1);
        } on Refusal catch (refusal) {
          first ??= refusal;
        }
      }
    }
  }

  if (feature.placement.isEmpty) first = const Refusal('It has no place of its own');
  final Json json = shapeJson(feature);
  final List<Json> leaves = _leaves(json).toList();
  if (leaves.isEmpty) throw const Refusal('It places nothing');
  final List<String?> reasons = <String?>[for (final Json leaf in leaves) _reason(leaf)];
  if (!reasons.contains(null)) throw Refusal(reasons.firstWhere((String? reason) => reason != _refused['no_op'], orElse: () => _refused['no_op'])!);
  read(feature.placement, json, share, 0);
  if (parts.isEmpty) throw first ?? const Refusal('It places nothing');
  return parts;
}
