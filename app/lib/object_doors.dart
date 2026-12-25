/// The doorways of saved objects. An object has them in a file of its own with the same key.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iob.dart' show objectSize;
import 'iris_values.dart';
import 'pack.dart';
import 'preview.dart' show Model, Voxel;
import 'sight.dart';

const String doorType = 'doors';
const String _objects = 'objects/', _objectEnding = '.iob', _doors = '$doorType/', _doorEnding = '.json';

/// The file with the doors of the object at [path], or the object of a file with doors.
/// It is null for any other file.
String? partnerOf(String path) => path.startsWith(_objects) && path.endsWith(_objectEnding)
    ? '$_doors${path.substring(_objects.length, path.length - _objectEnding.length)}$_doorEnding'
    : path.startsWith(_doors) && path.endsWith(_doorEnding)
    ? '$_objects${path.substring(_doors.length, path.length - _doorEnding.length)}$_objectEnding'
    : null;

/// [pack] without the file at [path]. An object takes its doors with it.
Pack without(Pack pack, String path) => pack.edit(<String, Uint8List?>{
  path: null,
  if (path.startsWith(_objects))
    if (partnerOf(path) case final String doors when pack.files.containsKey(doors)) doors: null,
});

typedef ObjectSize = ({int width, int height, int depth});

/// The size that the object at [path] gives itself, or null without a file that tells it.
ObjectSize? sizeOf(Pack pack, String? path) {
  final Uint8List? bytes = pack.files[path];
  if (bytes == null || bytes.length < 12) return null;
  final (int width, int height, int depth) = objectSize(bytes);
  return (width: width, height: height, depth: depth);
}

/// A doorway as Iris reads it. It is counted from the lowest north-western block of its
/// object, and it runs to the east or to the south from there.
class ObjectDoor {
  final String side, kind;
  final int x, y, z, width, height;
  const ObjectDoor({
    this.side = IrisObjectDoor.side,
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.width = IrisObjectDoor.width,
    this.height = IrisObjectDoor.height,
    this.kind = IrisObjectDoor.kind,
  });

  factory ObjectDoor.read(Pack pack, Json door) {
    final Json position = snippetEntry(pack, 'snippet/position-3d', door['position']) ?? IrisObjectDoor.position;
    int whole(Object? value, int usual) => value is num ? value.toInt() : usual;
    return ObjectDoor(
      side: door['side'] is String ? door['side'] as String : IrisObjectDoor.side,
      x: whole(position['x'], IrisPosition.x),
      y: whole(position['y'], IrisPosition.y),
      z: whole(position['z'], IrisPosition.z),
      width: whole(door['width'], IrisObjectDoor.width),
      height: whole(door['height'], IrisObjectDoor.height),
      kind: door['kind'] is String ? door['kind'] as String : IrisObjectDoor.kind,
    );
  }

  Json get written => <String, dynamic>{
    'side': side,
    'position': <String, dynamic>{'x': x, 'y': y, 'z': z},
    'width': width,
    'height': height,
    'kind': kind,
  };

  /// [entry] with what differs between it and [before]. The rest stays as it was written.
  Json into(Json entry, ObjectDoor before) {
    final Json old = before.written;
    return <String, dynamic>{
      ...entry,
      for (final MapEntry<String, dynamic> setting in written.entries)
        if ('${setting.value}' != '${old[setting.key]}') setting.key: setting.value,
    };
  }

  ObjectDoor changed({String? side, String? kind, int? x, int? y, int? z, int? width, int? height}) => ObjectDoor(
    side: side ?? this.side,
    kind: kind ?? this.kind,
    x: x ?? this.x,
    y: y ?? this.y,
    z: z ?? this.z,
    width: width ?? this.width,
    height: height ?? this.height,
  );

  /// Whether it runs from west to east.
  bool get alongX => side != 'EAST' && side != 'WEST';

  /// One block out of the object.
  ({int x, int z}) get out => switch (side) {
    'NORTH' => (x: 0, z: -1),
    'EAST' => (x: 1, z: 0),
    'WEST' => (x: -1, z: 0),
    'SOUTH' || _ => (x: 0, z: 1),
  };

  int get lastX => alongX ? x + width - 1 : x;
  int get lastZ => alongX ? z : z + width - 1;
  int get lastY => y + height - 1;

  bool isOutside(ObjectSize size) =>
      x < 0 || y < 0 || z < 0 || lastX >= size.width || lastY >= size.height || lastZ >= size.depth;

  /// Whether the two share a block, or lie behind each other on one side.
  bool overlaps(ObjectDoor other) {
    if (y > other.lastY || other.y > lastY) return false;
    final bool acrossX = x <= other.lastX && other.x <= lastX, acrossZ = z <= other.lastZ && other.z <= lastZ;
    return acrossX && acrossZ || side == other.side && (alongX ? acrossX : acrossZ);
  }

  /// This door on the nearest place inside an object of [size].
  ObjectDoor within(ObjectSize size) {
    int fit(int at, int length, int whole) => math.max(0, math.min(at, whole - length));
    return changed(
      x: fit(x, alongX ? width : 1, size.width),
      y: fit(y, height, size.height),
      z: fit(z, alongX ? 1 : width, size.depth),
    );
  }

  /// This door in the place of [other], in the middle of it and on the same floor.
  ObjectDoor at(ObjectDoor other) {
    final int shift = (other.width - width) ~/ 2;
    return changed(
      side: other.side,
      x: other.x + (other.alongX ? shift : 0),
      y: other.y,
      z: other.z + (other.alongX ? 0 : shift),
    );
  }

  /// This door in the outermost blocks on [side], in the middle of it.
  ObjectDoor on(String side, ObjectSize size) {
    final ObjectDoor turned = changed(side: side);
    return turned.changed(
      x: turned.alongX ? (size.width - width) ~/ 2 : side == 'EAST' ? size.width - 1 : 0,
      z: turned.alongX ? (side == 'NORTH' ? 0 : size.depth - 1) : (size.depth - width) ~/ 2,
    ).within(size);
  }
}

/// A doorway and its place in the list of its file.
typedef ListedDoor = ({int entry, ObjectDoor door});

/// The doorways that a list of doors stands for, in its order.
List<ListedDoor> listedDoors(Pack pack, Object? doors) => <ListedDoor>[
  if (doors is List<dynamic>)
    for (final (int entry, Object? written) in doors.indexed)
      if (written is Json) (entry: entry, door: ObjectDoor.read(pack, written)),
];

/// [pack] with the list of doors of [object] changed by [edit]. A list without any goes with
/// its file.
Pack editDoors(Pack pack, String object, void Function(List<dynamic> doors) edit) {
  final String file = partnerOf(object)!;
  final Json document = pack.files.containsKey(file) ? pack.read(file) : <String, dynamic>{};
  final List<dynamic> doors = <dynamic>[
    if (document[doorType] case final List<dynamic> written) ...written,
  ];
  edit(doors);
  return doors.isEmpty ? pack.remove(file) : pack.write(file, <String, dynamic>{...document, doorType: doors});
}

/// What is wrong with the place of each door, by its number. The rule is the one of Iris,
/// see PackDoorValidator.
Map<int, String> doorProblems(List<ObjectDoor> doors, ObjectSize size) => <int, String>{
  for (final (int i, ObjectDoor door) in doors.indexed)
    if (door.isOutside(size))
      i: 'lies outside the object, which is ${size.width} wide, ${size.height} high and ${size.depth} deep'
    else if (doors.take(i).toList().indexWhere(door.overlaps) case final int other when other >= 0)
      i: 'overlaps door ${other + 1}',
};

/// The blocks that show a doorway, by whether it is the chosen one or has a problem.
const String doorBlock = 'minecraft:lime_stained_glass',
    chosenDoorBlock = 'minecraft:yellow_stained_glass',
    wrongDoorBlock = 'minecraft:red_stained_glass';
const String _step = 'minecraft:lime_carpet', _chosenStep = 'minecraft:yellow_carpet', _wrongStep = 'minecraft:red_carpet';

/// The lowest corner of an object of [size] in the coordinates of its blocks.
({int x, int y, int z}) _corner(ObjectSize size) => (x: -(size.width ~/ 2), y: -(size.height ~/ 2), z: -(size.depth ~/ 2));

/// [model] with its [doors] filled with glass, and a carpet in front of each on the side it
/// leads out of.
Model markedDoors(Model model, ObjectSize size, List<ObjectDoor> doors, {int? chosen}) {
  if (doors.isEmpty) return model;
  final Map<int, String> problems = doorProblems(doors, size);
  final ({int x, int y, int z}) low = _corner(size);
  final Map<(int, int, int), String> marks = <(int, int, int), String>{}, steps = <(int, int, int), String>{};
  // A mistyped number must not make the view shrink the object to a dot.
  final int reach = IrisObjectDoor.widthRange.max.toInt();
  bool near(int at, int whole) => at >= -reach && at < whole + reach;
  for (final (int i, ObjectDoor door) in doors.indexed) {
    final bool wrong = problems.containsKey(i), picked = i == chosen;
    for (int x = door.x; x <= door.lastX && near(x, size.width); x++) {
      for (int z = door.z; z <= door.lastZ && near(z, size.depth); z++) {
        for (int y = door.y; y <= door.lastY && near(y, size.height); y++) {
          marks[(x + low.x, y + low.y, z + low.z)] = picked ? chosenDoorBlock : wrong ? wrongDoorBlock : doorBlock;
        }
        if (!near(door.y, size.height)) continue;
        steps[(x + door.out.x + low.x, door.y + low.y, z + door.out.z + low.z)] = wrong ? _wrongStep : picked ? _chosenStep : _step;
      }
    }
  }
  final List<Voxel> kept = <Voxel>[];
  for (final Voxel voxel in model.voxels) {
    final (int, int, int) at = (voxel.x, voxel.y, voxel.z);
    if (marks.containsKey(at)) continue;
    steps.remove(at);
    kept.add(voxel);
  }
  return Model()
    ..file = model.file
    ..tiles.addAll(model.tiles)
    ..voxels.addAll(kept)
    ..voxels.addAll(<Voxel>[
      for (final MapEntry<(int, int, int), String> mark in <(int, int, int), String>{...steps, ...marks}.entries)
        (x: mark.key.$1, y: mark.key.$2, z: mark.key.$3, block: mark.value),
    ]);
}

/// The number of the door that [sight] meets first, or null when a wall or nothing is
/// in front.
int? doorSeen(Model model, ObjectSize size, List<ObjectDoor> doors, Sight sight) {
  final ({int x, int y, int z}) low = _corner(size);
  final Set<(int, int, int)> solid = _solids(model, size);
  for (final (int, int, int, String?) step in _walk(sight, size)) {
    final (int x, int y, int z, _) = step;
    final int door = doors.indexWhere((ObjectDoor door) =>
        x >= door.x && x <= door.lastX && y >= door.y && y <= door.lastY && z >= door.z && z <= door.lastZ);
    if (door >= 0) return door;
    if (solid.contains((x + low.x, y + low.y, z + low.z))) return null;
  }
  return null;
}

/// The doorway where [sight] meets the object: the tightest opening it goes through, or a
/// door of the usual size on the wall it ends at. It is null at a floor or a roof.
ObjectDoor? doorwayAt(Model model, ObjectSize size, Sight sight) {
  final ({int x, int y, int z}) low = _corner(size);
  final Set<(int, int, int)> solid = _solids(model, size);
  bool open(int x, int y, int z) => !solid.contains((x + low.x, y + low.y, z + low.z));
  ObjectDoor? tightest;
  for (final (int x, int y, int z, String? side) in _walk(sight, size)) {
    if (!open(x, y, z)) {
      if (tightest != null) return tightest;
      return side == null ? null : ObjectDoor(side: side, x: x, y: y, z: z).within(size);
    }
    if (side == null) continue;
    final ObjectDoor? found = _opening(size, open, side, x, y, z);
    if (found != null && (tightest == null || found.width * found.height < tightest.width * tightest.height)) tightest = found;
  }
  return null;
}

Set<(int, int, int)> _solids(Model model, ObjectSize size) => <(int, int, int)>{
  for (final Voxel v in model.voxels)
    // The leaf of a door does not close its opening.
    if (!v.block.split('[').first.endsWith('_door')) (v.x, v.y, v.z),
};

/// The opening around a block in the plane of a wall on [side], when the wall closes it to
/// both sides and above.
ObjectDoor? _opening(ObjectSize size, bool Function(int x, int y, int z) open, String side, int x, int y, int z) {
  final bool alongX = side != 'EAST' && side != 'WEST';
  final int last = (alongX ? size.width : size.depth) - 1;
  final int widest = IrisObjectDoor.widthRange.max.toInt(), highest = IrisObjectDoor.heightRange.max.toInt();
  final Set<(int, int)> seen = <(int, int)>{(alongX ? x : z, y)};
  final List<(int, int)> todo = seen.toList();
  int left = todo.first.$1, right = left, bottom = y, top = y;
  while (todo.isNotEmpty) {
    final (int along, int up) = todo.removeLast();
    if (along == 0 || along == last || up == size.height - 1) return null;
    left = math.min(left, along);
    right = math.max(right, along);
    bottom = math.min(bottom, up);
    top = math.max(top, up);
    if (right - left >= widest || top - bottom >= highest) return null;
    for (final (int, int) next in <(int, int)>[(along - 1, up), (along + 1, up), (along, up + 1), if (up > 0) (along, up - 1)]) {
      if (open(alongX ? next.$1 : x, next.$2, alongX ? z : next.$1) && seen.add(next)) todo.add(next);
    }
  }
  return ObjectDoor(side: side, x: alongX ? left : x, y: bottom, z: alongX ? z : left, width: right - left + 1, height: top - bottom + 1);
}

/// The blocks of the object's box that [sight] goes through, counted from its corner, from
/// the viewer on. Each has the side it is entered from, and null from above or below.
Iterable<(int, int, int, String?)> _walk(Sight sight, ObjectSize size) sync* {
  final ({int x, int y, int z}) low = _corner(size);
  final List<double> at = <double>[sight.through.x - low.x, sight.through.y - low.y, sight.through.z - low.z];
  final List<double> way = <double>[sight.along.x, sight.along.y, sight.along.z];
  final List<int> sizes = <int>[size.width, size.height, size.depth];
  double enter = double.negativeInfinity, leave = double.infinity;
  int axis = 1;
  for (int i = 0; i < 3; i++) {
    if (way[i] == 0) {
      if (at[i] < 0 || at[i] >= sizes[i]) return;
      continue;
    }
    final double a = -at[i] / way[i], b = (sizes[i] - at[i]) / way[i];
    if (math.min(a, b) > enter) {
      enter = math.min(a, b);
      axis = i;
    }
    leave = math.min(leave, math.max(a, b));
  }
  if (enter >= leave) return;
  final List<int> cell = <int>[
    for (int i = 0; i < 3; i++)
      i == axis && way[i] != 0
          ? (way[i] > 0 ? 0 : sizes[i] - 1)
          : (at[i] + way[i] * enter).floor().clamp(0, sizes[i] - 1),
  ];
  while (true) {
    final bool back = way[axis] > 0;
    yield (cell[0], cell[1], cell[2], switch (axis) { 0 => back ? 'WEST' : 'EAST', 2 => back ? 'NORTH' : 'SOUTH', _ => null });
    double next = double.infinity;
    for (int i = 0; i < 3; i++) {
      if (way[i] == 0) continue;
      final double t = (cell[i] + (way[i] > 0 ? 1 : 0) - at[i]) / way[i];
      if (t < next) {
        next = t;
        axis = i;
      }
    }
    cell[axis] += way[axis] > 0 ? 1 : -1;
    if (cell[axis] < 0 || cell[axis] >= sizes[axis]) return;
  }
}

