import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_builds.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_home.dart' show BiomeRole, PackHome;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_pack.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

/// A mod with an ore, a plant, a tree and two biomes. The key of one biome is that of a plant.
Future<ModJar> tinMod() => readModJar(jarOf(<String, Object>{
  'fabric.mod.json': <String, Object>{'id': 'tin', 'name': 'Tin', 'version': '1'},
  'assets/tin/blockstates/tin_ore.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{}}},
  'assets/tin/blockstates/tin_bush.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{}}},
  'data/minecraft/tags/block/stone_ore_replaceables.json': stoneTag,
  'data/minecraft/tags/worldgen/biome/is_forest.json': <String, Object>{'values': <String>['tin:tin_wood']},
  'data/tin/worldgen/biome/tin_wood.json': biomeJson(temperature: 0.7, downfall: 0.8, features: <List<String>>[
    ...List<List<String>>.filled(6, const <String>[]), <String>['tin:tin_ore'], <String>[], <String>[], <String>['tin:trees', 'tin:tin_bush', 'tin:moor'],
  ]),
  'data/tin/worldgen/biome/moor.json': biomeJson(temperature: 0.2, downfall: 0.9, features: <List<String>>[
    ...List<List<String>>.filled(9, const <String>[]), <String>['tin:moor'],
  ]),
  'data/tin/worldgen/structure/hut.json': <String, Object>{
    'type': 'minecraft:jigsaw', 'start_pool': 'tin:hut', 'biomes': <String>['tin:tin_wood'], 'step': 'surface_structures',
  },
  'data/tin/worldgen/placed_feature/tin_ore.json': placedJson(oreJson('tin:tin_ore')),
  'data/tin/worldgen/placed_feature/loose_ore.json': placedJson(oreJson('tin:tin_ore', size: 3)),
  'data/tin/worldgen/placed_feature/tin_bush.json': _plant('tin:tin_bush'),
  'data/tin/worldgen/placed_feature/sapling.json': _plant('minecraft:poppy'),
  'data/tin/worldgen/placed_feature/moor.json': _plant('minecraft:fern'),
  'data/tin/worldgen/placed_feature/trees.json': <String, Object>{
    'feature': <String, Object>{'type': 'minecraft:tree', 'config': <String, Object>{}},
    'placement': _onGround(3),
  },
}));

List<Json> _onGround(int count) => <Json>[
  <String, dynamic>{'type': 'minecraft:count', 'count': count},
  <String, dynamic>{'type': 'minecraft:in_square'},
  <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'WORLD_SURFACE_WG'},
  <String, dynamic>{'type': 'minecraft:biome'},
];

Json _plant(String block) => <String, dynamic>{
  'feature': <String, dynamic>{
    'type': 'minecraft:simple_block',
    'config': <String, dynamic>{
      'to_place': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': <String, dynamic>{'Name': block}},
    },
  },
  'placement': _onGround(8),
};

Pack packOf([Map<String, Object> more = const <String, Object>{}]) {
  final Map<String, Object> files = <String, Object>{
    'dimensions/home.json': <String, dynamic>{
      'name': 'Home',
      'dimensionHeight': <String, dynamic>{'min': -64, 'max': 320},
      'regions': <String>['green', 'cold'],
    },
    'regions/green.json': <String, dynamic>{
      'name': 'Green',
      'landBiomes': <String>['forest', 'plains'],
      'caveBiomes': <Json>[<String, dynamic>{'biome': 'cave', 'weight': 3}],
    },
    'regions/cold.json': <String, dynamic>{'name': 'Cold', 'landBiomes': <String>['ice']},
    'biomes/forest.json': _biome('forest', <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]),
    'biomes/plains.json': _biome('plains', <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]),
    'biomes/ice.json': _biome('snowy_plains', <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]),
    'biomes/cave.json': _biome('dripstone_caves', <Json>[<String, dynamic>{'block': 'minecraft:stone', 'weight': 4}]),
    'loot/chest.json': <String, dynamic>{'name': 'Chest', 'loot': <Json>[<String, dynamic>{'type': 'minecraft:stick'}]},
    ...more,
  };
  return Pack('home', <String, Uint8List>{
    for (final MapEntry<String, Object> each in files.entries)
      each.key: each.value is Uint8List ? each.value as Uint8List : encodeDocument(each.value),
  });
}

Json _biome(String derivative, List<Json> palette) => <String, dynamic>{
  'name': derivative,
  'derivative': 'minecraft:$derivative',
  'layers': <Json>[<String, dynamic>{'palette': palette}],
  'objects': <Json>[<String, dynamic>{'place': <String>['trees/oak']}],
};

late final ModJar jar;
final ModContent tin = jar.mods.firstWhere((ModContent mod) => mod.id == 'tin');
ModPack of(Pack pack) => ModPack(pack, tin);

void same(Pack a, Pack b) {
  expect(a.files.keys.toSet(), b.files.keys.toSet());
  for (final String file in a.files.keys) {
    expect(utf8.decode(a.files[file]!), utf8.decode(b.files[file]!), reason: file);
  }
}

Pack withBiome(Pack pack, [String key = 'tin:tin_wood']) => of(pack).take(ModPart.biome, key, buildMod(ModPart.biome, key, jar, pack: pack));

void main() {
  setUpAll(() async => jar = await tinMod());

  group('features', () {
    test('an ore becomes a deposit of the dimension and the mod keeps its hands off', () {
      final Pack pack = withBiome(packOf()), next = of(pack).setFeature('tin:tin_ore', ModUse.iris);
      expect(of(pack).feature('tin:tin_ore'), ModUse.mod);
      expect(of(next).feature('tin:tin_ore'), ModUse.iris);
      expect(of(next).fileOf(ModPart.feature, 'tin:tin_ore'), 'snippet/deposit/tin/tin_ore.json');
      expect(jsonDecode(utf8.decode(next.files['snippet/deposit/tin/tin_ore.json']!)), <Json>[
        <String, dynamic>{
          'minHeight': 24,
          'maxHeight': 124,
          'heightDistribution': 'UNIFORM',
          'surfaceClearance': 0,
          'placementScope': 'FULL_HEIGHT',
          'minPerChunk': 10,
          'maxPerChunk': 10,
          'minSize': 8,
          'maxSize': 8,
          'shape': 'VANILLA_ELLIPSOID',
          'replaceableBlocks': <String>['minecraft:granite', 'minecraft:stone'],
          'palette': <Json>[<String, dynamic>{'block': 'tin:tin_ore'}],
          'includedBiomes': <String>['tin:tin_wood'],
        },
      ]);
      expect(next.read(next.dimension)['deposits'], <String>['snippet/deposit/tin/tin_ore']);
      expect(next.read(next.dimension)['importedFeatures'], <String, dynamic>{'disabledExact': <String>['tin:tin_ore']});
    });

    test('an ore that nobody told the biomes of comes everywhere', () {
      final Pack next = of(packOf()).setFeature('tin:loose_ore', ModUse.iris);
      expect((jsonDecode(utf8.decode(next.files['snippet/deposit/tin/loose_ore.json']!)) as List<dynamic>).single, isNot(contains('includedBiomes')));
    });

    test('a plant goes into the biomes that have it', () {
      final Pack pack = withBiome(packOf()), next = of(pack).setFeature('tin:tin_bush', ModUse.iris);
      expect(next.read('biomes/tin/tin_wood.json')['decorators'], <String>['snippet/decorator/tin/tin_bush']);
      expect(next.read('biomes/forest.json'), pack.read('biomes/forest.json'));
      final Json decorator = (jsonDecode(utf8.decode(next.files['snippet/decorator/tin/tin_bush.json']!)) as List<dynamic>).single as Json;
      expect(decorator['palette'], <Json>[<String, dynamic>{'block': 'tin:tin_bush'}]);
      expect(decorator['chance'], closeTo(1 - exp(-8 * exp(-3 * 20 / 256) / 256), 1e-6));
    });

    test('a feature needs one of its biomes, or biomes that the user names', () {
      final ModPack bare = of(packOf());
      expect(bare.refusal(ModPart.feature, 'tin:tin_bush'), isNull);
      final ModNeed need = bare.need(ModPart.feature, 'tin:tin_bush')!;
      expect(need.biomes, <String>['tin:tin_wood']);
      expect(need.roles, <BiomeRole>{BiomeRole.land, BiomeRole.shore});
      expect(of(withBiome(packOf())).need(ModPart.feature, 'tin:tin_bush'), isNull);
      same(bare.setFeature('tin:tin_bush', ModUse.iris), packOf());
      final ModBuild build = buildMod(ModPart.feature, 'tin:tin_bush', jar, pack: packOf());
      final Pack next = bare.take(ModPart.feature, 'tin:tin_bush', build, places: <String>['ice', 'gone']);
      expect(next.read('biomes/ice.json')['decorators'], <String>['snippet/decorator/tin/tin_bush']);
      expect(next.read('biomes/forest.json').containsKey('decorators'), isFalse);
      same(of(next).setFeature('tin:tin_bush', ModUse.mod), packOf());
    });

    test('an ore for named biomes stays out of the others', () {
      final Pack pack = packOf();
      final Pack next = of(pack).take(ModPart.feature, 'tin:tin_ore', buildMod(ModPart.feature, 'tin:tin_ore', jar, pack: pack), places: <String>['ice']);
      final List<dynamic> deposits = jsonDecode(utf8.decode(next.files['snippet/deposit/tin/tin_ore.json']!)) as List<dynamic>;
      expect(deposits.single['includedBiomes'], <String>['ice']);
    });

    test('a feature that no biome has only lacks a place', () {
      final ModPack uses = of(withBiome(packOf()));
      expect(uses.refusal(ModPart.feature, 'tin:sapling'), isNull);
      expect(uses.need(ModPart.feature, 'tin:sapling')!.biomes, isEmpty);
    });

    test('off and back leaves the pack as it was', () {
      final Pack pack = withBiome(packOf());
      for (final String key in <String>['tin:tin_ore', 'tin:tin_bush', 'tin:trees']) {
        final Pack off = of(pack).setFeature(key, ModUse.off);
        expect(of(off).feature(key), ModUse.off);
        same(of(off).setFeature(key, ModUse.mod), pack);
      }
    });

    test('any way through the uses ends where its last step says', () {
      final Random random = Random(5);
      const List<String> keys = <String>['tin:tin_ore', 'tin:tin_bush', 'tin:moor', 'tin:loose_ore'];
      final Pack start = withBiome(packOf());
      Pack pack = start;
      final Map<String, ModUse> uses = <String, ModUse>{for (final String key in keys) key: ModUse.mod};
      for (int i = 0; i < 300; i++) {
        final String key = keys[random.nextInt(keys.length)];
        pack = of(pack).setFeature(key, uses[key] = ModUse.values[random.nextInt(3)]);
        for (final String each in keys) {
          expect(of(pack).feature(each), uses[each]);
        }
      }
      for (final String key in keys) {
        pack = of(pack).setFeature(key, ModUse.mod);
      }
      same(pack, start);
    });

    test('switching one on where all mods are off keeps the others off', () {
      final Pack pack = packOf(<String, Object>{
        'dimensions/home.json': <String, dynamic>{'regions': <String>['green'], 'importedFeatures': <String, dynamic>{'mods': false}},
      });
      expect(of(pack).feature('tin:tin_ore'), ModUse.off);
      final Pack next = of(pack).setFeature('tin:tin_ore', ModUse.mod);
      expect(of(next).feature('tin:tin_ore'), ModUse.mod);
      expect(of(next).feature('tin:tin_bush'), ModUse.off);
      expect(next.read(next.dimension)['importedFeatures'], containsPair('mods', true));
    });

    test('an entry for a family is taken apart for one of it', () {
      final Pack pack = packOf(<String, Object>{
        'dimensions/home.json': <String, dynamic>{'regions': <String>['green'], 'importedFeatures': <String, dynamic>{'disabled': <String>['tin:tin']}},
      });
      expect(of(pack).feature('tin:tin_ore'), ModUse.off);
      expect(of(pack).feature('tin:moor'), ModUse.mod);
      final Pack next = of(pack).setFeature('tin:tin_ore', ModUse.mod);
      expect(of(next).feature('tin:tin_ore'), ModUse.mod);
      expect(of(next).feature('tin:tin_bush'), ModUse.off);
    });
  });

  group('builds', () {
    test('the same input gives the same build, and it goes into a pack that changed meanwhile', () {
      final Pack pack = withBiome(packOf());
      ModBuild build() => buildMod(ModPart.feature, 'tin:tin_bush', jar, pack: pack);
      expect(jsonEncode(build().entries), jsonEncode(build().entries));
      final Pack edited = pack.write('regions/cold.json', <String, dynamic>{'name': 'Colder', 'landBiomes': <String>['ice']});
      final Pack next = of(edited).take(ModPart.feature, 'tin:tin_bush', build());
      expect(next.read('regions/cold.json')['name'], 'Colder');
      expect(of(next).feature('tin:tin_bush'), ModUse.iris);
    });

    test('nothing happens without the mod, the entry or a build', () {
      final Pack pack = withBiome(packOf());
      expect(of(pack).take(ModPart.feature, 'tin:gone', const ModBuild(list: 'deposits', entries: <Json>[<String, dynamic>{}])), same_(pack));
      expect(of(pack).take(ModPart.feature, 'tin:tin_ore', const ModBuild(refusal: 'No')), same_(pack));
      expect(buildMod(ModPart.feature, 'tin:gone', jar, pack: pack).refusal, isNotNull);
    });

    test('files that two features share go with the last one', () {
      final Pack pack = withBiome(packOf());
      ModBuild rock(String object) => ModBuild(
        files: <String, Object>{'objects/tin/$object.iob': _rock, 'objects/tin/shared.iob': _rock},
        entries: <Json>[
          <String, dynamic>{'place': <String>['tin/$object', 'tin/shared']},
        ],
        list: 'objects',
      );
      Pack next = of(pack).take(ModPart.feature, 'tin:trees', rock('a'));
      next = of(next).take(ModPart.feature, 'tin:tin_bush', rock('b'));
      expect(next.files.keys, containsAll(<String>['objects/tin/a.iob', 'objects/tin/b.iob', 'objects/tin/shared.iob']));
      next = of(next).setFeature('tin:trees', ModUse.mod);
      expect(next.files.keys, containsAll(<String>['objects/tin/b.iob', 'objects/tin/shared.iob']));
      expect(next.files.keys, isNot(contains('objects/tin/a.iob')));
      same(of(next).setFeature('tin:tin_bush', ModUse.mod), pack);
    });
  });

  group('structures', () {
    const ModBuild hut = ModBuild(
      files: <String, Object>{'structures/tin/hut.json': <String, dynamic>{'pieces': <Object>[]}},
      entries: <Json>[<String, dynamic>{'structures': <String>['tin/hut']}],
      list: 'structures',
    );

    test('go into the biomes that have them', () {
      final Pack pack = withBiome(packOf());
      expect(of(pack).places(ModPart.structure, 'tin:hut'), <String>['tin/tin_wood']);
      final Pack next = of(pack).take(ModPart.structure, 'tin:hut', hut);
      expect(next.read('biomes/tin/tin_wood.json')['structures'], hut.entries);
      expect(of(next).structure('tin:hut'), ModUse.iris);
      same(of(next).setStructure('tin:hut', ModUse.mod), pack);
    });

    test('go where the user says when the pack has none of their biomes', () {
      final Pack pack = packOf();
      expect(of(pack).places(ModPart.structure, 'tin:hut'), isEmpty);
      expect(of(pack).refusal(ModPart.structure, 'tin:hut'), isNull);
      expect(of(pack).take(ModPart.structure, 'tin:hut', hut), same_(pack));
      final Pack next = of(pack).take(ModPart.structure, 'tin:hut', hut, places: <String>['ice', 'gone']);
      expect(next.read('biomes/ice.json')['structures'], hut.entries);
      expect(next.read('biomes/forest.json').containsKey('structures'), isFalse);
      same(of(next).setStructure('tin:hut', ModUse.mod), pack);
    });
  });

  test('caves and islands use the biomes that their settings name', () {
    final Json grove = _biome('forest', <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]);
    final PackHome home = PackHome(packOf(<String, Object>{
      'dimensions/home.json': <String, dynamic>{
        'name': 'Home', 'regions': <String>['green'],
        'carving': <Json>[<String, dynamic>{'biome': 'basin'}],
        'subterrainFeatures': <Json>[<String, dynamic>{'biome': 'hall', 'childBiome': 'nook'}],
      },
      'caves/frost.json': <String, dynamic>{'biome': 'frost', 'cavern': <String, dynamic>{'pillars': <String, dynamic>{'biome': 'pillar'}}},
      'biomes/plains.json': <String, dynamic>{...grove, 'floatingChildBiomes': <Json>[<String, dynamic>{'biome': 'isle', 'carving': 'gap'}]},
      'biomes/isle.json': <String, dynamic>{...grove, 'children': <String>['peak']},
      for (final String key in <String>['basin', 'hall', 'nook', 'frost', 'pillar', 'gap', 'peak', 'spare']) 'biomes/$key.json': grove,
    }));
    for (final String key in <String>['basin', 'hall', 'nook', 'frost', 'pillar', 'gap']) {
      expect(home.roles[key], <BiomeRole>{BiomeRole.cave}, reason: key);
    }
    expect(home.roles['isle'], <BiomeRole>{BiomeRole.land});
    expect(home.roles['peak'], <BiomeRole>{BiomeRole.land});
    expect(home.roles['spare'], isEmpty);
    expect(home.islands, <String>{'isle', 'peak'});
  });

  group('biomes', () {
    test('a biome goes beside the one that it is like', () {
      final ModBiomeSpot best = ModPack(packOf(), tin, vanilla: vanilla).spots('tin:tin_wood').first;
      expect((best.region, best.list, best.basis), ('regions/green.json', 'landBiomes', 'biomes/forest.json'));
      final ModBiomeSpot cold = ModPack(packOf(), tin, vanilla: vanilla).spots('tin:moor').first;
      expect(cold.region, 'regions/cold.json');
    });

    test('it takes the ground of its basis, and trees only from the mod', () {
      final Pack next = withBiome(packOf());
      expect(next.read('regions/green.json')['landBiomes'], <String>['forest', 'plains', 'tin/tin_wood']);
      final Json biome = next.read('biomes/tin/tin_wood.json');
      expect(biome, containsPair('name', 'Tin Wood'));
      expect(biome, containsPair('derivative', 'tin:tin_wood'));
      expect(biome, isNot(contains('objects')));
      expect(biome['layers'], isNotEmpty);
      expect(of(next).biome('tin:tin_wood').single.region, 'regions/green.json');
      expect(of(next).fileOf(ModPart.biome, 'tin:tin_wood'), 'biomes/tin/tin_wood.json');
    });

    test('it does not take the custom biome of its basis along', () {
      const Json custom = <String, dynamic>{'customDerivitives': <Json>[<String, dynamic>{'id': 'oak_forest'}]};
      final Pack start = packOf(), pack = start.write('biomes/forest.json', <String, dynamic>{...start.read('biomes/forest.json'), ...custom});
      final Pack next = withBiome(pack);
      expect(next.read('biomes/tin/tin_wood.json'), isNot(contains('customDerivitives')));
      expect(next.files['biomes/forest.json'], pack.files['biomes/forest.json']);
    });

    test('a second region shares the file, and removing it leaves nothing', () {
      final Pack pack = packOf(), one = withBiome(pack), two = withBiome(one);
      expect(of(two).biome('tin:tin_wood').length, 2);
      expect(two.files.length, one.files.length);
      same(of(two).removeBiome('tin:tin_wood'), pack);
    });

    test('a biome that comes later gets what Iris places in it', () {
      Pack pack = of(withBiome(packOf())).setFeature('tin:moor', ModUse.iris);
      pack = withBiome(pack, 'tin:moor');
      expect(pack.read('biomes/tin/moor.json')['decorators'], <String>['snippet/decorator/tin/moor']);
      expect(of(pack).feature('tin:moor'), ModUse.iris);
      expect(of(pack).fileOf(ModPart.biome, 'tin:moor'), 'biomes/tin/moor.json');
      expect(of(pack).fileOf(ModPart.feature, 'tin:moor'), 'snippet/decorator/tin/moor.json');
      expect(of(of(pack).removeBiome('tin:moor')).feature('tin:moor'), ModUse.iris);
    });
  });

  group('without', () {
    test('everything that the pack took goes again', () {
      final Pack start = packOf();
      Pack pack = withBiome(withBiome(start), 'tin:moor');
      for (final String key in tin.land.features.keys) {
        pack = of(pack).setFeature(key, ModUse.iris);
      }
      pack = of(pack).setFeature('tin:trees', ModUse.off);
      pack = of(pack).mix('tin:tin_ore', of(pack).holding('minecraft:stone'), 0.3);
      pack = of(pack).addLoot('tin:tin_ingot', const <String>['loot/chest.json'], rarity: 3, least: 1, most: 4);
      final List<ModTrace> traces = of(pack).traces();
      expect(<String>{for (final ModTrace trace in traces) if (trace.only) trace.file}, <String>{
        'biomes/tin/tin_wood.json', 'biomes/tin/moor.json', 'snippet/deposit/tin/tin_ore.json', 'snippet/deposit/tin/loose_ore.json',
        'snippet/decorator/tin/tin_bush.json', 'snippet/decorator/tin/moor.json',
      });
      expect(traces.where((ModTrace trace) => trace.id == 'tin:moor').map((ModTrace trace) => trace.part).toSet(), <ModPart>{ModPart.biome, ModPart.feature});
      same(of(pack).without(), start);
      expect(of(start).traces(), isEmpty);
    });

    test('what the pack itself held back stays held back', () async {
      final ModJar game = await readModJar(jarOf(<String, Object>{
        'pack.mcmeta': <String, Object>{'pack': <String, Object>{'description': 'Rocks', 'pack_format': 129}},
        'data/minecraft/tags/block/stone_ore_replaceables.json': stoneTag,
        'data/minecraft/worldgen/placed_feature/rock.json': placedJson(oreJson('minecraft:gravel')),
      }));
      ModPack here(Pack pack) => ModPack(pack, game.mods.singleWhere((ModContent each) => each.id == 'minecraft'));
      const List<String> held = <String>['minecraft:lake', 'minecraft:rock', 'minecraft:geode'];
      final Pack start = packOf(<String, Object>{
        'dimensions/home.json': <String, dynamic>{'regions': <String>['green'], 'importedFeatures': <String, dynamic>{'enabled': true, 'disabledExact': held}},
      });
      List<Object?> exact(Pack pack) => (pack.read(pack.dimension)['importedFeatures'] as Json)['disabledExact'] as List<Object?>;
      final Pack iris = here(start).setFeature('minecraft:rock', ModUse.iris);
      expect(here(iris).feature('minecraft:rock'), ModUse.iris);
      same(here(iris).without(), start);
      same(here(iris).setFeature('minecraft:rock', ModUse.off), start);
      expect(exact(here(iris).setFeature('minecraft:rock', ModUse.iris)), exact(iris));
      expect(exact(here(iris).setFeature('minecraft:rock', ModUse.mod)), <String>['minecraft:lake', 'minecraft:geode']);
      same(here(start).setFeature('minecraft:rock', ModUse.off), start);
    });

    test('an owner that has nothing else goes along', () {
      final Pack start = packOf();
      final Json biome = start.read('biomes/plains.json');
      final Pack pack = packOf(<String, Object>{
        'entities/golem.json': <String, dynamic>{'type': 'tin:golem'},
        'spawners/golems.json': <String, dynamic>{'spawns': <Json>[<String, dynamic>{'entity': 'golem'}]},
        'spawners/both.json': <String, dynamic>{'spawns': <Json>[<String, dynamic>{'entity': 'golem'}, <String, dynamic>{'entity': 'pig'}]},
        'loot/tins.json': <String, dynamic>{'loot': <Json>[<String, dynamic>{'type': 'tin:tin_ingot'}]},
        'biomes/plains.json': <String, dynamic>{
          ...biome,
          'entitySpawners': <String>['golems', 'both'],
          'loot': <String, dynamic>{'tables': <String>['tins']},
          'decorators': <Json>[
            <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'tin:tin_bush'}]},
            <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'tin:tin_bush'}, <String, dynamic>{'block': 'minecraft:fern'}]},
            <String, dynamic>{'whitelist': <Json>[<String, dynamic>{'block': 'tin:tin_ore'}], 'palette': <Json>[<String, dynamic>{'block': 'minecraft:fern'}]},
          ],
        },
        'biomes/forest.json': <String, dynamic>{...start.read('biomes/forest.json'), 'derivative': 'tin:tin_wood', 'vanillaDerivative': 'minecraft:forest'},
      });
      final Pack next = of(pack).without();
      expect(next.files.keys.toSet(), <String>{...start.files.keys, 'spawners/both.json'});
      expect(next.read('spawners/both.json')['spawns'], <Json>[<String, dynamic>{'entity': 'pig'}]);
      expect(next.read('biomes/plains.json'), <String, dynamic>{
        ...biome,
        'entitySpawners': <String>['both'],
        'decorators': <Json>[
          <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:fern'}]},
        ],
      });
      expect(next.read('biomes/forest.json')['derivative'], 'minecraft:forest');
    });

    test('objects with blocks of the mod go with their references', () {
      final Uint8List tins = encodeFixedObject(1, 1, 1, const <Voxel>[(x: 0, y: 0, z: 0, block: 'tin:tin_ore')]);
      final Pack start = packOf(<String, Object>{'objects/trees/oak.iob': _rock});
      final Pack pack = start.write('objects/tins.iob', tins).write('biomes/forest.json', <String, dynamic>{
        ...start.read('biomes/forest.json'),
        'objects': <Json>[
          <String, dynamic>{'place': <String>['trees/oak', 'tins']},
          <String, dynamic>{'place': <String>['tins']},
        ],
      });
      final Pack next = of(pack).without();
      expect(next.files.keys, isNot(contains('objects/tins.iob')));
      expect(next.read('biomes/forest.json')['objects'], <Json>[<String, dynamic>{'place': <String>['trees/oak']}]);
    });
  });
}

final Uint8List _rock = encodeFixedObject(1, 1, 1, const <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]);
Matcher same_(Pack pack) => _Same(pack);

class _Same extends Matcher {
  final Pack pack;
  const _Same(this.pack);
  @override
  bool matches(Object? item, Map<dynamic, dynamic> matchState) => identical(item, pack);
  @override
  Description describe(Description description) => description.add('the same pack');
}

/// Enough of Minecraft to know what the biomes of the pack are like.
final VanillaLand vanilla = VanillaLand(<String, Uint8List>{
  VanillaLand.release: encodeDocument(<String, Object>{'data': 129, 'resource': 104, 'features': <String>[]}),
  for (final MapEntry<String, (double, double)> each in const <String, (double, double)>{
    'forest': (0.7, 0.8), 'plains': (0.8, 0.4), 'snowy_plains': (0.0, 0.5), 'dripstone_caves': (0.8, 0.4),
  }.entries)
    'data/minecraft/worldgen/biome/${each.key}.json': encodeDocument(biomeJson(temperature: each.value.$1, downfall: each.value.$2)),
  'data/minecraft/tags/worldgen/biome/is_forest.json': encodeDocument(<String, Object>{'values': <String>['minecraft:forest']}),
});
