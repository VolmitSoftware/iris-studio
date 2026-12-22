import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

void main() {
  test('an upstream threshold separates falls from cascades and riffles', () {
    final water = WaterSketch({});
    final upper = water.column(
      {},
      {'waterfallMinDrop': 4},
      HydrologyFeatures.river,
      2,
      1,
    );
    final lower = water.column(
      {},
      {'waterfallMinDrop': 8},
      HydrologyFeatures.majorRiver,
      3,
      2,
    );
    final lake = water.column({}, {}, HydrologyFeatures.lake, 6, 1);
    expect(dropFeature(upper, lower, 1), lower.feature);
    expect(dropFeature(upper, lower, 2), HydrologyFeatures.cascade);
    expect(dropFeature(upper, lower, 4), HydrologyFeatures.waterfall);
    expect(dropFeature(lower, upper, 4), HydrologyFeatures.cascade);
    expect(dropFeature(upper, lake, 6), lake.feature);
  });

  test(
    'Rivers classifies the falling columns from the same 3D terrain',
    () async {
      final base =
          (Creation(Foundation.blank)
                ..key = 'falls'
                ..name = 'Falls'
                ..scale = .35
                ..low = 8
                ..high = 195
                ..landShare = 1
                ..rivers = true
                ..waterDensity = 1
                ..climateZones = false)
              .build();
      final dim = base.read(base.dimension);
      final pack = base.write(base.dimension, {
        ...dim,
        'decorate': false,
        'hydrology': {
          'enabled': true,
          'density': 1,
          'tiers': [
            // Deliberate changes in inset exercise both thresholds at
            // channel junctions, independent of the surrounding slope.
            for (final tier in riverTiers)
              {
                ...tier,
                'waterfallMinDrop': 4,
                'inset': switch (tier['name']) {
                  'stream' => 1,
                  'river' => 3,
                  _ => 11,
                },
              },
          ],
        },
      });
      const request = MapRequest(
        'RIVER',
        x: 256,
        z: 256,
        scale: 1,
        size: 512,
        shading: false,
        borders: false,
      );
      final noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
      final map = await estimateTerrainMap(
        pack,
        1337,
        request,
        () => true,
        noise: noise,
      );
      final region = await estimateRegion(
        (pack: pack, seed: 1337, x: 0, z: 0),
        () => true,
        noise: noise,
      );
      final seen = <String, int>{};
      for (var z = 0; z < 512; z++) {
        for (var x = 0; x < 512; x++) {
          final kind = map.at(x, z)?.path;
          if (kind != 'water/cascade' && kind != 'water/waterfall') continue;
          int count = 0;
          for (
            int y = region.floor + region.height - 1;
            y >= region.floor;
            y--
          ) {
            final block = region.block(x, z, y);
            if (block == 'minecraft:air') continue;
            if (block != 'minecraft:water[level=8]') break;
            count++;
          }
          if (count < 2 || (kind == 'water/waterfall') != (count >= 4)) {
            fail('Wrong $kind at $x $z with $count falling water blocks');
          }
          seen.update(kind!, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      expect(seen.keys, unorderedEquals(['water/cascade', 'water/waterfall']));
      final dry = pack.write(pack.dimension, {
        ...pack.read(pack.dimension),
        'disabledComponents': ['RIVER_HYDROLOGY'],
      });
      final noFalls = await estimateTerrainMap(
        dry,
        1337,
        request,
        () => true,
        noise: noise,
      );
      expect(noFalls.shares, isNotEmpty);
      expect(
        noFalls.shares.any((row) => seen.containsKey(row.subject.path)),
        isFalse,
      );
    },
  );
}
