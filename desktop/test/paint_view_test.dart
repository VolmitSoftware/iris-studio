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

import 'desk.dart';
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

typedef _Order = ({PaintJob job, bool Function() active, PaintPace? pace, Completer<Pixels?> done});

/// Threads that wait for the test before they answer, unless they [run].
class _Threads implements PaintHost {
  final List<_Painter> painters = <_Painter>[];
  bool run = false;

  /// What a picture takes.
  double milliseconds = 5;
  _Painter get last => painters.last;
  @override
  RegionPainter open(RegionRenderer region) {
    final _Painter painter = _Painter(this, PaintBench(region.area, region.atlas));
    painters.add(painter);
    return painter;
  }
}

class _Painter implements RegionPainter {
  final _Threads threads;
  final PaintBench bench;
  final List<_Order> orders = <_Order>[];

  /// The pixels of every picture asked for.
  final List<int> asked = <int>[];
  Completer<void>? hold;
  bool closed = false;
  _Painter(this.threads, this.bench);

  @override
  Future<Pixels?> paint(PaintJob job, bool Function() active, {PaintPace? pace}) {
    final _Order order = (job: job, active: active, pace: pace, done: Completer<Pixels?>());
    orders.add(order);
    asked.add(job.width * job.height);
    if (threads.run) Timer(const Duration(milliseconds: 4), () => finish(orders.indexOf(order)));
    return order.done.future;
  }

  void finish([int index = 0]) {
    final _Order order = orders.removeAt(index);
    final Pixels frame = Pixels(order.job.width, order.job.height);
    if (order.active()) bench.begin(order.job, frame)(0, order.job.length);
    order.pace?.took(threads.milliseconds, frame.rgba.length);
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

/// Finishes the first picture and the sharp one that follows.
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

/// Threads that show an object of ten blocks on a screen with two pixels to a point.
Future<_Threads> _object(WidgetTester tester) async {
  final _Threads threads = _Threads()..run = true;
  PaintHost.current = threads;
  addTearDown(() => PaintHost.current = null);
  final Desk desk = Desk(tester);
  await desk.open('procedural/sample.json', <String, dynamic>{
    'materials': <dynamic>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
    'parts': <dynamic>[
      <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': 10, 'depth': 10, 'height': 10}},
    ],
  });
  tester.view
    ..physicalSize = tester.view.physicalSize * 2
    ..devicePixelRatio = 2;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return threads;
}

/// Leaves less than half of the layers of the object.
Future<void> _cut(WidgetTester tester) async {
  final Rect box = tester.getRect(_named('Object layer'));
  final TestGesture mouse = await tester.startGesture(box.topCenter + const Offset(0, 14), kind: PointerDeviceKind.mouse);
  for (int i = 0; i < 6; i++) {
    await mouse.moveBy(Offset(0, box.height * .1));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await mouse.up();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Whether the picture and the sharp part over it belong to the same frame.
bool _fits(TerrainFrame view) =>
    view.patch == null || (view.source.width, view.source.height) == (view.patch!.width, view.patch!.height);

double _yaw(_Order order) => (order.job as OrbitJob).yaw;

void main() {
  testWidgets('the still stays until threads have the whole frame', (WidgetTester tester) async {
    final _Threads threads = await _open(tester);
    expect(_terrain, findsNothing);
    expect(_still, findsOneWidget);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_still, findsNothing);
    expect(_view(tester).source.width, _view(tester).widthUnits);
    expect(threads.last.orders, isEmpty);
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
    expect(_view(tester).source, isNot(same(settled)));
    expect(_view(tester).source.width, _view(tester).widthUnits);
    expect(_yaw(threads.last.orders.single), isNot(first));
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(threads.last.orders, isEmpty);
    await mouse.up();
    await _close(tester, threads);
  });

  testWidgets('a moving frame that comes too late is not shown', (WidgetTester tester) async {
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
    expect(_view(tester).source.width, greaterThan(1000));
    await _settle(tester, threads);
    final Raster full = _view(tester).source;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    threads.last.finish();
    await tester.pump(const Duration(milliseconds: 1));
    expect(_view(tester).source.width, full.width);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await tester.pump(const Duration(milliseconds: 60));
    Future<int> walked(double milliseconds, int pictures) async {
      threads.milliseconds = milliseconds;
      for (int i = 0; i < pictures; i++) {
        threads.last.finish();
        await tester.pump(const Duration(milliseconds: 30));
      }
      return _view(tester).source.width;
    }

    // In time for a turn, but not for a walk.
    final int smooth = await walked(35, 2);
    expect(smooth, inExclusiveRange(full.width * .8, full.width * .86));
    expect(await walked(200, 4), lessThanOrEqualTo(smooth ~/ 2));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    await _settle(tester, threads);
    expect(_view(tester).source.width, full.width);
    await _close(tester, threads);
  });

  testWidgets('an object keeps every pixel while it turns, is cut, moves and grows', (WidgetTester tester) async {
    final _Threads threads = await _object(tester);
    final int sharp = _view(tester).patch!.pixels.rgba.length;
    expect(sharp, greaterThan(1500000));
    expect(_view(tester).patch!.bounds.scale, 2);

    TestGesture mouse = await _press(tester);
    for (int i = 0; i < 6; i++) {
      final Pixels last = _view(tester).patch!.pixels;
      await mouse.moveBy(const Offset(9, 2));
      await tester.pump(const Duration(milliseconds: 20));
      expect(_view(tester).patch!.pixels, isNot(same(last)));
      expect(_view(tester).patch!.pixels.rgba.length, sharp);
    }
    final Pixels released = _view(tester).patch!.pixels;
    await mouse.up();
    for (int i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 5));
      expect(_view(tester).patch!.pixels, same(released), reason: 'nothing changes after the turn');
    }

    final Rect box = tester.getRect(_named('Object layer'));
    mouse = await tester.startGesture(box.topCenter + const Offset(0, 14), kind: PointerDeviceKind.mouse);
    for (int i = 0; i < 6; i++) {
      await mouse.moveBy(Offset(0, box.height * .1));
      await tester.pump(const Duration(milliseconds: 20));
      expect(_view(tester).patch!.pixels.rgba.length, sharp);
    }
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));

    final TestPointer wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(tester.getCenter(_terrain));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -500)));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    final RegionCrop close = _view(tester).patch!.bounds;
    expect(close.scale, greaterThan(4));
    mouse = await tester.startGesture(tester.getCenter(_terrain), kind: PointerDeviceKind.mouse);
    for (int i = 0; i < 6; i++) {
      await mouse.moveBy(const Offset(30, 8));
      await tester.pump(const Duration(milliseconds: 20));
      expect(_view(tester).patch!.bounds.scale, close.scale);
    }
    expect(_view(tester).patch!.bounds.left, lessThan(close.left));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_view(tester).patch!.bounds.scale, close.scale);
    // Whole frames appear under the sharp part, and never instead of it.
    expect(threads.last.asked.where((int pixels) => pixels < 400000), isEmpty);
    await _close(tester, threads);
  });

  testWidgets('late pictures get smaller, and larger again once they are in time', (WidgetTester tester) async {
    final _Threads threads = await _object(tester);
    final int sharp = _view(tester).patch!.pixels.rgba.length;
    Future<int> turned(int steps) async {
      final TestGesture mouse = await _press(tester);
      for (int i = 0; i < steps; i++) {
        await mouse.moveBy(const Offset(9, 0));
        await tester.pump(const Duration(milliseconds: 20));
      }
      final int pixels = threads.last.asked.last;
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 400));
      return pixels;
    }

    threads.milliseconds = 90;
    expect(await turned(6), lessThan(sharp ~/ 3));
    expect(_view(tester).patch!.pixels.rgba.length, sharp, reason: 'a picture at rest is sharp');
    threads.milliseconds = 4;
    expect(await turned(30), sharp);
    await _close(tester, threads);
  });

  testWidgets('new blocks and a fitted camera come sharp from the start', (WidgetTester tester) async {
    final _Threads threads = await _object(tester);
    final TestPointer wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(tester.getCenter(_terrain));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -500)));
    await tester.pump(const Duration(milliseconds: 300));
    final Raster zoomed = _view(tester).source;
    final TestGesture mouse = await _press(tester);
    await mouse.moveBy(const Offset(40, 10));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_view(tester).source, isNot(same(zoomed)));
    await tester.tap(_named('Fit object'));
    for (int i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 5));
      expect(_view(tester).patch, isNotNull);
    }
    expect(_view(tester).patch!.bounds.scale, 2);
    await _close(tester, threads);
  });

  testWidgets('a frame of another size replaces the old one as a whole', (WidgetTester tester) async {
    final _Threads threads = await _object(tester);
    await _cut(tester);
    for (final String name in const <String>['Frame selection', 'Surface']) {
      final TerrainFrame before = _view(tester);
      threads.run = false;
      await tester.tap(_named(name));
      await tester.pump();
      expect((_view(tester).widthUnits, _view(tester).heightUnits), isNot((before.widthUnits, before.heightUnits)));
      expect(_view(tester).source, same(before.source));
      expect(_view(tester).patch, same(before.patch));
      expect(_fits(_view(tester)), isTrue);
      threads.run = true;
      while (threads.last.orders.isNotEmpty) {
        threads.last.finish();
      }
      for (int i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 5));
        expect(_fits(_view(tester)), isTrue, reason: name);
      }
      final TerrainFrame view = _view(tester);
      expect((view.patch!.width, view.patch!.height), (view.widthUnits, view.heightUnits));
      expect(view.patch!.bounds.scale, 2);
    }
    await _close(tester, threads);
  });

  testWidgets('a turn right after a frame of another size leaves nothing of the old one', (WidgetTester tester) async {
    final _Threads threads = await _object(tester);
    await _cut(tester);
    final Raster before = _view(tester).source;
    threads.run = false;
    await tester.tap(_named('Frame selection'));
    await tester.pump();
    final TestGesture mouse = await _press(tester);
    threads.run = true;
    for (int i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(9, 0));
      while (threads.last.orders.length > 1) {
        threads.last.finish();
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(_view(tester).source, isNot(same(before)));
    expect(_fits(_view(tester)), isTrue);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_view(tester).source.pixels().blank, isFalse);
    expect(_fits(_view(tester)), isTrue);
    await _close(tester, threads);
  });
}
