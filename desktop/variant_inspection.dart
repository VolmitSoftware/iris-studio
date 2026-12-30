import 'dart:collection';

import 'package:iris_studio/mod_shape_blocks.dart' show idOf, isSolid;
import 'package:iris_studio/structure_replay.dart';

/// A floor patch needs room for a player above four adjacent floor tiles.
/// Keep a witness per component, so the author can find a split in a cutaway.
/// This tests the geometry in the replay, without assuming anything about keys,
/// traps or the terrain in which a particular server will place the dungeon.
List<GridPoint> dungeonPatches(StructureReplay layout) {
  if (layout.floors.isEmpty) return [];
  final floors = layout.floors.toSet();
  final solid = <GridPoint>{}, ladders = <GridPoint>{};
  final kinds = <String, bool>{};
  for (final part in layout.steps) {
    for (final v in part.model.voxels) {
      final at = part.at(v.x, v.y, v.z);
      final id = idOf(v.block);
      if (id == 'minecraft:ladder') {
        ladders.add(at);
        solid.remove(at);
      } else {
        ladders.remove(at);
        if (kinds.putIfAbsent(v.block, () => !id.endsWith('_door') && isSolid(v.block))) {
          solid.add(at);
        } else {
          solid.remove(at);
        }
      }
    }
  }

  GridPoint move(GridPoint p, int x, int y, int z) => (x: p.x + x, y: p.y + y, z: p.z + z);
  // A point is the support under a player's feet. A ladder can also hold them.
  final left = {
    for (final p in solid.followedBy(ladders.map((p) => move(p, 0, -1, 0))))
      if (!solid.contains(move(p, 0, 1, 0)) && !solid.contains(move(p, 0, 2, 0))) p,
  };
  final patches = [
    for (final p in left)
      if (floors.contains(p.y) && left.contains(move(p, 1, 0, 0)) && left.contains(move(p, 0, 0, 1)) && left.contains(move(p, 1, 0, 1))) p,
  ];
  final found = <GridPoint>[];
  final queue = Queue<GridPoint>();
  void visit(GridPoint p) {
    if (left.remove(p)) queue.add(p);
  }

  for (final start in patches) {
    if (!left.contains(start)) continue;
    found.add(start);
    visit(start);
    while (queue.isNotEmpty) {
      final p = queue.removeFirst();
      for (final (x, z) in const [(1, 0), (0, 1), (-1, 0), (0, -1)]) {
        visit(move(p, x, 0, z));
        // Stepping up needs headroom over the lower of the two blocks.
        if (!solid.contains(move(p, 0, 3, 0))) visit(move(p, x, 1, z));
        if (!solid.contains(move(p, x, 2, z))) visit(move(p, x, -1, z));
      }
      if (ladders.contains(move(p, 0, 1, 0))) visit(move(p, 0, 1, 0));
      if (ladders.contains(p)) visit(move(p, 0, -1, 0));
    }
  }
  return found;
}
