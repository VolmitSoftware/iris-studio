import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart' as arcane show ValueKey;
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_data.dart' show NoiseStyle;
import 'package:iris_studio/noise_atlas.dart' show NoiseWall;
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_meter.dart' show CostRequest, OnCost;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/pixels.dart';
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

/// A place that only shows things, and never edits one.
class _View {
  final String name;

  /// The style of noise that is shown large.
  final String style;
  const _View(this.name, {this.style = ''});

  bool get noise => name == stylesView;

  /// Whether it is a picture that can be pressed and dragged, and not a list.
  bool get picture => placeNamed(name)?.kind == null;
}

final List<_View> _views = <_View>[
  const _View(mapView),
  const _View(regionView),
  const _View('3D world: Caves'),
  const _View(stylesView),
  const _View(stylesView, style: 'SIMPLEX'),
  for (final PackKind kind in const <PackKind>[
    PackKind.regions, PackKind.biomes, PackKind.images, PackKind.caves, PackKind.towns, PackKind.structures, PackKind.shared,
  ])
    _View(kind.title),
];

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

  /// Shows the styles of every family that match [term], and none of them large.
  Future<void> _showWall(String term) async {
    // The family that was chosen last stays until another wall was open.
    await show(PackKind.terrain.title);
    await show(stylesView);
    if (uses['Dock'] case final Element dock?) await use(dock);
    if (uses['Close'] case final Element close?) await use(close);
    expect(uses.keys, contains(NoiseWall.styles));
    await fill('Filter noise', term);
  }

  /// Shows [view] as it is when it opens, without a panel over it.
  Future<void> enter(_View view) async {
    for (int i = 0; i < 4 && panelOpen; i++) {
      await key('ESCAPE');
    }
    if (!view.noise) return show(view.name);
    await _showWall(view.style.isEmpty ? 'hexagon' : view.style);
    if (view.style.isNotEmpty) await use(uses[view.style]!);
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

/// Uses everything in every view once, with or without an Iris on this computer.
void useEveryView({required bool engine}) {
  for (final _View view in _views) {
    final String title = view.style.isEmpty ? view.name : '${view.name} with ${view.style}';
    testWidgets('$title never changes the pack${engine ? ' with Iris' : ''}', (WidgetTester tester) async {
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

      await desk.enter(view);
      expect(desk.selection['view'], startsWith(view.name));
      if (view.picture) {
        await desk.handle();
        check('the picture');
      }
      for (final String key in _keys) {
        await desk.enter(view);
        await desk.key(key);
        check('key $key');
      }
      await desk.enter(view);
      // The wall behind another search is only more pictures of the same kind.
      final int depth = view.noise && view.style.isEmpty ? 0 : 2;
      final Set<String> seen = <String>{
        // A style can become a terrain shape of the pack, once its panel says so.
        'Create',
        if (view.style.isNotEmpty)
          for (final NoiseStyle style in desk.host.agent.draft!.schemas.values.noiseStyles) style.id,
      };
      final Set<String> first = view.noise ? desk.uses.keys.toSet() : const <String>{};
      final List<List<String>> open = <List<String>>[<String>[]];
      while (open.isNotEmpty) {
        final List<String> path = open.removeAt(0);
        Future<bool> reach() async {
          await desk.enter(view);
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
          if (view.noise && path.isEmpty && desk.uses[name] == null) await desk.enter(view);
          if (path.isEmpty ? desk.uses[name] == null : !await reach()) continue;
          final Element? control = desk.uses[name];
          if (control == null) continue;
          await desk.use(control);
          check(<String>[...path, name].join(' > '));
          final bool still = '${desk.selection['view']}'.startsWith(view.name);
          final bool more = desk.uses.keys.any((String other) => !seen.contains(other) && !first.contains(other));
          if (still && more && path.length < depth) open.add(<String>[...path, name]);
          if (!still || desk.panelOpen) await desk.enter(view);
        }
      }
      expect(changes, isEmpty);
      await desk.close();
    });
  }
}
