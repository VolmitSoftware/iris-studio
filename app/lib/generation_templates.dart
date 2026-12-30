part of 'recipes.dart';

Json _link(String name, {num? times, num? plus}) => {'param': name, 'times': ?times, 'plus': ?plus};

Json _umbrellaTree() => {
  'seed': 309,
  'variants': 6,
  'rootRole': 'wood',
  'canopyRole': 'leaves',
  'joined': true,
  'materials': _materials({'wood': 'acacia_log', 'leaves': 'acacia_leaves'}),
  'params': [
    {
      'name': 'wind',
      'value': [.06, .28],
    },
    {
      'name': 'size',
      'value': [7, 11],
    },
    {
      'name': 'rise',
      'value': _link('size'),
      'formula': {'operation': 'MULTIPLY', 'b': .85},
    },
  ],
  'parts': [
    {
      'role': 'wood',
      'colony': {
        'crown': 'UMBRELLA',
        'trunk': [4, 7],
        'trunkRadius': .83,
        'radius': _link('size'),
        'height': _link('rise'),
        'points': 180,
        'gnarl': .18,
        'spacing': 1.65,
        'sweep': [0, 3],
        'bias': {'x': _link('wind'), 'y': .1},
        'avoid': {'x': -4, 'y': 10},
        'clearance': 3,
        'part': {
          'role': 'leaves',
          'mode': 'FILL',
          'blob': {
            'radius': [2.2, 2.9],
            'height': 1.67,
            'depth': 1.15,
            'jitter': .18,
          },
        },
      },
    },
  ],
  'warps': [
    {
      'x': 3,
      'z': 2,
      'fade': 12,
      'mask': {
        'on': ['leaves'],
        'threshold': .32,
      },
    },
  ],
};

Json _balloonTree() => {
  'seed': 309,
  'variants': 6,
  'rootRole': 'wood',
  'canopyRole': 'leaves',
  'joined': true,
  'materials': _materials({'wood': 'stripped_dark_oak_log', 'leaves': 'cherry_leaves'}),
  'themes': [
    _theme('Blossom', {'leaves': 'cherry_leaves'}),
    _theme('Lime', {'leaves': 'azalea_leaves'}),
    _theme('Silver', {'leaves': 'pale_oak_leaves'}),
  ],
  'params': [
    _wholeParam('size', [4, 7]),
    _wholeParam('fullness', [6, 11]),
  ],
  'parts': [
    {
      'role': 'wood',
      'stem': {
        'length': [8, 12],
        'radius': .9,
        'sway': 1.2,
      },
      'children': [
        {
          'role': 'leaves',
          'offset': {'y': _link('size')},
          'blob': {
            'radius': _link('size'),
            'height': _link('size', times: 1.6),
            'depth': _link('size'),
            'profile': [
              [0, .15],
              [.09, .32],
              [.28, .71],
              [.44, .92],
              [.6, 1],
              [.72, .96],
              [.84, .82],
              [.94, .54],
              [1, .2],
            ],
          },
        },
        {
          'role': 'wood',
          'stem': {'pitch': 90, 'length': _link('size', times: 2.25), 'radius': .5},
          'children': [
            {
              'branches': {
                'pitch': 20,
                'count': 7,
                'along': {'from': .33, 'to': .87},
                'azimuth': 'GOLDEN',
                'part': {
                  'stem': {'length': _link('size', times: .62)},
                },
              },
            },
          ],
        },
        {
          'role': 'leaves',
          'offset': {'y': -1},
          'blob': {'radius': 1.6, 'height': .5, 'depth': .8},
        },
      ],
    },
  ],
  'warps': [
    {
      'mode': 'INFLATE',
      'amount': _link('fullness'),
      'span': 16,
      'pivotY': 5,
      'mask': {
        'on': ['leaves'],
      },
    },
  ],
};

Json _disassemblingHouse() {
  final doc = _crookedHouse();
  (doc['params'] as List).add(_wholeParam('gap', 3));
  doc['warps'] = [
    {
      'mode': 'EXPLODE',
      'amount': _link('gap'),
      'span': 5,
      'mask': {'bottom': 5},
    },
  ];
  return doc;
}

/// Recursive copies use the same building rule, with independent roof and window
/// draws. The age and floor count are shared by the whole family.
Json _branchingManor() {
  final doc = _crookedHouse();
  final main = doc['parts'][0] as Json;
  final house = main['building'] as Json;
  final params = doc['params'] as List<Json>;
  params.first['value'] = 0;
  params.first['formula'] = {'operation': 'PICK', 'b': 1, 'c': 2};
  params.addAll([
    {'name': 'age', 'value': .45},
    {
      'name': 'damage',
      'value': _link('age', times: 2, plus: -1),
      'formula': {'operation': 'CLAMP', 'b': 0, 'c': 1},
    },
    _wholeParam('floors', [2, 4]),
    {'name': 'wing_floors', 'whole': true, 'value': _link('floors', plus: -1)},
    _wholeParam('sides', [1, 2]),
    {
      'name': 'tower',
      'value': 0,
      'formula': {'operation': 'PICK', 'low': .35, 'high': 1, 'b': 1, 'c': 1},
    },
  ]);
  house['storeys'] = _link('floors');
  (house['rooms'] as List).add(
    _room(
      'pantry',
      [
        _piece('WALL', [_fixture('barrel'), _fixture('barrel', up: 1)]),
      ],
      {
        'beside': 'kitchen',
        'levels': ['GROUND'],
        'most': 1,
        'weight': 3,
      },
    ),
  );
  Json wings(int side) => {
    'when': {'param': 'sides', 'min': side < 0 ? 1 : 2},
    'branches': {
      'count': 1,
      'depth': 2,
      'along': {'from': 0, 'to': 0},
      'part': {
        'when': {'param': 'age', 'min': .2},
        'offset': {
          'x': side * 12,
          'z': [0, 3],
        },
        'building': {
          ..._houseBody(),
          'width': 13,
          'depth': 15,
          'storeys': _link('wing_floors'),
          'storeyHeight': 5,
          'lean': 0,
          'sway': 0,
          'swell': 0,
          'footprints': ['RECTANGLE'],
          'frames': ['TIMBER', 'CORNERS'],
          'roofs': [
            {'shape': 'HIP', 'pitch': 1, 'overhang': 1},
            {'shape': 'GABLE', 'pitch': 1, 'overhang': 1},
          ],
          'windows': [
            {'height': 2, 'width': 1, 'shutters': .45},
          ],
          'doors': [
            {'porch': 'NONE'},
          ],
        },
      },
    },
  };
  main['children'] = [
    wings(-1),
    wings(1),
    {
      'at': 0,
      'when': {'param': 'age', 'min': .35},
      'children': [
        {
          'when': {'param': 'tower', 'min': 1},
          'offset': {'z': -11},
          'building': {
            'width': 11,
            'depth': 11,
            'storeys': _link('floors', plus: 2),
            'storeyHeight': 5,
            'footprints': ['OCTAGON'],
            'roofs': [
              {'shape': 'CONE', 'pitch': 2, 'finial': 3},
            ],
          },
        },
      ],
    },
  ];
  doc['warps'] = [
    {
      'mode': 'ERODE',
      'amount': 1,
      'mask': {'bottom': 6},
      'when': {'param': 'age', 'min': .6},
    },
    {
      'mode': 'FRACTURE',
      'amount': 2,
      'span': 8,
      'mask': {'bottom': 10},
      'when': {'param': 'age', 'min': .74},
    },
    {
      'mode': 'COLLAPSE',
      'amount': 14,
      'mask': {'bottom': 4},
      'when': {'param': 'age', 'min': .82},
    },
  ];
  doc['wear'] = {
    'decay': _link('damage'),
    'rubble': .45,
    'keep': ['foundation'],
  };
  doc['variants'] = 6;
  return doc;
}

/// The wall and its window row share a span. Each window is one editable
/// module, including the jambs, sill and occasional planter.
Json _fittedGallery() {
  Json box(String role, Object w, int height, int depth, {Object x = 0, int y = 0, int z = 0}) => {
    'role': role,
    'offset': {'x': x, 'y': y, 'z': z},
    'box': {'width': w, 'height': height, 'depth': depth},
  };
  final width = _link('span', times: 2, plus: 1);
  return {
    'seed': 650,
    'variants': 6,
    'params': [
      {
        'name': 'span',
        'value': [10, 16],
        'whole': true,
      },
      {'name': 'bay', 'value': 6},
      {'name': 'damp', 'value': .53},
    ],
    'materials': [
      {
        'role': 'wall',
        'block': 'minecraft:bricks',
        'rules': [
          {'site': 'CORNER', 'block': 'minecraft:polished_andesite'},
          {
            'field': {'style': 'SIMPLEX', 'zoom': .24},
            'threshold': _link('damp'),
            'height': {'to': .45},
            'block': 'minecraft:mossy_stone_bricks',
          },
        ],
      },
      ..._materials({
        'foundation': 'deepslate_tiles',
        'frame': 'dark_oak_planks',
        'window': 'light_blue_stained_glass',
        'trim': 'smooth_sandstone',
        'roof': 'oxidized_cut_copper',
        'flowers': 'flowering_azalea_leaves',
      }),
    ],
    'parts': [
      box('foundation', width, 1, 3),
      box('wall', width, 7, 1, y: 1),
      for (final direction in [-1, 1]) box('frame', 1, 7, 3, x: _link('span', times: direction), y: 1),
      {
        'cluster': {
          'layout': 'BAYS',
          'radius': _link('span'),
          'facing': 0,
          'margin': 1,
          'spacing': _link('bay'),
          'part': {
            'children': [
              box('window', 3, 4, 1, y: 2),
              for (final x in [-2, 2]) box('trim', 1, 5, 2, x: x, y: 1, z: 1),
              box('trim', 5, 1, 2, y: 6, z: 1),
              box('frame', 3, 1, 2, y: 1, z: 1),
              {...box('flowers', 3, 1, 1, y: 2, z: 1), 'chance': .55},
            ],
          },
        },
      },
      box('frame', width, 1, 3, y: 7),
      box('roof', _link('span', times: 2, plus: 3), 1, 5, y: 8),
      box('roof', width, 1, 3, y: 9),
      box('trim', width, 1, 1, y: 10),
    ],
    'warps': [
      {
        'mode': 'SHEAR',
        'span': 10,
        'amount': 2,
        'mask': {'protectAccess': true},
      },
    ],
  };
}
