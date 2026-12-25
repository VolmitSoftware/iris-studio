import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/layout_objects.dart';
import 'package:iris_studio/object_doors.dart' show chosenDoorBlock, wrongDoorBlock;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_tools.dart';
import 'package:iris_studio/structure_replay.dart';
import 'package:test/test.dart';

const String stone = 'minecraft:stone', stairs = 'minecraft:oak_stairs[facing=north,half=bottom]', path = 'minecraft:dirt_path';

/// An answer of Iris: one house that stands twice, a path between them and the land beside it.
final Json answer = <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': 'COMPLETE · 2 pieces',
    'refusals': <Json>[],
    'steps': <Json>[
      for (final int x in <int>[-4, 4])
        <String, dynamic>{
          'key': 'procedural/house',
          'bounds': <String, dynamic>{'minX': x - 1, 'minY': 0, 'minZ': -1, 'maxX': x + 1, 'maxY': 1, 'maxZ': 1},
        },
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': -4, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/house', 'model': 0},
    <String, dynamic>{'x': 4, 'y': 0, 'z': 0, 'north': 'EAST_POSITIVE_X', 'object': 'procedural/house', 'model': 0},
  ],
  'floors': <int>[],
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
    'refusals': <Json>[],
    'steps': <Json>[
      <String, dynamic>{
        'key': 'drawn:site',
        'bounds': <String, dynamic>{'minX': -8, 'minY': -20, 'minZ': -8, 'maxX': 8, 'maxY': 20, 'maxZ': 8},
      },
      <String, dynamic>{
        'key': 'procedural/tomb',
        'bounds': <String, dynamic>{'minX': -1, 'minY': -9, 'minZ': 3, 'maxX': 1, 'maxY': -8, 'maxZ': 5},
      },
    ],
  },
  'transforms': <Json>[
    <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'drawn:site', 'drawn': true, 'model': 0},
    <String, dynamic>{'x': 0, 'y': -9, 'z': 4, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/tomb', 'drawn': false, 'model': 1},
  ],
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
    final StructureReplay replay = StructureReplay.read(answer);
    final List<Voxel> voxels = replay.model(1).voxels;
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
    expect(replay.model(0).voxels, hasLength(5));
    expect(replay.model(1, roof: 0).voxels, hasLength(6));
  });

  test('the plan covers the ground works and opens the object of a step', () {
    final StructureReplay replay = StructureReplay.read(answer);
    expect((replay.extent.min.x, replay.extent.max.x, replay.extent.max.z), (-5, 5, 9));
    expect(replay.steps.first.path, 'procedural/house.json');
    final (double u, double v) = replay.map.location((x: 0, y: 0, z: 9));
    final (double u2, double v2) = replay.map.location((x: -5, y: 0, z: 9));
    final Pixels plan = replay.draw(0);
    int color(double u, double v) => plan.rgba[(v * plan.height).floor() * plan.width + (u * plan.width).floor()];
    expect(color(u, v), isNot(color(u2, v2)));
  });

  test('a turned object takes along its contents, its rails and its signs', () {
    final Uint8List inside = Uint8List.fromList(<int>[1, 2]);
    final Model object = Model()
      ..voxels.addAll(const <Voxel>[
        (x: 2, y: 0, z: 0, block: 'minecraft:chest[facing=north]'),
        (x: 0, y: 0, z: 1, block: 'minecraft:rail[shape=south_east]'),
        (x: 0, y: 1, z: 0, block: 'minecraft:oak_sign[rotation=14]'),
        (x: 0, y: 0, z: 3, block: 'minecraft:oak_fence[east=true,north=false]'),
      ])
      ..tiles.add((x: 2, y: 0, z: 0, data: inside));
    StructureStep step(int height) => StructureStep('object', object, (x: 10, y: height, z: 0), turn: 1);
    final Model model = StructureReplay(<StructureStep>[step(0), step(9)], '').model(1, roof: 8);
    expect(model.voxels, const <Voxel>[
      (x: 10, y: 0, z: 2, block: 'minecraft:chest[facing=east]'),
      (x: 9, y: 0, z: 0, block: 'minecraft:rail[shape=south_west]'),
      (x: 10, y: 1, z: 0, block: 'minecraft:oak_sign[rotation=2]'),
      (x: 7, y: 0, z: 0, block: 'minecraft:oak_fence[south=true,east=false]'),
    ]);
    expect(model.tiles, <BlockTile>[(x: 10, y: 0, z: 2, data: inside)]);
  });

  test('a spot of the plan picks the object that a step has placed there', () {
    final StructureReplay replay = StructureReplay.read(answer);
    for (final (int i, StructureStep step) in replay.steps.indexed) {
      final (double u, double v) = replay.map.location(step.point);
      expect(replay.pick(u, v, 1), i);
      expect(replay.pick(u, v, i - 1), isNull);
    }
    expect(replay.pick(0, 0, 1), isNull);
    expect(replay.model(1, roof: -1).voxels, isEmpty);
  });

  test('a level underground is cut open over its floor', () {
    final StructureReplay replay = StructureReplay.read(crypt);
    expect(replay.floors, <int>[-10, -20]);
    expect((replay.cut(0), replay.cut(1)), (-10 + StructureReplay.waist, -20 + StructureReplay.waist));
    expect(replay.steps.first.bounds.caption, const StructureBox((x: -8, y: -20, z: -8), (x: 6, y: -8, z: 8)).caption);
    expect(replay.steps.first.path, isNull, reason: 'the pack has no file for what the layout built');
    expect(replay.model(1, roof: replay.cut(0)).voxels, isNot(contains(isA<Voxel>().having((Voxel v) => v.y, 'y', 0))));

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

  /// [answer] with what Iris turned down on the way.
  Json refusing(List<Json> refusals) => <String, dynamic>{
    ...answer,
    'replay': <String, dynamic>{...answer['replay'] as Json, 'refusals': refusals},
  };
  const Json northDoor = <String, dynamic>{'x': 4, 'y': 1, 'z': -2, 'side': 'NORTH', 'kind': 'door', 'width': 4, 'height': 2};

  test('a refused object belongs to the step that stood when it was tried', () {
    Json refusal(int placed, String key) => <String, dynamic>{'placed': placed, 'key': key, 'reason': 'Too deep'};
    final StructureReplay replay = StructureReplay.read(
      refusing(<Json>[refusal(0, 'start'), refusal(1, 'hall'), refusal(1, 'bend'), refusal(2, 'cell'), refusal(3, 'end')]),
    );
    List<String> keys(int step) => <String>[for (final StructureRefusal each in replay.refusedAt(step)) each.key];
    expect(keys(0), <String>['start', 'hall', 'bend']);
    expect(keys(1), <String>['cell', 'end']);
    expect(replay.refusals.first.reason, 'Too deep');
    expect(replay.refusals.first.marked, isFalse, reason: 'it has no place to draw');
    expect(StructureReplay.read(answer).refusedAt(0), isEmpty);
  });

  test('a refused object is outlined where it would have stood, and so is its door', () {
    const Json bounds = <String, dynamic>{'minX': 2, 'minY': 0, 'minZ': -12, 'maxX': 6, 'maxY': 3, 'maxZ': -3};
    final StructureReplay replay = StructureReplay.read(
      refusing(<Json>[
        <String, dynamic>{'placed': 1, 'key': 'hall', 'reason': 'Overlaps another piece', 'door': northDoor, 'bounds': bounds},
      ]),
    );
    final StructureRefusal hall = replay.refusals.single;
    expect(hall.marked, isTrue);
    expect(hall.door!.caption, const StructureBox((x: 3, y: 1, z: -2), (x: 6, y: 2, z: -2)).caption);
    Iterable<GridPoint> of(Model model, String block) =>
        <GridPoint>[for (final Voxel v in model.voxels) if (v.block == block) (x: v.x, y: v.y, z: v.z)];
    final Model drawn = replay.model(0, refused: hall);
    expect(of(drawn, chosenDoorBlock), hasLength(4 * 2));
    final Iterable<GridPoint> outline = of(drawn, wrongDoorBlock);
    // The twelve edges of 5 by 4 by 10 blocks.
    expect(outline, hasLength(4 * (3 + 2 + 8) + 8));
    expect(outline, containsAll(<GridPoint>[(x: 2, y: 0, z: -12), (x: 6, y: 3, z: -3), (x: 4, y: 3, z: -12)]));
    expect(outline, isNot(contains((x: 4, y: 3, z: -8))));
    expect(of(replay.model(0), wrongDoorBlock), isEmpty);

    // The plan has room for it from the start, and only an open one is drawn.
    final (double u, double v) = replay.map.location((x: 2, y: 0, z: -12));
    expect((u >= 0, v >= 0), (true, true));
    final Pixels plain = replay.draw(0), marked = replay.draw(0, refused: hall);
    int color(Pixels plan) => plan.rgba[(v * plan.height).floor() * plan.width + ((u * plan.width) - replay.map.scale / 2 + 1).floor()];
    expect(color(marked), isNot(color(plain)));
    expect(replay.extent.min.z, -1, reason: 'the site itself is no larger');
  });

  test('a drawing of the layout without a block is no step', () {
    final Json empty = <String, dynamic>{
      ...crypt,
      'models': <Json>[
        <String, dynamic>{'palette': <String>[], 'voxels': <int>[]},
        (crypt['models'] as List<Json>)[1],
      ],
    };
    final StructureReplay replay = StructureReplay.read(empty);
    expect(replay.steps.single.key, 'procedural/tomb');
    expect(replay.extent.min, (x: -1, y: -9, z: 0));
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
    final Json layout = <String, dynamic>{
      'any-kind': <String, dynamic>{
        'pieces': <dynamic>['snippet/old/houses', <String, dynamic>{'place': <String>['well', 'gone']}],
        'deeper': <String, dynamic>{
          'pieces': <dynamic>[<String, dynamic>{'place': <String>['procedural/house']}],
        },
      },
    };
    final StructureReplay replay = LayoutObjects(pack).sketch(layout, 1);
    expect(replay.outcome, 'Sketch · 2 objects');
    expect(<String>[for (final StructureStep step in replay.steps) step.key], <String>['procedural/house', 'well']);
    final StructureBox house = replay.steps[0].bounds, well = replay.steps[1].bounds;
    expect(well.min.x > house.max.x || well.min.z > house.max.z, isTrue, reason: 'nothing overlaps');
    expect(replay.steps[1].path, 'objects/well.iob');
    expect(replay.model(1).voxels.map((Voxel voxel) => voxel.y).reduce((int a, int b) => a < b ? a : b), 0);
    expect(replay.model(1).voxels.length, greaterThan(replay.model(0).voxels.length));
    expect(LayoutObjects(pack).sketch(<String, dynamic>{'dungeon': <String, dynamic>{}}, 1).steps, isEmpty);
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
    final LayoutObjects objects = LayoutObjects(pack);
    expect(
      objects.keys(<String, dynamic>{
        'any-kind': <String, dynamic>{
          'pieces': <dynamic>[<String, dynamic>{'place': <String>['gone', 'procedural/house']}, 'snippet/lamps'],
          'wall': <String, dynamic>{
            'towers': <dynamic>[<String, dynamic>{'place': <String>['procedural/house', 'tower']}],
          },
        },
      }),
      <String>['gone', 'procedural/house', 'well', 'lamp', 'tower'],
    );
    expect(objects.keys(<String, dynamic>{'dungeon': <String, dynamic>{'levels': 2}}), isEmpty);
    int blocks(String key, [double? decay]) => objects.model(key, 1, decay: decay).voxels.length;
    expect(blocks('procedural/house'), 9 * 9 * 9);
    expect(blocks('procedural/house', .5), allOf(greaterThan(0), lessThan(9 * 9 * 9)));
    expect(blocks('well', .5), 1);
    expect(() => objects.model('gone', 1), throwsFormatException);
    final Pack broken = pack.write('procedural/broken.json', <String, dynamic>{'parts': <dynamic>[]});
    expect(() => LayoutObjects(broken).model('procedural/broken', 1), throwsFormatException);
  });

  test('a layout gives every recipe one of its themes and its wear', () {
    Json theme(String block, int weight) => <String, dynamic>{
      'weight': weight,
      'materials': <Json>[<String, dynamic>{'role': 'main', 'block': 'minecraft:$block'}],
    };
    final Pack pack = Pack('test', <String, Uint8List>{}).write('procedural/house.json', <String, dynamic>{
      'materials': <Json>[<String, dynamic>{'role': 'main', 'block': stone}],
      'parts': <Json>[<String, dynamic>{'role': 'main', 'box': <String, dynamic>{'width': 9, 'height': 9, 'depth': 9}}],
    }).write('snippet/procedural-theme/dry.json', theme('sandstone', 1));
    final LayoutObjects objects = LayoutObjects(pack);
    Json layout(Json rest) => <String, dynamic>{
      'site': <String, dynamic>{'objects': <Json>[<String, dynamic>{'place': <String>['procedural/house']}]},
      ...rest,
    };
    Set<String> blocks(Json rest, [int seed = 1]) =>
        <String>{for (final Voxel voxel in objects.sketch(layout(rest), seed).model(0).voxels) voxel.block};
    expect(blocks(const <String, dynamic>{}), <String>{stone});
    expect(blocks(const <String, dynamic>{'themes': <String>['snippet/procedural-theme/dry']}), <String>{'minecraft:sandstone'});
    final Json two = <String, dynamic>{'themes': <Object>['snippet/procedural-theme/dry', theme('tuff', 1000)]};
    expect(<Set<String>>[for (int seed = 0; seed < 5; seed++) blocks(two, seed)], everyElement(<String>{'minecraft:tuff'}));
    expect(objects.themeOf(layout(two), 3)!['weight'], 1000);
    int count(Json rest) => objects.sketch(layout(rest), 1).model(0).voxels.length;
    expect(count(const <String, dynamic>{}), 9 * 9 * 9);
    expect(count(const <String, dynamic>{'decay': <double>[.4, .6]}), objects.model('procedural/house', 1, decay: .5).voxels.length);
  });

  test('a preview can set the decay of a layout', () {
    const AssemblyTool worn = AssemblyTool(3, 'structures/town.json', 9, decay: .4);
    final Pack pack = Pack('test', <String, Uint8List>{})
        .write('structures/town.json', <String, dynamic>{'layout': <String, dynamic>{'decay': .1, 'themes': <dynamic>[]}});
    expect(PreviewTool.parse(pack, worn.options).options, worn.options);
    for (final Json bad in <Json>[
      <String, dynamic>{...worn.options, 'decay': 2},
      <String, dynamic>{...worn.options, 'decay': 'most'},
    ]) {
      expect(() => PreviewTool.parse(pack, bad), throwsFormatException, reason: '$bad');
    }
  });
}
