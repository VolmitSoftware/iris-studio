import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart' as arcane show ValueKey;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_data.dart' show NoiseStyle;
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_meter.dart' show CostRequest, OnCost;
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/view_list.dart';

import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'editing.dart';

/// What a noise looks like and costs does not matter here, so it takes no time.
class _FlatNoise extends LocalSketches {
  _FlatNoise() : super(() async => SmoothIris());

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) => SketchJob<NoiseGrid>(
    Future<NoiseGrid>.value(NoiseGrid(Float32List(request.size * request.size)..fillRange(0, request.size, 1), request.size)), () {});

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) => SketchJob<Pixels>(Future<Pixels>.value(Pixels(704, 432)), () {});

  @override
  SketchJob<bool> costs(Pack pack, CostRequest request, OnCost onCost) => SketchJob<bool>(Future<bool>.microtask(() {
    for (final String source in request.wanted) {
      onCost(source, 1, 1);
    }
    return true;
  }), () {});
}

class _ViewHost extends EditingHost {
  int maps = 0;
  @override
  Sketches createSketches() => _FlatNoise();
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

  Future<void> _search(String name, String term) async {
    await tester.enterText(find.descendant(of: named(name), matching: find.byType(EditableText)).first, term);
    await settle();
  }

  /// Shows the pictures of every family that match [term], and none of them large.
  Future<void> showWall(String term) async {
    await _search('Search noise', term);
    await use(uses['All']!);
    if (uses['Dock'] case final Element dock?) await use(dock);
    if (uses['Close'] case final Element close?) await use(close);
  }

  /// Opens [file] in the list of [view], whatever was typed or closed there before.
  Future<void> choose(StudioView view, String file) async {
    final PackNames names = host.agent.draft!.index().names;
    if (view.name == noiseView) {
      final String card = pack.files.containsKey(file) ? names.of(file).full : file;
      await showWall(card);
      await use(uses[card]!);
      return;
    }
    if (view.name == objectsView) {
      final WallObject object = ObjectWall(host.agent.draft!.index()).objects.firstWhere((WallObject each) => each.path == file);
      if (uses['Done'] case final Element done?) await use(done);
      await use(uses['All']!);
      await _search('Search objects', object.name);
      await use(uses[object.name]!);
      return;
    }
    final String row = names.of(file).full;
    if (!uses.containsKey(row)) await _search('Search ${view.name.toLowerCase()}', '');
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

/// What [view] can show of the pack of the test. Null is the view before anything was chosen.
List<String?> _things(StudioView view, Pack pack, PackNames names) => <String?>[
  if (view.types.isEmpty || view.name == cavesView || view.name == noiseView) null,
  for (final String file in pack.files.keys)
    if (view.shows(file) && names.entryOf(file) == file) file,
  if (view.name == noiseView) 'SIMPLEX',
];

/// Uses everything in every view once, with or without an Iris on this computer.
void useEveryView({required bool engine}) {
  for (final StudioView view in studioViews) {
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

      for (final String? thing in _things(view, before, desk.host.agent.draft!.index().names)) {
        final String file = before.files.containsKey(thing) ? thing! : '';
        Future<void> enter() async {
          for (int i = 0; i < 4 && desk.panelOpen; i++) {
            await desk.key('ESCAPE');
          }
          await desk.show(view.name);
          if (thing != null) {
            await desk.choose(view, thing);
          } else if (view.name == cavesView) {
            await desk.press('Region caves');
          } else if (view.name == noiseView) {
            await desk.showWall('hexagon');
          }
          await desk.settle();
        }

        await enter();
        expect(desk.selection['view'], view.types.isEmpty ? startsWith(view.name) : view.name);
        if (thing != null) expect(desk.selection['path'], file);
        await desk.handle();
        check('$thing: the picture');
        for (final String key in _keys) {
          await enter();
          await desk.key(key);
          check('$thing: key $key');
        }
        await enter();
        // The wall behind another search is only more pictures of the same kind.
        final bool wall = view.name == noiseView;
        final int depth = wall && thing == null ? 0 : 2;
        final Set<String> seen = <String>{
          if (wall && thing != null)
            for (final NoiseStyle style in desk.host.agent.draft!.schemas.values.noiseStyles) style.id,
        };
        final Set<String> first = wall ? desk.uses.keys.toSet() : const <String>{};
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
            // Its picture can be in a window by now.
            if (wall && path.isEmpty && desk.uses[name] == null) await enter();
            if (path.isEmpty ? desk.uses[name] == null : !await reach()) continue;
            final Element? control = desk.uses[name];
            if (control == null) continue;
            await desk.use(control);
            check('$thing: ${<String>[...path, name].join(' > ')}');
            final bool still = '${desk.selection['view']}'.startsWith(view.name) && (thing == null || desk.selection['path'] == file);
            final bool more = desk.uses.keys.any((String other) => !seen.contains(other) && !first.contains(other));
            if (still && more && path.length < depth) open.add(<String>[...path, name]);
            if (!still || desk.panelOpen) await enter();
          }
        }
      }
      expect(changes, isEmpty);
      await desk.close();
    });
  }
}
