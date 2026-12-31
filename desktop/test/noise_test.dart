import 'dart:async';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'editing.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise_designer_layout.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

class _Host extends StudioHost implements NoiseWorker {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  final jobs = <Completer<Float32List>>[];
  int cancellations = 0;
  @override
  bool get hasEngine => true;
  @override
  NoiseWorker createNoiseWorker() => this;
  @override
  void cancel() => cancellations++;
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    expect(grid.size, 512);
    final job = Completer<Float32List>();
    jobs.add(job);
    return job.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'a terrain shape with an image comes from a world, resamples edits and stops when closed',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1550, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _Host();
      final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
      final Pack plain =
          (Creation(Foundation.overworld)
                ..key = 'test'
                ..name = 'Test')
              .build();
      final Json terrain = plain.read('generators/terrain.json');
      final Pack pack = plain.write('image-maps/dots.json', <String, dynamic>{'image': 'dots'}).write('generators/terrain.json', <String, dynamic>{
        ...terrain,
        'composite': <Json>[
          for (final Json layer in (terrain['composite'] as List<dynamic>).cast<Json>()) <String, dynamic>{...layer, 'style': <String, dynamic>{'style': 'SIMPLEX', 'imageMap': 'dots'}},
        ],
      });
      final slots = nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(terrainSlot, NativeTerrain.new);
      await tester.pumpWidget(
        ArcaneApp(
          slots: slots,
          child: Studio(assets, host, initialPack: pack),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      Finder text(String value) => find.text(value, findRichText: true);
      Future<void> key(String name) async {
        host.onKey!(name, false, false);
        await settle();
      }

      Future<void> answer(double value) async {
        host.jobs.last.complete(Float32List(512 * 512)..fillRange(0, 512 * 512, value));
        await settle();
      }

      await key('N');
      await tester.tap(text('Terrain shapes').last);
      await settle();
      expect(host.jobs, isEmpty);
      // A palette has the name of the terrain shape.
      await tester.tap(text('Terrain').last);
      await settle();
      expect(host.jobs, hasLength(1));
      expect(text('Sample with Iris'), findsNothing);
      expect(text('Sampling…'), findsOneWidget);
      await answer(.625);
      expect(text('Mean 0.6250'), findsOneWidget);

      await tester.tap(text('Output'));
      await settle();
      expect(host.jobs, hasLength(1));
      int cancelled = host.cancellations;
      await tester.tap(text('Dunes'));
      await settle();
      expect(host.jobs, hasLength(1));
      expect(host.cancellations, greaterThan(cancelled));
      host.onKey!('Z', true, false);
      await settle();
      expect(host.jobs, hasLength(2));
      cancelled = host.cancellations;
      await key('O');
      expect(host.cancellations, cancelled + 1);
      host.jobs.last.complete(Float32List(512 * 512));
      await settle();
      expect(text('Mean 0.0000'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    },
  );

  testWidgets('a node has room for the longest name, the zoom and the octaves of its style', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack(), size: const Size(1480, 940));
    await desk.design('expressions/swell.json');
    final Rect name = tester.getRect(find.textContaining('FRACTAL_', findRichText: true).first);
    final Rect octaves = tester.getRect(find.text('12 octaves', findRichText: true).first);
    expect(octaves.top, greaterThan(name.bottom));
    expect(octaves.bottom - name.top, lessThanOrEqualTo(NodeBox.picture));
    await desk.close();
  });

  testWidgets('the noise atlas and the designs fit a phone', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack(), size: const Size(390, 844));
    void fits(String what) => expect(tester.takeException(), isNull, reason: what);
    for (final (String place, String name) in const <(String, String)>[('Terrain shapes', 'Terrain'), ('Noise designs', 'Swell')]) {
      await desk.show(place);
      fits(place);
      await desk.press(name);
      expect(desk.has('Design'), isTrue, reason: name);
      fits(name);
      desk.host.onKey!('MOUSEBACK', false, false);
      await desk.settle();
      expect(desk.has('Design'), isFalse, reason: name);
      expect(desk.has('Filter noise'), isTrue);
    }
    await desk.show('Noise styles');
    fits('Noise styles');
    await desk.fill('Filter noise', 'simplex');
    await desk.pressHere('SIMPLEX');
    await desk.pressHere('Next noise');
    expect(desk.has('New terrain shape'), isTrue);
    fits('a style');
    await desk.press('New terrain shape');
    expect(desk.has('Create'), isTrue);
    fits('the New dialog');
    await desk.close();
  });
}
