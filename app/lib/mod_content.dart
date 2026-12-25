/// What a mod, a datapack or a server plugin brings: blocks, items, creatures and the land it makes.
library;

import 'atlas.dart' show Json;
import 'mod_climate.dart' show ModClimate;

enum ModSource { jar, datapack, server, plugin }

/// Which land a key means. A feature and a biome of one mod can have the same key.
enum ModPart { feature, biome, structure }

/// The content of one namespace. A jar with several namespaces gives several.
class ModContent {
  /// The namespace, such as `create`.
  final String id;
  final String name, version;
  final ModSource source;

  /// The values of each property by block id.
  final Map<String, Map<String, List<String>>> blocks;
  final List<String> items, entities;

  /// English names by block, item, entity and biome id.
  final Map<String, String> titles;
  final ModLand land;
  const ModContent({
    required this.id,
    required this.name,
    required this.version,
    required this.source,
    required this.blocks,
    required this.items,
    required this.entities,
    required this.titles,
    required this.land,
  });
}

class ModLand {
  static const ModLand none = ModLand(
    biomes: <String, ModBiome>{},
    features: <String, ModFeature>{},
    structures: <String, ModStructure>{},
    blockTags: <String, List<String>>{},
  );
  final Map<String, ModBiome> biomes;
  final Map<String, ModFeature> features;
  final Map<String, ModStructure> structures;

  /// The blocks of each tag that a feature names, without the #.
  final Map<String, List<String>> blockTags;
  const ModLand({required this.biomes, required this.features, required this.structures, required this.blockTags});
}

class ModBiome {
  final String key;
  final double temperature, downfall;
  final bool precipitation;

  /// Tags without the #.
  final Set<String> tags;

  /// The placed features of each decoration step.
  final List<List<String>> features;
  final Json definition;

  /// Where it lies and how much land it takes. Null when no file says so.
  final ModClimate? climate;
  const ModBiome({
    required this.key,
    required this.temperature,
    required this.downfall,
    required this.precipitation,
    required this.tags,
    required this.features,
    required this.definition,
    this.climate,
  });
}

/// What a feature makes, as far as a list has to tell them apart.
enum ModFeatureKind { ore, plant, tree, other }

/// A placed feature: an ore, a flower patch, a tree or anything else that a mod puts into land.
class ModFeature {
  final String key, type;
  final Json config;
  final List<Json> placement;
  final ModFeatureKind kind;

  /// The biomes that declare it. Empty when the mod adds it in its code and no server told us.
  final List<String> biomes;

  /// The blocks it places, for its picture.
  final List<String> blocks;
  const ModFeature({
    required this.key,
    required this.type,
    required this.config,
    required this.placement,
    required this.kind,
    required this.biomes,
    required this.blocks,
  });
}

class ModStructure {
  final String key, type;
  final List<String> biomes;
  final Json definition;
  const ModStructure(this.key, this.type, this.biomes, this.definition);
}
