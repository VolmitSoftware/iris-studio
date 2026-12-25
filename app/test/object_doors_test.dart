import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_options.dart' show nowhereKind;
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sight.dart';
import 'package:test/test.dart';

import 'render_scene.dart' show sceneAtlas;

const ObjectSize _size = (width: 7, height: 6, depth: 9);

/// A stone house around a room, with the blocks at [holes] left out. They are counted from
/// the lowest corner.
Uint8List house([Set<(int, int, int)> holes = const <(int, int, int)>{}, ObjectSize size = _size]) =>
    encodeFixedObject(size.width, size.height, size.depth, <Voxel>[
      for (int x = 0; x < size.width; x++)
        for (int y = 0; y < size.height; y++)
          for (int z = 0; z < size.depth; z++)
            if ((x == 0 || y == 0 || z == 0 || x == size.width - 1 || y == size.height - 1 || z == size.depth - 1) &&
                !holes.contains((x, y, z)))
              (x: x - size.width ~/ 2, y: y - size.height ~/ 2, z: z - size.depth ~/ 2, block: 'minecraft:stone'),
    ]);

Set<(int, int, int)> hole(ObjectDoor door) => <(int, int, int)>{
  for (int x = door.x; x <= door.lastX; x++)
    for (int y = door.y; y <= door.lastY; y++)
      for (int z = door.z; z <= door.lastZ; z++) (x, y, z),
};

/// A line of sight through the middle of a block that is counted from the lowest corner.
Sight sight((int, int, int) block, Point along, [ObjectSize size = _size]) => (
  through: (
    x: block.$1 - size.width ~/ 2 + .5,
    y: block.$2 - size.height ~/ 2 + .5,
    z: block.$3 - size.depth ~/ 2 + .5,
  ),
  along: along,
);

void main() {
  Model model(Uint8List bytes) => FixedObject.read(bytes).model;
  const Point north = (x: 0, y: 0, z: -1), down = (x: 0, y: -1, z: 0), slanted = (x: -.4, y: -.5, z: -.7);

  test('the doors of an object are in the file with its key', () {
    expect(partnerOf('objects/keep/hall.iob'), 'doors/keep/hall.json');
    expect(partnerOf('doors/keep/hall.json'), 'objects/keep/hall.iob');
    expect(partnerOf('procedural/hall.json'), isNull);
    expect(partnerOf('objects/readme.json'), isNull);
  });

  test('a list says what its entries hold', () {
    final Pack pack = Pack('realm', <String, Uint8List>{
      'snippet/position-3d/left.json': encodeDocument(<String, int>{'x': 0, 'y': 2, 'z': 3}),
    });
    final List<ListedDoor> doors = listedDoors(pack, <Object>[
      <String, dynamic>{'side': 'SOUTH', 'position': <String, int>{'x': 1, 'z': 8}, 'height': 3, 'kind': 'gate'},
      'a word',
      <String, dynamic>{'side': 'WEST', 'position': 'snippet/position-3d/left', 'width': 3},
    ]);
    expect(doors.map((ListedDoor door) => door.entry), <int>[0, 2]);
    expect(doors.map((ListedDoor door) => door.door.written), <Json>[
      const ObjectDoor(x: 1, z: 8, height: 3, kind: 'gate').written,
      const ObjectDoor(side: 'WEST', y: 2, z: 3, width: 3).written,
    ]);
    expect(listedDoors(pack, null), isEmpty);
  });

  test('a door is judged as Iris judges it', () {
    final List<dynamic> cases = jsonDecode(File('../build/iris/golden/doors.json').readAsStringSync()) as List<dynamic>;
    expect(cases, isNotEmpty);
    final Pack pack = Pack('realm', const <String, Uint8List>{});
    for (final Json each in cases.cast<Json>()) {
      final ObjectSize size = (width: each['width'] as int, height: each['height'] as int, depth: each['depth'] as int);
      final ObjectDoor door = ObjectDoor.read(pack, each['door'] as Json), other = ObjectDoor.read(pack, each['other'] as Json);
      expect((!door.isOutside(size), door.overlaps(other), door.joins(other)), (each['inside'], each['overlaps'], each['joins']), reason: '$each');
    }
  });

  test('a door has to lie inside the object', () {
    String? problem(ObjectDoor door) => doorProblems(<ObjectDoor>[door], _size)[0];
    for (final ObjectDoor door in const <ObjectDoor>[
      ObjectDoor(x: 5, y: 4, z: 8, width: 2),
      ObjectDoor(side: 'WEST', y: 1, z: 6, width: 3),
      ObjectDoor(side: 'NORTH', width: 7, height: 6),
    ]) {
      expect(problem(door), isNull, reason: '${door.written}');
    }
    for (final ObjectDoor door in const <ObjectDoor>[
      ObjectDoor(x: 6, z: 8, width: 2),
      ObjectDoor(side: 'EAST', x: 6, z: 7, width: 3),
      ObjectDoor(y: 5, z: 8),
      ObjectDoor(y: -1, z: 8),
      ObjectDoor(x: -1, z: 8),
      ObjectDoor(x: 1, z: 9),
    ]) {
      expect(problem(door), contains('7 wide, 6 high and 9 deep'), reason: '${door.written}');
    }
  });

  test('doors overlap where they share a block and behind each other on one side', () {
    const ObjectDoor south = ObjectDoor(x: 2, y: 1, z: 8, width: 2, height: 3);
    for (final (ObjectDoor other, bool overlaps) in const <(ObjectDoor, bool)>[
      (ObjectDoor(x: 3, y: 1, z: 8), true),
      (ObjectDoor(x: 4, y: 1, z: 8), false),
      (ObjectDoor(x: 2, y: 4, z: 8), false),
      // Behind it on the same side, and just as far in on the other.
      (ObjectDoor(x: 2, y: 1, z: 4), true),
      (ObjectDoor(side: 'NORTH', x: 2, y: 1, z: 4), false),
      // Around a corner.
      (ObjectDoor(side: 'EAST', x: 3, y: 1, z: 7, width: 2), true),
      (ObjectDoor(side: 'EAST', x: 4, y: 1, z: 7, width: 2), false),
    ]) {
      expect(south.overlaps(other), overlaps, reason: '${other.written}');
      expect(other.overlaps(south), overlaps, reason: '${other.written}');
    }
    expect(doorProblems(const <ObjectDoor>[south, ObjectDoor(side: 'NORTH', x: 2, y: 1), ObjectDoor(x: 3, y: 2, z: 8)], _size),
        <int, String>{2: 'overlaps door 1'});
  });

  test('an opening in a wall gives the door its size', () {
    const ObjectDoor gate = ObjectDoor(x: 2, y: 1, z: 8, width: 3, height: 3), side = ObjectDoor(side: 'WEST', y: 1, z: 3, height: 3);
    final Model hall = model(house(<(int, int, int)>{...hole(gate), ...hole(side)}));
    for (final (int, int, int) block in hole(gate)) {
      expect(doorwayAt(hall, _size, sight(block, north))!.written, gate.written, reason: '$block');
    }
    expect(doorwayAt(hall, _size, sight((3, 2, 8), slanted))!.written, gate.written);
    expect(doorwayAt(hall, _size, sight((0, 2, 3), (x: .6, y: -.4, z: .5)))!.written, side.written);
  });

  test('a click in the picture finds the doorway that is drawn there', () {
    const ObjectDoor gate = ObjectDoor(x: 2, y: 1, z: 8, width: 3, height: 3), side = ObjectDoor(side: 'EAST', x: 6, y: 1, z: 3, height: 3);
    final Model hall = model(house(<(int, int, int)>{...hole(gate), ...hole(side)}));
    final RegionVolume area = RegionVolume.model(hall);
    final RegionOrbit scene = RegionOrbit(area.renderer(sceneAtlas()))..yaw = .7..pitch = .5;
    for (final bool perspective in const <bool>[false, true]) {
      scene.perspective = perspective;
      for (final (ObjectDoor door, double x, double z) in const <(ObjectDoor, double, double)>[(gate, .5, 5), (side, 4, -.5)]) {
        final (double u, double v) = scene.lens().project(x - area.startX, -.5 - area.floor, z - area.startZ);
        expect(doorwayAt(hall, _size, scene.sight(u, v))!.written, door.written);
      }
      expect(doorwayAt(hall, _size, scene.sight(1, 1)), isNull);
    }
  });

  test('the leaf of a door does not close its opening', () {
    const ObjectDoor door = ObjectDoor(x: 3, y: 1, z: 8);
    final Model hall = model(house(hole(door)));
    for (final (int x, int y, int z) in hole(door)) {
      hall.voxels.add((x: x - 3, y: y - 3, z: z - 4, block: 'minecraft:oak_door[half=lower]'));
    }
    expect(doorwayAt(hall, _size, sight((3, 1, 8), slanted))!.written, door.written);
  });

  test('a closed wall gets a door of the usual size where it was clicked', () {
    final Model hall = model(house());
    expect(doorwayAt(hall, _size, sight((2, 1, 8), north))!.written, const ObjectDoor(x: 2, y: 1, z: 8).written);
    expect(doorwayAt(hall, _size, sight((2, 5, 8), north))!.written, const ObjectDoor(x: 2, y: 4, z: 8).written);
    expect(doorwayAt(hall, _size, sight((6, 2, 4), (x: -1, y: 0, z: 0)))!.written,
        const ObjectDoor(side: 'EAST', x: 6, y: 2, z: 4).written);
    expect(doorwayAt(hall, _size, sight((3, 5, 4), down))!.written, const ObjectDoor(side: 'UP', x: 3, y: 5, z: 4).written);
    expect(doorwayAt(hall, _size, sight((3, 0, 8), (x: 0, y: 1, z: 0)))!.written, const ObjectDoor(side: 'DOWN', x: 3, z: 7).written);
    expect(doorwayAt(hall, _size, sight((3, 9, 4), north)), isNull, reason: 'past the object');
  });

  test('an opening in the roof or the floor lies flat', () {
    const ObjectDoor hatch = ObjectDoor(side: 'UP', x: 2, y: 5, z: 3, width: 3, height: 4), hole1 = ObjectDoor(side: 'DOWN', x: 4, z: 2, height: 1);
    final Model hall = model(house(<(int, int, int)>{...hole(hatch), ...hole(hole1)}));
    expect(hole(hatch), hasLength(12));
    expect(doorwayAt(hall, _size, sight((3, 5, 4), down))!.written, hatch.written);
    expect(doorwayAt(hall, _size, sight((3, 5, 5), slanted))!.written, hatch.written);
    expect(doorwayAt(hall, _size, sight((4, 0, 2), (x: 0, y: 1, z: 0)))!.written, hole1.written);
    expect(doorSeen(hall, _size, const <ObjectDoor>[hole1, hatch], sight((3, 5, 4), down)), 1);
    // A court has a way in at its side and is open at its top.
    const ObjectDoor gate = ObjectDoor(side: 'NORTH', x: 2, y: 1, width: 3, height: 4), open = ObjectDoor(side: 'UP', x: 1, y: 5, z: 1, width: 5, height: 7);
    final Model court = model(house(<(int, int, int)>{...hole(gate), ...hole(open)}));
    expect(doorwayAt(court, _size, sight((3, 2, 0), (x: .1, y: -.5, z: .7)))!.written, gate.written);
    expect(doorwayAt(court, _size, sight((3, 0, 4), down))!.written, open.written);
  });

  test('a flat door moves between the walls and the roof', () {
    const ObjectDoor hatch = ObjectDoor(side: 'UP', x: 1, y: 5, z: 1, width: 3, height: 2, kind: 'shaft');
    expect(hatch.on('DOWN', _size).written, const ObjectDoor(side: 'DOWN', x: 2, z: 3, width: 3, kind: 'shaft').written);
    expect(hatch.on('SOUTH', _size).written, const ObjectDoor(x: 2, z: 8, width: 3, kind: 'shaft').written);
    expect(const ObjectDoor(x: 3, y: 1, z: 8).on('UP', _size).written, const ObjectDoor(side: 'UP', x: 3, y: 5, z: 3).written);
    expect(hatch.at(const ObjectDoor(side: 'UP', x: 2, y: 5, z: 2, width: 5, height: 6)).within(_size).written,
        const ObjectDoor(side: 'UP', x: 3, y: 5, z: 4, width: 3, kind: 'shaft').written);
    expect(const ObjectDoor(side: 'UP', y: 5, x: 5, z: 8, width: 3).within(_size).written, const ObjectDoor(side: 'UP', x: 4, y: 5, z: 7, width: 3).written);
  });

  test('a door that leads nowhere says so alone', () {
    String? problem(ObjectDoor door) => doorProblems(<ObjectDoor>[door], _size)[0];
    const ObjectDoor door = ObjectDoor(x: 3, y: 1, z: 8);
    expect(door.exits, <String>['door']);
    expect(door.changed(leadsTo: <String>['cellar']).exits, <String>['cellar']);
    expect(door.changed(leadsTo: <String>[nowhereKind]).exits, isEmpty);
    expect(problem(door.changed(leadsTo: <String>[nowhereKind])), isNull);
    expect(problem(door.changed(leadsTo: <String>['cellar', 'street'])), isNull);
    expect(problem(door.changed(kind: nowhereKind)), "cannot have the kind 'none', because a door that leads to 'none' leads nowhere");
    expect(problem(door.changed(leadsTo: <String>['cellar', nowhereKind])), "leads to 'none', which is nowhere, and to other kinds");
  });

  test('a row of the room behind a porch is not taken for the door', () {
    // A roof on two posts stands in front of a wall with a doorway.
    const ObjectSize size = (width: 7, height: 6, depth: 9);
    const ObjectDoor porch = ObjectDoor(x: 1, y: 1, z: 8, width: 5, height: 4), door = ObjectDoor(x: 3, y: 1, z: 6);
    final Model hall = model(house(hole(porch), size));
    for (int x = 1; x < 6; x++) {
      for (int y = 1; y < 5; y++) {
        if (!hole(door).contains((x, y, 6))) hall.voxels.add((x: x - 3, y: y - 3, z: 2, block: 'minecraft:stone'));
      }
    }
    expect(doorwayAt(hall, size, sight((3, 2, 6), north))!.written, door.written);
  });

  test('a moved door keeps its size and stays inside', () {
    const ObjectDoor wide = ObjectDoor(side: 'EAST', x: 6, y: 1, z: 3, width: 3, height: 3, kind: 'gate');
    expect(wide.at(const ObjectDoor(x: 3, y: 1, z: 8)).within(_size).written,
        const ObjectDoor(x: 2, y: 1, z: 8, width: 3, height: 3, kind: 'gate').written);
    expect(wide.at(const ObjectDoor(side: 'WEST', y: 4, z: 0)).within(_size).written,
        const ObjectDoor(side: 'WEST', y: 3, z: 0, width: 3, height: 3, kind: 'gate').written);
    expect(wide.on('NORTH', _size).written, const ObjectDoor(side: 'NORTH', x: 2, y: 1, width: 3, height: 3, kind: 'gate').written);
    expect(wide.on('EAST', _size).written, wide.written);
  });

  test('a line of sight meets the first door before a wall', () {
    const ObjectDoor front = ObjectDoor(x: 3, y: 1, z: 8), back = ObjectDoor(side: 'NORTH', x: 3, y: 1);
    final Model hall = model(house(<(int, int, int)>{...hole(front), ...hole(back)}));
    const List<ObjectDoor> doors = <ObjectDoor>[back, front];
    expect(doorSeen(hall, _size, doors, sight((3, 2, 8), north)), 1);
    expect(doorSeen(hall, _size, doors, sight((3, 2, 0), (x: 0, y: 0, z: 1))), 0);
    expect(doorSeen(hall, _size, doors, sight((1, 2, 8), north)), isNull);
  });

  test('the doors are marked in a copy of the object', () {
    const ObjectDoor front = ObjectDoor(x: 3, y: 1, z: 8), wrong = ObjectDoor(side: 'WEST', x: -1, y: 1, z: 3);
    final Model hall = model(house(hole(front)));
    final int blocks = hall.voxels.length;
    final Model marked = markedDoors(hall, _size, const <ObjectDoor>[front, wrong], chosen: 0);
    expect(marked.materials, <String, int>{
      'minecraft:stone': blocks,
      chosenDoorBlock: 2,
      'minecraft:yellow_carpet': 1,
      wrongDoorBlock: 2,
      'minecraft:red_carpet': 1,
    });
    final Model shafts = markedDoors(hall, _size, const <ObjectDoor>[ObjectDoor(side: 'UP', x: 2, y: 5, z: 3), ObjectDoor(side: 'DOWN', x: 2, z: 3)]);
    expect(shafts.voxels.where((Voxel v) => v.block == doorBlock).map((Voxel v) => (v.x, v.y, v.z)),
        unorderedEquals(<(int, int, int)>[(-1, 2, -1), (-1, 2, 0), (-1, -3, -1), (-1, -3, 0)]));
    expect(shafts.voxels.where((Voxel v) => v.block == 'minecraft:lime_carpet').map((Voxel v) => v.y), unorderedEquals(<int>[3, 3, -4, -4]));
    expect(marked.voxels, contains((x: 0, y: -2, z: 4, block: chosenDoorBlock)));
    expect(marked.voxels, contains((x: 0, y: -2, z: 5, block: 'minecraft:yellow_carpet')));
    expect(marked.file, same(hall.file), reason: 'a download is without the marks');
    expect(hall.voxels, hasLength(blocks));
    expect(markedDoors(hall, _size, const <ObjectDoor>[]), same(hall));
    expect(markedDoors(hall, _size, const <ObjectDoor>[ObjectDoor(x: 100000, y: 1)]).size.width, lessThan(80));
  });

  test('an edit writes what changed, and the file goes with the last door', () {
    final Pack pack = Pack('realm', <String, Uint8List>{'objects/hall.iob': house()});
    const ObjectDoor door = ObjectDoor(x: 3, y: 1, z: 8);
    final Pack one = editDoors(pack, 'objects/hall.iob', (List<dynamic> doors) => doors.add(door.written));
    expect(one.read('doors/hall.json'), <String, Object>{'doors': <Json>[door.written]});

    final Json entry = <String, dynamic>{'side': 'SOUTH', 'position': 'snippet/position-3d/front', 'note': 'gate'};
    expect(door.changed(width: 3).into(entry, door), <String, Object>{...entry, 'width': 3});
    expect(door.changed(x: 2).into(entry, door), <String, Object>{...entry, 'position': <String, int>{'x': 2, 'y': 1, 'z': 8}});
    final ObjectDoor blind = door.changed(leadsTo: <String>[nowhereKind], turns: false, cuts: false);
    final Json closed = <String, dynamic>{...entry, 'leadsTo': <String>[nowhereKind], 'turns': false, 'cuts': false};
    expect(blind.into(entry, door), closed);
    expect(door.into(closed, blind), entry, reason: 'what is as usual is not written');
    expect(ObjectDoor.read(pack, closed).written, blind.changed(x: 0, y: 0, z: 0).written);

    final Pack two = editDoors(one, 'objects/hall.iob', (List<dynamic> doors) => doors.add(entry));
    expect(two.read('doors/hall.json')['doors'], hasLength(2));
    final Pack none = editDoors(two, 'objects/hall.iob', (List<dynamic> doors) => doors.clear());
    expect(none.files.keys, <String>['objects/hall.iob']);
  });
}
