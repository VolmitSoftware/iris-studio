import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'object_fixture.dart' show biome, model;
import 'smooth_iris.dart';

typedef _Column = ({int x, int z, int top, List<String> blocks});

void main() {
  final PackNoise noise = smoothNoise();
  final Pack skylands = (Creation(Foundation.skylands)
        ..key = 'sky'
        ..name = 'Sky')
      .build()
      .write('objects/test.iob', model);
  final Json starter = skylands.read(biome);
  final Json usual = (starter['floatingChildBiomes'] as List<dynamic>).single as Json;

  Pack sky(Json entry, [Json extra = const <String, dynamic>{}]) => skylands.write(biome, <String, dynamic>{
        ...starter,
        'decorators': <Json>[],
        'floatingChildBiomes': <Json>[<String, dynamic>{...usual, ...entry}],
        ...extra,
      });
  Future<RegionVolume> draw(Pack pack) => estimateRegion((pack: pack, seed: 1337, x: 0, z: 0), () => true, noise: noise);

  /// The blocks from the highest one down to the first gap, on every fourth block both ways.
  List<_Column> islands(RegionVolume area, {int above = 0}) {
    final List<_Column> found = <_Column>[];
    for (int z = 0; z < 512; z += 4) {
      for (int x = 0; x < 512; x += 4) {
        int y = area.floor + area.height - 1;
        while (y > above && area.block(x, z, y) == 'minecraft:air') {
          y--;
        }
        if (y <= above) continue;
        final int top = y;
        final List<String> blocks = <String>[];
        for (; area.block(x, z, y) != 'minecraft:air'; y--) {
          blocks.add(area.block(x, z, y).split(':').last);
        }
        found.add((x: x, z: z, top: top, blocks: blocks));
      }
    }
    return found;
  }

  Json flat(int y, [Json more = const <String, dynamic>{}]) => <String, dynamic>{
        'minHeightAboveSurface': y,
        'maxHeightAboveSurface': y,
        'topShapeMode': 'FLAT',
        'maxTopHeight': 0,
        'bottomDepthMin': 9,
        'bottomDepthMax': 9,
        ...more,
      };

  test('islands float between their two heights', () async {
    final int low = usual['minHeightAboveSurface'] as int, high = usual['maxHeightAboveSurface'] as int;
    final List<_Column> found = islands(await draw(sky(<String, dynamic>{})), above: 100);
    expect(found.length, greaterThan(1500));
    expect(found.every((_Column column) => column.top >= low), isTrue);
    final List<_Column> raised =
        islands(await draw(sky(<String, dynamic>{'minHeightAboveSurface': low + 60, 'maxHeightAboveSurface': high + 60})), above: 100);
    expect(raised, hasLength(found.length));
    for (int i = 0; i < found.length; i += 50) {
      expect(raised[i].top, found[i].top + 60);
    }
  });

  test('a footprint that only Iris can sample takes the usual one', () async {
    final Pack pack = sky(const <String, dynamic>{
      'footprintStyle': <String, dynamic>{'expression': 'engine'},
    }).write('expressions/engine.json', <String, dynamic>{
      'expression': 'h * 0.01',
      'variables': <Json>[<String, dynamic>{'name': 'h', 'engineValue': 'MAXIMUM_HEIGHT'}],
    });
    expect(islands(await draw(pack), above: 100), isNotEmpty);
  });

  test('a higher threshold leaves less land in the sky', () async {
    int last = 16385;
    for (final double threshold in <double>[0, .35, .5, .65, 1]) {
      final int here = islands(await draw(sky(<String, dynamic>{'footprintThreshold': threshold})), above: 100).length;
      expect(here, lessThan(last), reason: '$threshold');
      last = here;
    }
    expect(last, 0);
  });

  test('the edge tapers over its width, and the bottom has its depth', () async {
    Future<Map<int, int>> depths(int width) async {
      final Map<int, int> count = <int, int>{};
      for (final _Column column in islands(await draw(sky(flat(200, <String, dynamic>{'edgeTaperWidth': width}))), above: 100)) {
        count[column.blocks.length] = (count[column.blocks.length] ?? 0) + 1;
        expect(column.top, 200);
      }
      return count;
    }

    final Map<int, int> sharp = await depths(2), soft = await depths(30);
    expect(sharp.keys.reduce((int a, int b) => a > b ? a : b), 10, reason: 'nine blocks below its middle');
    expect(sharp[10]!, greaterThan(soft[10] ?? 0));
    expect((soft[2] ?? 0) + (soft[3] ?? 0), greaterThan((sharp[2] ?? 0) + (sharp[3] ?? 0)));
  });

  test('the top follows the generators of the biome, up to its limit', () async {
    final List<_Column> hilly = islands(
        await draw(sky(<String, dynamic>{...flat(180), 'topShapeMode': 'BIOME', 'maxTopHeight': 12, 'edgeTaperWidth': 2}, <String, dynamic>{
          'generators': <Json>[<String, dynamic>{'generator': ((starter['generators'] as List<dynamic>).first as Json)['generator'], 'min': 0, 'max': 40}],
        })),
        above: 110);
    final Set<int> tops = <int>{for (final _Column column in hilly) column.top};
    expect(tops.reduce((int a, int b) => a > b ? a : b), 192);
    expect(tops.length, greaterThan(5));
  });

  test('the layers of the biome lie on top, and the bottom has its own palette', () async {
    Json layer(String block, int thick) => <String, dynamic>{
          'minHeight': thick,
          'maxHeight': thick,
          'palette': <Json>[<String, dynamic>{'block': 'minecraft:$block'}],
        };
    final Json layers = <String, dynamic>{'layers': <Json>[layer('snow_block', 1), layer('dirt', 2), layer('tuff', 1)]};
    Future<List<String>> thickest(Json entry) async => islands(await draw(sky(flat(200, entry), layers)), above: 100)
        .firstWhere((_Column column) => column.blocks.length == 10)
        .blocks;
    expect(await thickest(<String, dynamic>{}), <String>['snow_block', 'dirt', 'dirt', for (int i = 0; i < 7; i++) 'tuff']);
    expect(await thickest(<String, dynamic>{'bottomPaletteMode': 'MIRROR_TOP'}),
        <String>['snow_block', 'dirt', 'dirt', 'tuff', 'tuff', 'tuff', 'tuff', 'dirt', 'dirt', 'snow_block']);
    expect(
        await thickest(<String, dynamic>{'bottomPaletteMode': 'CUSTOM', 'bottomPalette': <Json>[layer('basalt', 2), layer('calcite', 1)]}),
        <String>['snow_block', 'dirt', 'dirt', 'tuff', 'tuff', 'calcite', 'calcite', 'calcite', 'basalt', 'basalt']);
  });

  test('plants, objects and recipes of the biome stand on the islands', () async {
    final Json extra = <String, dynamic>{
      'decorators': <Json>[<String, dynamic>{'chance': 1, 'palette': <Json>[<String, dynamic>{'block': 'minecraft:poppy'}]}],
      'proceduralObjects': <String, dynamic>{
        'recipes': <Json>[<String, dynamic>{'place': <String>['procedural/slab'], 'chance': 1, 'density': 2}],
      },
      'objects': <Json>[<String, dynamic>{'place': <String>['test'], 'chance': 1, 'density': 3}],
    };
    int count(RegionVolume area, String block) {
      int found = 0;
      for (int z = 0; z < 512; z++) {
        for (int x = 0; x < 512; x++) {
          if (area.block(x, z, 201).contains(block)) found++;
        }
      }
      return found;
    }

    Pack planted(Json entry) => sky(entry, extra).write('procedural/slab.json', <String, dynamic>{
          'materials': <Json>[<String, dynamic>{'role': 'wall', 'block': 'minecraft:tuff'}],
          'parts': <Json>[<String, dynamic>{'role': 'wall', 'box': <String, dynamic>{'width': 3, 'height': 2, 'depth': 3}}],
        });
    final RegionVolume grown = await draw(planted(flat(200)));
    expect(count(grown, 'poppy'), greaterThan(50000));
    expect(count(grown, 'oak_stairs'), greaterThan(1000));
    expect(count(grown, 'tuff'), greaterThan(1000));
    final RegionVolume bare = await draw(planted(flat(200, <String, dynamic>{'inheritDecorators': false, 'inheritObjects': false})));
    expect(count(bare, 'poppy') + count(bare, 'oak_stairs') + count(bare, 'tuff'), 0);
    final Pack undecorated = planted(flat(200));
    final RegionVolume still = await draw(undecorated.write(undecorated.dimension, <String, dynamic>{...undecorated.read(undecorated.dimension), 'decorate': false}));
    expect(count(still, 'poppy'), greaterThan(50000), reason: 'Decorate only stops plants on the land');
  });

  test('entries share the sky by their rarity, or lie over each other when merged', () async {
    Json entry(String block, int y, {int rarity = 1}) => <String, dynamic>{...usual, ...flat(y), 'biome': block, 'rarity': rarity, 'footprintThreshold': .3};
    Pack two(int rarity, {bool merged = false}) {
      Json den(String block) => <String, dynamic>{
            'name': block,
            'layers': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:$block'}]}],
          };
      return skylands
          .write('biomes/tuff.json', den('tuff'))
          .write('biomes/calcite.json', den('calcite'))
          .write(biome, <String, dynamic>{
            ...starter,
            'decorators': <Json>[],
            'mergeFloatingChildBiomes': merged,
            'floatingChildBiomes': <Json>[entry('tuff', 160), entry('calcite', 220, rarity: rarity)],
          });
    }

    (int, int, int) share(RegionVolume area) {
      int low = 0, high = 0, both = 0;
      for (int z = 0; z < 512; z += 4) {
        for (int x = 0; x < 512; x += 4) {
          final bool tuff = area.block(x, z, 160).endsWith('tuff'), calcite = area.block(x, z, 220).endsWith('calcite');
          if (tuff) low++;
          if (calcite) high++;
          if (tuff && calcite) both++;
        }
      }
      return (low, high, both);
    }

    final (int low, int high, int both) = share(await draw(two(1)));
    expect(low, greaterThan(1000));
    expect(high, greaterThan(1000));
    expect(both, 0);
    final (int often, int seldom, int _) = share(await draw(two(6)));
    expect(often, greaterThan(3 * seldom));
    final (int _, int _, int stacked) = share(await draw(two(1, merged: true)));
    expect(stacked, greaterThan(3000));
  });
}
