import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/structure_replay.dart';
import 'package:test/test.dart';

/// A box of stone, counted from its middle at the bottom.
Model _box(int width, int height, int depth, [String block = 'minecraft:stone']) => Model()
  ..voxels.addAll(<Voxel>[
    for (int x = 0; x < width; x++)
      for (int y = 0; y < height; y++)
        for (int z = 0; z < depth; z++) (x: x - width ~/ 2, y: y, z: z - depth ~/ 2, block: block),
  ]);

/// A hall with a cellar under it and a tower on it, and a yard to the south on the ground.
StructureReplay _keep({List<StructureRefusal> refusals = const <StructureRefusal>[]}) => StructureReplay(
  <StructureStep>[
    StructureStep('hall', _box(9, 4, 9), (x: 0, y: 0, z: 0)),
    StructureStep('cellar', _box(5, 4, 5), (x: 0, y: -4, z: 0)),
    StructureStep('tower', _box(5, 8, 5), (x: 0, y: 4, z: 0)),
    StructureStep('yard', _box(9, 1, 5), (x: 0, y: 0, z: 7)),
  ],
  '',
  refusals: refusals,
  land: Model()..voxels.addAll(<Voxel>[
    for (int x = -8; x <= 8; x++)
      for (int z = -8; z <= 9; z++) (x: x, y: -1, z: z, block: 'minecraft:grass_block'),
  ]),
);

int _color(Pixels plan, (double, double) at) => plan.rgba[(at.$2 * plan.height).floor() * plan.width + (at.$1 * plan.width).floor()];

void main() {
  test('pieces above each other lie on each other in the plan, with the one of the step on top', () {
    final StructureReplay keep = _keep();
    final (double, double) middle = keep.map.location((x: 1, y: 0, z: 1)), beside = keep.map.location((x: 3, y: 0, z: 1));
    // The step is blue, and what stood before is green.
    bool isStep(int step, (double, double) at) {
      final int color = _color(keep.draw(step), at);
      return color >> 16 & 255 > color >> 8 & 255;
    }

    expect(<bool>[for (int i = 0; i < 4; i++) isStep(i, middle)], <bool>[true, true, true, false], reason: 'the cellar too, however deep it lies');
    expect(<bool>[for (int i = 0; i < 4; i++) isStep(i, beside)], <bool>[true, false, false, false]);
  });

  test('a click in the plan takes the highest piece, and the next one those under it', () {
    final StructureReplay keep = _keep();
    final (double u, double v) = keep.map.location((x: 0, y: 0, z: 0));
    expect(keep.pick(u, v, 3), 2);
    expect(keep.pick(u, v, 2), 0, reason: 'the hall is under the tower');
    expect(keep.pick(u, v, 1), 0, reason: 'nothing is under the cellar, so it begins again');
    expect(keep.pick(u, v, 0), 0);
  });

  test('from the south the pieces stand on each other and in the land', () {
    final StructureReplay keep = _keep();
    expect(keep.tiered, isTrue);
    expect(StructureReplay(<StructureStep>[for (final int x in <int>[0, 20]) StructureStep('hall', _box(9, 4, 9), (x: x, y: 0, z: 0))], '').tiered, isFalse);
    (double, double) at(int x, int y) => keep.front.location((x: x, y: 0, z: -y));
    final Pixels side = keep.draw(3, south: true);
    final Set<int> colors = <int>{for (final (int, int) spot in <(int, int)>[(-8, 8), (-8, -3), (4, 2), (4, 0)]) _color(side, at(spot.$1, spot.$2))};
    expect(colors, hasLength(4), reason: 'air, land, the hall and the yard before it');
    expect(_color(side, at(-7, -3)), _color(side, at(-8, -3)));

    int? pick(int x, int y, int step) {
      final (double u, double v) = at(x, y);
      return keep.pick(u, v, step, south: true);
    }

    expect(pick(0, 9, 3), 2);
    expect(pick(0, -3, 3), 1);
    expect(pick(0, 0, 2), 0, reason: 'only the hall is on this floor');
    expect(pick(-8, 9, 3), isNull);
  });

  test('a door in a roof or a floor is as wide and as deep as Iris says', () {
    StructureBox door(String side) => StructureRefusal.read(<String, dynamic>{
      'placed': 1, 'key': 'loft', 'reason': 'Too deep',
      'door': <String, dynamic>{'x': 4, 'y': 7, 'z': -2, 'side': side, 'kind': 'ladder', 'width': 4, 'height': 2},
    }).door!;
    const StructureBox hatch = StructureBox((x: 3, y: 7, z: -2), (x: 6, y: 7, z: -1));
    expect(door('UP').caption, hatch.caption);
    expect(door('DOWN').caption, hatch.caption);
  });

  test('the model of a step has the last block of every spot up to it', () {
    final StructureReplay replay = StructureReplay(
      <StructureStep>[
        StructureStep('a', _box(3, 1, 1), (x: 0, y: 0, z: 0)),
        StructureStep('b', _box(1, 2, 1, 'minecraft:dirt'), (x: 0, y: 0, z: 0)),
        StructureStep('c', _box(1, 1, 1, 'minecraft:clay'), (x: 0, y: 0, z: 0)),
      ],
      '',
      ground: Model()..voxels.add((x: 0, y: 0, z: 0, block: 'minecraft:dirt_path')),
    );
    Map<(int, int, int), String> blocks(int step, {int? roof}) {
      final Model model = replay.model(step, roof: roof);
      final Map<(int, int, int), String> spots = <(int, int, int), String>{for (final Voxel v in model.voxels) (v.x, v.y, v.z): v.block.split(':').last};
      expect(spots, hasLength(model.voxels.length));
      return spots;
    }

    // Forwards and backwards, as people drag the timeline.
    for (final int step in <int>[2, 0, 1, 2, 1, 0]) {
      expect(blocks(step)[(0, 0, 0)], const <String>['stone', 'dirt', 'clay'][step]);
      expect(blocks(step), hasLength(step == 0 ? 3 : 4));
    }
    expect(blocks(2, roof: 0), hasLength(3));
  });

  test('what was refused is counted once for a plan', () {
    final StructureReplay keep = _keep(refusals: const <StructureRefusal>[
      StructureRefusal(1, 'hall', 'Too deep'), StructureRefusal(2, 'hall', 'Too deep'), StructureRefusal(2, 'yard', 'Too deep'), //
    ]);
    expect(keep.refusedOnce, <(String, String), int>{('hall', 'Too deep'): 2, ('yard', 'Too deep'): 1});
    expect(<int>[for (int i = 0; i < 4; i++) keep.refusedAt(i).length], <int>[1, 2, 0, 0]);
    expect(identical(keep.refusedAt(1), keep.refusedAt(1)), isTrue);
  });
}
