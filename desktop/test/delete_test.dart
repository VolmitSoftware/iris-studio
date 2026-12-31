import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton, PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/rendering.dart' show Offset, OffsetLayer, Rect, Size;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

Uint8List _object(String block) => encodeFixedObject(3, 3, 3, <Voxel>[
  for (int x = -1; x <= 1; x++) (x: x, y: -1, z: 0, block: 'minecraft:$block'),
]);

const String _grey = 'objects/rocks/grey.iob', _doors = 'doors/rocks/grey.json', _red = 'objects/rocks/red.iob';

Pack _pack() => (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build()
    .edit(<String, Uint8List?>{_grey: _object('stone_bricks'), _red: _object('bricks')})
    .write(_doors, <String, dynamic>{
      'doors': <dynamic>[
        <String, dynamic>{'side': 'SOUTH', 'position': <String, int>{'x': 1, 'y': 1, 'z': 2}},
      ],
    })
    .write('procedural/tent.json', <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'variants': 3})
    .write('biomes/meadow.json', <String, dynamic>{
      'name': 'Meadow',
      'objects': <dynamic>[
        <String, dynamic>{'place': <String>['rocks/grey']},
      ],
    });

extension on Desk {
  Future<bool> key(String name) async {
    final bool taken = host.onKey!(name, false, false);
    await settle();
    return taken;
  }

  /// Opens the menu of [name] with the other mouse button.
  Future<void> menu(String name) async {
    await tester.tapAt(tester.getCenter(named(name).last), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await settle();
  }

  /// The colors on screen in [area].
  Future<Set<int>> colors(Rect area) async {
    final OffsetLayer screen = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final Set<int> found = <int>{};
    await tester.runAsync(() async {
      final ui.Image image = await screen.toImage(area);
      found.addAll((await image.toByteData())!.buffer.asUint32List());
      image.dispose();
    });
    return found;
  }

  /// The color of the edge of the row [name].
  Future<int> edge(String name) async =>
      (await colors(Rect.fromCenter(center: tester.getRect(named(name).first).centerLeft + const Offset(3, 0), width: 1, height: 1))).single;

  /// Chooses Delete from the menu of the open page.
  Future<void> delete() async {
    await press('More');
    await press('Delete');
  }

  Set<String> get files => pack.files.keys.toSet();
  bool get asks => has('Cancel');
}

void main() {
  Future<Desk> open(WidgetTester tester, String file, {Size size = const Size(1500, 1000)}) async {
    final Desk desk = Desk(tester, engine: false);
    await desk.start(_pack(), size: size);
    await desk.design(file);
    return desk;
  }

  testWidgets('the menu of an object asks once and takes its doors along', (WidgetTester tester) async {
    final Desk desk = await open(tester, _grey);
    final Set<String> before = desk.files;
    await desk.delete();
    expect(desk.has('Delete 2 files'), isTrue);
    expect((desk.has(_grey), desk.has(_doors)), (true, true));
    expect((desk.has('This will leave 1 broken reference.'), desk.has('Used by')), (true, true));
    expect(desk.files, before);
    // Enter presses the button that the panel starts with.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await desk.settle();
    expect(before.difference(desk.files), <String>{_grey, _doors});
    expect(desk.asks, isFalse);
    // The next object is open, and one step back brings everything back.
    expect(desk.host.agent.draft!.selection()['path'], _red);
    await desk.press('Undo');
    expect(desk.files, before);
    await desk.close();
  });

  testWidgets('the Delete key asks, and Escape or the other button cancels', (WidgetTester tester) async {
    final Desk desk = await open(tester, _red);
    final Set<String> before = desk.files;
    for (final String key in <String>['DELETE', 'BACKSPACE']) {
      expect(await desk.key(key), isTrue);
      expect(desk.has('Delete object'), isTrue, reason: key);
      await desk.key('ESCAPE');
      expect(desk.asks, isFalse);
    }
    await desk.key('DELETE');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await desk.settle();
    expect(desk.asks, isFalse);
    expect(desk.files, before);
    await desk.close();
  });

  testWidgets('the pack stays in sight behind the question', (WidgetTester tester) async {
    final Desk desk = await open(tester, _red);
    final TestGesture mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(700, 700));
    await desk.key('DELETE');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await desk.settle();
    expect((await desk.colors(const Rect.fromLTWH(0, 0, 270, 1000))).length, greaterThan(20));
    await tester.tapAt(const Offset(700, 700));
    await desk.settle();
    expect(desk.asks, isFalse);
    await desk.close();
  });

  testWidgets('the project itself stays', (WidgetTester tester) async {
    final Desk desk = await open(tester, 'dimensions/test.json');
    await desk.delete();
    expect(desk.asks, isFalse);
    await desk.key('ESCAPE');
    // A page of its own has nothing to delete, even with an object behind it.
    for (final (String file, String page) in const <(String, String)>[
      ('dimensions/test.json', ''), (_grey, 'Map'), (_grey, 'Objects'), (_grey, 'Biomes'),
    ]) {
      await desk.design(file);
      if (page.isNotEmpty) await desk.show(page);
      expect(await desk.key('DELETE'), isFalse, reason: '$file $page');
      expect(desk.asks, isFalse, reason: '$file $page');
    }
    await desk.close();
  });

  testWidgets('the parts of an object stay while another page is on screen', (WidgetTester tester) async {
    final Desk desk = await open(tester, 'procedural/tent.json');
    final Uint8List tent = desk.pack.files['procedural/tent.json']!;
    await desk.press('Select parts.0');
    await desk.show('Map');
    expect(await desk.key('DELETE'), isFalse);
    expect(desk.pack.files['procedural/tent.json'], tent);
    await desk.show('Objects');
    await desk.press('Select');
    await desk.press('Select Grey');
    await desk.press('Delete');
    expect(desk.has('Delete 2 files'), isTrue);
    expect(desk.pack.files['procedural/tent.json'], tent);
    await desk.close();
  });

  testWidgets('an entry of the list has a menu, and the open file stays', (WidgetTester tester) async {
    final Desk desk = await open(tester, _grey);
    await desk.menu('Open Red');
    await desk.press('Delete');
    expect(desk.has(_red), isTrue);
    await desk.press('Delete');
    expect(desk.files, isNot(contains(_red)));
    expect(desk.host.agent.draft!.selection()['path'], _grey);
    await desk.close();
  });

  testWidgets('a card of the grid has a menu, and a selection goes at once', (WidgetTester tester) async {
    final Desk desk = await open(tester, _grey);
    await desk.show('Objects');
    await desk.menu('Red');
    await desk.press('Delete');
    expect(desk.has('Delete object'), isTrue);
    await desk.press('Cancel');
    await desk.press('Select');
    await desk.press('Select Grey');
    // A selection can have objects of several lists.
    await desk.show('Trees');
    await desk.press('Select Tent #1');
    expect(await desk.key('DELETE'), isTrue);
    expect(desk.has('Delete 3 files'), isTrue);
    expect(desk.has('procedural/tent.json   ·   3 variants'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await desk.settle();
    expect(desk.files.where((String file) => file.startsWith(RegExp('objects/|doors/|procedural/'))), <String>[_red]);
    expect(desk.has('Done'), isFalse);
    await desk.close();
  });

  testWidgets('the doors are on the list as their object', (WidgetTester tester) async {
    final Desk desk = await open(tester, _doors, size: const Size(1500, 1000));
    expect(desk.has('Open Grey'), isTrue);
    expect(desk.has('Open Doors Grey'), isFalse);
    // They can go alone. Their object is open then.
    await desk.delete();
    expect(desk.has('Delete doors'), isTrue);
    await desk.press('Delete');
    expect(desk.files, isNot(contains(_doors)));
    expect(desk.host.agent.draft!.selection()['path'], _grey);
    await desk.close();
  });

  testWidgets('the tree marks the image map that an open image belongs to', (WidgetTester tester) async {
    final Uint8List png = Pixels(1, 1).png();
    final Desk desk = Desk(tester, engine: false);
    await desk.start(_pack()
        .edit(<String, Uint8List?>{'images/hills.png': png})
        .write('image-maps/land.json', <String, String>{'source': 'hills'})
        .write('image-maps/other.json', <String, String>{'source': 'none'}));
    desk.host.agent.draft!.reveal('images/hills.png', 'Settings');
    await desk.settle();
    expect(desk.has('Hills'), isTrue);
    expect(desk.has('Open Hills'), isFalse);
    final int marked = await desk.edge('Open Land');
    expect(marked, isNot(await desk.edge('Open Other')));
    await desk.press('Open Other');
    expect(await desk.edge('Open Other'), marked);
    await desk.close();
  });
}
