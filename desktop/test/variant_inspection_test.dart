import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/structure_replay.dart';

import '../variant_inspection.dart';

void main() {
  const origin = (x: 12, y: -10, z: -3);
  const first = (x: 11, y: -10, z: -3);
  const stone = 'minecraft:stone_bricks';
  Voxel block(int x, int y, int z, [String id = stone]) => (x: x, y: y, z: z, block: id);
  List<Voxel> floor(int start, int y) => [
    for (int x = start; x < start + 3; x++)
      for (int z = 0; z < 3; z++) block(x, y, z),
  ];
  List<GridPoint> patches(List<Voxel> blocks, [List<int> floors = const [-10]]) {
    final room = StructureStep('test', Model()..voxels.addAll(blocks), origin, turn: 1);
    return dungeonPatches(StructureReplay([room], 'COMPLETE', floors: floors));
  }

  test('a door can open, a wall blocks both ways, and a single isolated block is not a room', () {
    final rooms = [...floor(0, 0), ...floor(4, 0), block(3, 0, 1), block(20, 0, 1)];
    expect(patches(rooms), [first]);
    expect(patches([...rooms, block(3, 1, 1, 'minecraft:oak_door'), block(3, 2, 1, 'minecraft:oak_door')]), [first]);
    final wall = [block(3, 1, 1), block(3, 2, 1)];
    expect(patches([...rooms, ...wall]), [first, (x: 11, y: -10, z: 1)]);
    expect(patches([...wall, ...rooms.reversed]), hasLength(2));
    expect(patches(rooms, []), isEmpty);
    expect(patches([block(0, 0, 0)]), isEmpty);
  });

  test('a step needs headroom over the lower tile in both directions', () {
    final rooms = [...floor(0, 0), block(3, 1, 1), ...floor(4, 1)];
    expect(patches(rooms, [-10, -9]), hasLength(1));
    final low = [...rooms, block(2, 3, 1)];
    expect(patches(low, [-10, -9]), hasLength(2));
    expect(patches(low.reversed.toList(), [-10, -9]), hasLength(2));
  });

  test('a ladder connects two floors unless a rung is missing', () {
    final rooms = [...floor(0, 0), ...floor(3, 5)];
    const levels = [-10, -5];
    final ladder = [for (int y = 1; y <= 6; y++) block(2, y, 1, 'minecraft:ladder')];
    expect(patches(rooms, levels), hasLength(2));
    expect(patches([...rooms, ...ladder], levels), hasLength(1));
    ladder.removeAt(2);
    expect(patches([...rooms, ...ladder], levels), hasLength(2));
  });
}
