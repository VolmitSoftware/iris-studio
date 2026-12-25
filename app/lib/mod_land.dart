/// Turns files of land into the biomes, features and structures of each namespace.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_blocks.dart';
import 'mod_climate.dart' show ModClimate;
import 'mod_climate_share.dart' show climatesOf;
import 'mod_content.dart';
import 'mod_json.dart';
import 'vanilla_land.dart';

/// The decoration steps of a biome in the order of its lists.
const List<String> decorationSteps = <String>[
  'raw_generation', 'lakes', 'local_modifications', 'underground_structures', 'surface_structures', 'strongholds',
  'underground_ores', 'underground_decoration', 'fluid_springs', 'vegetal_decoration', 'top_layer_modification',
];

/// The land of each namespace that [layers] describe on top of Minecraft, also when it has nothing
/// but noise. Later layers win.
Map<String, ModLand> readLand(List<Map<String, Uint8List>> layers, VanillaLand vanilla) {
  final LandFiles own = LandFiles(layers), all = LandFiles(<Map<String, Uint8List>>[vanilla.files, ...layers]);
  final Map<String, Set<String>> biomeTags = <String, Set<String>>{};
  for (final String tag in all.tags('biome')) {
    for (final String biome in all.members('biome', tag) ?? const <String>{}) {
      (biomeTags[biome] ??= <String>{}).add(tag);
    }
  }
  final Map<String, List<List<String>>> steps = <String, List<List<String>>>{
    for (final String biome in all.keys('biome')) biome: _steps(all, all.entry('biome', biome)),
  };
  final Set<String> named = _modify(own, all, steps);
  for (final String biome in own.keys('biome')) {
    named.addAll(steps[biome]!.expand((List<String> step) => step));
  }

  final Map<String, List<String>> declaring = <String, List<String>>{};
  steps.forEach((String biome, List<List<String>> steps) {
    for (final String feature in steps.expand((List<String> step) => step).toSet()) {
      (declaring[feature] ??= <String>[]).add(biome);
    }
  });

  final Map<String, ModClimate> climates = climatesOf(all);
  final Map<String, ModBiome> biomes = <String, ModBiome>{
    for (final String key in own.keys('biome'))
      if (own.entry('biome', key) case final Json json)
        key: ModBiome(
          key: key,
          temperature: asNumber(json['temperature']) ?? 0.5,
          downfall: asNumber(json['downfall']) ?? 0.5,
          precipitation: json['has_precipitation'] != false,
          tags: biomeTags[key] ?? <String>{},
          features: steps[key]!,
          definition: json,
          climate: climates[key],
        ),
  };
  final Set<String> parts = _parts(own);
  final Map<String, ModFeature> features = <String, ModFeature>{
    for (final String key in own.keys('placed_feature'))
      if (all.placed(key) case final Json placed)
        // Only the own files decide, so that the list is the same without those of Minecraft.
        if (named.contains(key) || !parts.contains(key) || namespaceOf(key) == 'minecraft')
          key: featureOf(key, asJson(placed['feature']), placed['placement'], declaring[key] ?? const <String>[]),
  };
  final Map<String, ModStructure> structures = <String, ModStructure>{
    for (final String key in own.keys('structure'))
      if (own.entry('structure', key) case final Json json)
        key: ModStructure(key, fullId('${json['type'] ?? ''}'), all.holders('biome', json['biomes']).toList()..sort(), json),
  };

  Map<String, V> of<V>(Map<String, V> all, String namespace) => <String, V>{
    for (final MapEntry<String, V> each in all.entries)
      if (namespaceOf(each.key) == namespace) each.key: each.value,
  };
  // Some datapacks only shape the ground.
  final Set<String> namespaces = <String>{
    for (final String registry in const <String>[
      'biome', 'placed_feature', 'structure', 'noise_settings', 'density_function', 'dimension',
    ])
      for (final String key in own.keys(registry)) namespaceOf(key),
  };
  return <String, ModLand>{
    for (final String namespace in namespaces)
      namespace: () {
        final Map<String, ModFeature> mine = of(features, namespace);
        final Set<String> tags = <String>{for (final ModFeature feature in mine.values) ...blockTagsIn(<Object?>[feature.config, feature.placement])};
        return ModLand(
          biomes: of(biomes, namespace),
          features: mine,
          structures: of(structures, namespace),
          blockTags: <String, List<String>>{
            for (final String tag in tags)
              if (all.members('block', tag) case final Set<String> blocks) tag: blocks.toList(),
          },
        );
      }(),
  };
}

ModFeature featureOf(String key, Json? feature, Object? placement, List<String> biomes) {
  final Json whole = feature ?? const <String, dynamic>{};
  final String type = '${whole['type'] ?? ''}';
  final Json config = <String, dynamic>{...whole}..remove('type');
  return ModFeature(
    key: key,
    type: type,
    config: config,
    placement: <Json>[for (final Object? each in asList(placement)) ?asJson(each)],
    kind: featureKind(key, whole),
    biomes: <String>[...biomes]..sort(),
    blocks: placedBlocks(whole),
  );
}

List<List<String>> _steps(LandFiles all, Json? biome) => <List<String>>[
  for (final Object? step in asList(biome?['features'])) all.holders('placed_feature', step).toList(),
];

/// Placed features that another feature has inside.
Set<String> _parts(LandFiles own) {
  final Set<String> found = <String>{};
  void walk(Object? value, String self) {
    if (value is Json) {
      for (final Object? each in value.values) {
        walk(each, self);
      }
    } else if (value is List) {
      for (final Object? each in value) {
        walk(each, self);
      }
    } else if (value is String && value.isNotEmpty && fullId(value) != self && own.has('placed_feature', fullId(value))) {
      found.add(fullId(value));
    }
  }

  // The key of a placed feature is often the key of its feature, which is no use of itself.
  for (final String key in own.keys('feature')) {
    walk(own.entry('feature', key), key);
  }
  for (final String key in own.keys('placed_feature')) {
    final Object? feature = own.entry('placed_feature', key)?['feature'];
    if (feature is Json) walk(feature, key);
  }
  return found;
}

/// Adds what the biome modifiers of the loaders say, and gives every feature they name.
Set<String> _modify(LandFiles own, LandFiles all, Map<String, List<List<String>>> steps) {
  final Set<String> known = steps.keys.toSet(), named = <String>{};
  for (final String registry in const <String>['forge/biome_modifier', 'neoforge/biome_modifier', 'lithostitched/worldgen_modifier']) {
    for (final String key in own.keys(registry)) {
      final Json? modifier = own.entry(registry, key);
      // Mods with a modifier of their own keep the name and the settings of this one.
      if (modifier == null || !'${modifier['type']}'.split(':').last.startsWith('add_features')) continue;
      final int step = decorationSteps.indexOf('${modifier['step']}'.toLowerCase());
      if (step < 0) continue;
      final Set<String> features = all.holders('placed_feature', modifier['features']);
      named.addAll(features);
      final Set<String> biomes = _biomes(all, modifier['biomes'] ?? modifier['allowed_biomes'], known, 0)
          .difference(_biomes(all, modifier['denied_biomes'], known, 0));
      for (final String biome in biomes) {
        final List<List<String>>? lists = steps[biome];
        if (lists == null || !_climate(modifier, all.entry('biome', biome)!)) continue;
        while (lists.length <= step) {
          lists.add(<String>[]);
        }
        lists[step].addAll(features.where((String feature) => !lists[step].contains(feature)));
      }
    }
  }
  return named;
}

bool _climate(Json modifier, Json biome) => const <String>['temperature', 'downfall'].every((String each) {
  final double value = asNumber(biome[each]) ?? 0.5;
  return value >= (asNumber(modifier['min_$each']) ?? value) && value <= (asNumber(modifier['max_$each']) ?? value);
});

/// The biomes of a set, which on the loaders can also be a combination of sets.
Set<String> _biomes(LandFiles all, Object? value, Set<String> known, int depth) {
  if (value is! Json) return all.holders('biome', value);
  if (depth > 16) return <String>{};
  Iterable<Set<String>> each() => asList(value['values']).map((Object? part) => _biomes(all, part, known, depth + 1));
  return switch ('${value['type']}'.split(':').last) {
    'any' => known,
    'or' => <String>{for (final Set<String> part in each()) ...part},
    'and' => each().fold(known, (Set<String> both, Set<String> part) => both.intersection(part)),
    'not' => known.difference(_biomes(all, value['value'], known, depth + 1)),
    _ => all.holders('biome', value['set']),
  };
}
