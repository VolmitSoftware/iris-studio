import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_server.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

Json _catalog() => <String, dynamic>{
  'format': 2,
  'namespaces': <Json>[
    <String, dynamic>{'namespace': 'gem', 'displayName': 'Gems', 'version': '3'},
  ],
  'biomes': <Json>[
    <String, dynamic>{
      'key': 'minecraft:plains', 'temperature': 0.8, 'downfall': 0.4, 'hasPrecipitation': true,
      'tags': <String>['minecraft:is_overworld'], 'featureSteps': <List<String>>[<String>[], <String>['gem:ruby']],
    },
    <String, dynamic>{
      'key': 'tin:hills', 'temperature': 0.2, 'downfall': 0.9, 'hasPrecipitation': false,
      'tags': <String>['minecraft:is_overworld', 'c:is_cold'], 'featureSteps': <List<String>>[<String>['tin:grove']],
      'definition': <String, dynamic>{'effects': <String, dynamic>{'water_color': 7}},
    },
  ],
  'placedFeatures': <Json>[
    <String, dynamic>{
      'key': 'gem:ruby', 'configuredFeature': 'gem:ruby', 'featureType': 'minecraft:ore',
      'config': oreJson('gem:ruby_ore')['config'], 'placement': placedJson('')['placement'],
    },
    <String, dynamic>{
      'key': 'tin:grove', 'configuredFeature': 'tin:grove', 'featureType': 'minecraft:random_selector',
      'config': <String, dynamic>{'features': <Object>[], 'default': 'tin:tree'}, 'placement': <Json>[],
    },
  ],
  'structures': <Json>[
    <String, dynamic>{'key': 'tin:mine', 'type': 'minecraft:jigsaw', 'biomes': <String>['tin:hills']},
  ],
  'blockTags': <String, dynamic>{'minecraft:stone_ore_replaceables': <String>['minecraft:stone']},
};

void main() {
  test('the land of a server replaces what the jar says', () async {
    final ModJar jar = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'tin', 'name': 'Tin', 'version': '1'},
      'assets/tin/blockstates/tin_log.json': <String, Object>{'variants': <String, Object>{}},
      'data/tin/worldgen/configured_feature/grove.json': <String, Object>{
        'type': 'minecraft:random_selector', 'config': <String, Object>{'features': <Object>[], 'default': 'tin:tree'},
      },
      'data/tin/worldgen/configured_feature/tree.json': <String, Object>{
        'type': 'minecraft:tree', 'config': <String, Object>{'trunk_provider': <String, Object>{'state': <String, Object>{'Name': 'tin:tin_log'}}},
      },
      'data/tin/worldgen/placed_feature/grove.json': placedJson('tin:grove'),
      'data/tin/worldgen/placed_feature/off.json': placedJson('tin:tree'),
      'data/tin/worldgen/biome/hills.json': biomeJson(temperature: 0.5),
    }));
    final List<ModContent> mods = withWorldgen(jar.mods, _catalog());
    expect(mods.map((ModContent mod) => (mod.id, mod.name, mod.version, mod.source)), <(String, String, String, ModSource)>[
      ('gem', 'Gems', '3', ModSource.server),
      ('tin', 'Tin', '1', ModSource.server),
    ]);
    final ModLand tin = mods.last.land;
    expect(mods.last.blocks.keys, <String>['tin:tin_log']);
    expect(tin.features.keys, <String>['tin:grove']);
    final ModFeature grove = tin.features['tin:grove']!;
    expect(grove.placement, isEmpty);
    expect(grove.biomes, <String>['tin:hills']);
    expect(grove.blocks, <String>['tin:tin_log']);
    expect(grove.kind, ModFeatureKind.tree);
    final ModBiome hills = tin.biomes['tin:hills']!;
    expect((hills.temperature, hills.downfall, hills.precipitation), (0.2, 0.9, false));
    expect(hills.tags, <String>{'minecraft:is_overworld', 'c:is_cold'});
    expect((hills.definition['effects'] as Json)['water_color'], 7);
    expect(tin.structures['tin:mine']!.biomes, <String>['tin:hills']);
    final ModLand gem = mods.first.land;
    expect(gem.features['gem:ruby']!.biomes, <String>['minecraft:plains']);
    expect(gem.blockTags, <String, List<String>>{'minecraft:stone_ore_replaceables': <String>['minecraft:stone']});
  });

  test('without a catalog the land of the jar stays', () async {
    final ModJar jar = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'tin'},
      'data/tin/worldgen/biome/hills.json': biomeJson(),
    }));
    expect(withWorldgen(jar.mods, <String, dynamic>{}).single.land.biomes.keys, <String>['tin:hills']);
  });

  test('content plugins show their ids', () {
    final List<ModContent> plugins = pluginContent(LiveCatalog(
      version: '5.0.0', minecraft: '26.4.1', digest: '',
      registries: Registries(<String, dynamic>{
        'block': <String, dynamic>{
          'minecraft:stone': <String, dynamic>{},
          'nexo:lamp': <String, dynamic>{'lit': <String>['true', 'false']},
        },
        'item': <String>['minecraft:stick', 'iris:wand', 'nexo:gem', 'craftengine:ruby'],
      }),
      specialEntities: const <String>[], terrainTransforms: const <String, List<String>>{},
    ));
    expect(plugins.map((ModContent each) => (each.id, each.name, each.source)), <(String, String, ModSource)>[
      ('craftengine', 'Craftengine', ModSource.plugin), ('nexo', 'Nexo', ModSource.plugin),
    ]);
    expect(plugins.last.blocks['nexo:lamp'], <String, List<String>>{'lit': <String>['true', 'false']});
    expect(plugins.last.items, <String>['nexo:gem']);
  });
}
