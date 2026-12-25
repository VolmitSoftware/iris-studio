/// Plants and other single blocks and columns as decorators.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_columns.dart';
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_land.dart' show decorationSteps;
import 'mod_placement.dart';
import 'mod_values.dart';

/// Features that spread another one, from before the placement could do that.
const Set<String> patchTypes = <String>{'random_patch', 'flower', 'no_bonemeal_flower'};

/// The shares of the land that leaves and earlier plants cover before a feature comes.
typedef Cover = ({double canopy, double taken});

/// How many columns a crown covers.
const double _crown = 20;

/// What the biomes of the mod place before [feature].
Cover coverBefore(ModFeature feature, ModLand land, HeightLimits limits) {
  double canopy = 0, taken = 0;
  int biomes = 0;
  final int step = decorationSteps.indexOf('vegetal_decoration');
  for (final String key in feature.biomes) {
    final List<List<String>>? steps = land.biomes[key]?.features;
    if (steps == null) continue;
    biomes++;
    if (steps.length <= step || !steps[step].contains(feature.key)) continue;
    double trees = 0, open = 1;
    for (final ModFeature earlier in steps[step].takeWhile((String each) => each != feature.key).map((String each) => land.features[each]).nonNulls) {
      try {
        if (earlier.kind == ModFeatureKind.tree) {
          final ModPlacement place = ModPlacement.read(earlier.placement, limits, blockTags: land.blockTags);
          if (place.spot == ModSpot.ground) trees += place.perChunk;
        } else if (earlier.kind == ModFeatureKind.plant) {
          final ModPlacement place = _plain(earlier, land, limits);
          if (place.spot == ModSpot.ground) open *= 1 - place.column();
        }
      } on Refusal {
        if (earlier.kind == ModFeatureKind.tree) trees++;
      }
    }
    canopy += 1 - math.exp(-trees * _crown / ModPlacement.columns);
    taken += 1 - open;
  }
  return biomes == 0 ? (canopy: 0, taken: 0) : (canopy: canopy / biomes, taken: taken / biomes);
}

/// The placement of a plant, with that of the block inside an old patch.
ModPlacement _plain(ModFeature feature, ModLand land, HeightLimits limits, [double share = 1]) => ModPlacement.read(
  <Json>[...feature.placement, ...patchSteps(feature)],
  limits,
  blockTags: land.blockTags,
  share: share,
);

/// Two dice that spread evenly to both sides, up to [far].
Json _dice(int far) => far == 0
    ? <String, dynamic>{'type': 'minecraft:constant', 'value': 0}
    : <String, dynamic>{'type': 'minecraft:trapezoid', 'min': -far, 'max': far, 'plateau': 0};

/// [tries] places around one, at most [wide] and [high] away.
List<Json> spread(int tries, int wide, int high) => <Json>[
  <String, dynamic>{'type': 'minecraft:count', 'count': tries},
  <String, dynamic>{'type': 'minecraft:random_offset', 'xz_spread': _dice(wide.abs()), 'y_spread': _dice(high.abs())},
];

/// An old patch as the steps that describe one today.
List<Json> patchSteps(ModFeature feature) {
  if (!patchTypes.contains(typeOf(<String, dynamic>{'type': feature.type}))) return const <Json>[];
  return <Json>[
    ...spread(wholeOf(feature.config['tries'], 128), wholeOf(feature.config['xz_spread'], 7), wholeOf(feature.config['y_spread'], 3)),
    for (final Object? step in asList(asJson(feature.config['feature'])?['placement'])) ?asJson(step),
  ];
}

/// [feature] of one of the [standTypes], which another one picks with the chance [share].
/// [before] is asked only where leaves and other plants can be in the way.
ModBuild modPlant(ModFeature feature, ModLand land, HeightLimits limits, Cover Function() before, {double share = 1}) {
  final Json what = <String, dynamic>{...feature.config, 'type': feature.type};
  final bool down = growsDown(what);
  final List<Stand> stands = standsOf(what);
  final ModPlacement place = _plain(feature, land, limits, share);
  if (place.spot != ModSpot.anywhere && down != (place.spot == ModSpot.ceiling) && stands.any((Stand each) => each.what.containsKey('stackMax'))) {
    throw Refusal(down ? 'It grows down from the ground' : 'It grows up from the ceiling');
  }
  final Cover cover = place.spot == ModSpot.ground ? before() : (canopy: 0, taken: 0);
  return ModBuild(
    list: 'decorators',
    entries: <Json>[for (final Stand each in stands) ...decorators(place, each.what, cover, share: each.share)],
    notes: <String>[
      ...place.notes,
      if (typeOf(what) == 'bamboo' && numberOf(what['probability'], 0) > 0) 'Leaves out the podzol around it',
    ],
  );
}

/// [what] as decorators at the spots of [place], with the settings that say where and how often.
List<Json> decorators(ModPlacement place, Json what, Cover cover, {double share = 1}) {
  if (place.spot == ModSpot.anywhere) throw const Refusal('It stands at any height');
  final double chance = place.column(canopy: cover.canopy, taken: cover.taken) * share;
  if (chance <= 0) throw const Refusal('It never appears');
  Json at(String part) => <String, dynamic>{
    if (part != 'NONE') 'partOf': part,
    'chance': rounded(chance),
    ...what,
    if (place.allowed.isNotEmpty) 'whitelist': <Json>[for (final String block in place.allowed) <String, dynamic>{'block': block}],
    if (place.notGround.isNotEmpty)
      'blacklist': <Json>[for (final String block in place.notGround.toList()..sort()) <String, dynamic>{'block': block}],
  };
  return switch ((place.spot, place.water)) {
    (ModSpot.ceiling, _) => <Json>[at('CEILING')],
    (ModSpot.floor, _) || (_, ModWater.dry) => <Json>[at('NONE')],
    (_, ModWater.surface) => <Json>[at('SEA_SURFACE')],
    (_, ModWater.under) => <Json>[at('SEA_FLOOR')],
    (_, ModWater.shallow) => <Json>[at('NONE'), at('SEA_FLOOR')],
  };
}
