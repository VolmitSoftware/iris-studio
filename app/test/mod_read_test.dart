import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_captured.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_codec.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_files.dart' show PackFilter;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_kept_land.dart';
import 'package:iris_studio/mod_read.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';
import 'mod_fixture.dart';

final VanillaLand _land = VanillaLand(<String, Uint8List>{
  'release.json': utf8.encode('{"data":129,"resource":104,"features":["minecraft:ore"]}'),
  'data/minecraft/tags/block/stone_ore_replaceables.json': utf8.encode(jsonEncode(stoneTag)),
});

final Uint8List _jar = jarOf(<String, Object>{
  'fabric.mod.json': <String, Object>{'id': 'tin', 'name': 'Tin', 'version': '1', 'depends': <String, Object>{'minecraft': '26.4'}},
  'assets/tin/blockstates/tin_ore.json': <String, Object>{'variants': <String, Object>{'lit=true': <String, Object>{}}},
  'data/tin/worldgen/placed_feature/ore.json': placedJson(oreJson('tin:tin_ore')),
  'data/tin/worldgen/biome/hills.json': biomeJson(temperature: 0.5),
});

Json _worldgen() => <String, dynamic>{
  'biomes': <Json>[
    for (final String key in <String>['minecraft:plains', 'tin:hills', 'gem:cave'])
      <String, dynamic>{
        'key': key, 'temperature': 0.2, 'downfall': 0.9, 'hasPrecipitation': false,
        'tags': <String>['minecraft:is_overworld'],
        'featureSteps': <List<String>>[<String>['tin:ore', 'gem:ruby']],
        'definition': <String, dynamic>{'big': 'x' * 100},
      },
  ],
  'placedFeatures': <Json>[
    for (final String key in <String>['tin:ore', 'gem:ruby'])
      <String, dynamic>{
        'key': key, 'configuredFeature': key, 'featureType': 'minecraft:ore',
        'config': oreJson('tin:tin_ore')['config'], 'placement': placedJson('')['placement'],
      },
  ],
  'structures': <Json>[<String, dynamic>{'key': 'gem:mine', 'type': 'minecraft:jigsaw', 'biomes': <String>['gem:cave']}],
  'blockTags': <String, dynamic>{},
};

void main() {
  List<Json> told(ModJar jar) => jar.mods.map(modToJson).toList();

  for (final bool server in <bool>[false, true]) {
    test('a worker answers with what this thread would read${server ? ' from a server' : ''}', () async {
      final ServerLand? land = server ? ServerLand.of(_worldgen(), <String>{'tin'}, format: 129) : null;
      final ModJar here = await openMod(_jar, _land, server: land);
      final ModJar there = modAnswer(await runMod(modRequest(_jar, _land, server: land)));
      expect((there.id, there.format, there.game), ('tin', server ? 129 : null, '26.4'));
      expect((here.id, here.format, here.game), ('tin', server ? 129 : null, '26.4'));
      expect(told(there), told(here));
      expect(there.media.keys, here.media.keys);
      expect(there.data.keys, here.data.keys);
      expect(there.archive, here.archive);
      expect(here.mods.single.source, server ? ModSource.server : ModSource.jar);
      expect(here.mods.single.land.biomes['tin:hills']!.temperature, server ? 0.2 : 0.5);
    });
  }

  test('a server without a catalog leaves the land that the file has', () async {
    final ModJar jar = await openMod(_jar, _land, server: ServerLand.of(const <String, dynamic>{}, <String>{'tin'}, format: 129));
    expect(jar.mods.single.land.biomes['tin:hills']!.temperature, 0.5);
    expect(jar.mods.single.land.features.keys, <String>['tin:ore']);
    expect(jar.mods.single.source, ModSource.server);
  });

  test('a datapack keeps its format and its filter on the way through a worker', () async {
    final Uint8List pack = jarOf(<String, Object>{
      'pack.mcmeta': <String, Object>{
        'pack': <String, Object>{'pack_format': 61, 'description': 'Old'},
        'filter': <String, Object>{'block': <Object>[<String, Object>{'namespace': 'minecraft', 'path': 'worldgen/.*'}]},
      },
      'data/hills/worldgen/biome/green.json': biomeJson(temperature: 0.5),
    });
    final ModJar there = modAnswer(await runMod(modRequest(pack, _land)));
    expect(there.format, 61);
    expect(there.filter, <PackFilter>[(namespace: 'minecraft', path: 'worldgen/.*')]);
  });

  test('a mod gets its own part of the land of a server', () {
    final Json cut = ServerLand.of(_worldgen(), <String>{'tin'}).worldgen;
    List<Object?> keys(String list) => <Object?>[for (final Json each in cut[list] as List<Json>) each['key']];
    expect(keys('placedFeatures'), <String>['tin:ore']);
    expect(keys('structures'), isEmpty);
    expect(keys('biomes'), <String>['minecraft:plains', 'tin:hills', 'gem:cave']);
    expect((cut['biomes'] as List<Json>).map((Json biome) => biome.containsKey('definition')), <bool>[false, true, false]);
  });

  test('a worker tells where the biomes of a server lie', () async {
    final Json shore = <String, dynamic>{
      'biome': 'a:shore',
      'parameters': <String, dynamic>{
        for (final String each in <String>['temperature', 'humidity', 'continentalness', 'erosion', 'weirdness', 'depth', 'offset']) each: 0,
      },
    };
    final CapturedLand land = CapturedLand(<String, dynamic>{
      'digest': 'a' * 64, 'dimensions': <Object>[<String, dynamic>{'id': 'minecraft:overworld', 'biomes': <Object>['a:hills', 'a:shore', 'tinker:hills'], 'missing': <Object>[]}],
    }, <String, Uint8List>{
      'minecraft:overworld': writeZip(bytesOf(groundPack(blockRule('minecraft:sand'), source: <String, dynamic>{
        'type': 'minecraft:multi_noise', 'biomes': <Object>[shore, <String, dynamic>{...shore, 'biome': 'a:hills'}],
      }))),
    });
    final Map<String, Iterable<String>> tags = biomeTags(<String, dynamic>{
      'biomes': <Object>[<String, dynamic>{'key': 'a:shore', 'tags': <Object>['minecraft:is_beach']}],
    }, const <ModContent>[]);
    final Map<String, ModClimate> found = climateAnswer(runClimates(climateRequest(land, tags, _land)));
    expect(climatesToJson(found), climatesToJson(land.climates(vanilla: _land, tags: tags)));
    expect(found['a:shore']!.place, GroundPlace.shore);
  });

  test('the tags of biomes come from the server, and from the mods where it names none', () {
    final List<ModContent> mods = <ModContent>[
      ModContent(
        id: 'a', name: 'A', version: '', source: ModSource.datapack,
        blocks: const <String, Map<String, List<String>>>{}, items: const <String>[], entities: const <String>[], titles: const <String, String>{},
        land: ModLand(
          biomes: <String, ModBiome>{for (final String key in <String>['a:hills', 'a:shore']) key: groundBiome(key, tags: <String>{'a:old'})},
          features: const <String, ModFeature>{}, structures: const <String, ModStructure>{}, blockTags: const <String, List<String>>{},
        ),
      ),
    ];
    expect(biomeTags(<String, dynamic>{'biomes': <Object>[<String, dynamic>{'key': 'a:shore', 'tags': <Object>['a:new']}]}, mods),
        <String, List<String>>{'a:hills': <String>['a:old'], 'a:shore': <String>['a:new']});
    expect(biomeTags(const <String, dynamic>{}, mods).keys, <String>['a:hills', 'a:shore']);
  });

  test('a file that is no archive says so', () {
    expect(openMod(Uint8List(20), _land), throwsFormatException);
  });
}
