import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'object_fixture.dart' show biome;
import 'smooth_iris.dart';

void main() {
  final PackNoise noise = smoothNoise();

  Pack land({int low = 96, int high = 96, required Json surface, Json world = const <String, dynamic>{}}) {
    final Pack pack = (Creation(Foundation.blank)
          ..key = 'trial'
          ..name = 'Trial'
          ..low = low
          ..high = high
          ..caves = false
          ..flowers = false)
        .build();
    return pack
        .write(biome, <String, dynamic>{...pack.read(biome), 'decorators': <Json>[], ...surface})
        .write(pack.dimension, <String, dynamic>{...pack.read(pack.dimension), ...world});
  }

  Json layer(List<String> blocks, {String style = 'STATIC', double zoom = 5, int min = 1, int max = 1, Json? slope}) => <String, dynamic>{
        'minHeight': min,
        'maxHeight': max,
        'zoom': zoom,
        'style': <String, dynamic>{'style': style},
        'slopeCondition': ?slope,
        'palette': <Json>[for (final String block in blocks) <String, dynamic>{'block': 'minecraft:$block'}],
      };
  Future<RegionVolume> draw(Pack pack) => estimateRegion((pack: pack, seed: 1337, x: 0, z: 0), () => true, noise: noise);
  List<String> column(RegionVolume area, int x, int z) => <String>[
        for (int y = area.floor + area.height - 1; y > area.floor; y--)
          if (area.block(x, z, y) case final String block when block != 'minecraft:air') block.split(':').last,
      ];

  test('patches of a surface follow the noise and the zoom of the layer', () async {
    Future<int> edges(String style, double zoom) async {
      final RegionVolume area = await draw(land(surface: <String, dynamic>{
        'layers': <Json>[layer(<String>['stone', 'dirt'], style: style, zoom: zoom)],
      }));
      int found = 0;
      for (int z = 0; z < 512; z += 8) {
        String last = column(area, 0, z).first;
        for (int x = 1; x < 512; x++) {
          final String here = column(area, x, z).first;
          if (here != last) found++;
          last = here;
        }
      }
      return found;
    }

    expect(await edges('STATIC', 5), greaterThan(10000));
    final int close = await edges('SIMPLEX', 1), wide = await edges('SIMPLEX', 2);
    expect(close, inInclusiveRange(300, 5000));
    expect(wide, inInclusiveRange(close ~/ 8, close ~/ 2));
  });

  test('plants stand in the patches of their style, as often as its low numbers and as thickly as the fill', () async {
    Future<({double share, double beside})> flowers(String style, double chance, {double? fill}) async {
      final RegionVolume area = await draw(land(surface: <String, dynamic>{
        'decorators': <Json>[
          <String, dynamic>{
            'chance': chance,
            'patchFill': ?fill,
            'style': <String, dynamic>{'style': style, 'zoom': .7},
            'palette': <Json>[<String, dynamic>{'block': 'minecraft:poppy'}],
          },
        ],
      }));
      int found = 0, pairs = 0;
      for (int z = 0; z < 512; z += 4) {
        bool last = false;
        for (int x = 0; x < 512; x++) {
          final bool here = column(area, x, z).first == 'poppy';
          if (here) found++;
          if (here && last) pairs++;
          last = here;
        }
      }
      return (share: found / (512 * 128), beside: found == 0 ? 0.0 : pairs / found);
    }

    final ({double beside, double share}) even = await flowers('STATIC', .15);
    expect(even.share, closeTo(.15, .01));
    expect(even.beside, closeTo(.15, .02));
    expect((await flowers('SIMPLEX', .15)).share, lessThan(.03));
    final ({double beside, double share}) loose = await flowers('SIMPLEX', .22), solid = await flowers('SIMPLEX', .22, fill: 1);
    expect(solid.share, inInclusiveRange(.05, .22));
    expect(solid.beside, greaterThan(3 * solid.share));
    expect(loose.share, closeTo(solid.share, .02));
    expect(loose.beside, inExclusiveRange(1.2 * loose.share, .6 * solid.beside));
  });

  test('a layer without a zoom takes the smallest one', () async {
    final RegionVolume area = await draw(land(surface: <String, dynamic>{
      'layers': <Json>[layer(<String>['stone', 'sand'], style: 'SIMPLEX', zoom: 0, max: 3)],
    }));
    expect(column(area, 100, 100), isNotEmpty);
  });

  test('a slope condition leaves its layer out, on flat land and on cliffs', () async {
    final RegionVolume area = await draw(land(low: 70, high: 180, surface: <String, dynamic>{
      'layers': <Json>[
        layer(<String>['snow_block'], slope: <String, dynamic>{'maximumSlope': 1.5}),
        layer(<String>['tuff'], slope: <String, dynamic>{'minimumSlope': 1.5, 'maximumSlope': 99}),
        layer(<String>['dirt'], min: 2, max: 2),
      ],
    }));
    int flat = 0, steep = 0;
    for (int z = 0; z < 500; z += 5) {
      for (int x = 0; x < 500; x += 5) {
        final List<String> here = column(area, x, z);
        final int east = column(area, x + 3, z).length - here.length, south = column(area, x, z + 3).length - here.length;
        final bool gentle = east * east + south * south <= 2.25;
        if (here.first == 'water') continue;
        expect(here.first, gentle ? 'snow_block' : 'tuff');
        expect(here[1], 'dirt');
        gentle ? flat++ : steep++;
      }
    }
    expect(flat, greaterThan(100));
    expect(steep, greaterThan(100));
  });

  test('without a layer for its slope the ground is rock, or the top layer where the pack says so', () async {
    final Json surface = <String, dynamic>{
      'layers': <Json>[layer(<String>['snow_block'], min: 3, max: 3, slope: <String, dynamic>{'minimumSlope': 5})],
    };
    expect(column(await draw(land(surface: surface)), 40, 40).first, 'stone');
    final RegionVolume covered = await draw(land(surface: surface, world: <String, dynamic>{'surfaceLayerFallback': 'TOP_LAYER'}));
    expect(column(covered, 40, 40).take(2), <String>['snow_block', 'stone']);
  });

  test('locked layers keep their height in the world', () async {
    final RegionVolume area = await draw(land(low: 70, high: 110, surface: <String, dynamic>{
      'lockLayers': true,
      'lockLayersMax': 5,
      'layers': <Json>[
        layer(<String>['red_terracotta'], min: 2, max: 2),
        layer(<String>['yellow_terracotta'], min: 3, max: 3),
        layer(<String>['terracotta'], min: 4, max: 4),
      ],
    }));
    final Map<int, Set<String>> bands = <int, Set<String>>{};
    int tall = 0;
    for (int z = 0; z < 512; z += 7) {
      for (int x = 0; x < 512; x += 7) {
        final List<String> here = column(area, x, z).where((String block) => block != 'water').toList();
        expect(here.where((String block) => block.endsWith('terracotta')), hasLength(5));
        for (int depth = 0; depth < 5; depth++) {
          (bands[here.length - depth] ??= <String>{}).add(here[depth]);
        }
        tall = tall < here.length ? here.length : tall;
      }
    }
    expect(bands.length, greaterThan(9));
    expect(bands.values.every((Set<String> blocks) => blocks.length == 1), isTrue);
    expect(bands[tall], isNot(bands[tall - 9 ~/ 2]));
  });
}
