
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

void main() {
  test('export issues link back to the original tier and pond settings', () {
    final base =
        (Creation(Foundation.blank)
              ..key = 'water'
              ..name = 'Water')
            .build();
    final inspector = PackInspector(
      Schemas(repositoryBundle('..', 'iris/editor')),
    );
    final invalid = base.write(base.dimension, {
      ...base.read(base.dimension),
      'hydrology': {
        'enabled': true,
        'tiers': [
          {'minCatchment': 42000, 'stepHeight': 1},
          {'minCatchment': 1200, 'stepHeight': 2},
        ],
        'ponds': {
          'natural': {'minArea': 65537},
          'decorators': [
            {...waterPlants['Kelp']!, 'partOf': 'NONE'},
          ],
        },
        'underground': {
          'cavePools': {'enabled': false, 'maxDepth': 1, 'deepFluid': ''},
        },
      },
    });
    final result = inspector.index(invalid);
    expect(result.exportErrors, hasLength(3));
    expect(
      [
        for (final message in result.exportErrors)
          result.locations[message]!.trail,
      ],
      unorderedEquals([
        ['hydrology', 'tiers', 0, 'stepHeight'],
        ['hydrology', 'ponds', 'natural', 'minArea'],
        ['hydrology', 'ponds', 'decorators', 0, 'partOf'],
      ]),
    );
    final repaired = invalid.read(base.dimension);
    repaired['hydrology']['ponds']['natural']['minArea'] = 256;
    repaired['hydrology']['ponds']['decorators'][0]['partOf'] = 'SEA_FLOOR';
    repaired['hydrology']['tiers'][0]['stepHeight'] = 2;
    expect(
      inspector.index(invalid.write(base.dimension, repaired)).exportErrors,
      isEmpty,
    );
    expect(inspector.index(invalid).exportErrors, hasLength(3));
  });

  test(
    'dryness fades across the transition, with a hard edge at zero width',
    () {
      expect(zoneWetness(.4, .5, .2, .2), closeTo(.2, 1e-8));
      expect(zoneWetness(.5, .5, .2, .2), closeTo(.6, 1e-8));
      expect(zoneWetness(.6, .5, .2, .2), closeTo(1, 1e-8));
      expect(zoneWetness(.49, .5, 0, .2), .2);
      expect(zoneWetness(.5, .5, 0, .2), 1);
      expect(zoneWetness(0, 0, .2, 0), 1);
    },
  );

  test('cave pool and crevasse policies are held against the values they inherit', () {
    final Pack base = (Creation(Foundation.blank)
          ..key = 'water'
          ..name = 'Water')
        .build();
    final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
    Pack pack({Json dimension = const <String, dynamic>{}, Json region = const <String, dynamic>{}}) => base
        .write(base.dimension, <String, dynamic>{
          ...base.read(base.dimension),
          'hydrology': <String, dynamic>{'enabled': true},
          'hydrologyPolicy': dimension,
        })
        .write('regions/starter.json', <String, dynamic>{...base.read('regions/starter.json'), 'hydrologyPolicy': region});
    List<List<dynamic>> trails(Pack pack) {
      final ResourceIndex index = inspector.index(pack);
      return <List<dynamic>>[
        for (final String message in index.exportErrors)
          if (index.locations[message]!.file == 'regions/starter.json') index.locations[message]!.trail.sublist(1),
      ];
    }

    Json pools(Json values) => <String, dynamic>{'cavePools': values};
    Json crevasses(Json values) => <String, dynamic>{'crevasses': values};
    final Json stepped = pools(<String, dynamic>{'steps': 3});
    expect(trails(pack(region: stepped)), <List<dynamic>>[
      <dynamic>['cavePools', 'steps'],
    ]);
    expect(trails(pack(region: stepped, dimension: pools(<String, dynamic>{'cut': 2}))), isEmpty);
    final num least = IrisCavePools.minArea;
    expect(trails(pack(region: pools(<String, dynamic>{'maxArea': least - 1}))), <List<dynamic>>[
      <dynamic>['cavePools', 'maxArea'],
    ]);
    expect(
      trails(pack(region: pools(<String, dynamic>{'maxArea': least - 1}), dimension: pools(<String, dynamic>{'minArea': 1}))),
      isEmpty,
    );
    expect(
      trails(
        pack(
          region: <String, dynamic>{
            ...pools(<String, dynamic>{'density': IrisCavePoolPolicy.densityRange.max + 1, 'bed': <String, dynamic>{'palette': <Json>[]}}),
            ...crevasses(<String, dynamic>{
              'width': <int>[0, IrisCrevasses.MAX_WIDTH],
              'bottom': <String, dynamic>{'fluid': 'nowhere'},
            }),
          },
        ),
      ),
      unorderedEquals(<List<dynamic>>[
        <dynamic>['cavePools', 'density'],
        <dynamic>['cavePools', 'bed'],
        <dynamic>['crevasses', 'width'],
        <dynamic>['crevasses', 'bottom', 'fluid'],
      ]),
    );
  });

  test('cave water is told apart from blocks that Iris refuses to hold it with', () {
    final Pack base = (Creation(Foundation.blank)
          ..key = 'water'
          ..name = 'Water')
        .build();
    Json blocks(List<Object> list) => <String, dynamic>{'palette': <Json>[for (final Object block in list) block is Json ? block : <String, dynamic>{'block': block}]};
    final Pack pack = base
        .write(base.dimension, <String, dynamic>{...base.read(base.dimension), 'hydrology': <String, dynamic>{'enabled': true}})
        .write('blocks/crumble.json', <String, dynamic>{'block': 'minecraft:gravel'})
        .write('blocks/brick.json', <String, dynamic>{'block': 'minecraft:mud_bricks'})
        .write('snippet/material-palette/slush.json', blocks(<Object>['minecraft:powder_snow']))
        .write('regions/starter.json', <String, dynamic>{
      ...base.read('regions/starter.json'),
      'hydrologyPolicy': <String, dynamic>{
        'cavePools': <String, dynamic>{
          'bed': blocks(<Object>['minecraft:packed_ice', 'minecraft:sand']),
          'rim': blocks(<Object>['minecraft:stone_stairs', 'brick', 'crumble']),
          'crust': 'snippet/material-palette/slush',
        },
        'crevasses': <String, dynamic>{
          'chance': 1,
          'lid': blocks(<Object>['minecraft:air', 'minecraft:glow_lichen']),
          'walls': blocks(<Object>[
            <String, dynamic>{'block': 'minecraft:stone_slab', 'data': <String, dynamic>{'waterlogged': true}},
          ]),
          'bottom': <String, dynamic>{'floor': blocks(<Object>['minecraft:lava']), 'fill': blocks(<Object>['minecraft:poppy', 'minecraft:red_sand'])},
        },
      },
    });
    final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
    final ResourceIndex index = inspector.index(pack);
    final Map<String, String> found = <String, String>{
      for (final String message in index.exportErrors)
        if (index.locations[message] case final SettingLocation at when at.file == 'regions/starter.json')
          at.trail.skip(1).join('.'): message,
    };
    expect(found.keys, unorderedEquals(<String>[
      'cavePools.bed', 'cavePools.rim', 'cavePools.crust', 'crevasses.lid', 'crevasses.walls', 'crevasses.bottom.floor', 'crevasses.bottom.fill',
    ]));
    expect(found['cavePools.bed'], endsWith('minecraft:sand.'));
    expect(found['cavePools.rim'], endsWith('crumble.'));
    expect(found['crevasses.bottom.fill'], endsWith('minecraft:red_sand.'));
    final Pack mended = pack.write('regions/starter.json', <String, dynamic>{
      ...pack.read('regions/starter.json'),
      'hydrologyPolicy': <String, dynamic>{'cavePools': <String, dynamic>{'bed': blocks(<Object>['brick'])}},
    });
    expect(inspector.index(mended).exportErrors, isEmpty);
  });

  test('lava caves are held to the limits of Iris, also while they are off', () {
    List<String> issues(Json lava, [Json rest = const <String, dynamic>{}]) => <String>[
          for (final WaterProblem problem in waterProblems(<String, dynamic>{
            'enabled': true,
            ...rest,
            'underground': <String, dynamic>{'lavaCaves': lava},
          }))
            problem.trail.skip(3).join('.'),
        ];
    for (final MapEntry<String, List<Object>>(key: String field, value: List<Object> values) in <String, List<Object>>{
      'spacing': <Object>[127, 4097],
      'area': <Object>[<num>[900, 200], <num>[0, 200], <num>[5, 23], <num>[140, 12001], <num>[1.5, 200]],
      'floodArea': <Object>[23, 12001],
      'floodChance': <Object>[-.1, 1.1],
      'crustCover': <Object>[-.1, 1.1],
      'streams': <Object>[<num>[-1, 3], <num>[1, 9]],
      'falls': <Object>[<num>[3, 1], <num>[1, 9]],
      'height': <Object>[<num>[-204, -244], <num>[-244]],
    }.entries) {
      for (final Object value in values) {
        expect(issues(<String, dynamic>{field: value}), <String>[field], reason: '$field $value');
      }
    }
    expect(issues(<String, dynamic>{
      'spacing': 128, 'area': <num>[5, 24], 'floodArea': 12000, 'floodChance': 1, 'crustCover': 0, 'streams': <num>[0, 8], 'falls': <num>[0, 0],
      'height': <num>[-60, -60], 'fluid': 'nothing', //
    }), isEmpty);
    expect(issues(<String, dynamic>{'enabled': true}), <String>['fluid']);
    final Json fluids = <String, dynamic>{'fluids': <Json>[waterFluid('water', 'water'), waterFluid('lava', 'lava', 'crust'), waterFluid('crust', 'obsidian')]};
    expect(issues(<String, dynamic>{'enabled': true}, fluids), isEmpty);
    expect(issues(<String, dynamic>{'enabled': true, 'fluid': 'crust'}, fluids), <String>['fluid']);
  });

  test('lava caves start with lava and inside the world', () {
    Json lavaOf(Json hydrology) => hydrology['underground']['lavaCaves'] as Json;
    final Json deep = <String, dynamic>{};
    startLavaCaves(deep, -256, 512);
    expect(lavaOf(deep), <String, dynamic>{'enabled': true});
    expect(activeFluids(deep), <String>{'water', 'lava'});
    expect(waterProblems(deep), isEmpty);

    final Json shallow = <String, dynamic>{
      'fluids': <Json>[waterFluid('brine', 'water'), waterFluid('lava', 'lava')],
    };
    startLavaCaves(shallow, -64, 320);
    expect(lavaOf(shallow), <String, dynamic>{'enabled': true, 'height': <num>[-52, -12]});
    expect(shallow['fluids'], hasLength(2));
    lavaOf(shallow)['height'] = <num>[-40, -30];
    startLavaCaves(shallow, -64, 320);
    expect(lavaOf(shallow)['height'], <num>[-40, -30]);
  });
}
