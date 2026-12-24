import 'package:iris_studio/atlas.dart' show Json;

/// What Iris would answer for a crypt whose levels have their floors at [floors], under one block of grass.
Json crypt(List<int> floors) => <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': 'COMPLETE · 1 piece',
    'omitted': 0,
    'steps': <Json>[
      <String, dynamic>{
        'action': 'PLACE',
        'key': 'drawn:site',
        'reason': 'Planned by the layout',
        'bounds': <String, dynamic>{'minX': -4, 'minY': floors.last, 'minZ': -4, 'maxX': 4, 'maxY': floors.first + 6, 'maxZ': 4},
      },
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'drawn:site', 'drawn': true, 'model': 0},
  ],
  'diagnostics': <Json>[],
  'models': <Json>[
    <String, dynamic>{
      'palette': <String>['minecraft:stone'],
      'voxels': <int>[
        for (final int floor in floors)
          for (int y = floor; y <= floor + 6; y++)
            for (int x = -4; x <= 4; x++)
              if (y == floor || y == floor + 6 || x.abs() == 4) ...<int>[x, y, 0, 0],
      ],
    },
  ],
  'floors': floors,
  'ground': const <String, dynamic>{'palette': <String>[], 'voxels': <int>[]},
  'land': const <String, dynamic>{'palette': <String>['minecraft:grass_block'], 'voxels': <int>[0, 0, 0, 0]},
};
