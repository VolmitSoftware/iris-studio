import 'package:arcane_ui/arcane_ui.dart' as a;
import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/studio_theme.dart';
import 'package:iris_studio_desktop/choice_box.dart';

ChoiceBox _box(
  ChoiceCursor cursor,
  void Function(String) pick, {
  bool returns = true,
}) => ChoiceBox(
  title: 'Object',
  cursor: cursor,
  height: 354,
  rowHeight: 30,
  colors: const StudioColors(true),
  pick: pick,
  row: (int i) => a.Text(cursor.rows[i].key),
  footer: () => cursor.typed == null ? null : a.Text('Use ${cursor.typed}'),
  returns: () => returns,
);

Widget _app(ChoiceBox? box, {a.Widget? opener}) => ArcaneApp(
  slots: nativeSlots()..registerLayout(choiceSlot, nativeChoices),
  child: a.ArcaneThemeProvider(
    theme: studioTheme,
    child: a.Center(
      child: a.SizedBox(
        width: 400,
        height: 420,
        child: a.Column(
          children: [
            opener ?? a.TextInput(name: 'opener', onChanged: (_) {}),
            if (box != null)
              a.PlatformSlot(
                choiceSlot,
                box,
                key: a.ValueKey<ChoiceCursor>(box.cursor),
                fallback: const a.SizedBox.shrink(),
              ),
          ],
        ),
      ),
    ),
  ),
);

Finder _field() => find.descendant(
  of: find.byKey(const ValueKey<String>('choices')),
  matching: find.byType(EditableText),
);

void main() {
  final List<String> names = [for (int i = 0; i < 4662; i++) 'trees/tree_$i'];

  testWidgets('opens on the value, takes the keys and gives the focus back', (
    tester,
  ) async {
    final List<String> picked = <String>[];
    final ChoiceCursor cursor = ChoiceCursor(
      Choices.values(names, open: true),
      'trees/tree_2000',
    );
    await tester.pumpWidget(_app(null));
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    final FocusNode opener = FocusManager.instance.primaryFocus!;

    await tester.pumpWidget(_app(_box(cursor, picked.add, returns: false)));
    await tester.pump();
    final EditableText field = tester.widget<EditableText>(_field());
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    expect(find.text('trees/tree_2000'), findsOneWidget);
    expect(find.text('trees/tree_1'), findsNothing);
    expect(find.text('4662 choices'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pump();
    expect(cursor.active, 0);
    expect(find.text('trees/tree_0'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pump();
    expect(cursor.active, 10);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(find.text('trees/tree_4661'), findsOneWidget);

    await tester.enterText(_field(), 'tree 46');
    await tester.pump();
    expect(cursor.rows[cursor.active].key, 'trees/tree_46');
    expect(find.text('Use tree 46'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(picked, ['trees/tree_460']);

    final ChoiceCursor next = ChoiceCursor(Choices.values(['A', 'B']), 'B');
    await tester.pumpWidget(_app(_box(next, picked.add)));
    await tester.pump();
    expect(
      tester.widget<EditableText>(_field()).focusNode.hasPrimaryFocus,
      isTrue,
    );
    await tester.pumpWidget(_app(null));
    await tester.pump();
    expect(opener.hasPrimaryFocus, isTrue);
  });

  testWidgets('leaves a control alone that a new dialog covers', (
    tester,
  ) async {
    await tester.pumpWidget(_app(null));
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    final FocusNode opener = FocusManager.instance.primaryFocus!;
    final ChoiceCursor cursor = ChoiceCursor(Choices.values(['A', 'B']), 'B');
    await tester.pumpWidget(_app(_box(cursor, (_) {}, returns: false)));
    await tester.pump();
    expect(opener.hasPrimaryFocus, isFalse);
    await tester.pumpWidget(_app(null));
    await tester.pump();
    expect(opener.hasPrimaryFocus, isFalse);
  });

  testWidgets('finds the control again in a dialog that was built anew', (tester) async {
    a.Widget dialog(int opened) => a.Column(
      key: a.ValueKey<int>(opened),
      children: <a.Widget>[
        for (final String name in <String>['Name', 'Start'])
          a.Card(ariaLabel: name, onTap: () {}, child: a.Text(name)),
      ],
    );
    String? focused() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<Semantics>()?.properties.label;
    Future<void> choose(a.Widget opener) async {
      final ChoiceCursor cursor = ChoiceCursor(Choices.values(<String>['A', 'B']), 'B');
      await tester.pumpWidget(_app(_box(cursor, (_) {}), opener: opener));
      await tester.pump();
      expect(tester.widget<EditableText>(_field()).focusNode.hasPrimaryFocus, isTrue);
    }

    await tester.pumpWidget(_app(null, opener: dialog(0)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focused(), 'Start');
    await choose(const a.SizedBox.shrink());
    // A choice of the first list opens another one.
    await choose(const a.SizedBox.shrink());
    await tester.pumpWidget(_app(null, opener: dialog(1)));
    await tester.pump();
    expect(focused(), 'Start');
  });

  testWidgets('picks once while Enter is held', (tester) async {
    final List<String> picked = <String>[];
    final ChoiceCursor cursor = ChoiceCursor(Choices.values(['A', 'B']), 'B');
    int opened = 0;
    Widget page(ChoiceBox? box) => _app(
      box,
      opener: a.Card(onTap: () => opened++, child: const a.Text('Edit')),
    );
    await tester.pumpWidget(page(null));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
    await tester.pumpWidget(page(_box(cursor, picked.add)));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpWidget(page(null));
    await tester.pump();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(picked, ['B']);
    expect(opened, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 2);
  });

  testWidgets('marks the value for a screen reader and picks on tap', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    final List<String> picked = <String>[];
    await tester.pumpWidget(
      _app(
        _box(
          ChoiceCursor(Choices.values(['A', 'B'], open: true), 'mod:c'),
          picked.add,
        ),
      ),
    );
    await tester.pump();
    final SemanticsData unknown = tester
        .getSemantics(find.bySemanticsLabel('mod:c'))
        .getSemanticsData();
    expect(unknown.value, 'Unknown');
    expect(unknown.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(unknown.hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(find.bySemanticsLabel('B'));
    expect(picked, ['B']);
    await tester.enterText(_field(), 'zzz');
    await tester.pump();
    expect(find.text(ChoiceBox.empty), findsOneWidget);
    handle.dispose();
  });
}
