import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/cave_look.dart';
import 'package:iris_studio/cave_scene.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_values.dart' show IrisCrevasses;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

Json _blocks(String key) => <String, dynamic>{
      'palette': <Json>[
        <String, dynamic>{'block': 'minecraft:$key'},
      ],
    };

void main() {
  final Pack hills = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills'
        ..caves = true
        ..rivers = true)
      .build();
  Pack pack(Json den) => hills
      .write('regions/starter.json', <String, dynamic>{
        ...hills.read('regions/starter.json'),
        'caveBiomes': <String>['den'],
      })
      .write('biomes/den.json', <String, dynamic>{
        'name': 'Den',
        'caves': <String>['halls'],
        'children': <String>['room'],
        'layers': <Json>[_blocks('mud')],
        ...den,
      })
      .write('biomes/room.json', <String, dynamic>{'name': 'Room'});
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final PackNoise noise = smoothNoise();
  Set<String> blocks(CaveScene scene) => <String>{for (final int id in scene.blocks) scene.palette[id].split('[').first};

  test('cave biomes and their rooms are found through the regions', () {
    final ResourceIndex index = PackInspector(schemas).index(pack(const <String, dynamic>{}));
    expect(index.caveBiomes, <String>{'biomes/den.json', 'biomes/room.json'});
    expect(biomesUsing(index, 'caves/halls.json'), <String>['den']);
    expect(homeOf(index, 'den'), (biome: 'den', region: 'starter'));
  });

  test('caves and ceiling or wall decorators are looked at under ground, the rest is not', () async {
    final Pack source = pack(const <String, dynamic>{})
        .write('snippet/decorator/lichen.json', <String, dynamic>{'partOf': 'WALL', 'chance': 1, ..._blocks('glow_lichen')})
        .write('snippet/decorator/flower.json', <String, dynamic>{..._blocks('poppy')});
    expect(CaveLook.of(source, 'caves/halls.json')!.cave, 'caves/halls.json');
    final CaveLook wall = CaveLook.of(source, 'snippet/decorator/lichen.json')!;
    expect(wall.cave, isNull);
    expect(blocks(await wall.job(smoothSketches(), 7).result), contains('minecraft:glow_lichen'));
    expect(CaveLook.of(source, 'snippet/decorator/flower.json'), isNull);
    expect(CaveLook.of(source, 'biomes/den.json'), isNull);
  });

  test('the stage always has the pool and the crevasse of a biome unless it has none', () async {
    Future<CaveScene> stage(num density, num chance, {int seed = 7, Json crack = const <String, dynamic>{}}) async => (await CaveBuild.of(
          pack(<String, dynamic>{
            'hydrologyPolicy': <String, dynamic>{
              'cavePools': <String, dynamic>{'density': density, 'cut': 1, 'rim': _blocks('calcite')},
              'crevasses': <String, dynamic>{'chance': chance, 'lid': _blocks('brittle_ice'), ...crack},
            },
          }),
          noise,
          seed,
          null,
          () => true,
          home: (biome: 'den', region: 'starter'),
        )).dress();
    for (final double chance in <double>[.01, 1]) {
      expect(blocks(await stage(chance, chance)), containsAll(<String>['minecraft:water', 'minecraft:calcite', 'minecraft:brittle_ice']));
    }
    final Json largest = <String, dynamic>{
      'length': <int>[IrisCrevasses.MAX_LENGTH, IrisCrevasses.MAX_LENGTH],
      'width': <int>[IrisCrevasses.MAX_WIDTH, IrisCrevasses.MAX_WIDTH],
      'depth': <int>[IrisCrevasses.MAX_DEPTH, IrisCrevasses.MAX_DEPTH],
    };
    for (final int seed in <int>[1, 7, 1337]) {
      expect(blocks(await stage(1, 1, seed: seed, crack: largest)), contains('minecraft:brittle_ice'), reason: 'seed $seed');
    }
    final Set<String> dry = blocks(await stage(0, 0));
    expect(dry, contains('minecraft:mud'));
    expect(dry.intersection(<String>{'minecraft:water', 'minecraft:calcite', 'minecraft:brittle_ice'}), isEmpty);
  });

  test('every cave growth is made of blocks that Minecraft has', () {
    final Registries registries = schemas.values.registries;
    for (final MapEntry<String, Json>(key: String name, value: Json row) in caveGrowth.entries) {
      for (final Json block in (row['palette'] as List<Json>)) {
        expect(registries.has('block', '${block['block']}'), isTrue, reason: name);
      }
      expect(const <String?>['CEILING', 'WALL', null], contains(row['partOf']), reason: name);
    }
  });
}
