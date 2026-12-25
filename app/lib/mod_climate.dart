/// Where a biome of a datapack lies, and how much land it takes.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'mod_json.dart';

/// Where a biome lies in an Iris pack.
enum GroundPlace { land, shore, river, sea, cave }

/// What the dimension of a biome says about it. A biome without one has null, never numbers of our own.
class ModClimate {
  static const int mostBeside = 8;
  final GroundPlace place;

  /// The part of the surface that it takes, or of the caves for a cave.
  final double share;

  /// The middle share of its neighbours of the same place.
  final double usual;

  /// The biomes that it borders on, those with the longest border first. For a shore and a river it is the land.
  final List<String> beside;
  const ModClimate({required this.place, required this.share, required this.usual, required this.beside});

  static ModClimate? read(Object? value) {
    final Json? json = asJson(value);
    final double? share = asNumber(json?['share']), usual = asNumber(json?['usual']);
    final GroundPlace? place = GroundPlace.values.asNameMap()[json?['place']];
    if (json == null || share == null || usual == null || place == null) return null;
    return ModClimate(place: place, share: share, usual: usual, beside: asList(json['beside']).whereType<String>().toList());
  }

  Json toJson() => <String, dynamic>{'place': place.name, 'share': share, 'usual': usual, 'beside': beside};
}

/// Tags of Minecraft and the loaders that say where a biome lies, and words in names that do.
const Map<GroundPlace, Set<String>> _tags = <GroundPlace, Set<String>>{
  GroundPlace.river: <String>{'is_river'},
  GroundPlace.sea: <String>{'is_ocean', 'is_deep_ocean'},
  GroundPlace.shore: <String>{'is_beach', 'is_stony_shores'},
  GroundPlace.cave: <String>{'is_cave', 'is_caves', 'caves', 'is_underground', 'underground'},
};
const Map<GroundPlace, List<String>> _names = <GroundPlace, List<String>>{
  GroundPlace.river: <String>['river'],
  GroundPlace.sea: <String>['ocean', 'sea', 'reef'],
  GroundPlace.shore: <String>['beach', 'shore', 'coast'],
  GroundPlace.cave: <String>['cave', 'caves', 'cavern', 'caverns', 'grotto'],
};

/// The place that [tags] name.
GroundPlace? placeOfTags(Iterable<String> tags) {
  final Set<String> known = <String>{
    for (final String tag in tags)
      if (const <String>{'minecraft', 'c', 'forge'}.contains(namespaceOf(tag))) tag.split(':').last,
  };
  return GroundPlace.values.where((GroundPlace place) => _tags[place]?.any(known.contains) ?? false).firstOrNull;
}

/// The place that words in the name of [biome] mean.
GroundPlace? placeOfName(String biome) {
  final Set<String> words = biome.split(':').last.split(RegExp('[/_]')).toSet();
  return GroundPlace.values.where((GroundPlace place) => _names[place]?.any(words.contains) ?? false).firstOrNull;
}

/// Where [biome] lies: as its climate says, else its tags, else its name.
GroundPlace placeOf(String biome, Set<String> tags, ModClimate? climate) =>
    climate?.place ?? placeOfTags(tags) ?? placeOfName(biome) ?? GroundPlace.land;

/// How much of what a biome borders on a region has, from 0 to 1. [derivatives] are the biomes of Minecraft and of mods
/// that the biomes of the region stand for.
double nearness(ModClimate climate, Iterable<String> derivatives) {
  final Set<String> known = derivatives.map(fullId).toSet();
  double all = 0, found = 0;
  for (int i = 0; i < climate.beside.length; i++) {
    final double weight = 1 / (i + 1);
    all += weight;
    if (known.contains(climate.beside[i])) found += weight;
  }
  return all == 0 ? 0 : found / all;
}

/// The rarity that gives a biome as much land beside the others of a list as it has beside its neighbours.
/// [around] are the rarities in that list.
int rarityOf(ModClimate climate, Iterable<int> around) {
  final List<int> sorted = around.toList()..sort();
  final double middle = sorted.isEmpty ? 1 : (sorted[(sorted.length - 1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2;
  final double times = climate.share <= 0 || climate.usual <= 0 ? 1 : climate.usual / climate.share;
  return math.max(IrisBiome.rarityRange.min, math.min(IrisBiome.rarityRange.max, middle * times)).round();
}
