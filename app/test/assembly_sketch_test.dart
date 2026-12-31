import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/layout_objects.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/recipes.dart' show layoutSketches, recipeTemplate, recipeTemplates;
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

  test('a procedural object cannot stand in an assembly, so it is only shown', () {
    final Pack own = pack.write('procedural/barn.json', recipeTemplate(recipeTemplates.first));
    final StructureReplay replay = LayoutObjects(own).sketch(<String, dynamic>{
      'assembly': <String, dynamic>{'start': <Json>[_place('procedural/barn')], 'pieces': <Json>[_place('hall')]},
    }, 1);
    expect(keys(replay), <String>['procedural/barn', 'hall']);
  });

  test('a door on another floor leads there', () {
    final StructureReplay replay = sketch(<String, dynamic>{'start': <Json>[_place('hall')], 'pieces': <Json>[_place('stairs', <String, dynamic>{'max': 1})], 'count': 2}, 3);
    final StructureBox hall = replay.steps[0].bounds, stairs = replay.steps[1].bounds;
    expect(hall.min.y - stairs.min.y, anyOf(0, 4));
  });

  test('a door leads to the kinds it names, and one that leads nowhere is only a way in', () {
    final Pack own = _with(
      _with(pack, 'porch', _hall, <ObjectDoor>[_door('NORTH', _hall).changed(leadsTo: <String>['gate']), _door('EAST', _hall).changed(leadsTo: <String>['none'])]),
      'yard', _hall, <ObjectDoor>[_door('SOUTH', _hall, kind: 'gate').changed(leadsTo: <String>['none']), _door('NORTH', _hall)], //
    );
    StructureReplay replay(String next) => LayoutObjects(own).sketch(<String, dynamic>{
      'assembly': <String, dynamic>{'start': <Json>[_place('porch')], 'pieces': <Json>[_place(next)], 'count': 4},
    }, 2);
    expect(keys(replay('hall')), <String>['porch']);
    final List<StructureStep> steps = replay('yard').steps;
    expect(<String>[for (final StructureStep step in steps) step.key], <String>['porch', 'yard', 'yard'], reason: 'the gate of the last yard leads nowhere');
    expect(steps[1].bounds.max.z, steps[0].bounds.min.z - 1);
  });

  test('pieces stand on each other where a roof opens, and turn only when the door lets them', () {
    const ObjectSize tower = (width: 5, height: 6, depth: 5), loft = (width: 5, height: 3, depth: 9);
    Pack own(ObjectDoor up) => _with(_with(pack, 'tower', tower, <ObjectDoor>[up.on('UP', tower)]), 'loft', loft, <ObjectDoor>[
      const ObjectDoor(width: 3, height: 2, kind: 'ladder').on('DOWN', loft),
    ]);
    Set<int> turns(ObjectDoor up) => <int>{
      for (int seed = 0; seed < 40; seed++)
        if (LayoutObjects(own(up)).sketch(<String, dynamic>{
          'assembly': <String, dynamic>{'start': <Json>[_place('tower')], 'pieces': <Json>[_place('loft')], 'count': 2, 'buried': true},
        }, seed).steps case <StructureStep>[final StructureStep below, final StructureStep above])
          () {
            expect(above.bounds.min.y, below.bounds.max.y + 1);
            (int, int, int, int) opening(StructureStep step, ObjectDoor door, ObjectSize size) {
              GridPoint corner(int x, int z) => (x: x - size.width ~/ 2, y: 0, z: z - size.depth ~/ 2);
              final StructureBox box = StructureBox(corner(door.x, door.z), corner(door.lastX, door.lastZ)).turned(step.turn).moved(step.point);
              return (box.min.x, box.max.x, box.min.z, box.max.z);
            }

            expect(opening(above, const ObjectDoor(width: 3, height: 2).on('DOWN', loft), loft), opening(below, up.on('UP', tower), tower));
            return above.turn;
          }(),
    };
    expect(turns(const ObjectDoor(width: 3, height: 2, kind: 'ladder')), <int>{0, 2});
    expect(turns(const ObjectDoor(width: 2, height: 3, kind: 'ladder')), <int>{1, 3});
    expect(turns(const ObjectDoor(width: 3, height: 2, kind: 'ladder', turns: false)), <int>{0});
    expect(turns(const ObjectDoor(width: 2, height: 3, kind: 'ladder', turns: false)), isEmpty);
  });

  test('a piece that follows the ground lies on it, however high the door is', () {
    final StructureReplay replay = sketch(<String, dynamic>{
      'start': <Json>[_place('hall', <String, dynamic>{'sink': 2})],
      'pieces': <Json>[_place('stairs', <String, dynamic>{'sink': 1, 'followGround': true})],
      'count': 2,
    });
    expect(keys(replay), <String>['hall', 'stairs']);
    // The ground is on the second layer of the hall, and the first of the stairs lies in it.
    expect(replay.steps[1].bounds.min.y, replay.steps[0].bounds.min.y + 1);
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
