import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Size;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/leaf_fix.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketches.dart';

import '../../app/test/smooth_iris.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

const String _log = 'minecraft:oak_log[axis=y]', _leaf = 'minecraft:oak_leaves[distance=7,persistent=true,waterlogged=false]';

/// A trunk with a leaf [far] blocks beside its top. 0 for none.
Uint8List _tree(int far) => encodeFixedObject(80, 8, 1, <Voxel>[
  for (int y = 0; y < 3; y++) (x: 0, y: y, z: 0, block: _log),
  if (far > 0) (x: far, y: 2, z: 0, block: _leaf),
]);

const String _a = 'objects/trees/a.iob', _b = 'objects/trees/b.iob';

Pack _pack() => (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build()
    .edit(<String, Uint8List?>{
      _a: _tree(8),
      _b: _tree(9),
      'objects/trees/near.iob': _tree(1),
      'objects/rocks/bare.iob': _tree(0),
    })
    .write('procedural/tent.json', <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'variants': 1});

Future<Desk> _open(WidgetTester tester, {Size size = const Size(1500, 1000), String object = ''}) async {
  final Desk desk = Desk(tester, engine: false);
  await desk.start(_pack(), size: size);
  if (object.isNotEmpty) {
    await desk.design(object);
  } else {
    desk.host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    await desk.press('Edit in Pack');
  }
  return desk;
}

extension on Desk {
  /// The panel loads its code when it opens for the first time, which takes real time.
  Future<void> fixLeaves() async {
    await press('Fix leaves');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle();
    await settle();
  }
}

void main() {
  // A load that one test begins does not end in the clock of the next.
  setUpAll(() async {
    final LocalSketches sketches = smoothSketches();
    await sketches.leaves('a', _tree(1), 0).result;
  });

  testWidgets('one object shows what will change before it does', (WidgetTester tester) async {
    final Desk desk = await _open(tester, object: _a);
    final Uint8List before = desk.pack.files[_a]!;
    await desk.fixLeaves();
    expect(desk.has('Leaves without a log'), isTrue);
    expect(desk.has('1 → 0'), isTrue);
    expect((desk.has('Fixed'), desk.has('Original')), (true, true));
    await desk.press('Original');
    await desk.press('Leaves');
    expect(desk.pack.files[_a], same(before));
    await desk.press('Cancel');
    expect(desk.pack.files[_a], same(before));

    await desk.fixLeaves();
    await desk.press('Apply');
    expect(desk.has('Leaves without a log'), isFalse);
    expect(desk.pack.files[_a], fixLeaves(before, leafSeed('trees/a')).object);
    await desk.press('Undo');
    expect(desk.pack.files[_a], before);
    await desk.close();
  });

  testWidgets('a reach that is too short changes nothing', (WidgetTester tester) async {
    final Desk desk = await _open(tester, object: _a);
    await desk.fixLeaves();
    await desk.type('Reach', '3');
    expect(desk.has('1 without a log in reach'), isTrue);
    expect(desk.has('Fixed'), isFalse);
    final Uint8List before = desk.pack.files[_a]!;
    await desk.press('Apply');
    expect(desk.pack.files[_a], same(before));
    await desk.type('Reach', '0');
    expect(desk.has('1 → 0'), isTrue);
    await desk.close();
  });

  testWidgets('objects without leaves and recipes have no such action', (WidgetTester tester) async {
    final Desk desk = await _open(tester, object: 'objects/rocks/bare.iob');
    expect((desk.has('Replace object'), desk.has('Fix leaves')), (true, false));
    await desk.design('procedural/tent.json');
    expect(desk.has('Fix leaves'), isFalse);
    await desk.close();
  });

  testWidgets('a folder is fixed at once, without the objects that were left out', (WidgetTester tester) async {
    final Desk desk = await _open(tester);
    final Pack before = desk.pack;
    await desk.fixLeaves();
    expect(desk.has('Apply to 2 objects'), isTrue);
    expect((desk.has('No leaves'), desk.has('All leaves near a log')), (true, true));
    await desk.press('Leave out trees/b');
    expect(desk.has('Apply to 1 object'), isTrue);
    await desk.press('Include trees/b');
    await desk.press('Apply to 2 objects');
    final Set<String> changed = <String>{
      for (final String path in before.files.keys) if (!identical(before.files[path], desk.pack.files[path])) path,
    };
    expect(changed, <String>{_a, _b});
    // One step takes back all of them.
    await desk.press('Undo');
    expect((desk.pack.files[_a], desk.pack.files[_b]), (before.files[_a], before.files[_b]));
    await desk.close();
  });

  testWidgets('only the selected objects are looked at', (WidgetTester tester) async {
    final Desk desk = await _open(tester);
    await desk.press('Select');
    await desk.press('Select Tent #0');
    expect(desk.has('Fix leaves'), isFalse);
    await desk.press('Select Trees A');
    await desk.fixLeaves();
    await desk.press('Apply');
    expect(desk.pack.files[_a], isNot(_tree(8)));
    expect(desk.pack.files[_b], _tree(9));
    expect(desk.has('Done'), isFalse);
    await desk.close();
  });

  testWidgets('Views has no such action', (WidgetTester tester) async {
    final Desk desk = await _open(tester);
    await desk.press('Show in Views');
    expect(desk.has('Fix leaves'), isFalse);
    await desk.press('Select');
    await desk.press('Select Trees A');
    expect(desk.has('Fix leaves'), isFalse);
    await desk.close();
  });

  testWidgets('a phone has room for all of it', (WidgetTester tester) async {
    final Desk desk = await _open(tester, size: const Size(390, 844));
    await desk.fixLeaves();
    await desk.press('Leave out trees/b');
    await desk.press('Original');
    await desk.press('Apply to 1 object');
    expect(desk.pack.files[_a], isNot(_tree(8)));
    await desk.press('Select');
    await desk.press('Select Trees B');
    await desk.fixLeaves();
    await desk.press('Apply');
    expect(desk.pack.files[_b], isNot(_tree(9)));
    await desk.close();
  });
}
