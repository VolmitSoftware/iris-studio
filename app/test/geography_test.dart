import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final PackNoise noise = smoothNoise();
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  final pack =
      (Creation(Foundation.standard)
            ..name = 'Sample'
            ..key = 'sample')
          .build();
  test('a new region starts with an assigned land biome, including weighted entries', () {
    expect(pack.firstLandBiome(pack.dimension), 'starter');
    final next = pack.addRegion(
      pack.dimension,
      'ash',
      'Ash',
      'Volcanic',
      'starter',
    );
    final weighted = next
        .write(pack.dimension, {
          'regions': [
            {'region': 'ash', 'weight': 8},
          ],
        })
        .write('regions/ash.json', {
          'landBiomes': [
            {'biome': 'starter', 'weight': 2},
          ],
        });
    expect(weighted.firstLandBiome(pack.dimension), 'starter');
    expect(
      () => next.addRegion(
        pack.dimension,
        'ash',
        'Duplicate',
        'Volcanic',
        'starter',
      ),
      throwsFormatException,
    );
  });
  test(
    'every preset produces linked editable terrain and a surface sketch',
    () async {
      for (final name in BiomePlan.presets.keys) {
        final plan = BiomePlan('regions/starter.json')
          ..preset(name)
          ..id = 'summer'
          ..name = 'Warm lands'
          ..cave = 'Crystal vaults';
        final result = plan.build(pack);
        final index = inspector.index(result);
        expect(index.errors, isEmpty, reason: name);
        expect(index.reachable, containsAll(plan.files));
        expect(
          (await biomeSketch(result, result.read(plan.biomePath), 37, noise, (Set<String> _) async => result.files)).voxels,
          isNotEmpty,
        );
        expect(() => plan.build(result), throwsFormatException);
        expect(
          result.files['biomes/starter.json'],
          same(pack.files['biomes/starter.json']),
        );
      }
    },
  );
  test(
    'water and cave settings round trip as a single reversible biome edit',
    () {
      final blank =
          (Creation(Foundation.blank)
                ..key = 'fen'
                ..name = 'Fen')
              .build();
      final plan = BiomePlan('regions/starter.json')
        ..id = 'reed-bed'
        ..name = 'Reed bed'
        ..preset('Swamp');
      final dry = plan.build(blank);
      expect(dry.files[dry.dimension], same(blank.files[blank.dimension]));
      expect(
        dry.read(plan.biomePath)['hydrologyPolicy'],
        climatePolicy('Tropical'),
      );
      final hydro = {
        'enabled': false,
        'density': .61,
        'tiers': riverTiers,
        'fluids': [
          waterFluid('water', 'water'),
          waterFluid('lava', 'lava', 'crust'),
          waterFluid('crust', 'obsidian'),
        ],
      };
      final original = blank.write(blank.dimension, {
        ...blank.read(blank.dimension),
        'hydrology': hydro,
        'hydrologyPolicy': {'streams': 'BLOCK'},
      });
      plan
        ..water = 'Wetlands'
        ..cave = 'Crystal vaults'
        ..waterPlant = 'Lily pads'
        ..enableHydrology = true
        ..fluid = 'crust';
      expect(() => plan.build(original), throwsFormatException);
      plan.fluid = 'water';
      final history = History(original)..edit(plan.build(original));
      final opened = Pack.unzip(history.current.zip());
      expect(inspector.index(opened).errors, isEmpty);
      expect(opened.read(opened.dimension), {
        ...original.read(original.dimension),
        'hydrology': {...hydro, 'enabled': true},
        'carvingEnabled': true,
      });
      expect(opened.read(plan.biomePath)['hydrologyPolicy'], {
        ...waterPolicies['Wetlands']!,
        'fluid': 'water',
        'decorators': [waterPlants['Lily pads']],
      });
      history.undo();
      expect(history.current, same(original));
      history.redo();
      expect(history.current.files.keys, containsAll(plan.files));
      plan.waterPlant = 'None';
      expect(plan.policy['decorators'], isEmpty);
      plan.waterPlant = 'Inherit';
      expect(plan.policy.containsKey('decorators'), isFalse);
    },
  );

  test(
    'height alignment keeps relief and leaves the weighted neighbor untouched',
    () {
      const region = 'regions/starter.json';
      final blank =
          (Creation(Foundation.blank)
                ..name = 'Test'
                ..key = 'test')
              .build()
              .write(region, {
                'landBiomes': [
                  {'biome': 'starter', 'weight': 4},
                ],
              });
      final plan = BiomePlan(region)
        ..id = 'fen'
        ..name = 'Fen';
      final target = plan.neighbor(blank)!;
      expect((target.low, target.high), (96, 96));
      plan.heightShift = target.shift;
      expect((plan.low, plan.high), (82, 111));
      final result = plan.build(blank);
      final range = result.read(plan.biomePath)['generators'].first;
      expect((range['min'], range['max']), (82, 111));
      expect(
        result.files['biomes/starter.json'],
        same(blank.files['biomes/starter.json']),
      );
      plan.heightShift = -450;
      expect(plan.error(blank), contains('build limits'));
      plan.preset('Swamp');
      expect((plan.low, plan.high), (-5, 22));
    },
  );
}
