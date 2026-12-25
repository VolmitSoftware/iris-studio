part of 'recipes.dart';

Json _theme(String name, Map<String, String> blocks) =>
    <String, dynamic>{'name': name, 'materials': _materials(blocks)};

/// The rooms of a small home, the kitchen beside or below the beds.
List<Json> _homeRooms() => <Json>[
  _room('kitchen', <Json>[
    _table,
    _piece('WALL', <Json>[_fixture('furnace'), _fixture('crafting_table', right: 1)]),
    _piece('CORNER', <Json>[_fixture('barrel', loot: _villageLoot)]),
    _lamp,
  ], <String, dynamic>{'least': 1, 'most': 1, 'levels': <String>['GROUND'], 'hearth': true}),
  _room('bedroom', <Json>[
    _piece('WALL', <Json>[_fixture('red_bed')]),
    _piece('CORNER', <Json>[_fixture('chest', loot: _villageLoot)]),
    _lamp,
  ], <String, dynamic>{'least': 1, 'most': 3, 'entrance': false}),
  _room('study', <Json>[
    _piece('WALL', <Json>[_fixture('bookshelf'), _fixture('bookshelf', up: 1)], <String, dynamic>{'row': <int>[1, 4]}),
    _piece('CORNER', <Json>[_fixture('lectern')]),
    _lamp,
  ], <String, dynamic>{'entrance': false}),
];

/// A timber house that leans over the street and widens toward its bent roof.
Json _crookedHouse() => <String, dynamic>{
  'variants': 10,
  'params': _plot(17, 21),
  'materials': _materials(<String, String>{'wall': 'white_terracotta', 'floor': 'spruce_planks', 'roof': 'dark_oak_planks'}),
  'themes': <Json>[
    _theme('timber', <String, String>{
      'wall': 'cobblestone',
      'upper': 'white_terracotta',
      'foundation': 'cobblestone',
      'frame': 'dark_oak_log',
      'trim': 'dark_oak_planks',
      'floor': 'spruce_planks',
      'roof': 'dark_oak_planks',
      'chimney': 'bricks',
    }),
    _theme('slate', <String, String>{
      'wall': 'stone_bricks',
      'upper': 'light_gray_terracotta',
      'foundation': 'cobbled_deepslate',
      'frame': 'stripped_spruce_log',
      'trim': 'spruce_planks',
      'floor': 'oak_planks',
      'roof': 'deepslate_tiles',
      'chimney': 'stone_bricks',
    }),
  ],
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'storeys': <int>[2, 3],
        'storeyHeight': 5,
        'frames': <String>['CORNERS', 'TIMBER'],
        'lean': <double>[0, 1],
        'sway': <double>[0, 1],
        'swell': .4,
        'foot': 1,
        'oriels': .6,
        'chimneys': <Json>[
          <String, dynamic>{'width': <int>[1, 2], 'rise': <int>[4, 7], 'crooked': true, 'pots': true},
        ],
        'mixedWindows': true,
        'windows': <Json>[
          <String, dynamic>{'width': 1, 'height': 2, 'shutters': .4},
          <String, dynamic>{'width': 2, 'height': 2, 'boxes': .4},
        ],
        'doors': <Json>[
          <String, dynamic>{'porch': 'CANOPY'},
          <String, dynamic>{'porch': 'NONE'},
        ],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'GABLE', 'pitch': 2, 'overhang': 2, 'bend': <int>[2, 4], 'sag': <int>[0, 1]},
          <String, dynamic>{'shape': 'HIP', 'pitch': 2, 'overhang': 2, 'bend': <int>[2, 4], 'tilt': <int>[0, 2], 'finial': 2},
        ],
        'rooms': _homeRooms(),
      },
    },
  ],
};

/// A round house under a mushroom cap, red or brown.
Json _mushroomHouse() => <String, dynamic>{
  'variants': 8,
  'params': _plot(15, 19),
  'materials': _materials(<String, String>{'wall': 'mushroom_stem', 'floor': 'birch_planks', 'roof': 'red_mushroom_block'}),
  'themes': <Json>[
    _theme('red', <String, String>{
      'wall': 'mushroom_stem',
      'foundation': 'mossy_cobblestone',
      'trim': 'birch_planks',
      'floor': 'birch_planks',
      'roof': 'red_mushroom_block',
      'spot': 'mushroom_stem',
      'gill': 'stripped_birch_wood',
    }),
    _theme('brown', <String, String>{
      'wall': 'mushroom_stem',
      'foundation': 'mossy_cobblestone',
      'trim': 'spruce_planks',
      'floor': 'spruce_planks',
      'roof': 'brown_mushroom_block',
      'spot': 'mushroom_stem',
      'gill': 'stripped_oak_wood',
    }),
  ],
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'footprints': <String>['ROUND'],
        'storeys': <int>[2, 3],
        'storeyHeight': 5,
        'sway': <double>[0, 1],
        'foot': 2,
        'windows': <Json>[
          <String, dynamic>{'width': 1, 'height': 2, 'sills': false},
        ],
        'doors': <Json>[
          <String, dynamic>{'shape': 'ROUND', 'porch': 'NONE'},
        ],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'MUSHROOM', 'pitch': <double>[.7, 1.1], 'overhang': 1, 'bulge': 2, 'spots': .25},
        ],
        'rooms': _homeRooms(),
      },
    },
  ],
};

/// Floors that narrow toward the top, each under a small roof with curled corners.
Json _pagoda() => <String, dynamic>{
  'variants': 6,
  'params': _plot(19, 23),
  'materials': _materials(<String, String>{
    'wall': 'white_terracotta',
    'foundation': 'stone_bricks',
    'frame': 'stripped_mangrove_log',
    'trim': 'mangrove_planks',
    'floor': 'dark_oak_planks',
    'roof': 'dark_prismarine',
    'finial': 'lightning_rod',
    'light': 'lantern',
  }),
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._fitted,
        'footprints': <String>['RECTANGLE', 'RECTANGLE', 'OCTAGON'],
        'storeys': <int>[3, 4],
        'storeyHeight': 5,
        'raised': 1,
        'frames': <String>['TIMBER'],
        'taper': 1,
        'skirt': 2,
        'windows': <Json>[
          <String, dynamic>{'width': 2, 'height': 2, 'sills': false},
        ],
        'doors': <Json>[
          <String, dynamic>{'width': 2, 'porch': 'NONE'},
        ],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'HIP', 'overhang': 3, 'sweep': 2, 'finial': 3, 'lanterns': true},
        ],
        'rooms': <Json>[
          _room('hall', <Json>[
            _piece('FAR_WALL', <Json>[_fixture('chest', loot: _villageLoot)]),
            _piece('CORNER', <Json>[_fixture('decorated_pot')], <String, dynamic>{'count': <int>[1, 3]}),
            _lamp,
          ], <String, dynamic>{'levels': <String>['GROUND']}),
          _room('library', <Json>[
            _table,
            _piece('WALL', <Json>[_fixture('bookshelf'), _fixture('bookshelf', up: 1)], <String, dynamic>{'row': <int>[1, 3], 'count': 2}),
            _lamp,
          ], <String, dynamic>{'levels': <String>['UPPER']}),
        ],
      },
    },
  ],
};
