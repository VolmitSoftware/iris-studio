import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

typedef _At = (int, int, int);

const List<Json> _materials = <Json>[
  <String, dynamic>{'role': 'rock', 'block': 'minecraft:stone'},
  <String, dynamic>{'role': 'cap', 'block': 'minecraft:glowstone'},
  <String, dynamic>{'role': 'leaf', 'block': 'minecraft:oak_leaves'},
  <String, dynamic>{'role': 'chain', 'block': 'minecraft:iron_chain'},
  <String, dynamic>{'role': 'vine', 'block': 'minecraft:vine'},
  <String, dynamic>{'role': 'drip', 'block': 'minecraft:pointed_dripstone'},
];

const Json _climbing = <String, dynamic>{
  'stem': <String, dynamic>{'length': 20, 'pitch': 35, 'azimuth': 90},
};

/// The pairs that meet at an edge or corner with no way around through the blocks right beside them.
List<String> _edges(Map<_At, String> blocks) {
  final List<String> found = <String>[];
  for (final _At at in blocks.keys) {
    for (int x = -1; x <= 1; x++) {
      for (int y = -1; y <= 1; y++) {
        for (int z = -1; z <= 1; z++) {
          if (x.abs() + y.abs() + z.abs() < 2) continue;
          final _At to = (at.$1 + x, at.$2 + y, at.$3 + z);
          if (blocks.containsKey(to) && !_isWayAround(blocks, at, (x, y, z))) found.add('${blocks[at]} $at / ${blocks[to]} $to');
        }
      }
    }
  }
  return found;
}

bool _isWayAround(Map<_At, String> blocks, _At from, _At step) {
  final List<_At> open = <_At>[(0, 0, 0)];
  final Set<_At> seen = <_At>{};
  final bool corner = step.$1 * step.$2 * step.$3 != 0;
  bool near(int at, int step) {
    final int room = corner || step == 0 ? 1 : 0;
    return at >= math.min(0, step) - room && at <= math.max(0, step) + room;
  }

  while (open.isNotEmpty) {
    final _At here = open.removeLast();
    if (here == step) return true;
    for (final (int x, int y, int z) in const <_At>[(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)]) {
      final _At next = (here.$1 + x, here.$2 + y, here.$3 + z);
      if (near(next.$1, step.$1) &&
          near(next.$2, step.$2) &&
          near(next.$3, step.$3) &&
          blocks.containsKey((from.$1 + next.$1, from.$2 + next.$2, from.$3 + next.$3)) &&
          seen.add(next)) {
        open.add(next);
      }
    }
  }
  return false;
}

void main() {
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  Map<_At, String> grown(Object parts, {bool? joined, List<Json> materials = _materials, int variant = 0, Pack? source}) {
    final Recipe recipe = Recipe(Schemas.copy(<String, dynamic>{
      'materials': materials,
      'joined': ?joined,
      'parts': parts is List ? parts : <Object>[parts],
    }) as Json);
    expect(recipe.issues, isEmpty);
    return <_At, String>{
      for (final Voxel v in Growth(source ?? pack, recipe, 42, variant).model().voxels) (v.x, v.y, v.z): v.block,
    };
  }

  Json joined(Json part, [bool value = true]) => <String, dynamic>{...part, 'joined': value};

  test('every kind of part is joined by sides', () {
    const Map<String, Json> thin = <String, Json>{
      'leaning stem': <String, dynamic>{
        'stem': <String, dynamic>{'length': <int>[14, 18], 'lean': <int>[30, 60]},
      },
      'winding stem': <String, dynamic>{
        'stem': <String, dynamic>{'length': 16, 'helixRadius': 2.5, 'helixTurns': 2},
      },
      'stem over corners': <String, dynamic>{
        'stem': <String, dynamic>{'length': 14, 'pitch': 35, 'azimuth': 45},
      },
      'rough stem': <String, dynamic>{
        'stem': <String, dynamic>{'length': 14, 'radius': 1, 'roughness': .9, 'jitter': .5, 'lean': 40},
      },
      'branches': <String, dynamic>{
        'stem': <String, dynamic>{'length': 10},
        'children': <Json>[
          <String, dynamic>{
            'branches': <String, dynamic>{
              'count': 8,
              'pitch': 35,
              'part': <String, dynamic>{'stem': <String, dynamic>{'length': 7}},
            },
          },
        ],
      },
      'colony': <String, dynamic>{
        'colony': <String, dynamic>{'part': <String, dynamic>{'stem': <String, dynamic>{'length': 5}}},
      },
      'field': <String, dynamic>{
        'field': <String, dynamic>{'height': 16, 'radius': 5, 'erosion': .8, 'scale': 2, 'holes': .6},
      },
      'cluster': <String, dynamic>{
        'cluster': <String, dynamic>{
          'layout': 'RING',
          'count': 9,
          'radius': 2,
          'part': <String, dynamic>{'stem': <String, dynamic>{'length': 3}},
        },
      },
      'child beside its parent': <String, dynamic>{
        'stem': <String, dynamic>{'length': 6},
        'children': <Json>[
          <String, dynamic>{
            'at': .4,
            'offset': <String, dynamic>{'x': 1, 'z': 1},
            'stem': <String, dynamic>{'length': 3},
          },
        ],
      },
    };
    thin.forEach((String kind, Json part) {
      bool open = false;
      for (int variant = 0; variant < 6; variant++) {
        final Map<_At, String> plain = grown(part, variant: variant), whole = grown(joined(part), variant: variant);
        open |= _edges(plain).isNotEmpty;
        expect(_edges(whole), isEmpty, reason: '$kind $variant');
        expect(whole.keys, containsAll(plain.keys), reason: kind);
      }
      expect(open, isTrue, reason: '$kind meets at edges on its own');
    });
  });

  test('a part is joined like its parent, and one at the base like the recipe says', () {
    Json leaning(bool? parent, bool? child) => <String, dynamic>{
      'stem': <String, dynamic>{'length': 8, 'lean': 40, 'facing': 90},
      'joined': ?parent,
      'children': <Json>[
        <String, dynamic>{
          'role': 'cap',
          'stem': <String, dynamic>{'length': 9, 'lean': 40, 'facing': 90},
          'joined': ?child,
        },
      ],
    };
    final Map<_At, String> plain = grown(leaning(null, null)), all = grown(leaning(true, null));
    expect(_edges(plain), isNotEmpty);
    expect(_edges(all), isEmpty);
    expect(grown(leaning(null, null), joined: true), all);
    expect(grown(leaning(false, null), joined: true), plain);
    expect(grown(leaning(false, null)), plain);
    final List<String> left = _edges(grown(leaning(null, true)));
    expect(left, isNotEmpty);
    expect(left.where((String edge) => edge.contains('glowstone')), isEmpty);
  });

  test('the added blocks belong to their part', () {
    final Growth growth = Growth(pack, Recipe(<String, dynamic>{
      'materials': _materials,
      'joined': true,
      'parts': <Json>[_climbing, <String, dynamic>{'offset': <String, dynamic>{'x': 9}, ..._climbing}],
    }), 42, 0);
    int blocks(String part) => growth.model(part).voxels.length;
    expect(blocks('parts.0'), greaterThan(20));
    expect(blocks('parts.0') + blocks('parts.1'), growth.model().voxels.length);
  });

  test('what hangs or grows may meet at edges and makes room for the rest', () {
    for (final String role in <String>['leaf', 'chain', 'vine', 'drip']) {
      final Json part = <String, dynamic>{'role': role, ..._climbing};
      expect(grown(joined(part)), grown(part), reason: role);
    }
    final Map<_At, String> crowned = grown(joined(<String, dynamic>{
      ..._climbing,
      'children': <Json>[
        <String, dynamic>{'role': 'leaf', 'mode': 'FILL', 'at': .5, 'blob': <String, dynamic>{'radius': 4}},
      ],
    }));
    expect(crowned.values.where((String block) => block.contains('leaves')), isNotEmpty);
    expect(_edges(<_At, String>{
      for (final MapEntry<_At, String> block in crowned.entries)
        if (block.value.contains('stone')) block.key: block.value,
    }), isEmpty);
  });

  test('bumps that hold on to the same side stay apart', () {
    List<Json> bumps(int y) => <Json>[
      <String, dynamic>{'box': <String, dynamic>{'width': 5, 'height': 1, 'depth': 5}},
      for (final int at in <int>[0, 1])
        <String, dynamic>{
          'offset': <String, dynamic>{'x': at, 'y': y, 'z': at},
          'blob': <String, dynamic>{'radius': 0},
        },
    ];
    expect(grown(bumps(1), joined: true), grown(bumps(1)));
    expect(grown(bumps(4), joined: true), hasLength(grown(bumps(4)).length + 1));
  });

  test('blocks of a placed object make no room', () {
    final Pack source = pack.write('procedural/bush.json', <String, dynamic>{
      'materials': <Json>[_materials[2]],
      'parts': <Json>[
        <String, dynamic>{'blob': <String, dynamic>{'radius': 3}},
      ],
      'variants': 1,
    });
    List<Json> twigs(Json bush) => <Json>[
      bush,
      for (final int at in <int>[0, 1])
        <String, dynamic>{
          'offset': <String, dynamic>{'x': at, 'y': 2 + at},
          'blob': <String, dynamic>{'radius': 0},
        },
    ];
    final List<Json> placed = twigs(<String, dynamic>{
      'object': <String, dynamic>{'place': <String>['procedural/bush']},
    });
    expect(grown(placed, joined: true, source: source), grown(placed, source: source));
    final List<Json> own = twigs(<String, dynamic>{'role': 'leaf', 'blob': <String, dynamic>{'radius': 3}});
    int stones(Map<_At, String> blocks) => blocks.values.where((String block) => block == 'minecraft:stone').length;
    expect(stones(grown(own, joined: true)), stones(grown(own)) + 1);
  });

  test('what is drawn by chance stays the same when blocks are added', () {
    final List<Json> mixed = <Json>[
      <String, dynamic>{
        'role': 'rock',
        'block': 'minecraft:stone',
        'rules': <Json>[<String, dynamic>{'chance': .5, 'block': 'minecraft:tuff'}],
      },
    ];
    Map<_At, String> beside({required bool bumps}) => grown(<Json>[
      joined(<String, dynamic>{'blob': <String, dynamic>{'radius': 4}}),
      for (final int at in <int>[0, 1])
        joined(<String, dynamic>{
          'offset': <String, dynamic>{'x': 20 + at, 'y': at},
          'blob': <String, dynamic>{'radius': 0},
        }, bumps),
    ], materials: mixed);
    final Map<_At, String> apart = beside(bumps: false), whole = beside(bumps: true);
    expect(whole, hasLength(apart.length + 1));
    expect(<_At, String>{...whole, ...apart}, whole);
  });
}
