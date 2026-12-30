part of 'recipes.dart';

/// The buildings a recipe can start from. Those of [recipeTemplates] grow in biomes.
const List<String> buildingTemplates = <String>[
  'Cottage',
  'Crooked house',
  'Domed tower',
  'Mushroom house',
  'Pagoda',
  'Stone tower',
  'Ruined house',
  'Branching manor',
  'Disassembling house',
];

const List<String> _villageLoot = <String>['minecraft:chests/village/village_plains_house'];

Json _fixture(String block, {int right = 0, int up = 0, int out = 0, List<String>? loot}) => <String, dynamic>{
  if (right != 0) 'right': right,
  if (up != 0) 'up': up,
  if (out != 0) 'out': out,
  'fixture': <String, dynamic>{'block': 'minecraft:$block', 'loot': ?loot},
};

Json _cut(String form, {int right = 0, int up = 0, int out = 0, int turn = 0, bool upper = false}) => <String, dynamic>{
  if (right != 0) 'right': right,
  if (up != 0) 'up': up,
  if (out != 0) 'out': out,
  'form': form,
  if (turn != 0) 'turn': turn,
  if (upper) 'upper': true,
};

Json _piece(String at, List<Json> blocks, [Json rest = const <String, dynamic>{}]) =>
    <String, dynamic>{'at': at, ...rest, 'blocks': blocks};

final Json _lamp = _piece('CEILING', <Json>[
  <String, dynamic>{'role': 'light'},
]);

final Json _table = _piece('MIDDLE', <Json>[
  _cut('FENCE'),
  _cut('PRESSURE_PLATE', up: 1),
  _cut('STAIRS', out: -1),
  _cut('STAIRS', out: 1, turn: 180),
]);

Json _room(String name, List<Json> furniture, [Json rest = const <String, dynamic>{}]) =>
    <String, dynamic>{'name': name, ...rest, 'furniture': furniture};

List<Json> _materials(Map<String, String> blocks) => <Json>[
  for (final MapEntry<String, String> block in blocks.entries)
    <String, dynamic>{'role': block.key, 'block': 'minecraft:${block.value}'},
];

List<Json> _plot(int least, int most) => <Json>[
  for (final String side in <String>['width', 'depth'])
    <String, dynamic>{'name': side, 'whole': true, 'value': <int>[least, most]},
];

const Json _fitted = <String, dynamic>{
  'width': <String, dynamic>{'param': 'width'},
  'depth': <String, dynamic>{'param': 'depth'},
};

List<String> _towerFootprints() => <String>['ROUND', 'OCTAGON'];
List<String> _houseFootprints() => <String>['RECTANGLE', 'L', 'T'];

/// A small timber house that fits the plot it gets, with an oak and a spruce theme.
Json _cottage() => <String, dynamic>{
  'variants': 8,
  'params': _plot(9, 13),
  'materials': _materials(<String, String>{'wall': 'white_terracotta', 'floor': 'oak_planks', 'roof': 'spruce_planks'}),
  'themes': <Json>[
    <String, dynamic>{
      'name': 'oak',
      'materials': _materials(<String, String>{
        'wall': 'white_terracotta',
        'foundation': 'cobblestone',
        'frame': 'oak_log',
        'trim': 'oak_planks',
        'floor': 'oak_planks',
        'roof': 'spruce_planks',
        'chimney': 'bricks',
      }),
    },
    <String, dynamic>{
      'name': 'spruce',
      'materials': _materials(<String, String>{
        'wall': 'cobblestone',
        'upper': 'spruce_planks',
        'foundation': 'cobblestone',
        'frame': 'stripped_spruce_log',
        'trim': 'spruce_planks',
        'floor': 'spruce_planks',
        'roof': 'dark_oak_planks',
        'chimney': 'stone_bricks',
      }),
    },
  ],
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'footprints': <String>['RECTANGLE', 'RECTANGLE', 'L'],
        'storeys': <int>[1, 2],
        'frames': <String>['TIMBER'],
        'windows': <Json>[
          <String, dynamic>{'width': 1, 'height': 2, 'shutters': .5},
          <String, dynamic>{'width': 2, 'height': 2, 'boxes': .5},
        ],
        'doors': <Json>[
          <String, dynamic>{'porch': 'CANOPY'},
          <String, dynamic>{'porch': 'NONE'},
        ],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'GABLE', 'pitch': 1, 'ridge': 'SIDEWAYS'},
          <String, dynamic>{'shape': 'GABLE', 'pitch': 1.5, 'ridge': 'FRONT_TO_BACK'},
        ],
        'rooms': <Json>[
          _room('living room', <Json>[
            _table,
            _piece('CORNER', <Json>[_fixture('chest', loot: _villageLoot)]),
            _piece('WALL', <Json>[_fixture('bookshelf'), _fixture('bookshelf', up: 1)], <String, dynamic>{'row': <int>[1, 3]}),
            _lamp,
          ], <String, dynamic>{'least': 1, 'most': 1, 'levels': <String>['GROUND'], 'hearth': true}),
          _room('kitchen', <Json>[
            _piece('WALL', <Json>[
              _fixture('furnace'),
              _fixture('crafting_table', right: 1),
              _cut('SLAB', right: 2, upper: true),
            ]),
            _piece('WALL', <Json>[_fixture('barrel')], <String, dynamic>{'count': <int>[1, 2]}),
            _lamp,
          ], <String, dynamic>{'most': 1, 'levels': <String>['GROUND']}),
          _room('bedroom', <Json>[
            _piece('WALL', <Json>[_fixture('red_bed')]),
            _piece('CORNER', <Json>[_fixture('chest', loot: _villageLoot)]),
            _lamp,
          ], <String, dynamic>{'least': 1, 'most': 3, 'entrance': false}),
        ],
      },
    },
  ],
};

/// A round tower with a guard room under a room with beds.
Json _tower() => <String, dynamic>{
  'variants': 6,
  'params': _plot(11, 13),
  'materials': _materials(<String, String>{
    'wall': 'stone_bricks',
    'foundation': 'cobblestone',
    'trim': 'polished_andesite',
    'floor': 'spruce_planks',
    'roof': 'deepslate_tiles',
  }),
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'footprints': _towerFootprints(),
        'storeys': <int>[3, 4],
        'storeyHeight': 5,
        'crown': 1,
        'windows': <Json>[
          <String, dynamic>{'width': 1, 'height': 2, 'chance': .6, 'sills': false},
        ],
        'doors': <Json>[
          <String, dynamic>{'shape': 'ARCHED'},
        ],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'CONE', 'pitch': 2},
          <String, dynamic>{'shape': 'FLAT', 'battlements': true},
        ],
        'rooms': <Json>[
          _room('guard room', <Json>[
            _table,
            _piece('WALL', <Json>[_fixture('barrel')], <String, dynamic>{'row': <int>[1, 3]}),
            _lamp,
          ], <String, dynamic>{'levels': <String>['GROUND']}),
          _room('beds', <Json>[
            _piece('WALL', <Json>[_fixture('red_bed')], <String, dynamic>{'count': 2}),
            _piece('WALL', <Json>[
              _fixture('chest', loot: <String>['minecraft:chests/village/village_weaponsmith']),
            ]),
            _lamp,
          ], <String, dynamic>{'levels': <String>['UPPER']}),
        ],
      },
    },
  ],
};

/// A stone house that has lost its roof and much of its walls.
Json _ruin() => <String, dynamic>{
  'variants': 12,
  'params': _plot(9, 15),
  'materials': _materials(<String, String>{
    'wall': 'cobblestone',
    'foundation': 'mossy_cobblestone',
    'frame': 'dark_oak_log',
    'floor': 'dark_oak_planks',
    'roof': 'dark_oak_planks',
  }),
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'footprints': _houseFootprints(),
        'storeys': <int>[1, 2],
        'windows': <Json>[const <String, dynamic>{}],
        'doors': <Json>[const <String, dynamic>{}],
        'rooms': <Json>[
          _room('empty room', <Json>[
            _piece('CORNER', <Json>[
              _fixture('chest', loot: <String>['minecraft:chests/simple_dungeon']),
            ], <String, dynamic>{'chance': .4}),
            _piece('CORNER', <Json>[_fixture('cobweb', up: 2)], <String, dynamic>{'count': <int>[1, 3]}),
          ]),
        ],
      },
    },
  ],
  'wear': <String, dynamic>{
    'decay': <double>[.4, .8],
    'keep': <String>['foundation'],
    'overgrowth': <Json>[
      <String, dynamic>{'block': 'minecraft:vine', 'chance': .4, 'pattern': 'PATCHES'},
      <String, dynamic>{'block': 'minecraft:moss_carpet', 'at': 'ABOVE', 'on': <String>['floor', 'foundation'], 'chance': .4, 'pattern': 'PATCHES'},
    ],
  },
};
