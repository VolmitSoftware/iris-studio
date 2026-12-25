import 'dart:typed_data';

import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/leaf_fix.dart';
import 'package:iris_studio/leaf_fixes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const String _log = 'minecraft:oak_log[axis=y]', _leaf = 'minecraft:oak_leaves[distance=7,persistent=true,waterlogged=false]';

/// A trunk with a leaf [far] blocks beside its top.
Uint8List _tree(int far) => encodeFixedObject(80, 8, 1, <Voxel>[
  for (int y = 0; y < 3; y++) (x: 0, y: y, z: 0, block: _log),
  if (far > 0) (x: far, y: 2, z: 0, block: _leaf),
]);

/// Counts the objects that are looked at.
class _Counted extends LocalSketches {
  final List<(String, int)> asked = <(String, int)>[];
  int cancelled = 0;
  _Counted() : super(() async => SmoothIris() as IrisNoise);
  @override
  SketchJob<LeafFix> leaves(String key, Uint8List object, int reach) {
    asked.add((key, reach));
    final SketchJob<LeafFix> job = super.leaves(key, object, reach);
    return SketchJob<LeafFix>(job.result, () {
      cancelled++;
      job.cancel();
    });
  }
}

void main() {
  final Pack pack = Pack('trial', <String, Uint8List>{
    'objects/near.iob': _tree(1),
    'objects/trees/a.iob': _tree(8),
    'objects/broken.iob': Uint8List(3),
    'objects/far.iob': _tree(30),
    'objects/stone.iob': _tree(0),
    'objects/trees/b.iob': _tree(9),
  });
  LeafFixes create(_Counted sketches, [void Function()? changed]) =>
      LeafFixes(pack, pack.files.keys.where((String path) => path.endsWith('.iob')).toList(), sketches, changed ?? () {});

  test('objects that change come first, then those with a problem that stays', () async {
    final LeafFixes fixes = create(_Counted());
    expect((fixes.read, fixes.done, fixes.edit.length), (0, false, 0));
    await fixes.start();
    expect((fixes.read, fixes.done), (6, true));
    expect(fixes.listed.map((LeafObject each) => each.path), <String>[
      'objects/trees/a.iob', 'objects/trees/b.iob',
      'objects/broken.iob', 'objects/far.iob',
      'objects/near.iob', 'objects/stone.iob',
    ]);
    expect(fixes['objects/near.iob']!.fix!.unreached, 0);
    expect(fixes['objects/far.iob']!.fix!.left, 1);
    expect(fixes['objects/stone.iob']!.fix!.leaves, 0);
    expect(fixes['objects/broken.iob']!.problem, isNotEmpty);

    final Map<String, Uint8List?> edit = fixes.edit;
    expect(edit.keys, unorderedEquals(<String>['objects/trees/a.iob', 'objects/trees/b.iob']));
    expect(edit['objects/trees/a.iob'], fixLeaves(pack.files['objects/trees/a.iob']!, leafSeed('trees/a')).object);
  });

  test('an object can be left out, also of the sum', () async {
    final LeafFixes fixes = create(_Counted());
    await fixes.start();
    final int both = fixes.sum.wood;
    fixes['objects/trees/a.iob']!.out = true;
    expect(fixes.edit.keys, <String>['objects/trees/b.iob']);
    expect(fixes.sum.wood, both - fixes['objects/trees/a.iob']!.fix!.wood);
    await fixes.start(reach: 20);
    expect(fixes['objects/trees/a.iob']!.out, isTrue);
  });

  test('another reach starts again', () async {
    final _Counted sketches = _Counted();
    final LeafFixes fixes = create(sketches);
    final Future<void> first = fixes.start();
    await fixes.start(reach: 40);
    await first;
    expect(sketches.cancelled, greaterThan(0));
    expect(fixes['objects/far.iob']!.needed, isTrue);
    expect(sketches.asked.where(((String, int) each) => each.$2 == 40), hasLength(6));
  });

  test('only what changed in the pack is looked at again', () async {
    final _Counted sketches = _Counted();
    final LeafFixes fixes = create(sketches);
    await fixes.start();
    sketches.asked.clear();
    await fixes.follow(pack.write('biomes/a.json', <String, dynamic>{}));
    expect(sketches.asked, isEmpty);
    await fixes.follow(pack.write('objects/trees/a.iob', _tree(1)).remove('objects/trees/b.iob'));
    expect(sketches.asked, <(String, int)>[('trees/a', leafReach)]);
    expect(fixes['objects/trees/b.iob'], isNull);
    expect(fixes.edit, isEmpty);
  });

  test('nothing is reported after a stop', () async {
    int changes = 0;
    final LeafFixes fixes = create(_Counted(), () => changes++);
    final Future<void> run = fixes.start();
    fixes.stop();
    changes = 0;
    await run;
    expect((changes, fixes.done), (0, false));
  });
}
