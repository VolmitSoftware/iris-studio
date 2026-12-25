/// Where a structure of a mod stands: the grid of its set, and the ground or the height it starts at.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisStructurePlacement;
import 'mod_json.dart';
import 'mod_structure_pools.dart';
import 'mod_values.dart';

/// The lowest free height of the land that Minecraft's three dimensions have around their sea.
const int _overworldSea = 63, _netherSea = 32, _endSea = 0;

/// The key of [structure] in a pack.
String packKey(String structure) => structure.replaceFirst(':', '/');

/// On the land, under it, or at a height of its own whatever the land does there.
enum StructureStand { ground, buried, free }

/// What the biomes of a pack have for a structure: ground, nothing but sea, or land that floats over the sea.
enum PackLand { ground, sea, islands }

class StructureSpot {
  final StructureStand stand;

  /// The first free height above the ground when the structure starts at the height 0.
  final int floor;

  /// The heights at which it starts when it does not stand on the land.
  final int least, most;
  final List<Json> _placed;
  const StructureSpot._(this.stand, this.floor, this.least, this.most, this._placed);

  /// What goes into the list `structures` of a biome, region or dimension.
  List<Json> get entries => entriesFrom(0);

  /// The same for a structure whose lowest layer is [low] blocks above its start.
  List<Json> entriesFrom(int low) {
    // The game counts the first free block, Iris the ground below it.
    final int under = stand == StructureStand.free ? low - 1 : low;
    return <Json>[
      for (final Json entry in _placed)
        <String, dynamic>{
          ...entry,
          'anchor': stand == StructureStand.ground ? 'SURFACE' : 'HEIGHT_BAND',
          // Off the ground it does not matter that the land there is a sea.
          if (stand != StructureStand.ground) ...<String, dynamic>{'minHeight': least + under, 'maxHeight': most + under, 'underwater': true},
        },
    ];
  }

  /// [packSea] is the height of the sea in the pack, or null when that is not known.
  /// With [packNether] the pack has a roof as well, so what a nether keeps in its rock moves with the sea. Without
  /// ground in [packLand] it stays at its height: above the sea, or on islands, which are where the original has them.
  factory StructureSpot.of(String key, StructureFiles files, void Function(String note) note, {int? packSea, bool packNether = false, PackLand packLand = PackLand.ground}) {
    final Json json = files.land.entry('structure', key)!;
    final Set<String> biomes = files.land.holders('biome', json['biomes']);
    bool all(String tag) {
      final Set<String>? members = files.land.members('biome', 'minecraft:$tag');
      return biomes.isNotEmpty && members != null && members.containsAll(biomes);
    }

    final int sea = all('is_nether') ? _netherSea : all('is_end') ? _endSea : _overworldSea;
    final bool wet = biomes.isNotEmpty && biomes.every((String biome) => <String>['is_ocean', 'is_river']
        .any((String tag) => files.land.members('biome', 'minecraft:$tag')?.contains(biome) ?? false));
    final List<Json> placed = _placements(key, biomes, files, note);
    if (wet || json['project_start_to_heightmap'] == 'OCEAN_FLOOR_WG') {
      for (final Json entry in placed) {
        entry.addAll(const <String, dynamic>{'allowWater': true, 'underwater': true});
      }
    }
    if (json['project_start_to_heightmap'] is String) return StructureSpot._(StructureStand.ground, 0, 0, 0, placed);
    final Band band = _band(json['start_height'], sea);
    final String heights = band.least == band.most ? '${band.least}' : '${band.least} to ${band.most}';
    final String shaped = typeOf(json, 'terrain_adaptation');
    final bool roofed = sea == _netherSea;
    final bool buried = (band.least + band.most) ~/ 2 < sea || json['step'] == 'underground_structures' ||
        const <String>{'bury', 'encapsulate'}.contains(shaped) || files.openCorners(json) != null;
    if (buried && !(roofed && packNether)) return StructureSpot._(StructureStand.buried, 1, band.least, band.most, placed);
    // Under a roof no height is the ground, so what stands there starts at the lava, where the lowest dry land is.
    final bool low = roofed && band.least == band.most && band.least <= sea + 1;
    // Without this setting the land does not change around it either.
    final bool alone = const <String>{'', 'none'}.contains(shaped) && !low;
    if ((alone || buried || packLand != PackLand.ground) && json.containsKey('start_height')) {
      final int higher = packLand == PackLand.islands ? 0 : (packSea ?? sea) - sea;
      if (higher != 0) note('The original stands at height $heights. This one stands ${higher.abs()} blocks ${higher > 0 ? 'higher' : 'lower'}, like the sea of the pack');
      if (!alone && !buried && packLand == PackLand.sea) note('It hangs in the air, because its biomes are sea in the pack');
      return StructureSpot._(buried ? StructureStand.buried : StructureStand.free, 1, band.least + higher, band.most + higher, placed);
    }
    if (json.containsKey('start_height')) note('The original stands at height $heights. This one stands on the ground');
    return StructureSpot._(StructureStand.ground, 1, 0, 0, placed);
  }

  static Band _band(Object? height, int sea) {
    final HeightLimits limits = sea == _overworldSea ? HeightLimits(-64, 384, sea) : HeightLimits(0, 256, sea);
    try {
      return bandOf(height, limits);
    } on Refusal {
      return (least: sea, most: sea, distribution: 'UNIFORM');
    }
  }
}

List<Json> _placements(String key, Set<String> biomes, StructureFiles files, void Function(String note) note) {
  final List<Json> found = <Json>[];
  for (final String set in files.land.keys('structure_set')) {
    final Json? json = files.land.entry('structure_set', set);
    final Json? placement = asJson(json?['placement']);
    final List<(String, double)> members = <(String, double)>[
      for (final Object? each in asList(json?['structures']))
        if (asJson(each) case {'structure': final String structure}) (fullId(structure), numberOf(asJson(each)!['weight'], 1)),
    ];
    final int own = members.indexWhere(((String, double) each) => each.$1 == key);
    if (placement == null || own < 0) continue;
    final double share = _share(own, members, biomes, files, note) * numberOf(placement['frequency'], 1).clamp(0.0001, 1);
    found.add(<String, dynamic>{
      'placementId': found.isEmpty ? packKey(key) : '${packKey(key)}-${found.length + 1}',
      'structures': <String>[packKey(key)],
      ..._spread(placement, share, own, note),
    });
    if (asJson(placement['exclusion_zone']) case final Json zone) {
      note('The original keeps ${zone['chunk_count']} chunks away from ${zone['other_set']}');
    }
  }
  if (found.isEmpty) {
    const int spacing = IrisStructurePlacement.spacing;
    note('The mod never places it. It gets one place in $spacing × $spacing chunks');
    found.add(<String, dynamic>{
      'placementId': packKey(key),
      'structures': <String>[packKey(key)],
      'spacing': spacing,
      'separation': IrisStructurePlacement.separation,
    });
  }
  return found;
}

/// The part of the places of a set that its member [own] gets, as the mean of its [biomes]. Where a structure cannot
/// stand the game draws again among the others, so only those that want a biome take places there.
double _share(int own, List<(String, double)> members, Set<String> biomes, StructureFiles files, void Function(String note) note) {
  final double weight = members[own].$2;
  final Map<String, double> wanted = <String, double>{for (final String biome in biomes) biome: weight};
  for (final (int i, (String other, double weight)) in members.indexed) {
    if (i == own) continue;
    final Json? rival = files.land.entry('structure', other);
    // A place next to a cave is rare, so the others get nearly all of its places.
    if (rival == null || files.openCorners(rival) != null) continue;
    for (final String biome in files.land.holders('biome', rival['biomes'])) {
      if (wanted[biome] case final double all) wanted[biome] = all + weight;
    }
  }
  if (biomes.isEmpty || weight <= 0) return 1;
  final double mean = wanted.values.fold<double>(0, (double sum, double all) => sum + weight / all) / biomes.length;
  // How far a biome is off, the same for half and for twice as often.
  double off(String biome) => math.log(mean * wanted[biome]! / weight).abs();
  final String worst = (biomes.toList()..sort()).reduce((String a, String b) => off(b) > off(a) ? b : a);
  final double often = mean * wanted[worst]! / weight;
  if (often > 1.5 || often < 0.5) note('In $worst it comes ${often.toStringAsFixed(1)} times as often as the original');
  return mean;
}

Json _spread(Json placement, double share, int own, void Function(String note) note) {
  final int salt = (numberOf(placement['salt'], 0).round() + own).toSigned(32);
  if (typeOf(placement) == 'concentric_rings') {
    // Rings of the game are six times this number of chunks apart, and the first one is closer.
    final int distance = math.max(1, wholeOf(placement['distance'], 32)) * 6;
    note('Its rings are $distance chunks apart, the first one too, and each has the same number of places');
    return <String, dynamic>{
      'distribution': 'CONCENTRIC_RINGS',
      'ringDistance': distance,
      'ringSpread': math.max(1, wholeOf(placement['spread'], 3)),
      'ringCount': math.max(1, (wholeOf(placement['count'], 128) * share).round()),
      'salt': salt,
    };
  }
  final int usual = math.max(1, wholeOf(placement['spacing'], IrisStructurePlacement.spacing));
  final double wider = 1 / math.sqrt(share);
  final int spacing = (usual * wider).round().clamp(1, IrisStructurePlacement.spacingRange.max.toInt());
  final int separation = (math.max(0, wholeOf(placement['separation'], IrisStructurePlacement.separation)) * wider).round();
  if (typeOf(placement) != 'random_spread') note('Its places follow code of the mod: ${placement['type']}. Here they lie on a plain grid');
  if (spacing != usual) {
    note('The set gives it ${math.max(1, (share * 100).round())} % of its places, so its grid is $spacing chunks wide instead of $usual');
  }
  return <String, dynamic>{
    'distribution': 'RANDOM_SPREAD',
    'spacing': spacing,
    'separation': math.min(separation, spacing - 1),
    'salt': salt,
  };
}
