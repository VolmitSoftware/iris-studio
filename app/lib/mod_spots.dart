/// Says the place of a feature in words that Iris can follow, where the mod leaves it to the game.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_columns.dart' show standTypes;
import 'mod_content.dart';
import 'mod_home.dart';
import 'mod_json.dart' show namespaceOf;
import 'mod_patches.dart' show groundTypes;
import 'mod_placement.dart';
import 'mod_sky.dart';
import 'mod_split.dart';
import 'mod_values.dart';
import 'vanilla_land.dart';

/// Where the pack has the floors that a feature stands on.
enum Floors { caves, land, both }

/// What a feature finds in the pack, and the heights of the dimension that it is made for.
typedef Origin = ({Floors floors, HeightLimits heights});

/// The origin of [feature]. The Nether and the End are caves and islands in the game, and most packs build them as land.
Origin originOf(ModFeature feature, ModLand land, PackHome home, VanillaLand vanilla) {
  bool tagged(String biome, String tag) {
    final Set<String>? tags = land.biomes[biome]?.tags;
    if (tags?.any((String each) => each.split(':').last == tag) ?? false) return true;
    return vanilla.land.members('biome', 'minecraft:$tag')?.contains(biome) ?? false;
  }

  // Nothing is known of the biomes of another mod.
  final Iterable<String> known = feature.biomes.where((String biome) => land.biomes.containsKey(biome) || namespaceOf(biome) == 'minecraft');
  if (known.isEmpty) return (floors: Floors.caves, heights: HeightLimits.overworld);
  if (known.every((String biome) => tagged(biome, 'is_nether'))) return (floors: _floorsOf(feature, home), heights: HeightLimits.nether);
  if (known.every((String biome) => tagged(biome, 'is_end'))) return (floors: _floorsOf(feature, home), heights: HeightLimits.end);
  final bool outside = known.every((String biome) => tagged(biome, 'is_nether') || tagged(biome, 'is_end'));
  if (outside) return (floors: _floorsOf(feature, home), heights: HeightLimits.overworld);
  final bool sky = skyRoleOf(feature, land, HeightLimits.overworld) == SkyRole.stands;
  return (floors: sky ? Floors.land : Floors.caves, heights: HeightLimits.overworld);
}

Floors _floorsOf(ModFeature feature, PackHome home) {
  bool has(Set<BiomeRole> some) =>
      home.standing(feature.biomes.toSet(), (Set<BiomeRole> roles) => roles.intersection(some).isNotEmpty).any((String key) => home.roles[key]!.isNotEmpty);
  if (!has(const <BiomeRole>{BiomeRole.cave})) return Floors.land;
  return has(const <BiomeRole>{BiomeRole.land, BiomeRole.shore}) ? Floors.both : Floors.caves;
}

/// Heights in a smaller range than this say nothing about how often a floor is near.
const int _heights = 16;

/// [plain] with a place that says everything. A plant at any height stands on the floor or hangs from
/// the ceiling, a patch looks for them in its own range, and what stands on floors stands on those of [origin].
ModFeature settled(ModFeature plain, ModLand land, HeightLimits limits, {required Origin origin}) {
  ModPlacement? read(List<Json> steps) {
    try {
      return ModPlacement.read(steps, limits, blockTags: land.blockTags);
    } on Refusal {
      return null;
    }
  }

  List<Json> own = plain.placement;
  if (own.any((Json step) => !identical(_told(step, limits, origin.heights), step))) {
    own = <Json>[for (final Json step in own) _told(step, limits, origin.heights)];
  }
  if (groundTypes.contains(typeOfFeature(plain))) own = _once(own);
  List<Json> steps = own;
  ModPlacement? place = read(steps);
  if (place == null) return plain;
  if (place.spot == ModSpot.anywhere && place.inside.isEmpty) {
    final Json config = plain.config;
    final String type = typeOfFeature(plain);
    final int heights = place.band!.most - place.band!.least + 1;
    final bool patch = type.endsWith('vegetation_patch') && heights >= _heights;
    final int? held = switch ('${config[patch ? 'surface' : 'direction'] ?? 'up'}'.toLowerCase()) {
      'up' || 'floor' => -1,
      'down' || 'ceiling' => 1,
      _ => null,
    };
    if (held != null && (patch || standTypes.contains(type))) {
      steps = <Json>[
        if (patch) <String, dynamic>{'type': 'minecraft:count', 'count': math.min(heights, 2 * wholeOf(config['vertical_range'], 1))},
        ...own, _holds(held), _free,
      ];
      place = read(steps) ?? place;
    }
  }
  if (origin.floors != Floors.caves && place.spot == ModSpot.floor) steps = _onLand(place, caves: origin.floors == Floors.both);
  return identical(steps, plain.placement) ? plain : placedAt(plain, steps);
}

/// [step] with the number of heights that its range has in the dimension of [origin], when the pack has others.
Json _told(Json step, HeightLimits limits, HeightLimits origin) {
  if (typeOf(step) != 'height_range') return step;
  int size(HeightLimits of) => switch (bandOf(step['height'], of)) {
    final Band band => band.most - band.least + 1,
  };
  try {
    final int heights = size(origin);
    return heights == size(limits) ? step : <String, dynamic>{...step, ModPlacement.levels: heights};
  } on Refusal {
    return step;
  }
}

const Set<String> _finds = <String>{'in_square', 'heightmap', 'height_range', 'environment_scan', 'count_on_every_layer'};
const Set<String> _moves = <String>{'random_offset', 'offset', 'lithostitched:offset', 'cuboid', 'randomly_selected'};

/// [steps] without counts at one and the same spot. A second patch there changes nothing, so only
/// the chance to get any is left.
List<Json> _once(List<Json> steps) {
  final int last = steps.lastIndexWhere((Json each) => _finds.contains(typeOf(each)));
  if (last < 0 || steps.skip(last).any((Json each) => _moves.contains(typeOf(each)))) return steps;
  return <Json>[
    ...steps.take(last + 1),
    for (final Json each in steps.skip(last + 1))
      switch (typeOf(each)) {
        'count' => <String, dynamic>{'type': 'minecraft:random_chance', 'chance': _any(each['count'])},
        'noise_based_count' || 'noise_threshold_count' => <String, dynamic>{...each, ModPlacement.once: true},
        _ => each,
      },
  ];
}

/// The chance that [count] gives at least one.
double _any(Object? count) =>
    chancesOf(count).entries.fold<double>(0, (double sum, MapEntry<int, double> each) => each.key > 0 ? sum + each.value : sum);

const Json _free = <String, dynamic>{
  'type': 'minecraft:block_predicate_filter',
  'predicate': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:air'},
};

Json _holds(int y) => <String, dynamic>{
  'type': 'minecraft:block_predicate_filter',
  'predicate': <String, dynamic>{'type': 'minecraft:solid', 'offset': <int>[0, y, 0]},
};

/// [place] on the floor of a cave as the steps for the same on the land, or on the land and in its caves.
List<Json> _onLand(ModPlacement place, {required bool caves}) {
  Json blocks(Set<String> of, int y) => <String, dynamic>{'type': 'minecraft:matching_blocks', 'offset': <int>[0, y, 0], 'blocks': of.toList()..sort()};
  Json only(Json predicate) => <String, dynamic>{'type': 'minecraft:block_predicate_filter', 'predicate': predicate};
  return <Json>[
    if (place.chance < 1) <String, dynamic>{'type': 'minecraft:rarity_filter', 'chance': 1 / place.chance},
    <String, dynamic>{
      'type': caves ? 'minecraft:count_on_every_layer' : 'minecraft:count',
      'count': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': place.least, 'max_inclusive': place.most},
    },
    if (!caves) ...const <Json>[
      <String, dynamic>{'type': 'minecraft:in_square'},
      <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'MOTION_BLOCKING_NO_LEAVES'},
    ],
    if (place.lift.least != 0 || place.lift.most != 0)
      <String, dynamic>{
        'type': 'minecraft:random_offset',
        'xz_spread': 0,
        'y_spread': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': place.lift.least, 'max_inclusive': place.lift.most},
      },
    if (place.ground.isNotEmpty) only(blocks(place.ground, -1)),
    if (place.notGround.isNotEmpty) only(<String, dynamic>{'type': 'minecraft:not', 'predicate': blocks(place.notGround, -1)}),
    if (place.inside.isNotEmpty) only(blocks(place.inside, 0)),
    for (final String plant in place.plants.toList()..sort())
      only(<String, dynamic>{'type': 'minecraft:would_survive', 'state': <String, dynamic>{'id': plant}}),
  ];
}

/// Where the parts of [feature] go, without those that nobody can read.
List<ModPlacement> placementsOf(ModFeature feature, ModLand land, HeightLimits limits, {required Origin origin}) {
  List<ModFeature> leaves;
  try {
    leaves = leavesOf(feature).toList();
  } on Refusal {
    leaves = <ModFeature>[feature];
  }
  final List<ModPlacement> found = <ModPlacement>[];
  for (final ModFeature leaf in leaves) {
    try {
      found.add(ModPlacement.read(settled(leaf, land, limits, origin: origin).placement, limits, blockTags: land.blockTags));
    } on Refusal {
      // The others can still say it.
    }
  }
  return found;
}
