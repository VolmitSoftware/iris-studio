/// Mod content as JSON, for the worker of the browser and for what a server said about its mods.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_captured.dart' show CapturedLand;
import 'mod_climate.dart' show ModClimate;
import 'mod_content.dart';
import 'mod_files.dart' show PackFilter;
import 'mod_jar.dart';

/// What a file says about itself.
Json headToJson(ModJar jar) => <String, dynamic>{
  'id': jar.id,
  'format': jar.format,
  'game': jar.game,
  'filter': <Json>[for (final PackFilter each in jar.filter) <String, dynamic>{'namespace': each.namespace, 'path': each.path}],
};

ModJar jarFromJson(
  Json head, {
  required List<ModContent> mods,
  required Map<String, Uint8List> media,
  required Map<String, Uint8List> data,
  required Uint8List archive,
  CapturedLand? server,
}) => ModJar(
  id: head['id'] as String,
  mods: mods,
  media: media,
  data: data,
  archive: archive,
  format: head['format'] as int?,
  game: head['game'] as String?,
  filter: <PackFilter>[
    for (final Json each in List<Json>.from(head['filter'] as List<dynamic>)) (namespace: each['namespace'] as String?, path: each['path'] as String?),
  ],
  server: server,
);

Json modToJson(ModContent mod) => <String, dynamic>{
  'id': mod.id,
  'name': mod.name,
  'version': mod.version,
  'source': mod.source.name,
  'blocks': mod.blocks,
  'items': mod.items,
  'entities': mod.entities,
  'titles': mod.titles,
  'biomes': <Json>[
    for (final ModBiome biome in mod.land.biomes.values)
      <String, dynamic>{
        'key': biome.key,
        'temperature': biome.temperature,
        'downfall': biome.downfall,
        'precipitation': biome.precipitation,
        'tags': biome.tags.toList(),
        'features': biome.features,
        'definition': biome.definition,
        'climate': biome.climate?.toJson(),
      },
  ],
  'features': <Json>[
    for (final ModFeature feature in mod.land.features.values)
      <String, dynamic>{
        'key': feature.key,
        'type': feature.type,
        'config': feature.config,
        'placement': feature.placement,
        'kind': feature.kind.name,
        'biomes': feature.biomes,
        'blocks': feature.blocks,
      },
  ],
  'structures': <Json>[
    for (final ModStructure structure in mod.land.structures.values)
      <String, dynamic>{'key': structure.key, 'type': structure.type, 'biomes': structure.biomes, 'definition': structure.definition},
  ],
  'blockTags': mod.land.blockTags,
};

ModContent modFromJson(Json json) => ModContent(
  id: json['id'] as String,
  name: json['name'] as String,
  version: json['version'] as String,
  source: ModSource.values.byName(json['source'] as String),
  blocks: <String, Map<String, List<String>>>{
    for (final MapEntry<String, dynamic> block in (json['blocks'] as Json).entries) block.key: _lists(block.value),
  },
  items: _texts(json['items']),
  entities: _texts(json['entities']),
  titles: Map<String, String>.from(json['titles'] as Map<dynamic, dynamic>),
  land: ModLand(
    biomes: _byKey(json['biomes'], (Json biome, String key) => ModBiome(
      key: key,
      temperature: (biome['temperature'] as num).toDouble(),
      downfall: (biome['downfall'] as num).toDouble(),
      precipitation: biome['precipitation'] as bool,
      tags: _texts(biome['tags']).toSet(),
      features: <List<String>>[for (final Object? step in biome['features'] as List<dynamic>) _texts(step)],
      definition: biome['definition'] as Json,
      climate: ModClimate.read(biome['climate']),
    )),
    features: _byKey(json['features'], (Json feature, String key) => ModFeature(
      key: key,
      type: feature['type'] as String,
      config: feature['config'] as Json,
      placement: List<Json>.from(feature['placement'] as List<dynamic>),
      kind: ModFeatureKind.values.byName(feature['kind'] as String),
      biomes: _texts(feature['biomes']),
      blocks: _texts(feature['blocks']),
    )),
    structures: _byKey(json['structures'], (Json structure, String key) =>
        ModStructure(key, structure['type'] as String, _texts(structure['biomes']), structure['definition'] as Json)),
    blockTags: _lists(json['blockTags']),
  ),
);

List<String> _texts(Object? list) => List<String>.from(list! as List<dynamic>);

Map<String, List<String>> _lists(Object? lists) => <String, List<String>>{
  for (final MapEntry<String, dynamic> each in (lists! as Json).entries) each.key: _texts(each.value),
};

Map<String, T> _byKey<T>(Object? list, T Function(Json json, String key) read) => <String, T>{
  for (final Json each in List<Json>.from(list! as List<dynamic>)) each['key'] as String: read(each, each['key'] as String),
};
