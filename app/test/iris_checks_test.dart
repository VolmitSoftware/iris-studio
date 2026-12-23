import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

void main() {
  final List<Json> cases =
      (jsonDecode(File('../build/iris/golden/validation.json').readAsStringSync()) as List<Object?>)
          .cast<Json>();
  List<String> problems(Json dimension) {
    final Object? policy = dimension['hydrologyPolicy'];
    return <String>[
      for (final WaterProblem problem in waterProblems(
        objectOrEmpty(dimension['hydrology']),
        policy is Json ? policy : null,
      ))
        problem.trail.join('.'),
      if (inletFloorProblem(objectOrEmpty(dimension['hydrology']), WorldHeight.read(dimension)) case final WaterProblem problem)
        problem.trail.join('.'),
    ];
  }

  test('world heights pass and fail as in Iris', () {
    final Iterable<Json> heights = cases.where((Json c) => c['check'] == 'height');
    expect(heights.length, greaterThan(10));
    for (final Json item in heights) {
      expect(
        WorldHeight.read(item['dimension'] as Json).issue == null,
        item['valid'],
        reason: '${item['name']}: ${item['errors']}',
      );
    }
  });

  test('water passes and fails as in Iris', () {
    final Iterable<Json> water = cases.where((Json c) => c['check'] == 'hydrology');
    expect(water.length, greaterThan(30));
    for (final Json item in water) {
      final List<String> found = problems(item['dimension'] as Json);
      expect(found.isEmpty, item['valid'], reason: '${item['name']}: ${item['errors']} $found');
      // Iris names the setting. It must be the one that Studio points at.
      for (final Object? error in item['errors'] as List<Object?>) {
        final Iterable<String> last = found.map((String path) => path.split('.').last.replaceFirst(RegExp(r's$'), ''));
        expect(
          last.any((String field) => '$error'.contains(field)) ||
              found.any((String path) => path.endsWith('.fluid')),
          isTrue,
          reason: '$error is not at $found',
        );
      }
    }
  });

  test('every number pair of Iris is checked and its default passes', () {
    for (final MapEntry(:String key, value: rule) in hydrologyRanges.entries) {
      Json at(Object? value) {
        final List<String> path = key.split('.');
        Object? node = value;
        for (final String field in path.reversed) {
          node = <String, dynamic>{field: node};
        }
        return <String, dynamic>{'hydrology': node};
      }

      expect(problems(at(<num>[rule.minimum, rule.maximum])), isEmpty, reason: key);
      expect(problems(at(<num>[rule.maximum, rule.minimum])), contains('hydrology.$key'));
      expect(problems(at(<num>[-1, rule.maximum])), contains('hydrology.$key'));
      expect(problems(at(rule.minimum)), contains('hydrology.$key'));
    }
  });

  test('single numbers stop at the limits of Iris', () {
    List<String> water(Json hydrology) => problems(<String, dynamic>{'hydrology': hydrology});
    Json tier(Json fields) => <String, dynamic>{
      'tiers': <Json>[fields],
    };
    expect(
      water(<String, dynamic>{'prefetchRings': HydrologySettings.MAX_PREFETCH_RINGS}),
      isEmpty,
    );
    expect(water(<String, dynamic>{'prefetchRings': 5}), <String>['hydrology.prefetchRings']);
    for (final String field in <String>['dryness', 'transition', 'dryRainfall']) {
      Json climate(num value) => <String, dynamic>{
        'climate': <String, dynamic>{'enabled': false, field: value},
      };
      expect(water(climate(1)), isEmpty);
      expect(water(climate(1.1)), <String>['hydrology.climate.$field']);
      expect(water(climate(-.1)), <String>['hydrology.climate.$field']);
    }
    expect(water(tier(<String, dynamic>{'bankBand': 65})), <String>['hydrology.tiers.0.bankBand']);
    expect(
      water(tier(<String, dynamic>{
        'estuary': <String, dynamic>{'flare': .5},
      })),
      <String>['hydrology.tiers.0.estuary.flare'],
    );
    for (final MapEntry(key: String part, value: Json fields) in <String, Json>{
      'contour': <String, dynamic>{'spread': 3.5, 'wobble': -.1, 'roughness': 4, 'cutReach': 40, 'cutReachPerWidth': 9},
      'bed': <String, dynamic>{'noise': 5},
      'meander': <String, dynamic>{
        'angle': 90,
        'wavelength': 1,
        'irregularity': 2,
        'skew': .3,
        'fatness': -.3,
        'steepSlope': 0,
        'smoothing': .6,
        'bendLength': <num>[20, 200],
      },
      'bars': <String, dynamic>{'minHalfWidth': 0, 'reach': .9},
      'rocks': <String, dynamic>{'density': 2, 'size': 7},
      'falls': <String, dynamic>{'run': 3, 'size': 1, 'rocks': 2},
      'riverbed': <String, dynamic>{
        'water': 0,
        'lean': 2,
        'wander': 2,
        'variation': 2,
        'arms': 2,
        'overgrown': 2,
        'armSize': <num>[.2, 1.2],
      },
      'valley': <String, dynamic>{
        'plain': 40,
        'plainPerWidth': 5,
        'slope': 0,
        'variation': 2,
        'outerSlope': 3,
        'reach': 2,
        'reachPerWidth': 9,
      },
      'source': <String, dynamic>{'growth': 4, 'minLength': 400},
    }.entries) {
      expect(
        water(tier(<String, dynamic>{part: fields})).toSet(),
        <String>{for (final String field in fields.keys) 'hydrology.tiers.0.$part.$field'},
        reason: part,
      );
    }
    expect(
      water(tier(<String, dynamic>{'widthVariation': .7, 'bendAsymmetry': 2, 'floodplain': 0})).toSet(),
      <String>{'hydrology.tiers.0.widthVariation', 'hydrology.tiers.0.bendAsymmetry'},
    );
    expect(water(tier(<String, dynamic>{'bankBand': 64, 'floodplain': 1})), <String>['hydrology.tiers.0.bankBand']);
    expect(
      water(tier(<String, dynamic>{
        'materials': <String, dynamic>{
          'rock': <String, dynamic>{'palette': <Json>[]},
        },
      })),
      <String>['hydrology.tiers.0.materials.rock'],
    );
    expect(
      water(tier(<String, dynamic>{
        'halfWidth': <num>[2, 64],
        'bankBand': 64,
        'delta': <String, dynamic>{'channels': 2, 'length': 384},
      })),
      <String>['hydrology.tiers.0.delta.length'],
    );
    for (final int channels in <int>[0, 1, 2, 3, 4, 5]) {
      final List<String> found = water(tier(<String, dynamic>{
        'delta': <String, dynamic>{'channels': channels},
      }));
      expect(found, <String>[if (channels == 1 || channels == 5) 'hydrology.tiers.0.delta.channels']);
    }
    expect(water(tier(<String, dynamic>{'stepHeight': 3})), <String>['hydrology.tiers.0.stepHeight']);
    expect(
      water(<String, dynamic>{
        'underground': <String, dynamic>{
          'seaInlets': <String, dynamic>{
            'enabled': false,
            'length': <int>[64, 441],
          },
        },
      }),
      <String>['hydrology.underground.seaInlets.length'],
    );
    Json pools(Json fields) => <String, dynamic>{
      'underground': <String, dynamic>{'cavePools': fields},
    };
    final num wide = IrisCavePools.radiusRange.max + 1;
    expect(water(pools(<String, dynamic>{'radius': wide})), hasLength(1));
    expect(water(pools(<String, dynamic>{'radius': wide, 'enabled': false})), isEmpty);
    expect(
      water(<String, dynamic>{
        'underground': <String, dynamic>{
          'seaInlets': <String, dynamic>{
            'headHalfWidth': <num>[3, 8],
            'mouthHalfWidth': <num>[7, 9],
          },
        },
      }),
      <String>['hydrology.underground.seaInlets.mouthHalfWidth'],
    );
  });

  test('the bed of an inlet stays above the floor of the world', () {
    final Json hydrology = <String, dynamic>{
      'underground': <String, dynamic>{
        'seaInlets': <String, dynamic>{
          'depth': <int>[2, 14],
        },
      },
    };
    List<String> at(int floor, int sea, [bool enabled = true]) => <String>[
      if (inletFloorProblem(
            <String, dynamic>{
              'underground': <String, dynamic>{
                'seaInlets': <String, dynamic>{...hydrology['underground']['seaInlets'] as Json, 'enabled': enabled},
              },
            },
            WorldHeight(floor, floor + 256, 256, sea),
          )
          case final WaterProblem problem)
        problem.trail.join('.'),
    ];
    const String depth = 'hydrology.underground.seaInlets.depth';
    expect(at(48, 63), <String>[depth]);
    expect(at(48, 64), isEmpty);
    expect(at(48, 48), isEmpty);
    expect(at(48, 49), <String>[depth]);
    expect(at(48, 63, false), isEmpty);
    expect(inletFloorProblem(<String, dynamic>{}, const WorldHeight(0, 256, 256, 7)), isNull);
    expect(inletFloorProblem(<String, dynamic>{}, const WorldHeight(0, 256, 256, 6))?.trail, isNotNull);
  });
}
