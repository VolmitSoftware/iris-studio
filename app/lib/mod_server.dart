/// What a connected server knows about its mods and plugins.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_data.dart';
import 'mod_blocks.dart';
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_land.dart';
import 'vanilla_land.dart';

/// The mods of a server with the land that the server really has. Its registries know what mods add
/// in their code, and what was switched off. Namespaces that no jar brought are added.
List<ModContent> withWorldgen(List<ModContent> mods, Json worldgen, {VanillaLand? vanilla}) {
  final Map<String, Uint8List> layer = _files(worldgen);
  final Map<String, ModLand> lands = layer.isEmpty
      ? const <String, ModLand>{}
      : readLand(<Map<String, Uint8List>>[layer], vanilla ?? VanillaLand.none);
  final Map<String, Json> names = <String, Json>{
    for (final Json each in _entries(worldgen, 'namespaces')) '${each['namespace']}': each,
  };
  final Map<String, ModContent> known = <String, ModContent>{for (final ModContent mod in mods) mod.id: mod};
  return <ModContent>[
    for (final String id in <String>{...known.keys, ...lands.keys.where((String id) => id != 'minecraft')}.toList()..sort())
      () {
        final ModContent? mod = known[id];
        // The catalog has nothing of Minecraft but the climate of its biomes.
        final ModLand land = layer.isEmpty || id == 'minecraft' ? mod?.land ?? ModLand.none : _filled(lands[id] ?? ModLand.none, mod?.land);
        return ModContent(
          id: id,
          name: mod?.name ?? '${names[id]?['displayName'] ?? titleOf(id)}',
          version: mod?.version ?? '${names[id]?['version'] ?? ''}',
          source: ModSource.server,
          blocks: mod?.blocks ?? const <String, Map<String, List<String>>>{},
          items: mod?.items ?? const <String>[],
          entities: mod?.entities ?? const <String>[],
          titles: mod?.titles ?? const <String, String>{},
          land: land,
        );
      }(),
  ];
}

/// The content plugins of a server, which only tell their ids.
List<ModContent> pluginContent(LiveCatalog catalog) {
  final Registries registries = catalog.registries;
  Map<String, List<String>> sorted(String registry) {
    final Map<String, List<String>> found = <String, List<String>>{};
    for (final String id in registries.ids(registry)) {
      final String space = namespaceOf(id);
      if (space != 'minecraft' && space != 'iris') (found[space] ??= <String>[]).add(id);
    }
    return found;
  }

  final Map<String, List<String>> blocks = sorted('block'), items = sorted('item'), entities = sorted('entity_type');
  return <ModContent>[
    for (final String id in <String>{...blocks.keys, ...items.keys, ...entities.keys}.toList()..sort())
      ModContent(
        id: id,
        name: titleOf(id),
        version: '',
        source: ModSource.plugin,
        blocks: <String, Map<String, List<String>>>{
          for (final String block in blocks[id] ?? const <String>[]) block: registries.states(block) ?? const <String, List<String>>{},
        },
        items: items[id] ?? const <String>[],
        entities: entities[id] ?? const <String>[],
        titles: const <String, String>{},
        land: ModLand.none,
      ),
  ];
}

/// The server names features that no placement of it holds, while the jar has them whole. The jar can
/// also have a dimension that says where its biomes lie.
ModLand _filled(ModLand land, ModLand? jar) => jar == null
    ? land
    : ModLand(
        biomes: <String, ModBiome>{
          for (final ModBiome biome in land.biomes.values)
            biome.key: ModBiome(
              key: biome.key,
              temperature: biome.temperature,
              downfall: biome.downfall,
              precipitation: biome.precipitation,
              tags: biome.tags,
              features: biome.features,
              definition: biome.definition,
              climate: biome.climate ?? jar.biomes[biome.key]?.climate,
            ),
        },
        structures: land.structures,
        blockTags: <String, List<String>>{...jar.blockTags, ...land.blockTags},
        features: <String, ModFeature>{
          for (final ModFeature feature in land.features.values)
            feature.key: switch (jar.features[feature.key]) {
              final ModFeature own when own.type == feature.type && openReferences(feature.config) > openReferences(own.config) => ModFeature(
                key: feature.key,
                type: feature.type,
                config: own.config,
                placement: feature.placement,
                kind: own.kind,
                biomes: feature.biomes,
                blocks: own.blocks,
              ),
              _ => feature,
            },
        },
      );

Iterable<Json> _entries(Json worldgen, String list) => asList(worldgen[list]).whereType<Json>();

/// The catalog in the form of a datapack.
Map<String, Uint8List> _files(Json worldgen) {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  void put(Object? key, String folder, Json json) {
    if (key is! String || !key.contains(':')) return;
    final int split = key.indexOf(':');
    files['data/${key.substring(0, split)}/$folder/${key.substring(split + 1)}.json'] = utf8.encode(jsonEncode(json));
  }

  final Map<String, List<String>> tags = <String, List<String>>{};
  for (final Json biome in _entries(worldgen, 'biomes')) {
    put(biome['key'], 'worldgen/biome', <String, dynamic>{
      ...?asJson(biome['definition']),
      'temperature': biome['temperature'],
      'downfall': biome['downfall'],
      'has_precipitation': biome['hasPrecipitation'],
      'features': biome['featureSteps'] ?? const <Object>[],
    });
    for (final Object? tag in asList(biome['tags'])) {
      if (tag is String) (tags[fullId(tag.replaceFirst('#', ''))] ??= <String>[]).add('${biome['key']}');
    }
  }
  tags.forEach((String tag, List<String> biomes) {
    put(tag, 'tags/worldgen/biome', <String, dynamic>{'replace': true, 'values': biomes});
  });
  (asJson(worldgen['blockTags']) ?? const <String, dynamic>{}).forEach((String tag, Object? blocks) {
    put(fullId(tag.replaceFirst('#', '')), 'tags/block', <String, dynamic>{'replace': true, 'values': blocks});
  });
  for (final Json feature in _entries(worldgen, 'placedFeatures')) {
    final Json whole = <String, dynamic>{'type': feature['featureType'], 'config': feature['config'] ?? const <String, dynamic>{}};
    put(feature['key'], 'worldgen/placed_feature', <String, dynamic>{'feature': whole, 'placement': feature['placement'] ?? const <Object>[]});
    put(feature['configuredFeature'], 'worldgen/feature', whole);
  }
  for (final Json structure in _entries(worldgen, 'structures')) {
    put(structure['key'], 'worldgen/structure', <String, dynamic>{'type': structure['type'], 'biomes': structure['biomes']});
  }
  return files;
}
