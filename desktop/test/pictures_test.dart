import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio_desktop/surface.dart' show NativeTerrain, PixelImage;

import 'desk.dart' show ShownWindow, shownWindow;
import 'desktop_widgets.dart';
import 'editing.dart';

extension on EditingDesk {
  /// Opens the editor of [it] unless it is on screen, without what a control has opened over it.
  Future<void> edit(Editing it) async {
    for (int i = 0; i < 3 && has('Close'); i++) {
      host.onKey!('ESCAPE', false, false);
      await settle();
    }
    final Json at = host.agent.draft!.selection();
    if (at['view'] != 'Design' || at['path'] != it.file) await design(it.file, it.part);
  }

  Finder get terrain => find.byType(NativeTerrain).hitTestable();

  /// Clicks at a share of the width and height of the square picture called [name].
  Future<void> clickPicture(String name, Offset at) async {
    final Finder found = named(name).first;
    await tester.ensureVisible(found);
    await settle();
    final Rect area = tester.getRect(found);
    await tester.tapAt(area.center + (at - const Offset(.5, .5)) * area.shortestSide);
    await settle();
  }
}

class _WindowDesk extends EditingDesk with ShownWindow {
  _WindowDesk(super.tester);
}

void main() {
  testWidgets('editors work without Iris and do not ask for it', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    for (final Editing it in editings) {
      await desk.design(it.file, it.part);
      expect(desk.has('Connect Iris'), isFalse, reason: it.name);
    }
    await desk.close();
  });

  testWidgets('a picture in 3D takes clicks, drags, the wheel and keys without changing the pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    final Pack before = desk.pack;
    final Set<String> shown = <String>{};
    for (final Editing it in editings) {
      // The water has pictures of its own below.
      if (it.part == 'Water') continue;
      await desk.design(it.file, it.part);
      if (desk.terrain.evaluate().isEmpty) continue;
      shown.add(it.name);
      Future<void> unchanged(String what) async {
        await desk.settle();
        expect(tester.takeException(), isNull, reason: '${it.name}: $what');
        expect(identical(desk.pack, before), isTrue, reason: '${it.name}: $what');
        await desk.edit(it);
      }

      final Rect area = tester.getRect(desk.terrain.first);
      for (int i = 0; i < 24; i++) {
        await tester.tapAt(Offset(area.left + area.width * (i % 6 + .5) / 6, area.top + area.height * (i ~/ 6 + .5) / 4));
        await unchanged('click $i');
      }
      for (final Offset from in <Offset>[area.center, area.topLeft + const Offset(40, 40), area.bottomRight - const Offset(40, 40)]) {
        await tester.dragFrom(from, const Offset(20, 15));
        await unchanged('drag');
        await tester.sendEventToBinding(PointerScrollEvent(position: from, scrollDelta: const Offset(0, 90)));
        await unchanged('wheel');
      }
      for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.enter, LogicalKeyboardKey.space, LogicalKeyboardKey.escape,
      ]) {
        await tester.sendKeyEvent(key);
        await unchanged('key ${key.keyLabel}');
      }
      for (final String key in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789[]+-'.split('')) {
        desk.host.onKey!(key, false, false);
        await unchanged('key $key');
      }
    }
    expect(shown, containsAll(<String>['Object', 'Procedural object', 'Site', 'Town']));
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

  testWidgets('a click on an image offers to assign its color', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.design('image-maps/colors.json');
    expect(desk.has('Assign #145028'), isFalse);
    await desk.clickPicture('Source pixels', const Offset(.9, .5));
    expect(desk.has('Assign #145028'), isTrue);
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

  testWidgets('a structure keeps its blocks in a window of its own', (WidgetTester tester) async {
    final _WindowDesk desk = _WindowDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.design('structures/vault.json');
    await desk.pressHere('Pop out Preview');
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: find.byKey(shownWindow), matching: desk.named('Assembled structure')), findsWidgets);
    await desk.pressHere('Dock Preview');
    expect(desk.has('Pop out Preview'), isTrue);
    await desk.close();
  });

  testWidgets('another world seed draws the small pictures of a list on screen again', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1600, 1200));
    await desk.design('structures/vault.json');
    await desk.pressHere('Placement');
    await desk.press('Open Caves');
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
