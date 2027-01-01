import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_files.dart' show PackFilter;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

final VanillaLand _vanilla = VanillaLand(<String, Uint8List>{
  for (final ZipEntry entry in zipDirectory(landOf(<String, Object>{
    'data/minecraft/tags/block/stone_ore_replaceables.json': stoneTag,
    'data/minecraft/tags/worldgen/biome/is_overworld.json': <String, Object>{
      'values': <String>['minecraft:plains', '#minecraft:is_forest'],
    },
    'data/minecraft/tags/worldgen/biome/is_forest.json': <String, Object>{'values': <String>['minecraft:forest']},
    'data/minecraft/worldgen/biome/plains.json': biomeJson(),
    'data/minecraft/worldgen/biome/forest.json': biomeJson(temperature: 0.7, downfall: 0.8),
    'data/minecraft/worldgen/feature/oak.json': <String, Object>{'type': 'minecraft:tree', 'trunk_provider': 'minecraft:oak_log'},
    'data/minecraft/worldgen/placed_feature/oak.json': <String, Object>{'feature': 'minecraft:oak', 'placement': <Json>[]},
  }))) entry.name: entry.inflate(),
});

final Uint8List _pixel = Uint8List.fromList(<int>[1, 2, 3]);

Map<String, Object> _fabric() => <String, Object>{
  'fabric.mod.json': '{"id": "tin", "name": "Tin\nworks", "version": "1.2.0"}',
  'assets/tin/blockstates/tin_ore.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{'model': 'tin:block/tin_ore'}}},
  'assets/tin/blockstates/tin_lamp.json': <String, Object>{
    'variants': <String, Object>{
      'facing=north,lit=true': <String, Object>{},
      'facing=south,lit=true': <String, Object>{},
      'facing=north,lit=false': <String, Object>{},
    },
  },
  'assets/tin/blockstates/tin_fence.json': <String, Object>{
    'multipart': <Object>[
      <String, Object>{'apply': <String, Object>{}},
      <String, Object>{'when': <String, Object>{'north': 'true'}, 'apply': <String, Object>{}},
      <String, Object>{
        'when': <String, Object>{'OR': <Object>[<String, Object>{'side': 'low|tall'}, <String, Object>{'south': true}]},
        'apply': <String, Object>{},
      },
    ],
  },
  'assets/tin/items/tin_ingot.json': <String, Object>{'model': <String, Object>{}},
  'assets/tin/items/tin_ore.json': <String, Object>{'model': <String, Object>{}},
  'assets/tin/models/block/tin_ore.json': <String, Object>{'textures': <String, Object>{'all': 'tin:ores/tin', 'top': '#all'}},
  'assets/tin/textures/ores/tin.png': _pixel,
  'assets/tin/textures/gui/panel.png': _pixel,
  'assets/tin/textures/block/tin_lamp.png': _pixel,
  'assets/tin/sounds/clank.ogg': _pixel,
  'assets/tin/lang/en_us.json': <String, Object>{
    'block.tin.tin_ore': 'Tin Ore',
    'item.tin.tin_ingot': 'Tin Ingot',
    'entity.tin.golem': 'Tin Golem',
    'entity.tin.golem.angry': 'Angry Golem',
    'biome.tin.tin_hills': 'Tin Hills',
  },
  'assets/tin/lang/de_de.json': <String, Object>{'block.tin.tin_ore': 'Zinnerz'},
  'com/tin/Tin.class': _pixel,
  'data/tin/worldgen/configured_feature/tin_ore.json': oreJson('tin:tin_ore'),
  'data/tin/worldgen/placed_feature/tin_ore.json': placedJson('tin:tin_ore'),
  'data/tin/worldgen/placed_feature/tin_tree.json': <String, Object>{
    'feature': <String, Object>{
      'type': 'minecraft:random_selector',
      'config': <String, Object>{
        'default': 'tin:tin_tree_checked',
        'features': <Object>[<String, Object>{'chance': 0.5, 'feature': 'minecraft:oak'}],
      },
    },
    'placement': <Json>[],
  },
  'data/tin/worldgen/placed_feature/tin_tree_checked.json': <String, Object>{
    'feature': <String, Object>{'type': 'minecraft:tree', 'config': <String, Object>{'trunk_provider': <String, Object>{'type': 'minecraft:simple_state_provider', 'state': <String, Object>{'Name': 'tin:tin_log'}}}},
    'placement': <Json>[],
  },
  'data/tin/worldgen/biome/tin_hills.json': biomeJson(
    temperature: 0.3,
    features: <List<String>>[<String>[], <String>['tin:tin_ore'], <String>['tin:tin_tree']],
  ),
  'data/tin/worldgen/structure/tin_mine.json': <String, Object>{'type': 'minecraft:jigsaw', 'biomes': '#tin:has_mine'},
  'data/tin/tags/worldgen/biome/has_mine.json': <String, Object>{'values': <Object>['#minecraft:is_overworld', <String, Object>{'id': 'tin:tin_hills', 'required': false}]},
  'data/minecraft/tags/worldgen/biome/is_overworld.json': <String, Object>{'values': <String>['tin:tin_hills']},
};

void main() {
  test('a Fabric jar becomes the content of its namespace', () async {
    final ModJar jar = await readModJar(jarOf(_fabric()), vanilla: _vanilla);
    expect(jar.mods.map((ModContent mod) => mod.id), <String>['tin']);
    final ModContent tin = jar.mods.single;
    expect((tin.name, tin.version, tin.source), ('Tin works', '1.2.0', ModSource.jar));
    expect(tin.blocks, <String, Map<String, List<String>>>{
      'tin:tin_fence': <String, List<String>>{
        'north': <String>['true', 'false'],
        'side': <String>['none', 'low', 'tall'],
        'south': <String>['true', 'false'],
      },
      'tin:tin_lamp': <String, List<String>>{'facing': <String>['north', 'south'], 'lit': <String>['true', 'false']},
      'tin:tin_ore': <String, List<String>>{},
    });
    expect(tin.items, <String>['tin:tin_ingot', 'tin:tin_ore']);
    expect(tin.entities, <String>['tin:golem']);
    expect(tin.titles, <String, String>{
      'tin:tin_ore': 'Tin Ore',
      'tin:tin_ingot': 'Tin Ingot',
      'tin:golem': 'Tin Golem',
      'tin:tin_hills': 'Tin Hills',
    });
  });

  test('its land has biomes, features with everything they name, and structures', () async {
    final ModLand land = (await readModJar(jarOf(_fabric()), vanilla: _vanilla)).mods.single.land;
    final ModBiome hills = land.biomes['tin:tin_hills']!;
    expect((hills.temperature, hills.downfall, hills.precipitation), (0.3, 0.4, true));
    expect(hills.tags, <String>{'minecraft:is_overworld', 'tin:has_mine'});
    expect(hills.features[1], <String>['tin:tin_ore']);

    final ModFeature ore = land.features['tin:tin_ore']!;
    expect((ore.type, ore.kind), ('minecraft:ore', ModFeatureKind.ore));
    expect(ore.biomes, <String>['tin:tin_hills']);
    expect(ore.blocks, <String>['tin:tin_ore']);
    expect(ore.config['size'], 8);
    expect(ore.placement, hasLength(4));
    expect(land.blockTags['minecraft:stone_ore_replaceables'], <String>['minecraft:stone', 'minecraft:granite']);

    // The checked tree is only a part of the other one.
    expect(land.features.keys, <String>['tin:tin_ore', 'tin:tin_tree']);
    final ModFeature tree = land.features['tin:tin_tree']!;
    expect(tree.kind, ModFeatureKind.tree);
    expect(tree.blocks, <String>['tin:tin_log', 'minecraft:oak_log']);
    expect(((tree.config['default'] as Json)['feature'] as Json)['type'], 'minecraft:tree');

    final ModStructure mine = land.structures['tin:tin_mine']!;
    expect(mine.type, 'minecraft:jigsaw');
    expect(mine.biomes, <String>['minecraft:forest', 'minecraft:plains', 'tin:tin_hills']);
    expect(mine.definition['biomes'], '#tin:has_mine');
  });

  test('keeps the pictures that models need and nothing that Studio does not read', () async {
    final ModJar jar = await readModJar(jarOf(_fabric()), vanilla: _vanilla);
    expect(jar.media.keys, containsAll(<String>[
      'assets/tin/blockstates/tin_ore.json',
      'assets/tin/items/tin_ingot.json',
      'assets/tin/models/block/tin_ore.json',
      'assets/tin/textures/block/tin_lamp.png',
      'assets/tin/textures/ores/tin.png',
    ]));
    expect(jar.media, hasLength(8));
    final Set<String> kept = <String>{for (final ZipEntry entry in zipDirectory(jar.archive)) entry.name};
    expect(kept, isNot(contains(endsWith('.class'))));
    expect(kept, isNot(contains(endsWith('.ogg'))));
    expect(kept, isNot(contains('assets/tin/textures/gui/panel.png')));
    expect(kept, isNot(contains('assets/tin/lang/de_de.json')));
    expect(jar.data, contains('data/tin/worldgen/biome/tin_hills.json'));
  });

  test('has the same ids in the same order before the files of Minecraft are there', () async {
    final Map<String, Object> files = _nested()
      // A part of another feature that a modifier places by itself too.
      ..['data/copper/worldgen/placed_feature/group.json'] = <String, Object>{
        'feature': <String, Object>{'type': 'minecraft:simple_random_selector', 'config': <String, Object>{'features': <String>['copper:ore', 'copper:shrub']}},
        'placement': <Json>[],
      }
      ..['data/minecraft/worldgen/placed_feature/oak.json'] = placedJson('minecraft:oak')
      ..['data/copper/worldgen/placed_feature/oaks.json'] = <String, Object>{
        'feature': <String, Object>{'type': 'minecraft:random_selector', 'config': <String, Object>{'default': 'minecraft:oak', 'features': <Object>[]}},
        'placement': <Json>[],
      };
    final Uint8List jar = jarOf(files);
    List<Object> ids(ModJar jar) => <Object>[
      jar.id,
      for (final ModContent mod in jar.mods) ...<Object>[
        mod.id, mod.name, mod.source.name, mod.blocks.keys.toList(), mod.items, mod.entities, mod.titles,
        mod.land.biomes.keys.toList(), mod.land.features.keys.toList(), mod.land.structures.keys.toList(),
      ],
    ];
    final ModJar before = await readModJar(jar), after = await readModJar(jar, vanilla: _vanilla);
    expect(ids(after), ids(before));
    expect(after.mods.first.land.features.keys, <String>['copper:group', 'copper:oaks', 'copper:ore', 'copper:shrub']);
    expect(after.media.keys, before.media.keys);
  });

  test('reads its own archive to the same content', () async {
    final ModJar jar = await readModJar(jarOf(_nested()), vanilla: _vanilla);
    final ModJar again = await readModJar(jar.archive, vanilla: _vanilla);
    expect(again.archive, jar.archive);
    expect(again.media, jar.media);
    expect(again.data, jar.data);
    expect(again.mods.map(_facts), jar.mods.map(_facts));
  });

  test('a NeoForge jar brings the jars inside it and its biome modifiers', () async {
    final ModJar jar = await readModJar(jarOf(_nested()), vanilla: _vanilla);
    expect(jar.mods.map((ModContent mod) => (mod.id, mod.name, mod.version)), <(String, String, String)>[
      ('copper', "Copper 'n' More", '4.0.1'),
      ('tin', 'Tin works', '1.2.0'),
    ]);
    final ModLand land = jar.mods.first.land;
    expect(land.features['copper:ore']!.biomes, <String>['minecraft:forest', 'minecraft:plains', 'tin:tin_hills']);
    expect(land.features['copper:shrub']!.biomes, <String>['minecraft:plains']);
    // Old jars have models for items and nothing else. Parts of an item have no name.
    expect(jar.mods.first.items, <String>['copper:wire']);
    expect(jar.media, contains('assets/tin/blockstates/tin_ore.json'));
  });

  test('the archive of a server keeps the jars inside a jar and the version of each', () async {
    // The server cuts every jar the same way: a manifest ends after its head.
    Map<String, Object> cut(String id, String version, [Map<String, Object> more = const <String, Object>{}]) => <String, Object>{
      'META-INF/mods.toml': '[[mods]]\nmodId = "$id"\nversion = "\${file.jarVersion}"\n',
      'META-INF/MANIFEST.MF': 'Manifest-Version: 1.0\r\nImplementation-Version: $version\n',
      'assets/$id/blockstates/${id}_block.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{}}},
      'data/$id/worldgen/placed_feature/ore.json': placedJson(oreJson('$id:${id}_block')),
      ...more,
    };
    final ModJar jar = await readModJar(jarOf(cut('outer', '1.5', <String, Object>{
      'fabric.mod.json': <String, Object>{'jars': <Json>[<String, dynamic>{'file': 'libs/deep.jar'}]},
      'libs/deep.jar': jarOf(cut('deep', '0.3')),
      'META-INF/jars/inner.jar': jarOf(cut('inner', '2.0+a', <String, Object>{'META-INF/jarjar/last.jar': jarOf(cut('last', '7'))})),
    })), vanilla: _vanilla);
    expect(jar.mods.map((ModContent mod) => (mod.id, mod.version)), <(String, String)>[('deep', '0.3'), ('inner', '2.0+a'), ('last', '7'), ('outer', '1.5')]);
    for (final ModContent mod in jar.mods) {
      expect(mod.blocks.keys, <String>['${mod.id}:${mod.id}_block']);
      expect(mod.land.features.keys, <String>['${mod.id}:ore']);
    }
  });

  test('a datapack of a server has nothing but its data', () async {
    final ModJar jar = await readModJar(jarOf(<String, Object>{
      'data/tin/worldgen/placed_feature/ore.json': placedJson(oreJson('minecraft:iron_ore')),
      'data/tin/lithostitched/worldgen_modifier/ores.json': <String, Object>{
        'type': 'lithostitched:add_features', 'biomes': '#minecraft:is_overworld', 'features': 'tin:ore', 'step': 'underground_ores',
      },
    }), vanilla: _vanilla);
    expect(jar.mods.map((ModContent mod) => (mod.id, mod.version, mod.source)), <(String, String, ModSource)>[('tin', '', ModSource.datapack)]);
    expect(jar.mods.single.land.features['tin:ore']!.biomes, <String>['minecraft:forest', 'minecraft:plains']);
  });

  test('a datapack can have several namespaces and replace land of Minecraft', () async {
    final ModJar pack = await readModJar(jarOf(<String, Object>{
      'pack.mcmeta': <String, Object>{
        'pack': <String, Object>{'min_format': 129, 'max_format': 129, 'description': 'Hills'},
        'overlays': <String, Object>{
          'entries': <Object>[
            <String, Object>{'directory': 'newer', 'min_format': <int>[129, 0], 'max_format': 200},
            <String, Object>{'directory': 'older', 'formats': <String, Object>{'min_inclusive': 15, 'max_inclusive': 71}},
          ],
        },
      },
      'data/hills/worldgen/feature/blob.json': oreJson('minecraft:tuff', size: 4),
      'data/hills/worldgen/placed_feature/blob.json': placedJson('hills:blob'),
      'newer/data/hills/worldgen/feature/blob.json': <String, Object>{
        'type': 'ore', 'size': 40,
        'targets': <Json>[<String, dynamic>{'state': 'minecraft:tuff', 'target': <String, dynamic>{'predicate_type': 'always_true'}}],
      },
      'older/data/hills/worldgen/feature/blob.json': oreJson('minecraft:tuff', size: 5),
      'data/minecraft/worldgen/biome/plains.json': biomeJson(temperature: 0.1, features: <List<String>>[<String>['hills:blob']]),
      'data/hills/worldgen/noise_settings/hills.json': <String, Object>{'sea_level': 63},
      'data/hills/structure/hut.nbt': _pixel,
      'data/hills/function/tick.mcfunction': 'say hi',
    }), vanilla: _vanilla);
    expect(pack.mods.map((ModContent mod) => (mod.id, mod.name, mod.source)), <(String, String, ModSource)>[
      ('hills', 'Hills', ModSource.datapack),
      ('minecraft', 'Minecraft', ModSource.datapack),
    ]);
    final ModFeature blob = pack.mods.first.land.features['hills:blob']!;
    expect((blob.type, blob.config['size']), ('minecraft:ore', 40));
    expect(blob.biomes, <String>['minecraft:plains']);
    expect(pack.mods.last.land.biomes['minecraft:plains']!.temperature, 0.1);
    expect(pack.data.keys, containsAll(<String>['data/hills/worldgen/noise_settings/hills.json', 'data/hills/structure/hut.nbt']));
    expect(pack.data.keys, isNot(contains(endsWith('.mcfunction'))));
  });

  test('a datapack for an older game keeps its format and its overlays', () async {
    final ModJar pack = await readModJar(jarOf(<String, Object>{
      'pack.mcmeta': <String, Object>{
        'pack': <String, Object>{'pack_format': 48, 'supported_formats': <String, Object>{'min_inclusive': 48, 'max_inclusive': 121}},
        'overlays': <String, Object>{
          'entries': <Object>[
            <String, Object>{'directory': 'New_1.21', 'formats': <int>[100, 121]},
            <String, Object>{'directory': 'next', 'min_format': 129, 'max_format': 999},
          ],
        },
        'filter': <String, Object>{'block': <Object>[<String, Object>{'namespace': 'minecraft', 'path': 'worldgen/structure/.*'}, <String, Object>{'path': 'x'}]},
      },
      'data/hills/worldgen/biome/a.json': biomeJson(temperature: 0.1),
      'New_1.21/data/hills/worldgen/biome/a.json': biomeJson(temperature: 0.2),
      'next/data/hills/worldgen/biome/a.json': biomeJson(temperature: 0.3),
    }), vanilla: _vanilla);
    expect((pack.format, pack.game), (121, null));
    expect(pack.mods.single.land.biomes['hills:a']!.temperature, 0.2);
    expect(pack.filter, <PackFilter>[(namespace: 'minecraft', path: 'worldgen/structure/.*'), (namespace: null, path: 'x')]);
    expect((await readModJar(jarOf(<String, Object>{'pack.mcmeta': '{"pack": {"min_format": 130, "max_format": [140, 2]}}'}), vanilla: _vanilla)).format, 129);
  });

  test('a mod names the game it is written for', () async {
    Future<String?> fabric(Object minecraft) async => (await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'a', 'depends': <String, Object>{'minecraft': minecraft}},
      'pack.mcmeta': '{"pack": {"pack_format": 15}}',
    }))).game;
    Future<String?> neoForge(Map<String, String> needs) async => (await readModJar(jarOf(<String, Object>{
      'META-INF/neoforge.mods.toml': <String>[
        '[[mods]]', 'modId = "a"',
        for (final MapEntry<String, String> each in needs.entries) '[[dependencies."a"]]\nmodId = "${each.key}"\nversionRange = "${each.value}"',
      ].join('\n'),
    }))).game;
    expect(await fabric('1.20.1'), '1.20.1');
    final ModJar forge = await readModJar(jarOf(<String, Object>{
      'META-INF/mods.toml': '[[mods]]\nmodId="hills"\n[[dependencies.hills]]\nmodId="minecraft"\nversionRange="[1.20.1]"',
      'data/hills/tags/blocks/rock.json': '{"values":["minecraft:stone"]}',
    }));
    expect(forge.game, '1.20.1');
    expect(forge.data, contains('data/hills/tags/blocks/rock.json'));
    expect(await fabric('26.4.1'), '26.4.1');
    expect(await fabric('>=1.21.4- <1.21.6'), '1.21.4');
    expect(await fabric('~26.2'), '26.2');
    expect(await fabric(<String>['1.21.10', '1.21.9']), '1.21.9');
    expect(await fabric('<1.21'), isNull);
    expect(await fabric('*'), isNull);
    expect(await neoForge(<String, String>{'neoforge': '[21.1.219,)', 'minecraft': '[1.21.1]'}), '1.21.1');
    expect(await neoForge(<String, String>{'minecraft': '[26.1,26.2)'}), '26.1');
    expect(await neoForge(<String, String>{'neoforge': '[26.4,)'}), '26.4');
    expect(await neoForge(<String, String>{'neoforge': '[26.1.2.75,)'}), '26.1.2');
    expect(await neoForge(<String, String>{'neoforge': '[21.1.219,)'}), '1.21.1');
    expect(await neoForge(<String, String>{'neoforge': '[21.0.10,)'}), '1.21');
    expect(await neoForge(<String, String>{'minecraft': '(,1.21]'}), isNull);
    expect((await readModJar(jarOf(<String, Object>{'fabric.mod.json': '{"id": "a"}', 'pack.mcmeta': '{"pack": {"pack_format": 15}}'}))).format, isNull);
  });

  test('mods have biome modifiers of their own, and their own kinds of features', () async {
    final ModJar jar = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'farm'},
      'data/farm/worldgen/configured_feature/carrots.json': <String, Object>{
        'type': 'farm:wild_crop',
        'config': <String, Object>{
          'primary_feature': <String, Object>{
            'feature': <String, Object>{
              'type': 'minecraft:simple_block',
              'config': <String, Object>{'to_place': <String, Object>{'state': <String, Object>{'Name': 'farm:carrots'}}},
            },
            'placement': <Object>[<String, Object>{'type': 'block_predicate_filter', 'predicate': <String, Object>{'blocks': 'minecraft:dirt'}}],
          },
        },
      },
      'data/farm/worldgen/placed_feature/carrots.json': placedJson('farm:carrots'),
      'data/farm/neoforge/biome_modifier/carrots.json': <String, Object>{
        'type': 'farm:add_features_by_filter',
        'allowed_biomes': '#minecraft:is_overworld',
        'denied_biomes': <String>['minecraft:swamp'],
        'min_temperature': 0.75,
        'features': 'farm:carrots',
        'step': 'vegetal_decoration',
      },
    }), vanilla: _vanilla);
    final ModFeature carrots = jar.mods.single.land.features['farm:carrots']!;
    expect((carrots.type, carrots.kind), ('farm:wild_crop', ModFeatureKind.plant));
    expect(carrots.biomes, <String>['minecraft:plains']);
    expect(carrots.blocks, <String>['farm:carrots']);
    expect(jar.id, 'farm');
  });

  test('a datapack that only shapes the ground is one too', () async {
    final ModJar jar = await readModJar(jarOf(<String, Object>{
      'Cliffs-main/pack.mcmeta': '{"pack": {}}',
      'Cliffs-main/data/cliffs/worldgen/density_function/a.json': '0.5',
      'Cliffs-main/data/cliffs/worldgen/noise_settings/b.json': '{}',
    }), vanilla: _vanilla);
    expect(jar.mods.map((ModContent mod) => (mod.id, mod.land.features.length)), <(String, int)>[('cliffs', 0)]);
    expect(jar.data.keys, contains('data/cliffs/worldgen/density_function/a.json'));
    expect(jar.id, 'cliffs');
  });

  test('damaged and hostile files leave the rest alone', () async {
    final Map<String, Object> files = _fabric()
      ..['assets/tin/blockstates/broken.json'] = '{"variants": '
      ..['assets/tin/blockstates/list.json'] = '[1]'
      ..['data/tin/worldgen/placed_feature/broken.json'] = 'no'
      ..['data/tin/worldgen/placed_feature/deep.json'] = '${'[' * 5000}${']' * 5000}'
      ..['data/tin/worldgen/placed_feature/loop.json'] = <String, Object>{'feature': 'tin:loop', 'placement': <Json>[]}
      ..['data/tin/worldgen/configured_feature/loop.json'] = <String, Object>{
        'type': 'minecraft:random_selector', 'default': 'tin:loop', 'features': <Object>['tin:loop'],
      }
      ..['data/tin/tags/worldgen/biome/a.json'] = <String, Object>{'values': <String>['#tin:b', 'tin:tin_hills']}
      ..['data/tin/tags/worldgen/biome/b.json'] = <String, Object>{'values': <String>['#tin:a']}
      ..['assets/tin/../../outside.json'] = '{}'
      ..['/data/tin/worldgen/biome/root.json'] = biomeJson()
      ..['META-INF/jars/broken.jar'] = 'not a jar';
    final ModJar jar = await readModJar(jarOf(files), vanilla: _vanilla);
    final ModContent tin = jar.mods.single;
    expect(tin.blocks.keys, <String>['tin:tin_fence', 'tin:tin_lamp', 'tin:tin_ore']);
    expect(tin.land.features.keys, <String>['tin:loop', 'tin:tin_ore', 'tin:tin_tree']);
    expect(tin.land.biomes['tin:tin_hills']!.tags, containsAll(<String>['tin:a', 'tin:b']));
    expect(tin.land.biomes, hasLength(1));
  });

  test('a feature that would grow without end stays small', () async {
    final Map<String, Object> files = <String, Object>{'pack.mcmeta': '{}'};
    for (int i = 0; i < 40; i++) {
      files['data/bomb/worldgen/feature/f$i.json'] = <String, Object>{
        'type': 'sequence',
        'features': <String>[for (int k = 0; k < 4; k++) i == 39 ? 'minecraft:oak' : 'bomb:f${i + 1}'],
      };
    }
    files['data/bomb/worldgen/placed_feature/start.json'] = <String, Object>{'feature': 'bomb:f0', 'placement': <Json>[]};
    final ModJar jar = await readModJar(jarOf(files), vanilla: _vanilla);
    expect(jsonEncode(jar.mods.single.land.features['bomb:start']!.config).length, lessThan(1 << 21));
  });

  test('says so when the file is no archive', () async {
    await expectLater(readModJar(utf8.encode('hello')), throwsFormatException);
    expect((await readModJar(jarOf(<String, Object>{'a.txt': 'a'}))).mods, isEmpty);
  });
}

Map<String, Object> _nested() => <String, Object>{
  'META-INF/neoforge.mods.toml': '''
modLoader = "javafml" # a loader
[[dependencies.copper]]
modId = "neoforge"
[[mods]]
description = \'\'\'
[[mods]]
modId = "not_me"
\'\'\'
modId="copper"
  version = "\${file.jarVersion}"
displayName = "Copper 'n' More"
[[dependencies.copper]]
modId = "minecraft"
''',
  'META-INF/MANIFEST.MF': 'Manifest-Version: 1.0\r\nImplementation-Version: 4.0\r\n .1\r\n',
  'META-INF/jarjar/tin.jar': jarOf(_fabric()),
  'assets/copper/models/item/wire.json': <String, Object>{'textures': <String, Object>{'layer0': 'copper:item/wire'}},
  'assets/copper/models/item/wire_part.json': <String, Object>{},
  'assets/copper/lang/en_us.json': <String, Object>{'item.copper.wire': 'Wire'},
  'data/copper/worldgen/configured_feature/ore.json': oreJson('copper:ore'),
  'data/copper/worldgen/placed_feature/ore.json': placedJson('copper:ore'),
  'data/copper/worldgen/placed_feature/shrub.json': placedJson('minecraft:oak'),
  'data/copper/neoforge/biome_modifier/ores.json': <String, Object>{
    'type': 'neoforge:add_features', 'biomes': '#c:is_overworld', 'features': <String>['copper:ore'], 'step': 'underground_ores',
  },
  'data/copper/forge/biome_modifier/shrub.json': <String, Object>{
    'type': 'forge:add_features',
    'biomes': <String, Object>{
      'type': 'forge:and',
      'values': <Object>['#minecraft:is_overworld', <String, Object>{'type': 'forge:not', 'value': <String>['minecraft:forest', 'tin:tin_hills']}],
    },
    'features': 'copper:shrub', 'step': 'vegetal_decoration',
  },
};

String _facts(ModContent mod) => jsonEncode(<Object>[
  mod.id, mod.name, mod.version, mod.source.name, mod.blocks, mod.items, mod.entities, mod.titles, mod.land.blockTags,
  <Object>[for (final ModBiome biome in mod.land.biomes.values) <Object>[biome.key, biome.features, biome.definition, biome.tags.toList()]],
  <Object>[for (final ModFeature each in mod.land.features.values) <Object>[each.key, each.type, each.config, each.placement, each.kind.name, each.biomes, each.blocks]],
  <Object>[for (final ModStructure each in mod.land.structures.values) <Object>[each.key, each.type, each.biomes]],
]);
