import 'dart:async';
import 'dart:math' as math;

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/opening.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/choice_box.dart';
import 'package:iris_studio_desktop/surface.dart';

import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'repository_assets.dart';

typedef _Job = ({Pack pack, int seed, MapRequest request, Completer<WorldMap> response});

/// A worker whose maps arrive when the test says so.
class _Worker implements MapWorker {
  final void Function(_Job) begin;
  int running = 0;
  _Worker(this.begin);
  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) {
    if (request == nearbyLand) running++;
    final _Job job = (pack: pack, seed: seed, request: request, response: Completer<WorldMap>());
    begin(job);
    return job.response.future;
  }

  @override
  void cancel() => running = 0;
}

typedef _Draft = ({Pack pack, int seed, MapRequest request, Completer<WorldMap> result});

/// Sketches that arrive when the test says so.
class _Sketches extends LocalSketches {
  _Sketches() : super(() async => SmoothIris());
  final List<_Draft> drafts = <_Draft>[];
  int cancelled = 0;
  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request, {CaveWater? pools, void Function(WorldMap part)? onPart}) {
    final _Draft draft = (pack: pack, seed: seed, request: request, result: Completer<WorldMap>());
    drafts.add(draft);
    return SketchJob<WorldMap>(draft.result.future, () => cancelled++);
  }
}

class _Host extends StudioHost {
  late final _Sketches sketches;
  @override
  Sketches createSketches() => sketches = _Sketches();
  final List<_Worker> workers = <_Worker>[];
  final List<_Job> jobs = <_Job>[];
  int get running => workers.fold(0, (int sum, _Worker worker) => sum + worker.running);
  @override
  bool get hasEngine => true;
  @override
  Future<String?> read(String key) async => null;
  @override
  MapWorker createMapWorker() {
    workers.add(_Worker(jobs.add));
    return workers.last;
  }

  @override
  void cancelLiveRegion() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const Key _heights = ValueKey<String>('heights');
const String _loading = 'Iris  ·  Refining…';

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump();
}

Future<void> _choose(WidgetTester tester, String name) async {
  final Finder button = find.text(name, findRichText: true).first;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await _wait(tester);
}

/// The geography step of a new design. Its search for the opening region is under way.
Future<_Host> _geography(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1290, 805);
  addTearDown(tester.view.reset);
  final _Host host = _Host();
  final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
  await tester.pumpWidget(
    ArcaneApp(
      slots: nativeSlots()
        ..register(surfaceSlot,
            (Surface surface) => surface.label == 'Height map' ? KeyedSubtree(key: _heights, child: desktopSurface(surface)) : desktopSurface(surface))
        ..registerLayout(choiceSlot, nativeChoices)
        ..register(terrainSlot, NativeTerrain.new),
      child: Studio(assets, host),
    ),
  );
  await _wait(tester);
  await _choose(tester, 'Create dimension');
  await tester.enterText(find.byType(EditableText).first, 'Highlands');
  await _wait(tester);
  await _choose(tester, 'Geography');
  return host;
}

Future<WorldMap> _map(WidgetTester tester, Pack pack, int seed, MapRequest request) async =>
    (await tester.runAsync(() => mapOf(pack, seed, request)))!;

/// The picture that Iris gives for [job].
Future<WorldMap> _exact(WidgetTester tester, _Job job) async {
  final WorldMap map = await _map(tester, job.pack, job.seed, job.request);
  return WorldMap(map.request, map.image, map.labels, map.subjects, heights: map.heights);
}

void main() {
  testWidgets('a sketch shows while Iris looks for the opening region and works on its map', (WidgetTester tester) async {
    final _Host host = await _geography(tester);
    final _Sketches sketches = host.sketches;
    expect(host.jobs.single.request, nearbyLand);
    expect(sketches.drafts, hasLength(1));
    Future<void> draw() async {
      final _Draft draft = sketches.drafts.last;
      expect(draft.request.layer, 'HEIGHT');
      draft.result.complete(await _map(tester, draft.pack, draft.seed, draft.request));
      await _wait(tester);
    }

    expect(find.byKey(_heights), findsNothing);
    await draw();
    expect(find.byKey(_heights), findsOneWidget);
    expect(find.text(_loading), findsOneWidget);
    expect(host.jobs, hasLength(1));

    host.jobs.last.response.complete(await _exact(tester, host.jobs.last));
    await _wait(tester);
    await _wait(tester);
    expect(host.jobs, hasLength(2));
    expect(host.jobs.last.request, sketches.drafts.last.request);
    await draw();
    expect(find.text(_loading), findsOneWidget);

    host.jobs.last.response.complete(await _exact(tester, host.jobs.last));
    await _wait(tester);
    expect(find.text(_loading), findsNothing);
    expect(find.text('Iris'), findsOneWidget);

    // The map of Iris stays while the next one is on its way.
    final int drawn = sketches.drafts.length;
    await tester.tap(find.byWidgetPredicate((Widget widget) => widget is Semantics && widget.properties.label == 'Shading').first);
    await _wait(tester);
    await _wait(tester);
    expect(host.jobs, hasLength(3));
    expect(sketches.drafts, hasLength(drawn));
    expect(find.text(_loading), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a sketch that comes after the map of Iris is ignored', (WidgetTester tester) async {
    final _Host host = await _geography(tester);
    final _Sketches sketches = host.sketches;
    host.jobs.last.response.complete(await _exact(tester, host.jobs.last));
    await _wait(tester);
    final int before = sketches.cancelled;
    host.jobs.last.response.complete(await _exact(tester, host.jobs.last));
    await _wait(tester);
    expect(find.text('Iris'), findsOneWidget);
    expect(sketches.cancelled, before + 1);
    final _Draft late = sketches.drafts.last;
    late.result.complete(await _map(tester, late.pack, late.seed, late.request));
    await _wait(tester);
    expect(find.text('Iris'), findsOneWidget);
    expect(find.text(_loading), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a new seed ends the search for the opening region of the seed before', (WidgetTester tester) async {
    final _Host host = await _geography(tester);
    expect(host.running, 1);
    Finder field(String text) => find.byWidgetPredicate((Widget widget) => widget is EditableText && widget.controller.text == text);
    String shown = '1337';
    for (final String typed in const <String>['7', '77', '777']) {
      await tester.enterText(field(shown), shown = typed);
      await _wait(tester);
      expect(host.running, 1);
    }
    await _choose(tester, 'Cancel');
    expect(host.running, 0);
  });

  for (final bool early in const <bool>[true, false]) {
    final String arrival = early ? 'before' : 'after';
    testWidgets('a wheel turn is kept when the last map arrives $arrival it is sent', (WidgetTester tester) async {
      final _Host host = await _geography(tester);
      Future<void> answer() async {
        final _Job job = host.jobs.last;
        job.response.complete(await _map(tester, job.pack, job.seed, job.request));
      }

      Future<void> nextJob(int before) async {
        for (int frame = 0; frame < 60 && host.jobs.length == before; frame++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(host.jobs.length, before + 1);
      }

      await answer();
      await _wait(tester);
      final double scale = host.jobs.last.request.scale;
      await answer();
      await _wait(tester);
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(tester.getCenter(find.byKey(_heights)));
      Future<void> turn() => tester.sendEventToBinding(pointer.scroll(const Offset(0, -115)));
      int sent = host.jobs.length;
      await turn();
      await nextJob(sent);
      expect(host.jobs.last.request.scale, closeTo(scale * math.exp(-.25), .001));
      sent = host.jobs.length;
      await turn();
      if (!early) await tester.pump(const Duration(milliseconds: 150));
      await answer();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      await nextJob(sent);
      expect(host.jobs.last.request.scale, closeTo(scale * math.exp(-.5), .001));
      await answer();
      await _wait(tester);
      sent = host.jobs.length;
      await turn();
      await nextJob(sent);
      expect(host.jobs.last.request.scale, closeTo(scale * math.exp(-.75), .001));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
