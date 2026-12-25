import 'dart:async';
import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/still.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

class _Host extends StudioHost {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<Uint8List> sampleRegion(String name) async => Uint8List.fromList(
    gzip.decode(File('../app/lib/assets/regions/$name.gz').readAsBytesSync()),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Order = ({PaintJob job, bool Function() active, Completer<Pixels?> done});

/// Threads that wait for the test before they answer.
class _Threads implements PaintHost {
  final List<_Painter> painters = <_Painter>[];
  _Painter get last => painters.last;
  @override
  RegionPainter open(RegionRenderer region) {
    final _Painter painter = _Painter(PaintBench(region.area, region.atlas));
    painters.add(painter);
    return painter;
  }
}

class _Painter implements RegionPainter {
  final PaintBench bench;
  final List<_Order> orders = <_Order>[];
  Completer<void>? hold;
  bool closed = false;
  _Painter(this.bench);

  @override
  Future<Pixels?> paint(PaintJob job, bool Function() active) {
    final _Order order = (job: job, active: active, done: Completer<Pixels?>());
    orders.add(order);
    return order.done.future;
  }

  void finish([int index = 0]) {
    final _Order order = orders.removeAt(index);
    final Pixels frame = Pixels(order.job.width, order.job.height);
    if (order.active()) bench.begin(order.job, frame)(0, order.job.length);
    order.done.complete(order.active() ? frame : null);
  }

  @override
  Future<T> ask<T>(T Function(PaintBench bench) question) async {
    await hold?.future;
    return question(bench);
  }

  @override
  void close() => closed = true;
}

final Finder _terrain = find.byType(NativeTerrain);
final Finder _still = find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region);
TerrainFrame _view(WidgetTester tester) => tester.widget<NativeTerrain>(_terrain).data;
Finder _named(String label) =>
    find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == label).first;

Future<_Threads> _open(WidgetTester tester) async {
  final _Threads threads = _Threads();
  PaintHost.current = threads;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1660, 1000);
  addTearDown(() {
    PaintHost.current = null;
    tester.view.reset();
  });
  final slots = nativeSlots()
    ..register(surfaceSlot, desktopSurface)
    ..register(pictureSlot, nativePicture)
    ..register(terrainSlot, NativeTerrain.new)
    ..register(stillSlot, NativeStill.new);
  final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
  await tester.pumpWidget(ArcaneApp(slots: slots, child: Studio(assets, _Host())));
  expect(threads.painters, isEmpty, reason: 'a still needs no threads');
  await tester.tap(_still);
  for (int i = 0; i < 300 && threads.painters.isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  await tester.pump(const Duration(milliseconds: 5));
  return threads;
}

/// Finishes the first two pictures and the sharp one that follows.
Future<void> _settle(WidgetTester tester, _Threads threads) async {
  for (int i = 0; i < 200; i++) {
    while (threads.last.orders.isNotEmpty) {
      threads.last.finish();
    }
    await tester.pump(const Duration(milliseconds: 2));
  }
}

Future<TestGesture> _press(WidgetTester tester) => tester.startGesture(
  tester.getCenter(_terrain),
  kind: PointerDeviceKind.mouse,
  buttons: kSecondaryMouseButton,
);

Future<void> _close(WidgetTester tester, _Threads threads) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  expect(threads.painters.every((_Painter painter) => painter.closed), isTrue);
}

double _yaw(_Order order) => (order.job as OrbitJob).yaw;

void main() {
  testWidgets('the still stays until threads have the small frame', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    expect(_terrain, findsNothing);
    expect(_still, findsOneWidget);
    expect(threads.last.orders, hasLength(2));
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_still, findsNothing);
    expect(_view(tester).source.width, _view(tester).widthUnits ~/ 3);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_view(tester).source.width, _view(tester).widthUnits);
    await _close(tester, threads);
  });

  testWidgets('turns ahead of the threads end in one more picture', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    await _settle(tester, threads);
    final Raster settled = _view(tester).source;
    final TestGesture mouse = await _press(tester);
    for (int i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(12, 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_view(tester).source, same(settled));
    final double first = _yaw(threads.last.orders.single);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_view(tester).source.width, _view(tester).widthUnits ~/ 3);
    expect(_yaw(threads.last.orders.single), isNot(first));
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(threads.last.orders, isEmpty);
    await mouse.up();
    await _close(tester, threads);
  });

  testWidgets('a small frame that comes too late is not shown', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    await _settle(tester, threads);
    final TestGesture mouse = await _press(tester);
    await mouse.moveBy(const Offset(12, 3));
    await tester.pump(const Duration(milliseconds: 16));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 130));
    await tester.pump(const Duration(milliseconds: 1));
    expect(threads.last.orders, hasLength(2));
    threads.last.finish(1);
    await tester.pump(const Duration(milliseconds: 1));
    final Raster full = _view(tester).source;
    expect(full.width, _view(tester).widthUnits);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_view(tester).source, same(full));
    await _close(tester, threads);
  });

  testWidgets('turns wait for the block they go around', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    await _settle(tester, threads);
    _view(tester).zoom(4);
    await _settle(tester, threads);
    final Completer<void> hold = threads.last.hold = Completer<void>();
    final TestGesture mouse = await _press(tester);
    await mouse.moveBy(const Offset(12, 3));
    await tester.pump(const Duration(milliseconds: 16));
    expect(threads.last.orders, isEmpty);
    hold.complete();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final OrbitJob job = threads.last.orders.single.job as OrbitJob;
    expect(job.anchor, isNotNull);
    expect(job.yaw, isNot(closeTo(0.7853981633974483, 1e-9)));
    await mouse.up();
    await _close(tester, threads);
  });

  testWidgets('a walk is painted by the threads as well', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    await _settle(tester, threads);
    await tester.tap(_named('Walk around'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 5));
    expect(_view(tester).walkKey, isNotNull);
    expect(_view(tester).source.width, 0);
    expect(threads.last.orders.map((_Order order) => order.job), everyElement(isA<WalkJob>()));
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    final Raster small = _view(tester).source;
    expect(small.width, greaterThan(0));
    await _settle(tester, threads);
    final Raster full = _view(tester).source;
    expect(full.width, greaterThan(small.width));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_view(tester).source.width, lessThan(full.width ~/ 2));
    await _settle(tester, threads);
    expect(_view(tester).source.width, full.width);
    await _close(tester, threads);
  });
}
