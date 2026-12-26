import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/land_ground.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/surface_layers.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final Pack pack = () {
    final Pack plain = (Creation(Foundation.blank)
          ..key = 'trial'
          ..name = 'Trial'
          ..caves = false)
        .build();
    final String region = plain.files.keys.singleWhere((String path) => path.startsWith('regions/'));
    return plain.write(region, <String, dynamic>{'name': 'Borrowed', 'land': <String, dynamic>{'dimension': 'minecraft:the_nether'}});
  }();

  Future<(List<String> outline, List<String> done)> columns(String biome) async {
    final PackNoise noise = smoothNoise();
    await noise.borrow(pack, (String file) async => landFile(<String>[biome]));
    final List<RegionVolume> outlines = <RegionVolume>[];
    final RegionVolume area = await estimateRegion((pack: pack, seed: 1337, x: 0, z: 0), () => true, noise: noise, onLand: outlines.add);
    List<String> column(RegionVolume area) {
      final List<String> runs = <String>[];
      for (int y = area.floor + area.height - 1; y >= area.floor; y--) {
        final String block = area.block(200, 200, y).split(':').last;
        if (runs.lastOrNull != block) runs.add(block);
      }
      return runs;
    }

    return (column(outlines.first), column(area));
  }

  Future<void> expectColumn(String biome, List<String> runs) async {
    final (List<String> outline, List<String> done) = await columns(biome);
    expect(outline, runs, reason: 'outline');
    expect(done, runs, reason: 'estimate');
  }

  test('land from another dimension has its own blocks down to the bottom', () async {
    await expectColumn('minecraft:nether_wastes', <String>['air', 'sand', 'sandstone']);
  });

  test('land below the sea lies under its own fluid', () async {
    await expectColumn('minecraft:lava_ocean', <String>['air', 'lava', 'sand', 'sandstone']);
  });

  test('a biome without ground stays empty', () async {
    await expectColumn('minecraft:the_void', <String>['air']);
  });

  test('a picture asks for a ground away from the edges of its biome', () async {
    final SmoothIris iris = SmoothIris();
    final PackNoise noise = PackNoise(iris);
    await noise.borrow(pack, (String file) async => landFile(<String>['minecraft:desert', 'minecraft:river']));
    // A bank of four columns, a river below the sea with a dry island, and the desert.
    int biome(int u, int v) => u < 100 ? 1 : 0;
    int height(int u, int v) => u < 4 || u >= 40 && u < 80 && v >= 200 && v < 240 ? 70 : u < 100 ? 50 : 80;
    LandGrounds(noise, pack, 1337, const <int, String>{0: 'biomes/minecraft:desert.json', 1: 'biomes/minecraft:river.json'},
        x: 512, z: -512, step: 4, sea: 63, biome: biome, height: height);
    expect(iris.grounds, unorderedEquals(<(int, int)>[(512 + 112, -512 + 12), (512 + 16, -512 + 12), (512 + 52, -512 + 212)]));
  });

  test('a ground keeps its first runs and the one at the bottom', () {
    final LandGround ground = LandGround(<String>['', for (int i = 0; i < 20; i++) ...<String>['b$i', 'b$i']]);
    final List<Json> layers = (ground.biome['layers'] as List<dynamic>).cast<Json>();
    expect(ground.fluid, isEmpty);
    expect(layers, hasLength(SurfaceLayers.most));
    expect(<Object?>[for (final Json layer in layers) (layer['palette'] as List<dynamic>).cast<Json>().single['block']],
        <String>[for (int i = 0; i < 11; i++) 'b$i', 'b19']);
    expect(<Object?>[for (final Json layer in layers.take(11)) layer['maxHeight']], everyElement(2));
  });
}
