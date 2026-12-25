import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/layout_objects.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/recipes.dart' show layoutSketches;
import 'package:iris_studio/structure_replay.dart';
import 'package:test/test.dart';

/// [pack] with an object whose blocks fill its box, and its [doors].
Pack _with(Pack pack, String key, ObjectSize size, List<ObjectDoor> doors) => pack.edit(<String, Uint8List?>{
  'objects/$key.iob': encodeFixedObject(size.width, size.height, size.depth, <Voxel>[
    for (int x = 0; x < size.width; x++)
      for (int y = 0; y < size.height; y++)
        for (int z = 0; z < size.depth; z++)
          (x: x - size.width ~/ 2, y: y - size.height ~/ 2, z: z - size.depth ~/ 2, block: 'minecraft:stone'),
  ]),
}).write('doors/$key.json', <String, dynamic>{'doors': <Json>[for (final ObjectDoor door in doors) door.written]});

ObjectDoor _door(String side, ObjectSize size, {int y = 1, String kind = 'door', int width = 3}) =>
    ObjectDoor(width: width, height: 2, kind: kind).on(side, size).changed(y: y);

const ObjectSize _hall = (width: 5, height: 4, depth: 8), _cross = (width: 9, height: 5, depth: 7), _stairs = (width: 5, height: 8, depth: 9), _cell = (width: 4, height: 4, depth: 3);

Pack _pack() {
  Pack pack = Pack('test', <String, Uint8List>{});
  pack = _with(pack, 'hall', _hall, <ObjectDoor>[_door('SOUTH', _hall), _door('NORTH', _hall)]);
  pack = _with(pack, 'cross', _cross, <ObjectDoor>[for (final String side in <String>['SOUTH', 'NORTH', 'EAST', 'WEST']) _door(side, _cross)]);
  pack = _with(pack, 'stairs', _stairs, <ObjectDoor>[_door('SOUTH', _stairs, y: 5), _door('NORTH', _stairs)]);
  pack = _with(pack, 'cell', _cell, <ObjectDoor>[_door('EAST', _cell, width: 3)]);
  pack = _with(pack, 'gate', _hall, <ObjectDoor>[_door('SOUTH', _hall, kind: 'gate')]);
  return pack.edit(<String, Uint8List?>{'objects/closed.iob': pack.files['objects/hall.iob']});
}

Json _place(String key, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{'place': <String>[key], ...rest};

bool _meet(StructureBox a, StructureBox b) =>
    a.min.x <= b.max.x && b.min.x <= a.max.x && a.min.y <= b.max.y && b.min.y <= a.max.y && a.min.z <= b.max.z && b.min.z <= a.max.z;

void main() {
  final Pack pack = _pack();
  StructureReplay sketch(Json assembly, [int seed = 1]) => LayoutObjects(pack).sketch(<String, dynamic>{'assembly': assembly}, seed);
  List<String> keys(StructureReplay replay) => <String>[for (final StructureStep step in replay.steps) step.key];

  test('a piece goes on wall to wall from a door, and the way in stays free', () {
    final StructureReplay replay = sketch(<String, dynamic>{
      'start': <Json>[_place('hall')],
      'pieces': <Json>[_place('hall')],
      'caps': <Json>[_place('cell')],
      'count': 3,
    });
    expect(keys(replay), <String>['hall', 'hall', 'hall', 'cell']);
    expect(replay.outcome, 'Sketch · 4 objects');
    final List<StructureBox> boxes = <StructureBox>[for (final StructureStep step in replay.steps) step.bounds];
    for (int i = 1; i < 4; i++) {
      expect(boxes[i].max.z, boxes[i - 1].min.z - 1, reason: 'the start has its front in the south');
      expect(boxes[i].min.y, boxes[0].min.y);
    }
    // The cell is turned so that its door in the east faces the hall.
    expect((boxes[3].size.x, boxes[3].size.z), (_cell.depth, _cell.width));
  });

  test('only doors of one kind and size join', () {
    expect(keys(sketch(<String, dynamic>{'start': <Json>[_place('hall')], 'pieces': <Json>[_place('gate'), _place('closed')]})), <String>['hall']);
    expect(keys(sketch(<String, dynamic>{'start': <Json>[_place('closed')], 'pieces': <Json>[_place('hall')]})), <String>['closed']);
  });

  test('a door on another floor leads there', () {
    final StructureReplay replay = sketch(<String, dynamic>{'start': <Json>[_place('hall')], 'pieces': <Json>[_place('stairs', <String, dynamic>{'max': 1})], 'count': 2}, 3);
    final StructureBox hall = replay.steps[0].bounds, stairs = replay.steps[1].bounds;
    expect(hall.min.y - stairs.min.y, anyOf(0, 4));
  });

  test('pieces never stand in each other, and each entry keeps to its numbers', () {
    for (int seed = 0; seed < 60; seed++) {
      final StructureReplay replay = sketch(<String, dynamic>{
        'start': <Json>[_place('cross')],
        'pieces': <Json>[
          _place('hall', <String, dynamic>{'weight': 3}),
          _place('cross'),
          _place('stairs', <String, dynamic>{'max': 2}),
          _place('cell', <String, dynamic>{'min': 1, 'max': 1, 'zone': <double>[.6, 1]}),
        ],
        'count': <int>[8, 12],
        'buried': true,
      }, seed);
      final List<String> placed = keys(replay);
      expect(placed.length, inInclusiveRange(8, 12), reason: '$seed');
      expect(placed.where((String key) => key == 'stairs').length, lessThan(3));
      expect(placed.where((String key) => key == 'cell'), hasLength(1), reason: '$seed');
      for (final (int i, StructureStep a) in replay.steps.indexed) {
        for (final StructureStep b in replay.steps.take(i)) {
          expect(_meet(a.bounds, b.bounds), isFalse, reason: '$seed ${a.key} ${b.key}');
        }
      }
      expect(keys(sketch(<String, dynamic>{'start': <Json>[_place('cross')], 'pieces': <Json>[_place('hall')]}, seed)),
          keys(sketch(<String, dynamic>{'start': <Json>[_place('cross')], 'pieces': <Json>[_place('hall')]}, seed)));
    }
  });

  test('entries come from snippets too, and a missing object is left out', () {
    final Pack shared = pack.write('snippet/layout-piece/halls.json', <Json>[_place('gone'), _place('hall')]);
    final StructureReplay replay = LayoutObjects(shared).sketch(<String, dynamic>{
      'assembly': <String, dynamic>{'start': <String>['snippet/halls'], 'pieces': <String>['snippet/halls'], 'count': 2},
    }, 1);
    expect(keys(replay), <String>['hall', 'hall']);
  });

  test('a structure without Iris shows its joined pieces next to the objects', () {
    final Json layout = <String, dynamic>{
      'assembly': <String, dynamic>{'start': <Json>[_place('hall')], 'pieces': <Json>[_place('hall')], 'count': 2},
    };
    final (String name, Model Function() draw) = layoutSketches(pack, layout, 1).single;
    expect(name, 'assembly');
    expect(draw().voxels, hasLength(2 * _hall.width * _hall.height * _hall.depth));
    expect(layoutSketches(pack, <String, dynamic>{'assembly': <String, dynamic>{}}, 1), isEmpty);
  });
}
