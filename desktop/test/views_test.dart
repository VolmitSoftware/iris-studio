import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart' as arcane show ValueKey;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/view_list.dart';

import 'desktop_widgets.dart';
import 'editing.dart';

class _ViewHost extends EditingHost {
  int maps = 0;
  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) async {
    maps++;
    throw const FormatException('No map in this test');
  }

  @override
  Future<bool> save(String name, Uint8List data) async => true;
}

/// Studio with a view on screen, and everything in the view that can be used.
class _ViewDesk extends EditingDesk {
  _ViewDesk(super.tester, {super.engine}) : super(host: _ViewHost());
  static const double _side = 270, _top = 38, _foot = 26;

  Json get selection => host.agent.draft!.selection();
  Finder get _panel => find.byWidgetPredicate((Widget widget) => switch (widget.key) {
    ValueKey<Object?>(value: arcane.ValueKey<String>(value: 'panel')) => true,
    _ => false,
  });
  bool get panelOpen => _panel.evaluate().isNotEmpty;

  Rect _place(Element element) {
    final RenderBox box = element.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  bool _used(Widget widget) => widget is Semantics && (widget.properties.label ?? '').isNotEmpty && switch (widget.properties) {
    final SemanticsProperties it => (it.button ?? it.textField ?? it.slider ?? it.link ?? false) ||
        it.toggled != null || it.checked != null || it.selected != null || it.onTap != null || it.onIncrease != null,
  };

  /// Each control of the view or of the panel over it, by its name.
  Map<String, Element> get uses {
    final Finder all = find.byWidgetPredicate(_used);
    final Iterable<Element> found = (panelOpen ? find.descendant(of: _panel, matching: all) : all).evaluate();
    final Size size = tester.view.physicalSize;
    return <String, Element>{
      for (final Element element in found)
        if (_place(element) case final Rect at
            when at.left >= (panelOpen ? 0 : _side) && at.top >= _top && at.bottom <= size.height - _foot && !at.isEmpty)
          (element.widget as Semantics).properties.label!: element,
    };
  }

  /// Uses one control in the way it can be used.
  Future<void> use(Element element) async {
    final SemanticsProperties it = (element.widget as Semantics).properties;
    final Offset at = _place(element).center;
    if (it.textField ?? false) {
      final Finder field = find.descendant(of: find.byElementPredicate((Element other) => other == element), matching: find.byType(EditableText));
      if (field.evaluate().isNotEmpty) {
        await tester.enterText(field.first, '7');
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
    } else if (it.slider ?? false) {
      it.onIncrease?.call();
      await tester.pump();
      await tester.dragFrom(at, const Offset(9, 9));
    } else {
      await tester.tapAt(at);
    }
    await settle();
  }

  Future<void> key(String name, {bool command = false, bool shift = false}) async {
    host.onKey!(name, command, shift);
    await settle();
  }

  /// Opens [file] in the list of [view], whatever was typed or closed there before.
  Future<void> choose(StudioView view, String file) async {
    final PackNames names = host.agent.draft!.index().names;
    final String row = names.of(file).full;
    if (!uses.containsKey(row)) {
      await tester.enterText(
        find.descendant(of: named('Search ${view.name.toLowerCase()}'), matching: find.byType(EditableText)).first, '');
      await settle();
    }
    if (!uses.containsKey(row)) await use(uses[names.kindOf(file).title]!);
    await use(uses[row]!);
  }

  /// Presses, drags and scrolls on the picture itself.
  Future<void> handle() async {
    final Size size = tester.view.physicalSize;
    for (final double x in <double>[.45, .6]) {
      final Offset at = Offset(size.width * x, size.height * .3);
      await tester.tapAt(at);
      await settle();
      await tester.tapAt(at, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.dragFrom(at, const Offset(60, 40), kind: PointerDeviceKind.mouse);
      await tester.dragFrom(at, const Offset(-60, 40), kind: PointerDeviceKind.mouse, buttons: kMiddleMouseButton);
      await tester.sendEventToBinding(PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)));
      await settle();
    }
  }
}

const List<String> _keys = <String>[
  ...<String>['A', 'B', 'D', 'F', 'G', 'H', 'K', 'L', 'Q', 'R', 'S', 'T', 'U', 'W', 'X', 'Y', 'Z'],
  ...<String>['0', '9', 'DELETE', 'BACKSPACE', 'ENTER', ' ', 'ARROWLEFT', 'ARROWRIGHT', 'ARROWUP', 'ARROWDOWN', 'ESCAPE'],
];

/// The entries of [view] in the pack of the test.
List<String> _files(StudioView view, Pack pack) => <String>[
  for (final String file in pack.files.keys)
    if (view.shows(file)) file,
];

void main() {
  for (final bool engine in <bool>[false, true]) {
    for (final StudioView view in studioViews) {
      // The atlas comes with the noise designer. Until then the designer itself stands there.
      if (view.name == noiseView) continue;
      testWidgets('${view.name} never changes the pack${engine ? ' with Iris' : ''}', (WidgetTester tester) async {
        final _ViewDesk desk = _ViewDesk(tester, engine: engine);
        await desk.openAll(editingPack(), size: const Size(1500, 1400));
        final Pack before = desk.pack;
        final List<String> changes = <String>[];
        void check(String what) {
          final Object? error = tester.takeException();
          if (error != null) changes.add('$what: ${'$error'.split('\n').first}');
          if (identical(desk.pack, before)) return;
          if (changes.isEmpty || changes.last != what) changes.add(what);
          if (changes.length > 40) fail(changes.join('\n'));
          desk.host.onKey!('Z', true, false);
        }

        final List<String?> things = view.types.isEmpty ? <String?>[null] : <String?>[if (view.name == cavesView) null, ..._files(view, before)];
        for (final String? thing in things) {
          Future<void> enter() async {
            for (int i = 0; i < 4 && desk.panelOpen; i++) {
              await desk.key('ESCAPE');
            }
            await desk.show(view.name);
            if (thing != null) {
              await desk.choose(view, thing);
            } else if (view.name == cavesView) {
              await desk.press('Region caves');
            }
            await desk.settle();
          }

          await enter();
          expect(desk.selection['view'], view.types.isEmpty ? startsWith(view.name) : view.name);
          if (thing != null) expect(desk.selection['path'], thing);
          await desk.handle();
          check('$thing: the picture');
          for (final String key in _keys) {
            await enter();
            await desk.key(key);
            check('$thing: key $key');
          }
          await enter();
          final Set<String> seen = <String>{};
          final List<List<String>> open = <List<String>>[<String>[]];
          while (open.isNotEmpty) {
            final List<String> path = open.removeAt(0);
            Future<bool> reach() async {
              await enter();
              for (final String step in path) {
                final Element? control = desk.uses[step];
                if (control == null) return false;
                await desk.use(control);
              }
              return true;
            }

            if (!await reach()) continue;
            for (final String name in desk.uses.keys.toList()) {
              if (!seen.add(name)) continue;
              if (path.isEmpty ? desk.uses[name] == null : !await reach()) continue;
              final Element? control = desk.uses[name];
              if (control == null) continue;
              await desk.use(control);
              check('$thing: ${<String>[...path, name].join(' > ')}');
              final bool still = '${desk.selection['view']}'.startsWith(view.name) && (thing == null || desk.selection['path'] == thing);
              if (still && path.length < 2 && desk.uses.keys.any((String other) => !seen.contains(other))) open.add(<String>[...path, name]);
              if (!still || desk.panelOpen) await enter();
            }
          }
        }
        expect(changes, isEmpty);
        await desk.close();
      });
    }
  }
}
