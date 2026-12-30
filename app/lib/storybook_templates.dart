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

Json _wholeParam(String name, Object value) => <String, dynamic>{'name': name, 'whole': true, 'value': value};

List<Json> _houseParams({required bool tower}) => <Json>[
  _wholeParam('crookedness', tower ? 0 : <int>[0, 2]),
  _wholeParam('roof_bend', tower ? 0 : <int>[2, 4]),
  if (!tower) _wholeParam('roof_tilt', <int>[0, 2]),
  _wholeParam('room_size', <int>[32, 58]),
  _wholeParam('decor', <int>[1, 3]),
  _wholeParam('layout', <int>[0, 2]),
  ..._plot(17, 21),
];

/// A single roll moves all the walls. The roof can still bend on a straight house.
Json _houseBody() => <String, dynamic>{
  ..._fitted,
  'roofSalt': 1,
  'furnitureSalt': 1,
  'lean': <String, dynamic>{'param': 'crookedness', 'times': .9},
  'sway': <String, dynamic>{'param': 'crookedness', 'times': .4},
  'swell': <String, dynamic>{'param': 'crookedness', 'times': .23},
  'roomSize': <String, dynamic>{'param': 'room_size'},
  'rooms': <Json>[
    _houseRoom('kitchen', <Json>[_fixture('furnace'), _fixture('crafting_table', right: 1)], ground: true),
    _houseRoom('bedroom', <Json>[_fixture('red_bed')]),
    _houseRoom('study', <Json>[_fixture('lectern'), _fixture('bookshelf', right: 1), _fixture('bookshelf', right: 1, up: 1)]),
  ],
};

Json _placed(String spot, int layout, List<Json> blocks) => _piece(spot, blocks, <String, dynamic>{
  'when': <String, dynamic>{'param': 'layout', 'min': layout, 'max': layout},
  'count': <String, dynamic>{'param': 'decor'},
});

Json _houseRoom(String name, List<Json> feature, {bool ground = false}) => _room(name, <Json>[
  _piece('CORNER', <Json>[_fixture('chest', loot: _villageLoot)], <String, dynamic>{'chance': .65}),
  _placed('WALL', 0, feature),
  _placed('MIDDLE', 1, feature),
  _placed('FAR_WALL', 2, feature),
  if (ground) <String, dynamic>{..._table, 'when': <String, dynamic>{'param': 'decor', 'min': 2}},
  _piece('WALL', <Json>[_fixture('bookshelf')], <String, dynamic>{
    'row': <int>[1, 3],
    'when': <String, dynamic>{'param': 'decor', 'min': 3},
  }),
  <String, dynamic>{..._lamp, 'when': <String, dynamic>{'param': 'decor', 'min': 1}},
], <String, dynamic>{
  'levels': <String>[ground ? 'GROUND' : 'UPPER'],
  if (ground) ...<String, dynamic>{'hearth': true, 'least': 1},
});

Json _houseRoof(String shape, {int? finial}) => <String, dynamic>{
  'shape': shape,
  'pitch': 2,
  'overhang': 2,
  'bend': <String, dynamic>{'param': 'roof_bend'},
  'tilt': <String, dynamic>{'param': 'roof_tilt'},
  'finial': ?finial,
};

/// A timber house that can lean over the street and widen toward its bent roof.
Json _crookedHouse() => <String, dynamic>{
  'variants': 10,
  'params': _houseParams(tower: false),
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
        ..._houseBody(),
        'footprints': _houseFootprints(),
        'storeys': <int>[2, 4],
        'storeyHeight': 5,
        'frames': <String>['CORNERS', 'TIMBER'],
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
        'roofs': <Json>[_houseRoof('GABLE'), _houseRoof('HIP', finial: 2), _houseRoof('MANSARD')],
      },
    },
  ],
};

Json _domedTower() => <String, dynamic>{
  'variants': 8,
  'params': _houseParams(tower: true),
  'materials': _materials(<String, String>{
    'wall': 'smooth_sandstone', 'foundation': 'cut_sandstone', 'frame': 'prismarine_bricks',
    'floor': 'jungle_planks', 'roof': 'oxidized_copper', 'trim': 'dark_prismarine',
    'finial': 'gold_block', 'light': 'lantern',
  }),
  'parts': <Json>[
    <String, dynamic>{
      'building': <String, dynamic>{
        ..._houseBody(),
        'footprints': _towerFootprints(),
        'storeys': <int>[3, 5],
        'storeyHeight': 5,
        'frames': <String>['COURSES'],
        'galleries': .7,
        'windows': <Json>[<String, dynamic>{'width': 1, 'height': 3, 'surrounds': true}],
        'doors': <Json>[<String, dynamic>{'shape': 'ARCHED', 'surround': true}],
        'roofs': <Json>[
          <String, dynamic>{'shape': 'DOME', 'pitch': 1, 'ribs': 4, 'finial': 2},
          <String, dynamic>{
            'shape': 'ONION', 'pitch': 2, 'bulge': 2, 'finial': 3, 'ribs': 4,
            'bend': <String, dynamic>{'param': 'roof_bend'},
          },
        ],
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
