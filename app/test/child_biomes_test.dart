import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final PackNoise noise = smoothNoise();
  final Pack plain = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills'
        ..caves = false
        ..rivers = false
        ..landShare = 1)
      .build();
  final String home = plain.files.keys.firstWhere((String path) => path.startsWith('biomes/'));
  Json layer(String block) => <String, dynamic>{
        'minHeight': 3,
        'maxHeight': 3,
        'palette': <Json>[
          <String, dynamic>{'block': 'minecraft:$block'},
        ],
      };
  final Pack nested = plain
      .write(home, <String, dynamic>{...plain.read(home), 'children': <String>['grove'], 'childShrinkFactor': 4})
      .write('biomes/grove.json', <String, dynamic>{
        ...plain.read(home),
        'name': 'Grove',
        'children': <String>['glade'],
        // Every biome reads the same noise, so the same factor would leave no grove.
        'childShrinkFactor': 9,
        'layers': <Json>[layer('gold_block')],
      })
      .write('biomes/glade.json', <String, dynamic>{...plain.read(home), 'name': 'Glade', 'layers': <Json>[layer('diamond_block')]});
  Map<String, double> shares(WorldMap map) => <String, double>{for (final Share share in map.shares) share.subject.path: share.fraction};
  MapRequest around(String layer) => MapRequest(layer, size: 512, scale: 2, water: false, borders: false);

  test('land is divided into the children of its biome and their children', () async {
    final Map<String, double> found = shares(await mapOf(nested, 7, around('BIOME')));
    expect(found[home], inInclusiveRange(.3, .7));
    expect(found['biomes/grove.json'], inInclusiveRange(.1, .4));
    expect(found['biomes/glade.json'], inInclusiveRange(.1, .4));
  });

  test('the map of one region leaves out the biomes of the others', () async {
    final Json dimension = plain.read(plain.dimension);
    final Pack pack = plain
        .write('biomes/glade.json', plain.read(home))
        .write('regions/west.json', <String, dynamic>{'landBiomes': <String>['glade'], 'seaBiomes': <String>['glade'], 'shoreBiomes': <String>['glade']})
        .write(plain.dimension, <String, dynamic>{...dimension, 'regions': <Object?>[...dimension['regions'] as List<dynamic>, 'west']});
    final MapRequest west = MapRequest('BIOME', size: 512, scale: 2, water: false, borders: false, region: 'west');
    expect(shares(await mapOf(pack, 7, around('BIOME'))), hasLength(2));
    expect(shares(await mapOf(pack, 7, west)).keys, <String>['biomes/glade.json']);
  });

  test('the views of one pool show the biomes that the region lists', () async {
    expect(shares(await mapOf(nested, 7, around('BIOME_LAND'))).keys, <String>[home]);
    expect(shares(await mapOf(nested, 7, around('BIOME'))), hasLength(3));
  });

  test('the 3D world lays the layers of the children', () async {
    final RegionVolume volume = await estimateRegion((pack: nested, seed: 7, x: 0, z: 0), () => true, noise: noise);
    final Set<String> tops = <String>{};
    for (int x = 0; x < 512; x += 16) {
      for (int z = 0; z < 512; z += 16) {
        int y = volume.floor + volume.height - 1;
        while (volume.block(x, z, y) == 'minecraft:air') {
          y--;
        }
        tops.add(volume.block(x, z, y));
      }
    }
    expect(tops, containsAll(<String>['minecraft:gold_block', 'minecraft:diamond_block']));
  });

  group('load views', () {
    Json place(num density, num chance) => <String, dynamic>{'place': <String>['tree'], 'density': density, 'chance': chance};
    Json grow(num chance, int stack) => <String, dynamic>{'chance': chance, 'stackMax': stack, 'palette': <Json>[]};
    final Json region = plain.read(plain.files.keys.firstWhere((String path) => path.startsWith('regions/')));
    Pack pair(Json first, Json second) => plain
        .write(home, <String, dynamic>{...plain.read(home), ...first})
        .write('biomes/other.json', <String, dynamic>{'name': 'Other', ...second})
        .write(plain.files.keys.firstWhere((String path) => path.startsWith('regions/')), <String, dynamic>{
      ...region,
      'landBiomes': <String>[...(region['landBiomes'] as List<dynamic>).cast<String>(), 'other'],
    });
    Future<Map<String, int>> colors(Pack pack, String layer) async {
      final WorldMap map = await mapOf(pack, 7, MapRequest(layer, size: 512, scale: 8, borders: false, shading: false));
      return <String, int>{
        for (int i = 0; i < 512 * 512; i += 37) map.at(i % 512, i ~/ 512)!.path: map.image.pixels().rgba[i] & 0xffffff,
      };
    }

    int distance(int a, int b) => <int>[0, 8, 16].map((int shift) => ((a >> shift & 255) - (b >> shift & 255)).abs()).reduce(math.max);

    test('objects count with their density and their chance', () async {
      final List<Json> many = <Json>[for (int i = 0; i < 9; i++) place(1, .01)];
      final Map<String, int> found = await colors(pair(<String, dynamic>{'objects': many}, <String, dynamic>{'objects': <Json>[place(6, .5)]}), 'OBJECT_LOAD');
      final Map<String, int> none = await colors(pair(<String, dynamic>{'objects': <Json>[]}, <String, dynamic>{'objects': <Json>[place(1, 1)]}), 'OBJECT_LOAD');
      expect(found['biomes/other.json'], none['biomes/other.json'], reason: 'the heaviest biome');
      expect(distance(found[home]!, none[home]!), lessThan(12), reason: 'nine rare entries');
    });

    test('recipes count like objects', () async {
      Json grown(num density, num chance) => <String, dynamic>{'proceduralObjects': <String, dynamic>{'recipes': <Json>[place(density, chance)]}};
      final Map<String, int> found = await colors(
          pair(<String, dynamic>{'objects': <Json>[place(1, .5)], ...grown(3, .5)}, <String, dynamic>{'objects': <Json>[], ...grown(4, 1)}), 'OBJECT_LOAD');
      final Map<String, int> same = await colors(
          pair(<String, dynamic>{'objects': <Json>[place(2, 1)]}, <String, dynamic>{'objects': <Json>[place(4, 1)]}), 'OBJECT_LOAD');
      expect(found, same);
    });

    test('decorators count with their chance and their height', () async {
      final Map<String, int> found = await colors(
          pair(<String, dynamic>{'decorators': <Json>[grow(.5, 1)]}, <String, dynamic>{'decorators': <Json>[grow(.25, 4)]}), 'DECORATOR_LOAD');
      final Map<String, int> even = await colors(
          pair(<String, dynamic>{'layers': <Json>[layer('stone')]}, <String, dynamic>{'layers': <Json>[layer('stone'), layer('dirt')]}), 'LAYER_LOAD');
      expect(found, even, reason: 'one is half of the other in both');
    });

    test('a pack without objects has one plain colour', () async {
      expect((await colors(pair(<String, dynamic>{'objects': <Json>[]}, const <String, dynamic>{}), 'OBJECT_LOAD')).values.toSet(), hasLength(1));
    });
  });
}
