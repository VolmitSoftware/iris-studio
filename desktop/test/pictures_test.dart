import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/view_list.dart' show viewOf;
import 'package:iris_studio_desktop/surface.dart' show PixelImage;

import 'desk.dart' show ShownWindow, shownWindow;
import 'desktop_widgets.dart';
import 'editing.dart';

/// What leaves the picture on purpose.
const Set<String> _leaving = <String>{'Edit in Pack', 'Dock'};

extension on EditingDesk {
  Future<void> view(String file) async {
    await design(file);
    await pressHere('Show in Views');
    expect(has('Edit in Pack'), isTrue, reason: file);
  }

  /// Leaves what a control has opened.
  Future<void> back(String file) async {
    for (int i = 0; i < 3 && (has('Close') || !has('Edit in Pack')); i++) {
      host.onKey!('ESCAPE', false, false);
      await settle();
    }
    if (!has('Edit in Pack')) await view(file);
  }

  /// Where the picture is: below the button that leads to its editor, right of the list.
  Rect get picture {
    final Finder edit = text('Edit in Pack').first;
    Rect header = tester.getRect(edit);
    tester.element(edit).visitAncestorElements((Element element) {
      if (element.renderObject case final RenderBox box when box.hasSize) header = box.localToGlobal(Offset.zero) & box.size;
      return header.width < 500;
    });
    final Size all = tester.view.physicalSize;
    return Rect.fromLTRB(header.left, header.bottom, all.width, all.height);
  }

  /// Clicks at a share of the width and height of the square picture called [name].
  Future<void> clickPicture(String name, Offset at) async {
    final Finder found = named(name).first;
    await tester.ensureVisible(found);
    await settle();
    final Rect area = tester.getRect(found);
    await tester.tapAt(area.center + (at - const Offset(.5, .5)) * area.shortestSide);
    await settle();
  }

  /// The controls of the picture by name.
  List<String> get parts {
    final Rect area = picture;
    final Set<String> names = <String>{};
    for (final Element element in find.byWidgetPredicate((Widget widget) => widget is Semantics).evaluate()) {
      final Semantics it = element.widget as Semantics;
      final String name = it.properties.label ?? '';
      final RenderObject? box = element.renderObject;
      if (name.isEmpty || _leaving.contains(name) || !(it.properties.button ?? it.properties.slider ?? false)) continue;
      if (box is RenderBox && box.hasSize && area.contains(box.localToGlobal(box.size.center(Offset.zero)))) names.add(name);
    }
    return names.toList();
  }
}

class _WindowDesk extends EditingDesk with ShownWindow {
  _WindowDesk(super.tester);
}

void main() {
  // The map shows geography and water, a recipe shows its drawings.
  final List<Editing> shown = <Editing>[
    for (final Editing it in editings)
      if ((it.part.isEmpty || it.part == 'Materials') && viewOf(it.file) != null) it,
  ];

  testWidgets('pictures and editors work without Iris and do not ask for it', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    for (final Editing it in editings) {
      await desk.design(it.file, it.part);
      expect(desk.has('Connect Iris'), isFalse, reason: it.name);
      if (!shown.contains(it)) continue;
      await desk.view(it.file);
      expect(desk.has('Connect Iris'), isFalse, reason: 'View of ${it.name}');
    }
    await desk.close();
  });

  testWidgets('a picture takes clicks, drags, the wheel and keys without changing the pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    final Pack before = desk.pack;
    for (final Editing it in shown) {
      await desk.view(it.file);
      Future<void> unchanged(String what) async {
        await desk.settle();
        expect(tester.takeException(), isNull, reason: '${it.name}: $what');
        expect(identical(desk.pack, before), isTrue, reason: '${it.name}: $what');
        await desk.back(it.file);
      }

      for (int i = 0; i < 24; i++) {
        final Rect area = desk.picture;
        await tester.tapAt(Offset(area.left + area.width * (i % 6 + .5) / 6, area.top + area.height * (i ~/ 6 + .5) / 4));
        await unchanged('click $i');
      }
      final Offset middle = desk.picture.center;
      for (final Offset from in <Offset>[middle, middle - const Offset(300, 250), middle - const Offset(100, 350)]) {
        await tester.dragFrom(from, const Offset(70, 50));
        await unchanged('drag');
        await tester.sendEventToBinding(PointerScrollEvent(position: from, scrollDelta: const Offset(0, 90)));
        await unchanged('wheel');
      }
      for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.enter, LogicalKeyboardKey.space, //
        LogicalKeyboardKey.delete, LogicalKeyboardKey.backspace, LogicalKeyboardKey.escape,
      ]) {
        await tester.sendKeyEvent(key);
        await unchanged('key ${key.keyLabel}');
      }
      for (final String key in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789[]+-'.split('')) {
        desk.host.onKey!(key, false, false);
        await unchanged('key $key');
      }
    }
    await desk.close();
  });

  testWidgets('no control of a picture changes the pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 2600));
    final Pack before = desk.pack;
    for (final Editing it in shown) {
      await desk.view(it.file);
      final Set<String> pressed = <String>{};
      while (true) {
        final String? name = desk.parts.where((String name) => !pressed.contains(name)).firstOrNull;
        if (name == null) break;
        pressed.add(name);
        await desk.press(name);
        expect(tester.takeException(), isNull, reason: '${it.name}: $name');
        expect(identical(desk.pack, before), isTrue, reason: '${it.name}: $name');
        await desk.back(it.file);
      }
      expect(pressed, isNotEmpty, reason: it.name);
    }
    await desk.close();
  });

  testWidgets('the picture of the water editor takes clicks, drags and the wheel without changing the pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    final Pack before = desk.pack;
    for (final String file in <String>['dimensions/test.json', 'regions/hills.json', 'biomes/meadow.json']) {
      await desk.design(file, 'Water');
      for (final String tab in <String>['Channel', 'Pond', 'Cave room', 'Map', '3D']) {
        await desk.pressHere(tab);
        final Rect bar = tester.getRect(desk.text('Channel').last);
        final Rect area = Rect.fromLTWH(bar.left - 20, bar.bottom + 90, 700, 380);
        for (int i = 0; i < 9; i++) {
          final Offset at = Offset(area.left + area.width * (i % 3 + .5) / 3, area.top + area.height * (i ~/ 3 + .5) / 3);
          await tester.tapAt(at);
          await tester.dragFrom(at, const Offset(40, 30));
          await tester.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 60)));
          await desk.settle();
          expect(tester.takeException(), isNull, reason: '$file: $tab $i');
          expect(identical(desk.pack, before), isTrue, reason: '$file: $tab $i');
        }
        expect(desk.has('Cave room'), isTrue, reason: '$file: $tab');
      }
    }
    await desk.close();
  });

  testWidgets('a click on a picture edits only in Pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));

    await desk.view('image-maps/colors.json');
    await desk.clickPicture('Source pixels', const Offset(.9, .5));
    expect(find.textContaining('#145028', findRichText: true), findsWidgets);
    expect(desk.has('Assign #145028'), isFalse);
    await desk.design('image-maps/colors.json');
    await desk.clickPicture('Source pixels', const Offset(.9, .5));
    expect(desk.has('Assign #145028'), isTrue);
    await desk.close();
  });

  testWidgets('a view and an editor of the same thing keep their own state', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.design('structures/vault.json');
    expect(desk.has('Block replacements'), isTrue);
    await desk.pressHere('Show in Views');
    await desk.pressHere('Placement');
    expect(desk.has('Block replacements'), isFalse);
    await desk.press('Edit in Pack');
    expect(desk.has('Block replacements'), isTrue);
    await desk.pressHere('Show in Views');
    for (int i = 0; i < 400 && !desk.has('View in 3D'); i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(desk.has('View in 3D'), isTrue);
    await desk.close();
  });

  testWidgets('the picture beside an editor has a window of its own', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    for (final (String, String) it in <(String, String)>[
      ('dimensions/test.json', 'Water'), ('biomes/meadow.json', 'Materials'), ('structures/vault.json', ''), //
      ('procedural/oak.json', ''), ('objects/box.iob', ''),
    ]) {
      await desk.design(it.$1, it.$2);
      await desk.pressHere('Pop out Preview');
      expect(tester.takeException(), isNull, reason: it.$1);
      expect(desk.has('Dock Preview'), isTrue, reason: it.$1);
      await desk.pressHere('Dock Preview');
      expect(desk.has('Pop out Preview'), isTrue, reason: it.$1);
    }
    await desk.close();
  });

  testWidgets('a structure on screen keeps its blocks in a window of its own', (WidgetTester tester) async {
    final _WindowDesk desk = _WindowDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.view('structures/vault.json');
    await desk.pressHere('Pop out Vault');
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: find.byKey(shownWindow), matching: desk.named('Assembled structure')), findsWidgets);
    await desk.pressHere('Dock');
    expect(desk.has('Pop out Vault'), isTrue);
    await desk.close();
  });

  testWidgets('another world seed draws the small pictures of a list on screen again', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.design('structures/vault.json');
    await desk.pressHere('Placement');
    await desk.press('Back to Pack');
    await desk.press('Caves');
    // The icon of a cave stands there until its picture is drawn.
    Pixels? picture() => switch (tester.widget<Image>(find.descendant(of: desk.named('Open Hall'), matching: find.byType(Image))).image) {
      final PixelImage image => image.pixels,
      _ => null,
    };
    Future<List<int>?> drawn([Pixels? last]) async {
      for (int i = 0; i < 200 && identical(picture(), last); i++) {
        await tester.pump(const Duration(milliseconds: 5));
      }
      return picture()?.rgba.toList();
    }

    final List<int>? first = await drawn();
    expect(first, isNotNull);
    final Pixels? shown = picture();
    await desk.type('World seed', '4242');
    expect(await drawn(shown), isNot(first));
    await desk.close();
  });
}
