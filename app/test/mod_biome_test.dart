import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_builds.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_pack.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';
import 'mod_fixture.dart';

Json _noise(String key) => <String, dynamic>{'type': 'minecraft:noise', 'noise': key, 'xz_scale': .25, 'y_scale': 0};
Json _box(String biome, double from, double to) => <String, dynamic>{
  'biome': biome,
  'parameters': <String, dynamic>{
    for (final String each in <String>['humidity', 'continentalness', 'erosion', 'weirdness']) each: <double>[-2, 2],
    'temperature': <double>[from, to],
    'depth': 0,
    'offset': 0,
  },
};

/// A datapack whose overworld is half `a:hills`, half `a:woods`, with a bit of `a:rare` in the woods.
Map<String, Object> _files() {
  final Map<String, Object> files = groundPack(
    sequence(<Object>[
      when(isBiome('a:hills'), when(depth(0), sequence(<Object>[
        when(noiseRange('minecraft:patch', 0, endless), when(above(100), blockRule('minecraft:red_sand'))),
        blockRule('minecraft:sand'),
      ]))),
      when(depth(0), blockRule('minecraft:podzol')),
    ]),
    source: <String, dynamic>{
      'type': 'minecraft:multi_noise',
      'biomes': <Json>[_box('a:hills', -2, 0), _box('a:woods', 0, .4), _box('a:rare', .4, 2)],
    },
  );
  (files['data/minecraft/worldgen/noise_settings/overworld.json']! as Json)['noise_router'] = <String, dynamic>{
    'temperature': _noise('a:patch'), 'vegetation': 0, 'continents': 0, 'erosion': 0, 'ridges': 0,
    'depth': <String, dynamic>{
      'type': 'minecraft:gradient', 'axis': 'y', 'from_coordinate': -64, 'to_coordinate': 320, 'from_value': 1.1, 'to_value': -1.9,
    },
  };
  return <String, Object>{
    ...files,
    'data/minecraft/worldgen/noise/patch.json': <String, dynamic>{'firstOctave': -5, 'amplitudes': <double>[1]},
    'data/a/worldgen/biome/hills.json': biomeJson(features: <List<String>>[<String>['a:frost']], temperature: 0),
    'data/a/worldgen/biome/woods.json': biomeJson(),
    'data/a/worldgen/biome/rare.json': biomeJson(),
    'data/a/worldgen/placed_feature/frost.json': <String, dynamic>{
      'feature': <String, dynamic>{'type': 'minecraft:freeze_top_layer'}, 'placement': <Object>[],
    },
  };
}

Json _biome(String derivative, {int? rarity}) => <String, dynamic>{
  'name': derivative,
  'derivative': derivative,
  'rarity': ?rarity,
  'slab': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:oak_slab'}]},
  'layers': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]}],
  'decorators': <Json>[<String, dynamic>{'chance': 0.5, 'palette': <Json>[<String, dynamic>{'block': 'minecraft:fern'}]}],
};

Pack _pack({String near = 'minecraft:plains'}) {
  final Map<String, Object> files = <String, Object>{
    'dimensions/home.json': <String, dynamic>{
      'name': 'Home', 'dimensionHeight': <String, dynamic>{'min': -64, 'max': 320}, 'regions': <String>['green', 'far'],
    },
    'regions/green.json': <String, dynamic>{'name': 'Green', 'landBiomes': <String>['plains'], 'shoreBiomes': <String>['beach']},
    'regions/far.json': <String, dynamic>{
      'name': 'Far', 'landBiomes': <Json>[<String, dynamic>{'biome': 'dry', 'weight': 200}, <String, dynamic>{'biome': 'wet', 'weight': 300}, <String, dynamic>{'biome': 'big', 'weight': 900}],
    },
    'biomes/plains.json': _biome('minecraft:plains', rarity: 2),
    'biomes/beach.json': _biome('minecraft:beach'),
    'biomes/dry.json': _biome(near, rarity: 2),
    'biomes/wet.json': _biome('minecraft:plains', rarity: 2),
    'biomes/big.json': _biome('minecraft:plains', rarity: 2),
  };
  return Pack('home', <String, Uint8List>{for (final MapEntry<String, Object> each in files.entries) each.key: encodeDocument(each.value)});
}

void main() {
  late final ModJar jar;
  late final ModContent mod;
  setUpAll(() async {
    jar = await readModJar(jarOf(_files()));
    mod = jar.mods.firstWhere((ModContent each) => each.id == 'a');
  });
  ModPack of(Pack pack) => ModPack(pack, mod);
  ModBuild build(String key, [Pack? pack]) => buildMod(ModPart.biome, key, jar, pack: pack ?? _pack());
  ModBiomeSpot spot(String region, String basis) => ModBiomeSpot('regions/$region.json', 'landBiomes', 'biomes/$basis.json');

  test('a biome knows how much land it has', () {
    final ModClimate climate = mod.land.biomes['a:hills']!.climate!;
    expect(climate.place, GroundPlace.land);
    expect(climate.share, closeTo(0.5, 0.05));
    expect(climate.beside, contains('a:woods'));
  });

  test('its build holds the ground and what the ground names', () {
    final ModBuild made = build('a:hills');
    expect(of(_pack()).bakes(ModPart.biome, 'a:hills'), isTrue);
    expect(made.refusal, isNull);
    final Json ground = made.files['biomes/a/hills.json']! as Json;
    expect(ground.keys, <String>['layers']);
    expect(ground.toString(), allOf(contains('red_sand'), contains('expression')));
    expect(made.files.keys.where((String file) => file.startsWith('expressions/a/hills/')), isNotEmpty);
    expect((made.list, made.entries.length), ('decorators', 1));
  });

  test('it takes the land of its place, and its own ground', () {
    final Pack pack = _pack(), next = of(pack).take(ModPart.biome, 'a:hills', build('a:hills'), spots: <ModBiomeSpot>[spot('green', 'plains'), spot('far', 'dry')]);
    final Json biome = next.read('biomes/a/hills.json');
    expect(biome['layers'].toString(), contains('red_sand'));
    expect(biome.containsKey('slab'), isFalse);
    final List<dynamic> decorators = biome['decorators'] as List<dynamic>;
    expect(<bool>[for (final Object? each in decorators) '$each'.contains('snow')], <bool>[false, true]);
    expect(next.read('regions/green.json')['landBiomes'], <String>['plains', 'a/hills']);
    expect((next.read('regions/far.json')['landBiomes'] as List<dynamic>).last, <String, dynamic>{'biome': 'a/hills', 'weight': 300});
    final Pack back = of(next).removeBiome('a:hills');
    expect(back.files.keys.toSet(), pack.files.keys.toSet());
    expect(back.read('regions/far.json'), pack.read('regions/far.json'));
    expect(of(next).without().files.keys.toSet(), pack.files.keys.toSet());
  });

  test('without a word it goes to the best place', () {
    final Pack next = of(_pack()).take(ModPart.biome, 'a:woods', build('a:woods'));
    expect(of(next).biome('a:woods'), hasLength(1));
  });

  test('what is rare in the original is rare in the pack', () {
    final ModClimate climate = mod.land.biomes['a:rare']!.climate!;
    expect(climate.usual / climate.share, greaterThan(1.5));
    final Pack next = of(_pack()).take(ModPart.biome, 'a:rare', build('a:rare'), spots: <ModBiomeSpot>[spot('far', 'big')]);
    expect(next.read('biomes/a/rare.json')['rarity'], rarityOf(climate, <int>[2, 2, 2]));
  });

  test('it goes to the region that has its neighbours', () {
    expect(of(_pack()).spots('a:hills').first.region, 'regions/green.json');
    expect(of(_pack(near: 'a:woods')).spots('a:hills').first.region, 'regions/far.json');
  });

  test('a ground that nobody can read leaves the land of the place', () async {
    final ModJar coded = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, dynamic>{'id': 'b', 'name': 'B', 'version': '1'},
      'data/b/worldgen/biome/glade.json': biomeJson(),
    }));
    final ModPack uses = ModPack(_pack(), coded.mods.single);
    final ModBuild made = buildMod(ModPart.biome, 'b:glade', coded, pack: uses.pack);
    expect(coded.mods.single.land.biomes['b:glade']!.climate, isNull);
    expect(made.refusal, isNull);
    expect(made.notes, isNotEmpty);
    final Json biome = uses.take(ModPart.biome, 'b:glade', made, spots: <ModBiomeSpot>[spot('green', 'plains')]).read('biomes/b/glade.json');
    expect(biome['layers'], _biome('minecraft:plains')['layers']);
    expect(biome, contains('slab'));
    expect(biome['rarity'], 2);
  });
}
