import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

import 'water_fixture.dart' show waterDraft;

void main() {
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  const biome = 'biomes/starter.json';
  const region = 'regions/starter.json';
  const other = 'dimensions/other.json';

  test('water switches are reversible and independent of selection order', () {
    final d = waterDraft();
    final original = d.build();
    final key = d.fingerprint;
    d.waterStyles.addAll(waterTemplates.keys.toList().reversed);
    d.biomePolicies['starter'] = 'Wetlands';
    d.channelFluid = 'lava';
    expect(d.fingerprint, isNot(key));
    final p = d.build();
    final h = p.read(p.dimension)['hydrology'];
    expect(h['climate'], containsPair('enabled', false));
    expect(h['climate']['dryness'], .63);
    expect(h['tiers'].first['minCatchment'], 900);
    expect(h['tiers'].last['delta']['channels'], 3);
    expect(waterRows(h, 'tiers').map((t) => t['fluid']), everyElement('lava'));
    expect(activeFluids(h), {'lava', 'water'});
    expect(p.read(biome)['hydrologyPolicy'], waterPolicies['Wetlands']);
    expect(inspector.index(p).exportErrors, isEmpty);
    d.waterStyles
      ..clear()
      ..addAll(waterTemplates.keys);
    expect(d.build().files, p.files);
    d.rivers = false;
    expect(d.build().read(biome).containsKey('hydrologyPolicy'), isFalse);
    d.rivers = true;
    d.waterStyles.clear();
    d.biomePolicies.clear();
    d.channelFluid = 'water';
    expect(d.build().files, original.files);
    expect(
      waterTemplates['Mountain stream']!['tiers'].first.containsKey('fluid'),
      isFalse,
    );
    d.biomes['spare'] = Foundation.desert;
    d.assignments['starter'] = {'spare', 'starter'};
    d.biomePolicies['spare'] = 'Oasis';
    d.removeBiome('spare');
    expect(d.assignments['starter'], {'starter'});
    expect(d.biomePolicies, isEmpty);
  });

  test('policies follow participating dimensions and refresh after profile edits and undo', () {
    final p = (waterDraft()..channelFluid = 'lava').build();
    final primary = p.write(biome, {
      ...p.read(biome),
      'hydrologyPolicy': {'fluid': 'lava'},
    });
    final shared = primary.write(other, waterDraft().build().read(p.dimension));
    final index = inspector.index(shared);
    expect(index.sharedFluids(biome), {'water'});
    expect(index.sharedFluids(region), {'water'});
    final message = index.exportErrors.single;
    expect(message, contains('other'));
    expect(index.locations[message]!.file, biome);
    expect(index.locations[message]!.trail, ['hydrologyPolicy', 'fluid']);
    final repaired = shared.write(other, p.read(p.dimension));
    expect(inspector.index(repaired).sharedFluids(biome), {'water', 'lava'});
    expect(inspector.index(repaired).exportErrors, isEmpty);
    expect(inspector.index(shared).exportErrors, {message});
    final disabled = shared.write(other, {
      ...shared.read(other),
      'hydrology': {'enabled': false},
    });
    expect(inspector.index(disabled).exportErrors, isEmpty);
    final seam = repaired.write(region, {
      ...p.read(region),
      'hydrologyPolicy': {'fluid': 'crust'},
    });
    final broken = inspector.index(seam);
    expect(broken.locations[broken.exportErrors.single]!.file, region);
  });

  test('an inlet below the world floor is found with the height of a snippet', () {
    const String bounds = 'snippet/range/low.json';
    final Pack p = waterDraft().build();
    List<SettingLocation> found(Map<String, dynamic> height, Map<String, dynamic> hydrology) {
      final ResourceIndex index = inspector.index(
        p.edit(<String, Uint8List?>{
          bounds: encodeDocument(<String, dynamic>{'min': 48, 'max': 304}),
          p.dimension: encodeDocument(<String, dynamic>{
            ...p.read(p.dimension),
            'fluidHeight': 53,
            'logicalHeight': 256,
            ...height,
            'hydrology': <String, dynamic>{'enabled': true, ...hydrology},
          }),
        }),
      );
      return <SettingLocation>[for (final String issue in index.exportErrors) index.locations[issue]!];
    }

    const Map<String, dynamic> snippet = <String, dynamic>{'dimensionHeight': 'snippet/range/low'};
    final SettingLocation inherited = found(snippet, <String, dynamic>{}).single;
    expect(inherited.file, p.dimension);
    expect(inherited.trail, <String>['hydrology', 'underground']);
    const Map<String, dynamic> deep = <String, dynamic>{
      'underground': <String, dynamic>{
        'seaInlets': <String, dynamic>{
          'depth': <int>[2, 5],
        },
      },
    };
    expect(found(snippet, deep).single.trail, <String>['hydrology', 'underground', 'seaInlets', 'depth']);
    expect(found(<String, dynamic>{...snippet, 'fluidHeight': 63}, deep), isEmpty);
    expect(found(<String, dynamic>{'logicalHeight': 384}, deep), isEmpty);
  });

  test('focus, nested children and inherited wet banks activate only placed policies', () {
    const extra = 'biomes/extra.json';
    final p = waterDraft().build();
    final spare = p.write(extra, {
      ...p.read(biome),
      'hydrologyPolicy': {
        'wetness': {'min': .7, 'max': .2},
      },
    });
    final inactive = spare.write(region, {
      ...p.read(region),
      'hydrologyPolicy': {
        'shoreBiomes': ['extra'],
      },
    });
    expect(inspector.index(inactive).sharedFluids(extra), isNull);
    expect(inspector.index(inactive).exportErrors, isEmpty);
    for (final edited in [
      inactive.write(p.dimension, {...p.read(p.dimension), 'focus': 'extra'}),
      inactive.write(biome, {
        ...p.read(biome),
        'hydrologyPolicy': {'shoreBiomeWidth': 2},
      }),
      inactive.write(biome, {
        ...p.read(biome),
        'children': ['extra'],
      }),
    ]) {
      final index = inspector.index(edited);
      final issue = index.locations[index.exportErrors.single]!;
      expect(issue.file, extra);
      expect(issue.trail, ['hydrologyPolicy', 'wetness', 'min']);
    }
  });

  group('water caves', () {
    final Pack blank = waterDraft().build();
    final Pack spare = blank
        .write('biomes/wet.json', <String, dynamic>{
          ...blank.read(biome),
          'hydrologyPolicy': <String, dynamic>{
            'wetness': <String, dynamic>{'min': .7, 'max': .2},
          },
        })
        .write('caves/tube.json', <String, dynamic>{'tunnel': <String, dynamic>{}, 'biome': 'wet'})
        .write('caves/room.json', <String, dynamic>{'cavern': <String, dynamic>{}})
        .write('caves/holes.json', <String, dynamic>{'noise': <String, dynamic>{}});
    ResourceIndex index(Map<String, dynamic> underground, {bool enabled = true}) => inspector.index(
      spare.write(spare.dimension, <String, dynamic>{
        ...spare.read(spare.dimension),
        'hydrology': <String, dynamic>{'enabled': enabled, 'underground': underground},
      }),
    );

    test('lead on into a tunnel or a cavern', () {
      final ResourceIndex wrong = index(<String, dynamic>{'passages': 'holes'});
      final String issue = wrong.exportErrors.single;
      expect(issue, contains('holes'));
      expect(wrong.locations[issue]!.trail, <String>['hydrology', 'underground', 'passages']);
      expect(index(<String, dynamic>{'passages': 'holes'}, enabled: false).exportErrors, isEmpty);
      expect(index(<String, dynamic>{'passages': 'nowhere'}).exportErrors.single, contains('needs caves/nowhere.json'));
      for (final String shape in <String>['', 'tube', 'room']) {
        expect(index(<String, dynamic>{'passages': shape}).exportErrors, isEmpty, reason: shape);
      }
    });

    test('put their biome under ground', () {
      for (final String kind in <String>['grottos', 'sinkingRivers']) {
        final ResourceIndex used = index(<String, dynamic>{
          kind: <String, dynamic>{'biome': 'wet'},
        });
        expect(used.caveBiomes, contains('biomes/wet.json'));
        expect(used.locations[used.exportErrors.single]!.file, 'biomes/wet.json');
        final ResourceIndex idle = index(<String, dynamic>{
          kind: <String, dynamic>{'biome': 'wet', 'enabled': false},
        });
        expect(idle.exportErrors, isEmpty);
      }
    });
  });

  test('water ranges distinguish whole blocks from fractional widths', () {
    final bad = waterProblems(
      {
        'density': 1.3,
        'ponds': {
          'freeboard': [0, 2],
          'seeded': {
            'depth': [1.5, 4],
            'channelSpacing': [0, 4],
          },
        },
        'underground': {
          'grottos': {
            'radius': [2.5, 3],
            'headroom': [6, 2],
            'arms': 5,
            'linkChance': 1,
          },
          'sinkingRivers': {
            'chance': 1.2,
            'length': [63, 100],
            'drop': [60, 20],
            'lowestY': -3000,
            'radius': [2.5, 3],
            'headroom': [5.5, 9],
            'fallHeight': [1, 20],
            'hallRadius': [6.5, 7.5],
            'linkChance': -.1,
            'roughness': 0,
          },
          'seaInlets': {
            'mouthHalfWidth': [3.5, 4],
          },
        },
      },
      {
        'rainfall': 17,
        'pondDensity': -1,
        'wetness': {'max': 1.1},
      },
    );
    expect(
      bad.map((e) => e.trail.join('.')),
      unorderedEquals([
        'hydrology.density',
        'hydrology.ponds.seeded.depth',
        'hydrology.ponds.seeded.channelSpacing',
        'hydrology.underground.grottos.headroom',
        'hydrology.underground.grottos.arms',
        'hydrology.underground.sinkingRivers.chance',
        'hydrology.underground.sinkingRivers.length',
        'hydrology.underground.sinkingRivers.drop',
        'hydrology.underground.sinkingRivers.lowestY',
        'hydrology.underground.sinkingRivers.headroom',
        'hydrology.underground.sinkingRivers.fallHeight',
        'hydrology.underground.sinkingRivers.linkChance',
        'hydrologyPolicy.rainfall',
        'hydrologyPolicy.pondDensity',
        'hydrologyPolicy.wetness.max',
      ]),
    );
  });

  test('falls use the highest neighboring head and keep the landing intact', () {
    final h = (waterDraft()..channelFluid = 'lava').build().read(
      'dimensions/inland.json',
    )['hydrology'];
    final sketch = WaterSketch(h);
    final lava = sketch.column({}, {'fluid': 'lava'}, HydrologyFeatures.stream, 1, 1);
    final pond = sketch.column({}, {}, HydrologyFeatures.pond, 1, 1);
    final cells = List<WaterColumn?>.filled(16, null)
      ..[3] = lava
      ..[4] = lava
      ..[5] = pond
      ..[6] = lava
      ..[9] = pond;
    final levels = Int32List(16)
      ..[3] = 80
      ..[4] = 33
      ..[5] = 42
      ..[6] = 45
      ..[9] = 44;
    final falls = sketchFalls(cells, levels, h);
    expect(falls, {
      4: (source: 5, fluid: 'water'),
      5: (source: 6, fluid: 'crust'),
    });
    expect(levels[4], 33);
    expect(cells[4], lava);
    levels[9] = 46;
    expect(sketchFalls(cells, levels, h)[5], (source: 9, fluid: 'water'));
  });

  test('seams cover diagonal and sea contacts without wrapping rows or spreading indefinitely', () {
    final h = (waterDraft()..channelFluid = 'lava').build().read(
      'dimensions/inland.json',
    )['hydrology'];
    final sketch = WaterSketch(h);
    final l = sketch.column({}, {'fluid': 'lava'}, HydrologyFeatures.stream, 1, 1);
    final w = sketch.column({}, {}, HydrologyFeatures.pond, 1, 1);
    final cells = List<WaterColumn?>.filled(64, null);
    cells[0] = w;
    cells[7] = l;
    for (int i = 9; i <= 14; i++) {
      cells[i] = l;
    }
    cells[63] = l;
    final water = Int32List(64)..[62] = 1;
    sealWaterEdges(cells, water, Int32List(64), h, 1337, -512, 0);
    expect(cells[0]!.fluid, 'water');
    expect(cells[7]!.fluid, 'lava');
    expect(cells[9]!.fluid, 'crust');
    expect(cells[11]!.fluid, 'lava');
    expect(cells[63]!.fluid, 'crust');
  });
}
