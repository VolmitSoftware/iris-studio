import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio_desktop/drag_rows.dart' show NativeDragRows;

import 'desk.dart';
import 'desktop_widgets.dart';

const String _file = 'procedural/sample.json';

Json _recipe(List<Json> parts) => <String, dynamic>{
  'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
  'parts': parts,
};

Json _part(String kind, [List<Json>? children]) => <String, dynamic>{...Recipe.newPart(kind), 'children': ?children};

extension on Desk {
  Recipe get recipe => Recipe(pack.read(_file));

  /// The parts from the top of the list, each with a sign for every part that it grows on.
  String get outline => recipe.nodes.map((RecipePart part) => '${'>' * part.depth}${part.kind}').join(' ');

  Finder row(String key) => named('Select $key');

  /// The chosen part. Only its row has a menu while the mouse is elsewhere.
  String get chosen => <String>[
    for (final RecipePart part in recipe.nodes)
      if (has('Part ${part.key}')) part.key,
  ].join(' and ');

  /// Presses the button on the row [from] and goes to the row [to], [share] of its height below its top.
  Future<TestGesture> hold(String from, String to, double share) async {
    final Rect goal = tester.getRect(row(to).last);
    final Offset start = tester.getCenter(row(from).last);
    final TestGesture mouse = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await mouse.moveTo(start + const Offset(0, 8));
    await mouse.moveTo(Offset(start.dx, goal.top + goal.height * share));
    await tester.pump();
    return mouse;
  }

  Future<void> drop(TestGesture mouse) async {
    await mouse.up();
    await mouse.removePointer();
    await settle();
  }

  Future<void> drag(String from, String to, double share) async => drop(await hold(from, to, share));

  Future<bool> key(String name, {bool command = false}) async {
    final bool taken = host.onKey!(name, command, false);
    await settle();
    return taken;
  }
}

void main() {
  testWidgets('a part is dragged to another place, onto a part and back to the ground', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('stem', <Json>[_part('blob')]), _part('box'), _part('wall')]));
    const List<(String, String)> steps = <(String, String)>[
      ('stem >blob box wall', 'parts.2'),
      ('stem >blob wall box', 'parts.1'),
      ('stem >blob >>wall box', 'parts.0.children.0.children.0'),
      ('stem >blob box wall', 'parts.2'),
    ];
    await desk.drag('parts.2', 'parts.1', .1);
    expect((desk.outline, desk.chosen), steps[1]);
    await desk.drag('parts.1', 'parts.0.children.0', .5);
    expect((desk.outline, desk.chosen), steps[2]);
    await desk.drag('parts.0.children.0.children.0', 'parts.1', 2.5);
    expect((desk.outline, desk.chosen), steps[3]);
    for (final (String, String) step in steps.reversed.skip(1)) {
      await desk.press('Undo');
      expect((desk.outline, desk.chosen), step);
    }
    for (final (String, String) step in steps.skip(1)) {
      await desk.press('Redo');
      expect((desk.outline, desk.chosen), step);
    }
    expect(tester.takeException(), isNull);
    await desk.close();
  });

  testWidgets('a drag shows where the part goes', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('choose'), _part('stem'), _part('box')]));
    expect(desk.has('Root'), isFalse);
    final TestGesture mouse = await desk.hold('parts.2', 'parts.1', .5);
    final Finder rows = find.byType(NativeDragRows);
    Finder shown(String word) => find.descendant(of: rows, matching: desk.text(word));
    expect((shown('Root').evaluate().length, shown('Child').evaluate().length), (1, 1));
    await mouse.moveTo(tester.getCenter(desk.row('parts.0').last));
    await tester.pump();
    expect((shown('Option').evaluate().length, shown('Child').evaluate().length), (1, 0));
    // Beside the list there is no place.
    await mouse.moveTo(tester.getRect(rows).centerRight + const Offset(60, 0));
    await tester.pump();
    expect((shown('Option').evaluate().length, shown('Child').evaluate().length), (0, 0));
    await desk.drop(mouse);
    expect((desk.outline, desk.has('Root')), ('choose >stem >blob stem box', false));
    await desk.close();
  });

  testWidgets('an alternative keeps its weight while it stays one', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[
      <String, dynamic>{'choose': <Json>[
        <String, dynamic>{'part': _part('blob'), 'weight': 3},
        <String, dynamic>{'part': _part('wall')},
      ]},
      _part('box'),
    ]));
    List<Object?> weights() => <Object?>[for (final Object? option in desk.recipe.nodes.first.options) (option! as Json)['weight']];
    await desk.drag('parts.0.choose.0.part', 'parts.0.choose.1.part', .9);
    expect((desk.outline, desk.chosen), ('choose >wall >blob box', 'parts.0.choose.1.part'));
    expect(weights(), <Object?>[null, 3]);
    await desk.drag('parts.1', 'parts.0', .5);
    expect(desk.outline, 'choose >wall >blob >box');
    expect(weights(), <Object?>[null, 3, null]);
    await desk.close();
  });

  testWidgets('an alternative loses its weight only after a yes', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    final Json object = _recipe(<Json>[
      <String, dynamic>{'choose': <Json>[
        <String, dynamic>{'part': _part('blob'), 'weight': 3},
        <String, dynamic>{'part': _part('wall')},
      ]},
      _part('box'),
      _part('stem'),
    ]);
    await desk.open(_file, object);
    const String blob = 'parts.0.choose.0.part', yes = 'Move and discard';
    final String before = desk.outline;
    void untouched() {
      expect((desk.outline, desk.has(yes)), (before, false));
      expect(desk.pack.read(_file)['parts'], object['parts']);
    }

    await desk.drag('parts.2', 'parts.1', .1);
    await desk.press('Undo');
    // Back on its own row, there is nothing to ask.
    await desk.drag(blob, blob, .6);
    untouched();
    await desk.drag(blob, 'parts.1', .5);
    expect((desk.outline, desk.has(yes), desk.has('This discards Weight 3.')), (before, true, true));
    // Nothing else changes the object while the question is open.
    expect(await desk.key('Z', command: true), isFalse);
    await expectLater(desk.host.agent.draft!.edit!(desk.pack, desk.pack.write(_file, _recipe(const <Json>[]))), throwsFormatException);
    await desk.press('Cancel');
    untouched();
    await desk.press('Select $blob');
    expect(await desk.key('ARROWLEFT', command: true), isTrue);
    expect(desk.has(yes), isTrue);
    expect(await desk.key('ESCAPE'), isTrue);
    untouched();
    expect(desk.chosen, blob);
    await desk.press('Redo');
    expect(desk.outline, 'choose >blob >wall stem box');
    await desk.press('Undo');
    await desk.press('Select $blob');
    await desk.key('ARROWLEFT', command: true);
    await desk.press(yes);
    const (String, String) moved = ('choose >wall blob box stem', 'parts.1');
    expect((desk.outline, desk.chosen), moved);
    await desk.press('Undo');
    untouched();
    expect(desk.chosen, blob);
    await desk.press('Redo');
    expect((desk.outline, desk.chosen), moved);
    await desk.close();
  });

  testWidgets('what Iris needs in its place is not dragged away', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[
      _part('cluster'),
      <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _part('wall')}]},
    ]));
    final String before = desk.outline;
    for (final (String key, String why) in const <(String, String)>[
      ('parts.0.cluster.part', 'A group needs its copy.'),
      ('parts.1.choose.0.part', 'Keep one part here.'),
    ]) {
      final TestGesture mouse = await desk.hold(key, 'parts.0', .1);
      expect((desk.has('Root'), desk.has(why)), (false, true), reason: key);
      await desk.drop(mouse);
      expect(desk.outline, before, reason: key);
    }
    // A group does not go onto what grows on it.
    await desk.drag('parts.0', 'parts.0.cluster.part', .5);
    expect(desk.outline, before);
    await desk.close();
  });

  testWidgets('Escape, and a drop that changes nothing, leave what can be redone', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('stem'), _part('box'), _part('wall')]));
    await desk.drag('parts.2', 'parts.0', .1);
    await desk.press('Undo');
    final TestGesture mouse = await desk.hold('parts.1', 'parts.0', .5);
    expect(desk.has('Root'), isTrue);
    expect(await desk.key('ESCAPE'), isTrue);
    expect(desk.has('Root'), isFalse);
    await mouse.moveTo(tester.getCenter(desk.row('parts.2').last));
    await desk.drop(mouse);
    await desk.drag('parts.1', 'parts.0', .9);
    await desk.drag('parts.1', 'parts.1', .9);
    expect(desk.outline, 'stem box wall');
    await desk.press('Redo');
    expect((desk.outline, desk.chosen), ('wall stem box', 'parts.0'));
    await desk.close();
  });

  testWidgets('a change of the object ends the drag', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('stem'), _part('box'), _part('wall')]));
    await desk.drag('parts.2', 'parts.0', .1);
    final TestGesture mouse = await desk.hold('parts.1', 'parts.2', .5);
    expect(await desk.key('Z', command: true), isTrue);
    expect(desk.has('Root'), isFalse);
    await desk.drop(mouse);
    expect(desk.outline, 'stem box wall');
    await desk.close();
  });

  testWidgets('a long list scrolls while a part is held at its edge', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[
      for (int i = 0; i < 60; i++) <String, dynamic>{'stem': <String, dynamic>{'length': i + 1}},
    ]));
    List<Object?> lengths() => <Object?>[for (final RecipePart part in desk.recipe.nodes) part.shape['length']];
    final Rect list = tester.getRect(find.byType(NativeDragRows));
    final TestGesture mouse = await desk.hold('parts.0', 'parts.1', .5);
    await mouse.moveTo(Offset(list.center.dx, list.bottom - 3));
    for (int i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The row that the drag began on is far out of sight by now.
    expect(desk.row('parts.0'), findsNothing);
    final Rect last = tester.getRect(desk.row('parts.59').last);
    await mouse.moveTo(Offset(last.center.dx, last.top + last.height * .9));
    await tester.pump();
    await desk.drop(mouse);
    expect(lengths(), <int>[for (int i = 1; i < 60; i++) i + 1, 1]);
    expect(desk.chosen, 'parts.59');
    await desk.press('Undo');
    expect(lengths(), <int>[for (int i = 0; i < 60; i++) i + 1]);
    expect(desk.chosen, 'parts.0');
    await desk.close();
  });

  testWidgets('a folded part stays folded wherever it goes', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('stem', <Json>[_part('blob')]), _part('box'), _part('wall')]));
    bool folded(String key) => desk.row('$key.children.0').evaluate().isEmpty;
    await desk.press('Toggle parts.0');
    expect(folded('parts.0'), isTrue);
    await desk.drag('parts.0', 'parts.1', .9);
    expect((desk.outline, folded('parts.1')), ('box stem >blob wall', true));
    await desk.press('Undo');
    expect((desk.outline, folded('parts.0')), ('stem >blob box wall', true));
    await desk.press('Redo');
    expect((desk.outline, folded('parts.1')), ('box stem >blob wall', true));
    // It opens for a part that is put on it.
    await desk.drag('parts.2', 'parts.1', .5);
    expect((desk.outline, folded('parts.1')), ('box stem >blob >wall', false));
    expect(desk.chosen, 'parts.1.children.1');
    await desk.close();
  });

  testWidgets('the arrow keys move the chosen part', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(<Json>[_part('stem'), _part('blob'), _part('box')]));
    await desk.press('Select parts.1');
    for (final (String name, String outline, String chosen) in <(String, String, String)>[
      ('ARROWRIGHT', 'stem >blob box', 'parts.0.children.0'),
      ('ARROWLEFT', 'stem blob box', 'parts.1'),
      ('ARROWUP', 'blob stem box', 'parts.0'),
      ('ARROWUP', 'blob stem box', 'parts.0'),
      ('ARROWDOWN', 'stem blob box', 'parts.1'),
    ]) {
      expect(await desk.key(name, command: true), isTrue, reason: name);
      expect((desk.outline, desk.chosen), (outline, chosen), reason: name);
    }
    await desk.key('ARROWRIGHT', command: true);
    await desk.press('Select parts.1');
    // The row above is a child of the neighbor above, and it is the neighbor that takes the part.
    await desk.key('ARROWRIGHT', command: true);
    expect((desk.outline, desk.chosen), ('stem >blob >box', 'parts.0.children.1'));
    // In the graph, something else than a part can be chosen.
    final String before = desk.outline;
    await desk.press('Graph');
    for (final String name in <String>['ARROWUP', 'ARROWDOWN', 'ARROWLEFT', 'ARROWRIGHT']) {
      expect(await desk.key(name, command: true), isFalse, reason: name);
      expect(desk.outline, before, reason: name);
    }
    await desk.close();
  });

  for (final (String where, Size size, double height) in const <(String, Size, double)>[
    ('a wide window', Size(1500, 1000), 28),
    ('a phone', Size(375, 3000), 40),
  ]) {
    testWidgets('the rows start at the edge and have no bin on $where', (WidgetTester tester) async {
      final Desk desk = Desk(tester);
      await desk.open(_file, _recipe(<Json>[_part('stem', <Json>[_part('blob')]), _part('box')]), size: size);
      final Finder rows = find.byType(NativeDragRows);
      await tester.ensureVisible(rows);
      await desk.settle();
      final Rect list = tester.getRect(rows);
      Rect at(String key) => tester.getRect(desk.row(key).last);
      expect(at('parts.0').left - list.left, lessThan(8));
      expect(at('parts.1').left, at('parts.0').left);
      expect(at('parts.0.children.0').left - at('parts.0').left, 14);
      expect(at('parts.1').top - at('parts.0.children.0').top, height);
      expect(
        find.descendant(
          of: rows,
          matching: find.byWidgetPredicate((Widget it) => it is Semantics && (it.properties.label ?? '').startsWith('Delete')),
        ),
        findsNothing,
      );
      await desk.drag('parts.1', 'parts.0.children.0', .1);
      expect(desk.outline, 'stem >box >blob');
      await desk.press('Part parts.0.children.0');
      await desk.press('Delete');
      expect(desk.outline, 'stem >blob');
      expect(await desk.key('DELETE'), isTrue);
      expect(desk.outline, '');
      expect(tester.takeException(), isNull);
      await desk.close();
    });
  }
}
