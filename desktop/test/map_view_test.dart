
import 'dart:async';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

/// A map that was asked for.
class _Asked {
  final MapRequest request;
  final Completer<void> gate = Completer<void>();
  bool cancelled = false;
  _Asked(this.request);
}

class _Counted extends LocalSketches {
  final bool held;
  final List<_Asked> asked = <_Asked>[];
  _Counted({this.held = false}) : super(() async => SmoothIris());
  int regions = 0, maps = 0;
  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) {
    regions++;
    return super.region(input, onLand: onLand);
  }

  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
      {CaveWater? pools, void Function(WorldMap part)? onPart}) {
    maps++;
    final _Asked one = _Asked(request);
    asked.add(one);
    final SketchJob<WorldMap> job = super.map(pack, seed, request, pools: pools, onPart: onPart);
    if (!held) return job;
    // Everything there is to see comes as a part, and the end waits for the test.
    Future<WorldMap> hold() async {
      final WorldMap map = await job.result;
      if (!one.cancelled) onPart!(map);
      await one.gate.future;
      return map;
    }

    return SketchJob<WorldMap>(hold(), () => one.cancelled = true);
  }
}

class _Host extends StudioHost {
  final bool held;
  late final _Counted sketches;
  int shown = 0;
  _Host({this.held = false});
  @override
  Sketches createSketches() => sketches = _Counted(held: held);
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _text(Pattern pattern) =>
    find.byWidgetPredicate((Widget w) => w is Text && pattern.allMatches(w.data ?? '').isNotEmpty);

Finder _labelled(String label) =>
    find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == label);

Future<_Host> _open(WidgetTester tester, {bool held = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1500, 1000);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final _Host host = _Host(held: held);
  final slots = nativeSlots()
    ..register(surfaceSlot, desktopSurface)
    ..register(pictureSlot, (Picture picture) {
      if (picture.label.endsWith(' map field')) host.shown = picture.image.width;
      return nativePicture(picture);
    })
    ..register(terrainSlot, NativeTerrain.new);
  final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
  final Pack pack =
      (Creation(Foundation.overworld)
            ..key = 'test'
            ..name = 'Test'
            ..caves = true)
          .build();
  await tester.pumpWidget(
    ArcaneApp(
      slots: slots,
      child: Studio(assets, host, initialPack: pack),
    ),
  );
  return host;
}

Future<void> _wait(WidgetTester tester, bool Function() done) async {
  for (int i = 0; i < 3000 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue);
}

/// Opens the settings of the dimension, which have a small picture beside them.
Future<void> _settings(WidgetTester tester, _Host host) async {
  host.onKey!('E', true, false);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(_labelled('Settings').first);
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('moving over a map rebuilds only its position', (tester) async {
    final _Host host = await _open(tester);
    final Finder field = _labelled('Biomes map field');
    await _wait(tester, () => field.evaluate().isNotEmpty);
    expect(host.sketches.maps, 1);
    final Offset center = tester.getCenter(field);
    final TestGesture mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(center + const Offset(4, 0));
    await tester.pump(const Duration(milliseconds: 100));
    final Finder position = _text(RegExp(r'   X -?\d+   Z -?\d+'));
    expect(position, findsOneWidget);

    int rebuilt = 0;
    debugOnRebuildDirtyWidget = (Element e, bool builtOnce) => rebuilt++;
    final Set<String> seen = <String>{};
    for (int i = 0; i < 6; i++) {
      await mouse.moveBy(const Offset(23, 11));
      await tester.pump(const Duration(milliseconds: 100));
      seen.add(tester.widget<Text>(position).data!);
    }
    debugOnRebuildDirtyWidget = null;
    expect(seen, hasLength(6));
    expect(rebuilt, lessThan(40));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a map only says what it leaves out', (tester) async {
    await _open(tester);
    final Finder mark = _text(RegExp('Estimate|Exact|sketched'));
    await _wait(tester, () => mark.evaluate().isNotEmpty);
    expect(tester.widget<Text>(mark).data, 'Estimate  ·  sketched rivers');
    await tester.tap(find.text('Regions').first);
    await _wait(tester, () => _labelled('Regions map field').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(mark, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the land of a map shows before the map is done', (tester) async {
    final _Host host = await _open(tester, held: true);
    await tester.pump();
    final _Asked biomes = host.sketches.asked.single;
    expect((biomes.request.layer, biomes.request.size), ('BIOME', 448));
    await _wait(tester, () => host.shown == 448);
    expect(biomes.gate.isCompleted, isFalse);

    host.shown = 0;
    host.onKey!('3', false, false);
    await tester.pump();
    expect(biomes.cancelled, isTrue);
    final _Asked height = host.sketches.asked.last;
    expect((host.sketches.asked.length, height.request.layer), (2, 'HEIGHT'));
    height.gate.complete();
    await _wait(tester, () => host.shown == 448);
    expect(height.cancelled, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a pointer at rest keeps its position when the map is done', (tester) async {
    final _Host host = await _open(tester, held: true);
    final Finder field = _labelled('Biomes map field');
    await _wait(tester, () => host.shown == 448);
    final Offset center = tester.getCenter(field);
    final TestGesture mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: center);
    addTearDown(mouse.removePointer);
    final Finder position = _text(RegExp(r'   X -?\d+   Z -?\d+'));
    Future<void> rest(Offset at) async {
      await mouse.moveTo(center);
      await mouse.moveTo(center + at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    await rest(const Offset(90, 40));
    expect(position, findsNothing);
    host.sketches.asked.last.gate.complete();
    await _wait(tester, () => position.evaluate().isNotEmpty);
    final String found = tester.widget<Text>(position).data!;
    await rest(const Offset(4, 0));
    expect(tester.widget<Text>(position).data, isNot(found));
    await rest(const Offset(90, 40));
    expect(tester.widget<Text>(position).data, found);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a map nobody looks at is not drawn to its end', (tester) async {
    final _Host host = await _open(tester, held: true);
    await tester.pump();
    host.onKey!('O', false, false);
    await tester.pump();
    expect(host.sketches.asked.single.cancelled, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an edit that no picture reads starts no estimate', (tester) async {
    final _Host host = await _open(tester);
    final Finder field = _labelled('Biomes map field');
    await _wait(tester, () => field.evaluate().isNotEmpty);
    await _settings(tester, host);
    final Finder preview = find.byWidgetPredicate(
      (Widget w) => w is Semantics && '${w.properties.label}'.startsWith('Preview of dimensions/'),
    );
    await _wait(tester, () => preview.evaluate().isNotEmpty);
    final int maps = host.sketches.maps;
    Finder input(String text) =>
        find.byWidgetPredicate((Widget w) => w is EditableText && w.controller.text == text);
    Future<void> type(String from, String to) async {
      await tester.enterText(input(from).first, to);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      // One frame takes the edit, the next runs what it started.
      for (int i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
    }

    await type('Test', 'Renamed');
    expect(preview, findsWidgets);
    host.onKey!('1', false, false);
    await tester.pump(const Duration(milliseconds: 1));
    expect(field, findsOneWidget);
    expect(host.sketches.maps, maps);

    await _settings(tester, host);
    expect(input('Renamed'), findsOneWidget);
    await type('0.68', '0.4');
    expect(host.sketches.maps, greaterThan(maps));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a 3D preview comes back with its last frame', (tester) async {
    final _Host host = await _open(tester);
    await _settings(tester, host);
    await tester.tap(_labelled('Preview 3D terrain'));
    final Finder terrain = find.byType(NativeTerrain);
    bool full() {
      if (terrain.evaluate().isEmpty) return false;
      final TerrainFrame frame = tester.widget<NativeTerrain>(terrain).data;
      return frame.source.width == frame.widthUnits;
    }

    await _wait(tester, full);
    final Raster frame = tester.widget<NativeTerrain>(terrain).data.source;
    final int regions = host.sketches.regions;
    host.onKey!('1', false, false);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(terrain, findsNothing);
    await _settings(tester, host);
    if (terrain.evaluate().isEmpty) await tester.tap(_labelled('Preview 3D terrain'));
    await tester.pump();
    expect(tester.widget<NativeTerrain>(terrain).data.source, same(frame));
    expect(host.sketches.regions, regions);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the regions beside the geography are drawn after the page, not in it', (tester) async {
    final _Host host = await _open(tester);
    await _wait(tester, () => _labelled('Biomes map field').evaluate().isNotEmpty);
    final int before = host.sketches.maps;
    host.onKey!('E', true, false);
    await tester.pump();
    final Finder sketch = _labelled('Preview of dimensions/test.json field');
    expect(sketch, findsNothing);
    expect(_text('Sampling region map…'), findsWidgets);
    await _wait(tester, () => sketch.evaluate().isNotEmpty);
    expect(host.sketches.maps, before + 1);
    expect(_text('Sampling region map…'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a cave design keeps its picture through edits it does not read', (tester) async {
    final _Host host = await _open(tester);
    await _settings(tester, host);
    await tester.enterText(
      find.byWidgetPredicate((Widget w) => w is EditableText && w.controller.text == 'Test').first,
      'Renamed',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 600));
    host.onKey!('C', false, false);
    await tester.pump();
    await tester.tap(_labelled('Open Halls').first);
    await tester.pump();
    final Finder terrain = find.byType(NativeTerrain);
    bool full() {
      if (terrain.evaluate().isEmpty) return false;
      final TerrainFrame frame = tester.widget<NativeTerrain>(terrain).data;
      return frame.source.width == frame.widthUnits;
    }

    await _wait(tester, full);
    final Raster frame = tester.widget<NativeTerrain>(terrain).data.source;
    host.onKey!('Z', true, false);
    // The first frame takes the undo, the rest leave time for a new picture.
    for (int i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(tester.widget<NativeTerrain>(terrain).data.source, same(frame));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
