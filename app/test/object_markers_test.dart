import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/object_markers.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:test/test.dart';

import 'object_doors_test.dart' show house, sight;

const ObjectSize _size = (width: 7, height: 6, depth: 9);

void main() {
  final Uint8List bytes = house();
  const BlockMarker guard = BlockMarker(x: 3, z: 4, marker: 'camp/guard'), roof = BlockMarker(x: 3, y: 5, z: 4, marker: 'owl');

  test('markers are read and written like Iris does', () {
    final Pack pack = Pack('realm', <String, Uint8List>{
      'snippet/position-3d/left.json': encodeDocument(<String, int>{'x': 0, 'y': 2, 'z': 3}),
    });
    final List<ListedMarker> markers = listedMarkers(pack, <Object>[
      <String, Object>{'position': <String, int>{'x': 3, 'z': 4}, 'marker': 'camp/guard'},
      'a word',
      <String, Object>{'position': 'snippet/position-3d/left'},
    ]);
    expect(markers.map((ListedMarker each) => each.entry), <int>[0, 2]);
    expect(markers.map((ListedMarker each) => each.marker.written), <Json>[guard.written, const BlockMarker(y: 2, z: 3).written]);
    expect(listedMarkers(pack, null), isEmpty);

    final Json entry = <String, dynamic>{'position': 'snippet/position-3d/left', 'marker': 'camp/guard', 'note': 'at the gate'};
    expect(guard.changed(marker: 'owl').into(entry, guard), <String, Object>{...entry, 'marker': 'owl'});
  });

  test('a marker needs a block of the object, and a block holds one', () {
    Map<int, String> problems(List<BlockMarker> markers) => markerProblems(markers, _size, bytes);
    expect(problems(const <BlockMarker>[guard, roof]), isEmpty);
    expect(problems(const <BlockMarker>[guard, BlockMarker(x: 3, z: 9, marker: 'owl')])[1], contains('7 wide, 6 high and 9 deep'));
    expect(problems(const <BlockMarker>[guard, BlockMarker(x: 3, y: 1, z: 4, marker: 'owl')]), <int, String>{1: 'is on no block of the object'});
    expect(problems(const <BlockMarker>[guard, roof, BlockMarker(x: 3, z: 4, marker: 'owl')]), <int, String>{2: 'is on the same block as marker 1'});
  });

  test('markers show at their blocks in a copy of the object', () {
    final Model hall = FixedObject.read(bytes).model;
    final Model marked = markedBlocks(hall, _size, const <BlockMarker>[guard, roof, BlockMarker(x: 3, y: 1, z: 4)], bytes, chosen: 1);
    String at(int x, int y, int z) => marked.voxels.singleWhere((Voxel v) => v.x == x - 3 && v.y == y - 3 && v.z == z - 4).block;
    expect(at(3, 0, 4), markerBlock);
    expect(at(3, 5, 4), chosenDoorBlock);
    expect(at(3, 1, 4), wrongDoorBlock);
    expect(marked.voxels, hasLength(hall.voxels.length + 1));
    expect(marked.file, same(hall.file));
    expect(markedBlocks(hall, _size, const <BlockMarker>[], bytes), same(hall));
  });

  test('a line of sight ends at a block and its marker', () {
    final Model hall = FixedObject.read(bytes).model;
    const (double, double, double) down = (0, -1, 0);
    final (int, int, int)? top = blockAt(hall, _size, sight((3, 5, 4), (x: down.$1, y: down.$2, z: down.$3)));
    expect(top, (3, 5, 4));
    expect(markerSeen(const <BlockMarker>[guard, roof], top), 1);
    expect(markerSeen(const <BlockMarker>[guard], top), isNull);
    expect(blockAt(hall, _size, sight((3, 9, 4), (x: 0, y: 0, z: -1))), isNull);
  });

  test('the file stays while it has doors or markers', () {
    final Pack pack = Pack('realm', <String, Uint8List>{'objects/hall.iob': bytes});
    const ObjectDoor door = ObjectDoor(x: 3, y: 1, z: 8);
    final Pack marked = editDoors(pack, 'objects/hall.iob', (List<dynamic> list) => list.add(guard.written), list: markerType);
    expect(marked.read('doors/hall.json'), <String, Object>{'markers': <Json>[guard.written]});
    final Pack both = editDoors(marked, 'objects/hall.iob', (List<dynamic> list) => list.add(door.written));
    final Pack without = editDoors(both, 'objects/hall.iob', (List<dynamic> list) => list.clear());
    expect(without.read('doors/hall.json'), marked.read('doors/hall.json'));
    final Pack none = editDoors(without, 'objects/hall.iob', (List<dynamic> list) => list.clear(), list: markerType);
    expect(none.files.keys, <String>['objects/hall.iob']);
  });
}
