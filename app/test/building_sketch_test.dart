import 'dart:math' as math;

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

const List<String> _roles = <String>[
  'wall', 'upper', 'foundation', 'trim', 'frame', 'floor', 'roof', 'spot', 'gill', 'fence', 'finial', 'light', 'window', 'chimney', //
];

const Json _hearth = <String, dynamic>{
  'rooms': <Json>[<String, dynamic>{'name': 'hall', 'hearth': true}],
};

/// The settings that only the exact shape from Iris shows.
const Set<String> _unseenRoof = <String>{'width', 'depth', 'round', 'when'};
const Set<String> _unseenBuilding = <String>{
  'attic', 'basement', 'leanTo', 'beamEnds', 'openRoof', 'dormers', 'balcony', 'roomSize', 'furnitureSalt', //
};

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  List<Voxel> grown(Json part, [Json rest = const <String, dynamic>{}]) {
    final Recipe recipe = Recipe(Schemas.copy(<String, dynamic>{
      'materials': <Json>[
        for (final String role in _roles) <String, dynamic>{'role': role, 'block': 'minecraft:$role'},
      ],
      'parts': <Json>[part],
      ...rest,
    }) as Json);
    expect(recipe.issues, isEmpty);
    final Growth growth = Growth(pack, recipe, 42, 0);
    expect(growth.clipped, isFalse);
    return growth.model().voxels;
  }

  List<Voxel> building(Json settings, [Json rest = const <String, dynamic>{}]) =>
      grown(<String, dynamic>{'building': settings}, rest);
  int count(List<Voxel> model, String role) => model.where((Voxel v) => v.block.split('[').first == 'minecraft:$role').length;
  int top(List<Voxel> model) => model.map((Voxel v) => v.y).reduce(math.max);
  Set<String> settingsOf(String kind) {
    final Json part = schemas.resolve(schemas.at('procedural', null, <dynamic>['parts', 0]))['properties'] as Json;
    return <String>{...(schemas.resolve(part[kind] as Json)['properties'] as Json).keys};
  }

  /// Fails for a setting that changes nothing in the sketch, and for one that is neither drawn nor known not to be.
  void changes(String kind, Json usual, Set<String> unseen, Map<String, (Json, Object)> drawn) {
    expect(<String>{...drawn.keys, ...unseen}, settingsOf(kind));
    for (final MapEntry<String, (Json, Object)> setting in drawn.entries) {
      final (Json base, Object value) = setting.value;
      final Json before = <String, dynamic>{...usual, ...base};
      final Set<Voxel> plain = grown(<String, dynamic>{kind: before}).toSet();
      final Set<Voxel> changed = grown(<String, dynamic>{kind: <String, dynamic>{...before, setting.key: value}}).toSet();
      expect(changed.length == plain.length && changed.containsAll(plain), isFalse, reason: '$kind ${setting.key}');
    }
  }

  test('every setting of a roof shows', () {
    Json of(String shape) => <String, dynamic>{'shape': shape};
    changes('roof', <String, dynamic>{'width': 13, 'depth': 13, 'pitch': 1.5}, _unseenRoof, <String, (Json, Object)>{
      'shape': (of('GABLE'), 'HIP'),
      'ridge': (of('GABLE'), 'FRONT_TO_BACK'),
      'pitch': (of('GABLE'), 1),
      'overhang': (of('GABLE'), 2),
      'flare': (of('GABLE'), 3),
      'parapet': (of('FLAT'), 3),
      'battlements': (of('FLAT'), true),
      'bend': (of('WITCH_HAT'), 4),
      'tilt': (of('GABLE'), 3),
      'bulge': (of('MUSHROOM'), 4),
      'sweep': (of('HIP'), 2),
      'sag': (of('GABLE'), 2),
      'spots': (of('MUSHROOM'), .3),
      'finial': (of('GABLE'), 3),
      'crest': (of('MANSARD'), true),
      'lanterns': (of('HIP'), true),
      'ribs': (of('DOME'), 6),
      'twist': (<String, dynamic>{...of('DOME'), 'ribs': 6}, .5),
      'turrets': (<String, dynamic>{...of('WITCH_HAT'), 'overhang': 2}, 3),
    });
  });

  test('every setting of a building shows', () {
    changes('building', <String, dynamic>{'width': 19, 'depth': 17, 'storeys': 3, 'storeyHeight': 5}, _unseenBuilding, <String, (Json, Object)>{
      'width': (const <String, dynamic>{}, 13),
      'depth': (const <String, dynamic>{}, 13),
      'footprints': (const <String, dynamic>{}, <String>['L']),
      'storeys': (const <String, dynamic>{}, 2),
      'wingStoreys': (const <String, dynamic>{'footprints': <String>['L']}, 1),
      'storeyHeight': (const <String, dynamic>{}, 4),
      'raised': (const <String, dynamic>{}, 2),
      'jetty': (const <String, dynamic>{}, 1),
      'taper': (const <String, dynamic>{}, 1),
      'crown': (const <String, dynamic>{}, 1),
      'lean': (const <String, dynamic>{}, 1),
      'leanSide': (const <String, dynamic>{'lean': 1}, 'SOUTH'),
      'sway': (const <String, dynamic>{}, 1),
      'swell': (const <String, dynamic>{}, .5),
      'foot': (const <String, dynamic>{}, 2),
      'skirt': (const <String, dynamic>{}, 2),
      'oriels': (const <String, dynamic>{}, 1),
      'galleries': (const <String, dynamic>{'footprints': <String>['ROUND']}, 1),
      'turret': (const <String, dynamic>{}, 1),
      'frames': (const <String, dynamic>{}, <String>['TIMBER']),
      'bay': (const <String, dynamic>{'frames': <String>['TIMBER']}, 6),
      'windows': (const <String, dynamic>{}, <Json>[const <String, dynamic>{'width': 2}]),
      'rooms': (const <String, dynamic>{}, _hearth['rooms'] as Object),
      'chimneys': (_hearth, <Json>[const <String, dynamic>{'rise': 6}]),
      'mixedWindows': (
        const <String, dynamic>{
          'windows': <Json>[<String, dynamic>{'width': 1, 'chance': 1}, <String, dynamic>{'width': 3, 'chance': 1}],
        },
        true,
      ),
      'slantedWindows': (const <String, dynamic>{'footprints': <String>['OCTAGON']}, 1),
      'doors': (const <String, dynamic>{}, <Json>[const <String, dynamic>{'width': 2}]),
      'roofs': (const <String, dynamic>{}, <Json>[const <String, dynamic>{'shape': 'MANSARD'}]),
      'roofSalt': (
        const <String, dynamic>{
          'roofs': <Json>[<String, dynamic>{'shape': 'GABLE', 'bend': 4, 'tilt': 2}],
        },
        5,
      ),
      'wingRoofs': (
        const <String, dynamic>{'footprints': <String>['L'], 'wingStoreys': 1},
        <Json>[const <String, dynamic>{'shape': 'HIP'}],
      ),
    });
  });

  test('every setting of a window, a door and a chimney shows, but for what hangs before the wall', () {
    final Json building = schemas.resolve((schemas.resolve(schemas.at('procedural', null, <dynamic>['parts', 0]))['properties'] as Json)['building'] as Json);
    void shows(String list, Json base, Set<String> unseen, Map<String, Object> drawn) {
      final Json items = ((building['properties'] as Json)[list] as Json)['items'] as Json;
      final Json rest = list == 'chimneys' ? _hearth : const <String, dynamic>{};
      expect(<String>{...drawn.keys, ...unseen}, <String>{...(schemas.resolve(items)['properties'] as Json).keys}, reason: list);
      List<Voxel> of(Json entry) => grown(<String, dynamic>{
        'building': <String, dynamic>{'width': 21, 'depth': 19, 'storeys': 2, 'storeyHeight': 6, 'bay': 7, ...rest, list: <Json>[entry]},
      });
      final Set<Voxel> plain = of(base).toSet();
      for (final MapEntry<String, Object> setting in drawn.entries) {
        final Set<Voxel> changed = of(<String, dynamic>{...base, setting.key: setting.value}).toSet();
        expect(changed.length == plain.length && changed.containsAll(plain), isFalse, reason: '$list ${setting.key}');
      }
    }

    shows('windows', const <String, dynamic>{'width': 3, 'height': 3, 'chance': 1}, const <String>{'sills', 'shutters', 'boxes'}, const <String, Object>{
      'width': 2, 'height': 2, 'chance': .3, 'lintels': true, 'surrounds': true, 'shape': 'POINTED', //
    });
    shows('doors', const <String, dynamic>{}, const <String>{'porch', 'light'}, const <String, Object>{
      'width': 2, 'open': true, 'shape': 'ROUND', 'surround': true, //
    });
    shows('chimneys', const <String, dynamic>{'width': 2}, const <String>{}, const <String, Object>{
      'width': 1, 'rise': 5, 'crooked': true, 'pots': true, //
    });
  });

  test('openings have the outline they are asked for', () {
    int stairs(String shape, int width, int height) => building(<String, dynamic>{
      'width': 15, 'depth': 15, 'storeys': 1, 'storeyHeight': 7, 'bay': 6, //
      'doors': <Json>[const <String, dynamic>{'width': 1}],
      'roofs': <Json>[<String, dynamic>{'shape': 'FLAT'}],
      'windows': <Json>[<String, dynamic>{'shape': shape, 'width': width, 'height': height, 'chance': 1}],
    }, <String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'},
        <String, dynamic>{'role': 'trim', 'block': 'minecraft:stone_bricks'},
      ],
    }).where((Voxel v) => v.block.startsWith('minecraft:stone_brick_stairs')).length;

    expect(stairs('SQUARE', 3, 3), 0);
    expect(stairs('ARCHED', 3, 3), isPositive);
    expect(stairs('ROUND', 3, 3), 2 * stairs('ARCHED', 3, 3));
    expect(stairs('POINTED', 3, 3), stairs('ARCHED', 3, 3));
    expect(stairs('ROUND', 1, 3), 0);
  });

  test('the openings of a free wall have the same outlines', () {
    List<Voxel> wall(Json gap) => grown(<String, dynamic>{
      'role': 'stone',
      'wall': <String, dynamic>{'length': 9, 'height': 7, 'openings': <Json>[<String, dynamic>{'width': 5, 'height': 5, 'sill': 0, ...gap}]},
    }, <String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{'role': 'stone', 'block': 'minecraft:stone_bricks'},
        <String, dynamic>{'role': 'window', 'block': 'minecraft:glass'},
      ],
    });
    int stairs(String shape) => wall(<String, dynamic>{'shape': shape}).where((Voxel v) => v.block.startsWith('minecraft:stone_brick_stairs')).length;
    expect(<int>[for (final String shape in <String>['SQUARE', 'ARCHED', 'POINTED', 'ROUND']) stairs(shape)], <int>[0, 2, 4, 8]);
    expect(count(wall(const <String, dynamic>{}), 'glass'), 0);
    expect(count(wall(const <String, dynamic>{'filled': true}), 'glass'), 25);
  });

  test('logs lie along the way a piece looks, and stand where nothing turns them', () {
    Set<String> logs(Json part) => <String>{
      for (final Voxel v in grown(<String, dynamic>{'role': 'log', ...part}, <String, dynamic>{
        'materials': <Json>[
          <String, dynamic>{'role': 'log', 'block': 'minecraft:oak_log'},
          <String, dynamic>{'role': 'frame', 'block': 'minecraft:oak_log'},
          <String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'},
        ],
      }))
        if (v.block.startsWith('minecraft:oak_log')) v.block,
    };
    const String alongX = 'minecraft:oak_log[axis=x]', alongZ = 'minecraft:oak_log[axis=z]', upright = 'minecraft:oak_log';
    Json drawn(Json symbol) => <String, dynamic>{
      'drawing': <String, dynamic>{
        'legend': <Json>[<String, dynamic>{'symbol': '#', 'role': 'log', ...symbol}],
        'layers': <Json>[const <String, dynamic>{'rows': <String>['#']}],
      },
    };
    expect(logs(<String, dynamic>{'blocks': <Json>[const <String, dynamic>{'role': 'log'}]}), <String>{alongZ});
    expect(logs(<String, dynamic>{'blocks': <Json>[const <String, dynamic>{'role': 'log', 'turn': 90}]}), <String>{alongX});
    expect(logs(<String, dynamic>{'turn': 90, 'blocks': <Json>[const <String, dynamic>{'role': 'log'}]}), <String>{alongX});
    expect(logs(drawn(const <String, dynamic>{})), <String>{upright});
    expect(logs(drawn(const <String, dynamic>{'turn': 0})), <String>{alongZ});
    expect(logs(drawn(const <String, dynamic>{'fixture': <String, dynamic>{'block': 'minecraft:oak_log[axis=y]'}})), <String>{'minecraft:oak_log[axis=y]'});
    Json house(String frame) => <String, dynamic>{
      'building': <String, dynamic>{'width': 11, 'depth': 11, 'storeys': 2, 'frames': <String>[frame]},
    };
    expect(logs(house('CORNERS')), <String>{upright});
    expect(logs(house('TIMBER')), <String>{upright, alongX, alongZ});
  });

  test('the slanted sides of a round building have whole glass between the panes', () {
    int glass(num share) => building(<String, dynamic>{
      'width': 17, 'depth': 17, 'storeys': 2, 'storeyHeight': 6, 'footprints': <String>['OCTAGON'], 'slantedWindows': share, //
      'windows': <Json>[const <String, dynamic>{'height': 2, 'chance': 1}],
    }, <String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'},
        <String, dynamic>{'role': 'window', 'block': 'minecraft:white_stained_glass_pane'},
      ],
    }).where((Voxel v) => v.block == 'minecraft:white_stained_glass').length;
    expect(<int>[glass(0), glass(1)], <int>[0, 16]);
  });

  test('a building that moves stays on its plot', () {
    for (final (String name, Json settings) in <(String, Json)>[
      ('leans', <String, dynamic>{'lean': 2}),
      ('sways', <String, dynamic>{'sway': 2, 'footprints': <String>['ROUND']}),
      ('swells', <String, dynamic>{'swell': 1, 'foot': 3}),
      ('has skirts', <String, dynamic>{'skirt': 3, 'taper': 1}),
      ('has bay windows', <String, dynamic>{'oriels': 1, 'lean': 1}),
      ('has a chimney', <String, dynamic>{..._hearth, 'chimneys': <Json>[const <String, dynamic>{'width': 3, 'rise': 7, 'crooked': true}]}),
      ('sways with a chimney', <String, dynamic>{..._hearth, 'sway': 1}),
      ('has galleries', <String, dynamic>{'galleries': 1, 'sway': 1, 'footprints': <String>['OCTAGON']}),
    ]) {
      final List<Voxel> model = building(<String, dynamic>{
        'width': 19, 'depth': 19, 'storeys': 4, ...settings, //
      });
      for (final Iterable<int> side in <Iterable<int>>[model.map((Voxel v) => v.x), model.map((Voxel v) => v.z)]) {
        expect(side.reduce(math.max) - side.reduce(math.min) + 1, lessThanOrEqualTo(19), reason: 'a building that $name');
      }
    }
  });

  test('a chimney stands above the roof around it by what is asked', () {
    int high(int rise) => building(<String, dynamic>{
      'width': 15, 'depth': 13, 'storeys': 2, ..._hearth, //
      'roofs': <Json>[<String, dynamic>{'shape': 'FLAT', 'parapet': 0}],
      'chimneys': <Json>[<String, dynamic>{'width': 1, 'rise': rise}],
    }).where((Voxel v) => v.block == 'minecraft:chimney').map((Voxel v) => v.y).reduce(math.max);
    expect(<int>[high(4) - high(1), high(12) - high(4)], <int>[3, 8]);
  });

  test('a building that leans is higher up further to that side', () {
    double middle(List<Voxel> model, int from, int to) {
      final Iterable<int> x = <int>[for (final Voxel v in model) if (v.y >= from && v.y < to) v.x];
      return (x.reduce(math.max) + x.reduce(math.min)) / 2;
    }

    for (final (String side, num way) in <(String, num)>[('EAST', 1), ('WEST', -1)]) {
      final List<Voxel> model = building(<String, dynamic>{
        'width': 21, 'depth': 15, 'storeys': 3, 'storeyHeight': 5, 'lean': 2, 'leanSide': side, //
      });
      expect((middle(model, 11, 14) - middle(model, 0, 3)) * way, greaterThan(2), reason: side);
    }
  });

  test('a building draws only a roof whose condition holds', () {
    final Json settings = <String, dynamic>{
      'width': 11,
      'depth': 11,
      'roofs': <Json>[
        <String, dynamic>{'shape': 'FLAT', 'when': <String, dynamic>{'param': 'tall', 'max': 1}},
        <String, dynamic>{'shape': 'WITCH_HAT', 'pitch': 3, 'when': <String, dynamic>{'param': 'tall', 'min': 2}},
      ],
    };
    int height(int tall) => top(building(settings, <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'tall', 'value': tall}],
    }));
    expect(height(2), greaterThan(height(1) + 5));
  });

  test('a mushroom has gills below its cap and spots on it', () {
    final List<Voxel> model = building(<String, dynamic>{
      'width': 17,
      'depth': 17,
      'footprints': <String>['ROUND'],
      'roofs': <Json>[<String, dynamic>{'shape': 'MUSHROOM', 'overhang': 1, 'bulge': 2, 'spots': .3}],
    });
    expect(count(model, 'gill'), greaterThan(20));
    expect(count(model, 'spot'), inInclusiveRange(10, count(model, 'roof')));
    final Set<(int, int, int)> held = <(int, int, int)>{for (final Voxel v in model) (v.x, v.y, v.z)};
    for (final Voxel v in model) {
      if (v.block == 'minecraft:gill') expect(held, isNot(contains((v.x, v.y - 1, v.z))));
    }
  });

  test('ivy of the recipe stays outside, and that of a ruin does not', () {
    const Json house = <String, dynamic>{'width': 9, 'depth': 9, 'storeyHeight': 5};
    int leaves(Json rest) {
      final List<Voxel> model = building(house, <String, dynamic>{
        'materials': <Json>[<String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'}],
        ...rest,
      });
      expect(count(model, 'moss_block'), isPositive);
      return model.where((Voxel v) => v.block == 'minecraft:moss_block' && v.y < 5 && v.x.abs() < 3 && v.z.abs() < 3).length;
    }

    const List<Json> ivy = <Json>[<String, dynamic>{'block': 'minecraft:moss_block', 'at': 'SIDE', 'chance': 1}];
    expect(leaves(const <String, dynamic>{'decorations': ivy}), 0);
    expect(leaves(const <String, dynamic>{
      'wear': <String, dynamic>{'decay': .3, 'overgrowth': ivy},
    }), isPositive);
  });

  test('the walls of a narrow round tower move at the lines of its floors', () {
    Iterable<int> moves(int plot) {
      final List<Voxel> model = building(<String, dynamic>{
        'width': plot, 'depth': plot, 'storeys': 4, 'storeyHeight': 5, 'lean': 1, 'leanSide': 'EAST', 'raised': 0, //
        'footprints': <String>['ROUND'], 'windows': <Json>[<String, dynamic>{'chance': 0}], 'roofs': <Json>[<String, dynamic>{'shape': 'FLAT'}],
      });
      int east(int y) => model.where((Voxel v) => v.y == y && v.block == 'minecraft:upper').map((Voxel v) => v.x).reduce(math.max);
      return <int>[
        for (int y = 6; y < 19; y++)
          if (y % 5 != 4 && y % 5 != 0 && east(y) != east(y + 1)) y % 5,
      ];
    }

    expect(moves(13), isEmpty);
    expect(moves(25), isNotEmpty);
  });

  test('bay windows keep off skirts and low eaves', () {
    final Json low = <String, dynamic>{'width': 19, 'depth': 19, 'storeys': 1, 'roofs': <Json>[<String, dynamic>{'shape': 'WITCH_HAT'}]};
    expect(building(<String, dynamic>{...low, 'oriels': 1}).where((Voxel v) => v.block == 'minecraft:window').length,
        building(low).where((Voxel v) => v.block == 'minecraft:window').length);
    final Json skirts = <String, dynamic>{'width': 19, 'depth': 19, 'storeys': 3, 'skirt': 2};
    expect(building(<String, dynamic>{...skirts, 'oriels': 1}).toSet(), building(skirts).toSet());
  });
}
