import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_captured.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_kept_land.dart';
import 'package:iris_studio/mod_pack.dart';
import 'package:iris_studio/mod_read.dart';
import 'package:iris_studio/mod_work.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';
import 'mod_fixture.dart';

Uint8List _json(Object value) => utf8.encode(jsonEncode(value));

void main() {
  const String key = 'tinker:mixed';
  // Iris keeps ores and plants in different lists.
  final Uint8List file = jarOf(<String, Object>{
    'fabric.mod.json': <String, Object>{'schemaVersion': 1, 'id': 'tinker', 'version': '1.0'},
    'data/tinker/worldgen/biome/hills.json': biomeJson(features: <List<String>>[<String>[], <String>[key]]),
    'data/tinker/worldgen/placed_feature/mixed.json': placedJson(<String, dynamic>{
      'type': 'minecraft:random_boolean_selector',
      'config': <String, dynamic>{
        'feature_true': <String, dynamic>{'feature': oreJson('tinker:tin_ore'), 'placement': <Object>[]},
        'feature_false': <String, dynamic>{
          'feature': <String, dynamic>{
            'type': 'minecraft:simple_block',
            'config': <String, dynamic>{
              'to_place': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': <String, dynamic>{'Name': 'tinker:fern'}},
            },
          },
          'placement': <Object>[],
        },
      },
    }),
  });
  final Pack pack = Pack('demo', <String, Uint8List>{
    'dimensions/demo.json': _json(<String, dynamic>{'name': 'Demo', 'regions': <String>['plains']}),
    'regions/plains.json': _json(<String, dynamic>{'landBiomes': <String>['tinker/hills']}),
    'biomes/tinker/hills.json': _json(<String, dynamic>{'derivative': 'tinker:hills'}),
  });

  test('a build with entries for several lists is the same after its way through a worker', () async {
    final ModJar jar = await openMod(file, VanillaLand.none);
    final ModBuild here = ModJob(ModPart.feature, key, jar, pack, VanillaLand.none).build();
    expect(here.refusal, isNull);
    expect(here.files.values, contains(isA<List<Json>>()));
    final ModBuild there = modBuild(runJob(modJob(ModPart.feature, key, jar, pack, VanillaLand.none)));
    Map<String, String> taken(ModBuild build) => <String, String>{
      for (final MapEntry<String, Uint8List> file in ModPack(pack, jar.mods.first).take(ModPart.feature, key, build).files.entries)
        file.key: utf8.decode(file.value),
    };
    expect(taken(there), taken(here));
    expect(taken(here).keys, hasLength(greaterThan(pack.files.length)));
  });

  test('the ground of a biome comes from the land of its server, also in a worker', () async {
    final CapturedLand land = CapturedLand(<String, dynamic>{
      'digest': 'a' * 64, 'dimensions': <Object>[<String, dynamic>{'id': 'minecraft:overworld', 'biomes': <Object>['a:hills', 'a:shore', 'tinker:hills'], 'missing': <Object>[]}],
    }, <String, Uint8List>{
      'minecraft:overworld': writeZip(bytesOf(<String, Object>{
        ...groundPack(when(isBiome(<String>['tinker:hills']), blockRule('tinker:slate')), source: <String, dynamic>{'type': 'minecraft:fixed', 'biome': 'tinker:hills'}),
        'data/tinker/worldgen/biome/hills.json': biomeJson(),
      })),
    });
    final ModJar plain = await openMod(file, VanillaLand.none), served = KeptLand(land, const <String, ModClimate>{}).under(plain);
    ModBuild built(ModJar jar) => ModJob(ModPart.biome, 'tinker:hills', jar, pack, VanillaLand.none).build();
    String ground(ModBuild build) => jsonEncode(build.files['biomes/tinker/hills.json']);
    expect(ground(built(served)), contains('tinker:slate'));
    expect(ground(modBuild(runJob(modJob(ModPart.biome, 'tinker:hills', served, pack, VanillaLand.none)))), ground(built(served)));
    expect(ground(built(plain)), isNot(contains('tinker:slate')));
    // Nothing else is made from it, so it stays here.
    expect(modJob(ModPart.feature, key, served, pack, VanillaLand.none).toFiles().keys.where((String each) => each.startsWith('server/')), isEmpty);
  });
}
