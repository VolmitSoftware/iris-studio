import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_builds.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_pack.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

Json _block(String name) => <String, dynamic>{'Name': 'minecraft:$name'};
Json _of(String block) => <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': _block(block)};

/// A ball of stone about seventeen blocks wide.
final Json _ball = <String, dynamic>{
  'type': 'minecraft:geode',
  'config': <String, dynamic>{
    'blocks': <String, dynamic>{
      for (final String layer in const <String>['filling', 'inner_layer', 'alternate_inner_layer', 'middle_layer', 'outer_layer'])
        '${layer}_provider': _of('stone'),
      'inner_placements': <Json>[_block('stone')],
      'cannot_replace': '#minecraft:features_cannot_replace',
      'invalid_blocks': '#minecraft:features_cannot_replace',
    },
    'layers': <String, dynamic>{'filling': 3, 'inner_layer': 5, 'middle_layer': 7, 'outer_layer': 9},
    'crack': <String, dynamic>{'generate_crack_chance': 0},
    'distribution_points': 3,
    'invalid_blocks_threshold': 255,
    'use_potential_placements_chance': 0,
  },
};

Json _placed(Json feature, int count, Json height) => <String, dynamic>{
  'feature': feature,
  'placement': <Json>[
    <String, dynamic>{'type': 'minecraft:count', 'count': count},
    <String, dynamic>{'type': 'minecraft:in_square'},
    height,
  ],
};
Json _plant(String block, String map) => _placed(
  <String, dynamic>{'type': 'minecraft:simple_block', 'config': <String, dynamic>{'to_place': _of(block)}},
  8, <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': map},
);

Pack _pack() {
  Json biome(String derivative) => <String, dynamic>{
    'name': derivative, 'derivative': 'minecraft:$derivative',
    'layers': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]}],
  };
  return Pack('home', <String, Uint8List>{
    for (final MapEntry<String, Json> each in <String, Json>{
      'dimensions/home.json': <String, dynamic>{
        'name': 'Home', 'dimensionHeight': <String, dynamic>{'min': -64, 'max': 320}, 'regions': <String>['green'],
      },
      'regions/green.json': <String, dynamic>{'name': 'Green', 'landBiomes': <String>['plains']},
      'biomes/plains.json': <String, dynamic>{...biome('plains'), 'floatingChildBiomes': <Json>[<String, dynamic>{'biome': 'rock'}]},
      'biomes/rock.json': biome('plains'),
    }.entries)
      each.key: encodeDocument(each.value),
  });
}

void main() {
  late final ModJar jar;
  late final ModContent mod;
  setUpAll(() async {
    jar = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'sky', 'name': 'Sky', 'version': '1'},
      'data/sky/worldgen/biome/isles.json': biomeJson(features: <List<String>>[
        ...List<List<String>>.filled(9, const <String>[]), <String>['sky:balls', 'sky:flower', 'sky:fern'],
      ]),
      'data/sky/worldgen/structure/hut.json': <String, Object>{
        'type': 'minecraft:jigsaw', 'start_pool': 'sky:hut', 'biomes': <String>['sky:isles'], 'step': 'surface_structures',
      },
      'data/sky/worldgen/placed_feature/balls.json': _placed(_ball, 12, <String, dynamic>{
        'type': 'minecraft:height_range', 'height': <String, dynamic>{'absolute': 200},
      }),
      'data/sky/worldgen/placed_feature/flower.json': _plant('poppy', 'WORLD_SURFACE'),
      'data/sky/worldgen/placed_feature/fern.json': _plant('fern', 'WORLD_SURFACE_WG'),
    }));
    mod = jar.mods.single;
  });
  ModPack of(Pack pack) => ModPack(pack, mod);
  Pack grown(Pack pack) => of(pack).take(ModPart.biome, 'sky:isles', buildMod(ModPart.biome, 'sky:isles', jar, pack: pack));
  Pack placed(Pack pack, String key) => of(pack).setFeature(key, ModUse.iris);
  List<Object?> decorators(Pack pack, String biome) => pack.read('biomes/sky/$biome.json')['decorators'] as List<Object?>? ?? const <Object?>[];

  test('the land in the sky of a biome is a biome of its own', () {
    final Pack next = grown(_pack());
    final Json biome = next.read('biomes/sky/isles.json'), above = next.read('biomes/sky/isles/sky.json');
    final Json island = (biome['floatingChildBiomes'] as List<dynamic>).single as Json;
    expect(island, allOf(containsPair('biome', 'sky/isles/sky'), hasLength(greaterThan(1))));
    expect(<Object?>[above['name'], above['derivative']], <Object?>['Isles Islands', 'sky:isles']);
    expect('${above['layers']}', contains('minecraft:stone'));
    expect('${biome['layers']}', contains('minecraft:grass_block'));
  });

  test('each feature is where the original has it', () {
    final Pack after = placed(placed(grown(_pack()), 'sky:flower'), 'sky:fern');
    // Without its biome only the user can say where a feature goes.
    final ModBuild flower = buildMod(ModPart.feature, 'sky:flower', jar, pack: _pack()), fern = buildMod(ModPart.feature, 'sky:fern', jar, pack: _pack());
    final Pack before = of(_pack()).take(ModPart.feature, 'sky:flower', flower, places: <String>['plains']);
    for (final Pack pack in <Pack>[after, grown(of(before).take(ModPart.feature, 'sky:fern', fern, places: <String>['plains']))]) {
      expect(decorators(pack, 'isles/sky'), <String>['snippet/decorator/sky/flower']);
      expect(decorators(pack, 'isles'), contains('snippet/decorator/sky/fern'));
      expect(decorators(pack, 'isles'), isNot(contains('snippet/decorator/sky/flower')));
    }
  });

  test('what the islands are made of is placed by nobody', () {
    final Pack next = grown(_pack());
    expect(of(_pack()).feature('sky:balls'), ModUse.mod);
    expect(of(next).feature('sky:balls'), ModUse.off);
    expect(of(next).refusal(ModPart.feature, 'sky:balls'), 'Its islands are made of it');
    expect(buildMod(ModPart.feature, 'sky:balls', jar, pack: next).refusal, 'Its islands are made of it');
    expect(of(next).feature('sky:flower'), ModUse.mod);
  });

  test('a structure stands below, and nothing stays when the biome goes', () {
    final Pack next = grown(_pack());
    expect(of(next).places(ModPart.structure, 'sky:hut'), <String>['sky/isles']);
    for (final Pack back in <Pack>[of(next).removeBiome('sky:isles'), of(next).without()]) {
      expect(back.files.keys.toSet(), _pack().files.keys.toSet());
      expect(jsonEncode(back.read('dimensions/home.json')), jsonEncode(_pack().read('dimensions/home.json')));
    }
  });
}
