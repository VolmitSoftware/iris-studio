import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_tools.dart';

import 'package:test/test.dart';

const String stone = 'minecraft:stone', stairs = 'minecraft:oak_stairs[facing=north,half=bottom]', path = 'minecraft:dirt_path';

/// An answer of Iris: one house that stands twice, a path between them and the land beside it.
final Json answer = <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': 'COMPLETE · 2 pieces',
    'omitted': 0,
    'steps': <Json>[
      for (final int x in <int>[-4, 4])
        <String, dynamic>{
          'action': 'PLACE',
          'key': 'procedural/house',
          'reason': 'Planned by the layout',
          'bounds': <String, dynamic>{'minX': x - 1, 'minY': 0, 'minZ': -1, 'maxX': x + 1, 'maxY': 1, 'maxZ': 1},
        },
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': -4, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/house', 'model': 0},
    <String, dynamic>{'x': 4, 'y': 0, 'z': 0, 'north': 'EAST_POSITIVE_X', 'object': 'procedural/house', 'model': 0},
  ],
  'diagnostics': <Json>[],
  'models': <Json>[
    <String, dynamic>{
      'palette': <String>[stone, stairs],
      'voxels': <int>[0, 0, 0, 0, 1, 0, 0, 1],
    },
  ],
  'ground': <String, dynamic>{
    'palette': <String>[path, 'minecraft:cobblestone_wall'],
    'voxels': <int>[0, 0, 0, 0, 0, 1, 9, 1, -4, 0, 0, 0],
  },
  'land': <String, dynamic>{
    'palette': <String>['minecraft:grass_block'],
    'voxels': <int>[1, 0, 0, 0],
  },
};

/// A crypt of two levels with a tomb on the first, under one block of grass.
final Json crypt = <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': 'COMPLETE · 2 pieces',
    'omitted': 0,
    'steps': <Json>[
      <String, dynamic>{
        'action': 'PLACE',
        'key': 'drawn:site',
        'reason': 'Planned by the layout',
        'bounds': <String, dynamic>{'minX': -8, 'minY': -20, 'minZ': -8, 'maxX': 8, 'maxY': 20, 'maxZ': 8},
      },
      <String, dynamic>{
        'action': 'PLACE',
        'key': 'procedural/tomb',
        'reason': 'Planned by the layout',
        'bounds': <String, dynamic>{'minX': -1, 'minY': -9, 'minZ': 3, 'maxX': 1, 'maxY': -8, 'maxZ': 5},
      },
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'drawn:site', 'drawn': true, 'model': 0},
    <String, dynamic>{'x': 0, 'y': -9, 'z': 4, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/tomb', 'drawn': false, 'model': 1},
  ],
  'diagnostics': <Json>[],
  'models': <Json>[
    <String, dynamic>{
      'palette': <String>[stone],
      'voxels': <int>[
        for (final (int x, int y, int z) in <(int, int, int)>[(0, -10, 0), (0, -10, 4), (6, -10, 0), (6, -9, 0), (6, -8, 0), (0, -20, 8), (-8, -20, -8)]) ...<int>[x, y, z, 0],
      ],
    },
    <String, dynamic>{
      'palette': <String>[stone],
      'voxels': <int>[0, 0, 0, 0],
    },
  ],
  'floors': <int>[-10, -20],
  'ground': <String, dynamic>{'palette': <String>[], 'voxels': <int>[]},
  'land': <String, dynamic>{
    'palette': <String>['minecraft:grass_block'],
    'voxels': <int>[0, 0, 0, 0],
  },
};

void main() {
  test('a layout comes with the blocks that Iris built', () {
    final JigReplay replay = JigReplay.read(answer);
    expect(replay.exact, isTrue);
    expect(replay.planned, isTrue);
    final Pack empty = Pack('test', <String, Uint8List>{});
    final List<Voxel> voxels = replay.model(empty, 1).voxels;
    expect(voxels, containsAll(<Voxel>[
      (x: -4, y: 0, z: 0, block: stone),
      (x: -3, y: 0, z: 0, block: stairs),
      (x: 4, y: 0, z: 0, block: stone),
      (x: 4, y: 0, z: 1, block: stairs.replaceFirst('north', 'east')),
      (x: 0, y: 0, z: 0, block: path),
      (x: 1, y: 0, z: 0, block: 'minecraft:grass_block'),
    ]));
    // The house stands on a path block and replaces it.
    expect(voxels, hasLength(7));
    expect(replay.model(empty, 0).voxels, hasLength(5));
    expect(replay.model(empty, 1, roof: 0).voxels, hasLength(6));
  });

  test('the plan covers the ground works and opens the object of a step', () {
    final JigReplay replay = JigReplay.read(answer);
    expect((replay.extent.min.x, replay.extent.max.x, replay.extent.max.z), (-5, 5, 9));
    expect(replay.steps.first.path, 'procedural/house.json');
    final (double u, double v) = replay.map.location((x: 0, y: 0, z: 9));
    final (double u2, double v2) = replay.map.location((x: -5, y: 0, z: 9));
    final Pixels plan = replay.draw(0);
    int color(double u, double v) => plan.rgba[(v * plan.height).floor() * plan.width + (u * plan.width).floor()];
    expect(color(u, v), isNot(color(u2, v2)));
  });

  test('a level underground is cut open over its floor', () {
    final JigReplay replay = JigReplay.read(crypt);
    final Pack empty = Pack('test', <String, Uint8List>{});
    expect(replay.floors, <int>[-10, -20]);
    expect((replay.cut(0), replay.cut(1)), (-10 + JigReplay.waist, -20 + JigReplay.waist));
    expect(replay.steps.first.bounds!.caption, const JigBox((x: -8, y: -20, z: -8), (x: 6, y: -8, z: 8)).caption);
    expect(replay.steps.first.path, isNull, reason: 'the pack has no file for what the layout built');
    expect(replay.model(empty, 1, roof: replay.cut(0)).voxels, isNot(contains(isA<Voxel>().having((Voxel v) => v.y, 'y', 0))));

    int color(Pixels plan, int x, int z) {
      final (double u, double v) = replay.map.location((x: x, y: 0, z: z));
      return plan.rgba[(v * plan.height).floor() * plan.width + (u * plan.width).floor()];
    }

    final Pixels first = replay.draw(1, level: 0), second = replay.draw(1, level: 1);
    final Set<int> colors = <int>{for (final int x in <int>[-6, 0, 6]) color(first, x, 0)};
    expect(colors, hasLength(3), reason: 'rock, floor and wall');
    expect(color(second, 0, 0), color(first, -6, 0), reason: 'the second level has no room here');
    expect(color(second, 0, 8), isNot(color(second, 0, 0)));
    expect(color(first, 0, 4), isNot(color(first, 0, 0)), reason: 'a tomb stands on this floor');
    expect(color(second, 0, 4), color(second, 0, 0), reason: 'and not on the next');
    final Pixels outside = replay.draw(1);
    expect(color(outside, 6, 0), isNot(color(outside, -6, 0)), reason: 'the outline of all levels');
  });

  test('without Iris the objects of a layout stand side by side', () {
    final Pack pack = Pack('test', <String, Uint8List>{}).write('procedural/house.json', <String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{'role': 'main', 'block': stone},
      ],
      'parts': <Json>[
        <String, dynamic>{'role': 'main', 'box': <String, dynamic>{'width': 5, 'height': 3, 'depth': 7}},
      ],
    }).edit(<String, Uint8List?>{
      'objects/well.iob': encodeFixedObject(3, 2, 3, <Voxel>[(x: 0, y: 0, z: 0, block: stone)]),
    }).write('snippet/layout-piece/old/houses.json', <Json>[
      <String, dynamic>{'place': <String>['procedural/house']},
    ]);
    final Json structure = <String, dynamic>{
      'layout': <String, dynamic>{
        'any-kind': <String, dynamic>{
          'pieces': <dynamic>['snippet/old/houses', <String, dynamic>{'place': <String>['well', 'gone']}],
          'deeper': <String, dynamic>{
            'pieces': <dynamic>[<String, dynamic>{'place': <String>['procedural/house']}],
          },
        },
      },
    };
    final JigReplay replay = JigGraph(pack).sketch(structure, 1);
    expect(replay.planned, isTrue);
    expect(replay.exact, isFalse);
    expect(<String>[for (final JigStep step in replay.steps) step.key], <String>['procedural/house', 'well']);
    expect(replay.steps[0].bounds!.intersects(replay.steps[1].bounds!), isFalse);
    expect(replay.steps[1].path, 'objects/well.iob');
    expect(replay.model(pack, 1).voxels.map((Voxel voxel) => voxel.y).reduce((int a, int b) => a < b ? a : b), 0);
    expect(replay.model(pack, 1).voxels.length, greaterThan(replay.model(pack, 0).voxels.length));
    expect(JigGraph(pack).sketch(<String, dynamic>{'layout': <String, dynamic>{'dungeon': <String, dynamic>{}}}, 1).steps, isEmpty);
  });

  test('a layout names its objects once, also in snippets and rarely chosen entries', () {
    final Pack pack = Pack('test', <String, Uint8List>{}).write('procedural/house.json', <String, dynamic>{
      'materials': <Json>[
        <String, dynamic>{'role': 'main', 'block': stone},
      ],
      'parts': <Json>[
        <String, dynamic>{'role': 'main', 'box': <String, dynamic>{'width': 9, 'height': 9, 'depth': 9}},
      ],
    }).edit(<String, Uint8List?>{
      'objects/well.iob': encodeFixedObject(3, 2, 3, <Voxel>[(x: 0, y: 0, z: 0, block: stone)]),
    }).write('snippet/layout-piece/lamps.json', <Json>[
      <String, dynamic>{'place': <String>['well', 'lamp']},
    ]);
    final JigGraph graph = JigGraph(pack);
    expect(
      graph.layoutObjects(<String, dynamic>{
        'any-kind': <String, dynamic>{
          'pieces': <dynamic>[<String, dynamic>{'place': <String>['gone', 'procedural/house']}, 'snippet/lamps'],
          'wall': <String, dynamic>{
            'towers': <dynamic>[<String, dynamic>{'place': <String>['procedural/house', 'tower']}],
          },
        },
      }),
      <String>['gone', 'procedural/house', 'well', 'lamp', 'tower'],
    );
    expect(graph.layoutObjects(<String, dynamic>{'dungeon': <String, dynamic>{'levels': 2}}), isEmpty);
    int blocks(String key, [double? decay]) => graph.layoutModel(key, 1, decay: decay).voxels.length;
    expect(blocks('procedural/house'), 9 * 9 * 9);
    expect(blocks('procedural/house', .5), allOf(greaterThan(0), lessThan(9 * 9 * 9)));
    expect(blocks('well', .5), 1);
    expect(() => graph.layoutModel('gone', 1), throwsFormatException);
    final Pack broken = pack.write('procedural/broken.json', <String, dynamic>{'parts': <dynamic>[]});
    expect(() => JigGraph(broken).layoutModel('procedural/broken', 1), throwsFormatException);
  });

  test('a preview can set the decay of a layout', () {
    const AssemblyTool worn = AssemblyTool(3, 'structures/town.json', 9, decay: .4);
    final Pack pack = Pack('test', <String, Uint8List>{})
        .write('structures/town.json', <String, dynamic>{'layout': <String, dynamic>{'decay': .1, 'themes': <dynamic>[]}})
        .write('structures/hall.json', <String, dynamic>{'startPool': 'hall'});
    expect(PreviewTool.parse(pack, worn.options).options, worn.options);
    for (final Json bad in <Json>[
      <String, dynamic>{...worn.options, 'decay': 2},
      <String, dynamic>{...worn.options, 'decay': 'most'},
      <String, dynamic>{...worn.options, 'path': 'structures/hall.json'},
    ]) {
      expect(() => PreviewTool.parse(pack, bad), throwsFormatException, reason: '$bad');
    }
  });
}
