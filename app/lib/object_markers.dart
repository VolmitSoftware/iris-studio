/// The markers on blocks of saved objects. They are in the file with the doors of the object.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iob.dart' show filledSpots;
import 'iris_values.dart' show IrisBlockMarker, IrisPosition;
import 'object_doors.dart';
import 'pack.dart';
import 'preview.dart' show Model, Voxel;
import 'sight.dart';

/// What a marked block looks like.
const String markerBlock = 'minecraft:light_blue_stained_glass';

/// A marked block, counted from the lowest north-western block of its object.
class BlockMarker {
  final int x, y, z;
  final String marker;
  const BlockMarker({this.x = 0, this.y = 0, this.z = 0, this.marker = IrisBlockMarker.marker});

  factory BlockMarker.read(Pack pack, Json entry) {
    final Json position = snippetEntry(pack, 'snippet/position-3d', entry['position']) ?? IrisBlockMarker.position;
    int whole(Object? value, int usual) => value is num ? value.toInt() : usual;
    return BlockMarker(
      x: whole(position['x'], IrisPosition.x),
      y: whole(position['y'], IrisPosition.y),
      z: whole(position['z'], IrisPosition.z),
      marker: entry['marker'] is String ? entry['marker'] as String : IrisBlockMarker.marker,
    );
  }

  (int, int, int) get block => (x, y, z);

  Json get written => <String, dynamic>{
    'position': <String, dynamic>{'x': x, 'y': y, 'z': z},
    'marker': marker,
  };

  Json into(Json entry, BlockMarker before) => editedEntry(entry, before.written, written);

  BlockMarker changed({int? x, int? y, int? z, String? marker}) =>
      BlockMarker(x: x ?? this.x, y: y ?? this.y, z: z ?? this.z, marker: marker ?? this.marker);

  bool isOutside(ObjectSize size) => x < 0 || y < 0 || z < 0 || x >= size.width || y >= size.height || z >= size.depth;
}

/// A marker and its place in the list of its file.
typedef ListedMarker = ({int entry, BlockMarker marker});

List<ListedMarker> listedMarkers(Pack pack, Object? markers) => <ListedMarker>[
  if (markers is List<dynamic>)
    for (final (int entry, Object? written) in markers.indexed)
      if (written is Json) (entry: entry, marker: BlockMarker.read(pack, written)),
];

/// What is wrong with the place of each marker on the [object], by its number. The rules are
/// those of Iris, see PackDoorValidator.
Map<int, String> markerProblems(List<BlockMarker> markers, ObjectSize size, Uint8List object) {
  final ({int x, int y, int z}) low = cornerOf(size);
  (int, int, int) spot(BlockMarker each) => (each.x + low.x, each.y + low.y, each.z + low.z);
  final Set<(int, int, int)> filled = markers.isEmpty
      ? const <(int, int, int)>{}
      : filledSpots(object, <(int, int, int)>{for (final BlockMarker each in markers) spot(each)});
  return <int, String>{
    for (final (int i, BlockMarker each) in markers.indexed)
      if (each.isOutside(size))
        i: outsideOf(size)
      else if (!filled.contains(spot(each)))
        i: 'is on no block of the object'
      else if (markers.take(i).toList().indexWhere((BlockMarker other) => other.block == each.block) case final int other when other >= 0)
        i: 'is on the same block as marker ${other + 1}',
  };
}

/// [model], which is that of the [object], with its [markers] in place of their blocks.
Model markedBlocks(Model model, ObjectSize size, List<BlockMarker> markers, Uint8List object, {int? chosen}) {
  if (markers.isEmpty) return model;
  final Map<int, String> problems = markerProblems(markers, size, object);
  final ({int x, int y, int z}) low = cornerOf(size);
  final Map<(int, int, int), String> marks = <(int, int, int), String>{
    for (final (int i, BlockMarker each) in markers.indexed)
      // A mistyped number must not make the view shrink the object to a dot.
      if (!each.isOutside(size))
        (each.x + low.x, each.y + low.y, each.z + low.z): i == chosen ? chosenDoorBlock : problems.containsKey(i) ? wrongDoorBlock : markerBlock,
  };
  return Model()
    ..file = model.file
    ..tiles.addAll(model.tiles)
    ..voxels.addAll(model.voxels.where((Voxel v) => !marks.containsKey((v.x, v.y, v.z))))
    ..voxels.addAll(<Voxel>[
      for (final MapEntry<(int, int, int), String> mark in marks.entries)
        (x: mark.key.$1, y: mark.key.$2, z: mark.key.$3, block: mark.value),
    ]);
}

/// The first block that [sight] meets, counted from the corner of the object.
(int, int, int)? blockAt(Model model, ObjectSize size, Sight sight) {
  final ({int x, int y, int z}) low = cornerOf(size);
  final Set<(int, int, int)> blocks = <(int, int, int)>{for (final Voxel v in model.voxels) (v.x - low.x, v.y - low.y, v.z - low.z)};
  for (final (int x, int y, int z, _) in blocksAlong(sight, size)) {
    if (blocks.contains((x, y, z))) return (x, y, z);
  }
  return null;
}

/// Sketch voxels use recipe coordinates. The origin can be outside the model.
(int, int, int)? recipeHit(Model model, Sight sight, {bool Function(Voxel)? visible}) {
  if (model.voxels.isEmpty) return null;
  final first = model.voxels.first;
  int x = first.x, y = first.y, z = first.z;
  final occupied = <(int, int, int)>{};
  for (final v in model.voxels) {
    if (v.x < x) x = v.x;
    if (v.y < y) y = v.y;
    if (v.z < z) z = v.z;
    if (visible == null || visible(v)) occupied.add((v.x, v.y, v.z));
  }
  for (final (dx, dy, dz, _) in blocksAlong(sight, model.size, origin: (x: x, y: y, z: z))) {
    final hit = (x + dx, y + dy, z + dz);
    if (occupied.contains(hit)) return hit;
  }
  return null;
}

/// The number of the marker on [block].
int? markerSeen(List<BlockMarker> markers, (int, int, int)? block) =>
    switch (markers.indexWhere((BlockMarker each) => each.block == block)) { < 0 => null, final int i => i };
