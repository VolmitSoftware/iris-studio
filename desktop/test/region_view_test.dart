import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/region_parts.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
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
  Future<String?> read(String key) async => null;
  @override
  Future<Uint8List> sampleRegion(String name) async => Uint8List.fromList(
    gzip.decode(File('../app/lib/assets/regions/$name.gz').readAsBytesSync()),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A live region where every column holds one closed gap.
class _CaveHost extends _Host {
  @override
  bool get hasEngine => true;
  @override
  void cancelLiveRegion() {}
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) =>
      take(regionPart(x, z, 'air', complete: chunksFrom(0, 1024), height: 32, others: const <String>['stone'],
          runs: (int column) => <int>[1 << 16, 6, 1 << 16 | 14 + column % 5, 24]));
}

/// Flat land of stone, [top] blocks high.
Uint8List _flat(int x, int z, int top) {
  final BytesBuilder region = BytesBuilder()
    ..add((ByteData(24)
          ..setUint32(0, 0x49525331)
          ..setInt32(4, x)
          ..setInt32(8, z)
          ..setUint16(16, 384)
          ..setUint16(18, 32)
          ..setUint32(20, 2))
        .buffer
        .asUint8List());
  for (final String block in <String>['minecraft:air', 'minecraft:stone']) {
    region.add(<int>[0, block.length, ...block.codeUnits]);
  }
  final Uint32List runs = Uint32List.fromList(<int>[for (int i = 0; i < 1024 * 256; i++) ...<int>[1 << 16, top]]);
  return (region..add(Uint8List.sublistView(runs))).takeBytes();
}

class _LowSketches extends LocalSketches {
  _LowSketches() : super(() async => SmoothIris());
  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) => SketchJob<RegionSketch>(
      Future<RegionSketch>.value((volume: RegionVolume.read(_flat(input.x, input.z, 100)), pools: null, sampled: false, missing: const <String>[])), () {});
}

/// Sketches low land. Its chunks arrive when the test says so.
class _LandHost extends _Host {
  late ({int x, int z, RegionTake take, Completer<void> result}) call;
  @override
  bool get hasEngine => true;
  @override
  Sketches createSketches() => _LowSketches();
  @override
  void cancelLiveRegion() {}
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) {
    call = (x: x, z: z, take: take, result: Completer<void>());
    return call.result.future;
  }

  Uint8List _part(int top, {int land = 0, int first = 0, int complete = 0}) =>
      regionPart(call.x, call.z, 'minecraft:air', land: chunksFrom(first, land), complete: chunksFrom(first, complete), height: 384,
          others: const <String>['minecraft:stone'], runs: (_) => <int>[1 << 16, top]);
  void deliver(int top) {
    unawaited(call.take(_part(top, land: 1024)).then((_) => call.take(_part(top, complete: 1024))).then((_) => call.result.complete()));
  }
}

/// Answers the page with the checks. Its live region never asks for anything.
class _ChecksHost extends _LandHost {
  int cancelled = 0;
  @override
  void cancelPreview() => cancelled++;
  @override
  Future<void> generateRegion(Pack pack, int seed, int x, int z, RegionTake take) => super.liveRegion(pack, seed, x, z, take);
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) => Completer<void>().future;
}

/// The edges of what [image] shows.
({int left, int right, int top, int bottom}) _extent(Raster image) {
  final Pixels pixels = image.pixels();
  int left = pixels.width, right = -1, top = pixels.height, bottom = -1;
  for (int y = 0; y < pixels.height; y++) {
    for (int x = 0; x < pixels.width; x++) {
      if (pixels.rgba[y * pixels.width + x] == 0) continue;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = y;
    }
  }
  return (left: left, right: right, top: top, bottom: bottom);
}

/// The edges where the picture of [view] ends within the window although its land goes on. Around a sharp part
/// is still the whole frame.
List<String> _torn(TerrainFrame view, Size size, Matrix4 camera) {
  final double fit = math.min(size.width / view.widthUnits, size.height / view.heightUnits), zoom = camera.getMaxScaleOnAxis(), unit = fit * zoom;
  final double x = camera.entry(0, 3) + (size.width - fit * view.widthUnits) * zoom / 2;
  final double y = camera.entry(1, 3) + (size.height - fit * view.heightUnits) * zoom / 2;
  final RegionCrop part = view.patch?.bounds ?? RegionCrop(0, 0, view.widthUnits, view.heightUnits, 1);
  final Pixels pixels = view.patch?.pixels ?? view.source.pixels();
  final double across = part.width * unit / pixels.width, down = part.height * unit / pixels.height;
  bool land(int column, int row) {
    final double a = x + part.left * unit + (column + .5) * across, b = y + part.top * unit + (row + .5) * down;
    return a > 0 && b > 0 && a < size.width && b < size.height && pixels.rgba[row * pixels.width + column] != 0;
  }

  bool column(int at) => Iterable<int>.generate(pixels.height).any((int row) => land(at, row));
  bool row(int at) => Iterable<int>.generate(pixels.width).any((int column) => land(column, at));
  return <String>[
    if (part.left <= 0 && x + part.left * unit > 2 && column(0)) 'left',
    if (part.right >= view.widthUnits && x + part.right * unit < size.width - 2 && column(pixels.width - 1)) 'right',
    if (part.top <= 0 && y + part.top * unit > 2 && row(0)) 'top',
    if (part.bottom >= view.heightUnits && y + part.bottom * unit < size.height - 2 && row(pixels.height - 1)) 'bottom',
  ];
}

final Finder _terrain = find.byType(NativeTerrain);
Finder _control(String label) =>
    find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == label).first;

TerrainFrame Function() _view(WidgetTester tester) => () => tester.widget<NativeTerrain>(_terrain).data;

Future<void> _start(WidgetTester tester, StudioHost host, [Pack? pack]) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1660, 1000);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final slots = nativeSlots()
    ..register(surfaceSlot, desktopSurface)
    ..register(pictureSlot, nativePicture)
    ..register(terrainSlot, NativeTerrain.new)
    ..register(stillSlot, NativeStill.new);
  final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
  await tester.pumpWidget(
    ArcaneApp(slots: slots, child: Studio(assets, host, initialPack: pack)),
  );
  addTearDown(() => tester.pump(const Duration(seconds: 1)));
}

Future<void> _appears(WidgetTester tester) async {
  for (int i = 0; i < 300 && _terrain.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<TerrainFrame Function()> _open(WidgetTester tester) async {
  await _start(tester, _Host());
  await tester.tap(find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region));
  await _appears(tester);
  return _view(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('a new view starts small and gets its full frame later', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    expect(view().source.width, view().widthUnits ~/ 3);
    await tester.pump(const Duration(milliseconds: 30));
    expect(view().source.width, view().widthUnits);
    await _close(tester);
  });

  testWidgets('a zoomed turn draws only the patch until it no longer covers', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    final TransformationController camera = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    final Size size = tester.getSize(_terrain);
    Matrix4 zoomed(double scale) => Matrix4.identity()
      ..translateByDouble(size.width / 2 * (1 - scale), size.height / 2 * (1 - scale), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    camera.value = zoomed(6);
    await tester.pump(const Duration(milliseconds: 400));
    final Raster settled = view().source;
    final TestGesture mouse = await tester.startGesture(
      tester.getCenter(_terrain),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    final Set<Pixels> patches = <Pixels>{};
    for (int i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(12, 3));
      await tester.pump(const Duration(milliseconds: 16));
      patches.add(view().patch!.pixels);
      expect(view().source, same(settled));
    }
    expect(patches, hasLength(4));

    camera.value = zoomed(1.2);
    await tester.pump(const Duration(milliseconds: 16));
    expect(view().patch, isNull);
    expect(view().source, isNot(same(settled)));
    expect(view().source.width, lessThan(view().widthUnits));

    await mouse.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(view().source.width, view().widthUnits);
    await _close(tester);
  });

  testWidgets('land beside the frame shows while it turns and moves, and sharp after that', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    final Size size = tester.getSize(_terrain);
    final TransformationController camera = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    Matrix4 at(double scale, double across, double down) => Matrix4.identity()
      ..translateByDouble(size.width * ((1 - scale) / 2 + across), size.height * ((1 - scale) / 2 + down), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    int beyond = 0;
    void whole(String when, {bool sharp = false}) {
      final TerrainFrame shown = view();
      expect(_torn(shown, size, camera.value), isEmpty, reason: when);
      final RegionCrop? part = shown.patch?.bounds;
      if (part != null && (part.left < 0 || part.top < 0 || part.right > shown.widthUnits || part.bottom > shown.heightUnits)) beyond++;
      if (!sharp || part == null) return;
      final double unit = math.min(size.width / shown.widthUnits, size.height / shown.heightUnits) * camera.value.getMaxScaleOnAxis();
      expect(part.scale, greaterThanOrEqualTo(unit), reason: when);
    }

    camera.value = at(2, 0, 0);
    await tester.pump(const Duration(milliseconds: 400));
    final TestGesture mouse = await tester.startGesture(tester.getRect(_terrain).topLeft + Offset(size.width * .22, size.height * .5),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    for (int i = 0; i < 12; i++) {
      await mouse.moveBy(const Offset(62, 2));
      await tester.pump(const Duration(milliseconds: 16));
      whole('turned $i times');
    }
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    whole('after the turn', sharp: true);
    for (final (double zoom, double across, double down) in const <(double, double, double)>[
      (2, .6, 0), (2, -.6, 0), (2, 0, .5), (2, 0, -.5), (6, 1.5, .4), (6, -1.5, -.4), (.6, 0, 0), (1, .3, 0),
    ]) {
      camera.value = at(zoom, across, down);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      whole('moved to $zoom $across $down');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      whole('settled at $zoom $across $down', sharp: zoom > 1);
    }
    expect(beyond, greaterThan(8));
    await _close(tester);
  });

  testWidgets('fitting a turned view keeps the last picture until the full frame is ready', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    final TestGesture mouse = await tester.startGesture(
      tester.getCenter(_terrain),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.moveBy(const Offset(40, 10));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 220));
    final Raster turned = view().source;
    expect(turned.width, view().widthUnits);

    final Finder fit = _control('Fit view');
    await tester.tap(fit);
    await tester.pump();
    expect(view().source, same(turned));
    await tester.pump(const Duration(milliseconds: 60));
    final Raster fitted = view().source;
    expect(fitted.width, view().widthUnits);
    expect(fitted, isNot(same(turned)));

    await tester.tap(fit);
    await tester.pump();
    expect(view().source, same(fitted));
    await _close(tester);
  });

  testWidgets('clearing a cut before it settles shows the kept full frame again', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    final Raster full = view().source;
    expect(full.width, view().widthUnits);
    final Rect box = tester.getRect(_control('Sample slice'));
    await tester.tapAt(box.center);
    await tester.pump(const Duration(milliseconds: 20));
    expect(view().source.width, lessThan(view().widthUnits));
    await tester.tap(_control('Surface'));
    await tester.pump();
    expect(view().source, same(full));
    await _close(tester);
  });

  testWidgets('fitting right after a zoomed turn never shows the base from before it', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    Future<void> turn() async {
      final TestGesture mouse = await tester.startGesture(
        tester.getCenter(_terrain),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.moveBy(const Offset(40, 10));
      await mouse.up();
    }

    await turn();
    await tester.pump(const Duration(milliseconds: 220));
    final Raster before = view().source;
    expect(before.width, view().widthUnits);
    final TestPointer wheel = TestPointer(1, PointerDeviceKind.mouse);
    wheel.hover(tester.getCenter(_terrain));
    for (int i = 0; i < 4; i++) {
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -500)));
    }
    await tester.pump(const Duration(milliseconds: 400));
    final Pixels settled = view().patch!.pixels;
    await turn();
    await tester.pump(const Duration(milliseconds: 20));
    expect(view().source, same(before));
    expect(view().patch!.pixels, isNot(same(settled)));

    await tester.tap(_control('Fit view'));
    await tester.pump();
    await tester.pump();
    expect(view().source, isNot(same(before)));
    expect(view().patch, isNull);
    await tester.pump(const Duration(milliseconds: 300));
    expect(view().source.width, view().widthUnits);
    await _close(tester);
  });

  testWidgets('a cave section returns to the kept frame, or to a small one after new terrain', (tester) async {
    final StudioHost host = _CaveHost();
    await _start(tester, host, (Creation(Foundation.blank)..key = 'fen'..name = 'Fen').build());
    await tester.pump();
    host.onKey!('C', false, false);
    await _appears(tester);
    await tester.pump(const Duration(seconds: 1));
    final TerrainFrame Function() view = _view(tester);
    final Raster full = view().source;
    expect(full.width, view().widthUnits);
    await tester.tap(_control('Section'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(view().source.width, 512);
    await tester.tap(_control('3D'));
    await tester.pump();
    expect(view().source, same(full));

    await tester.tap(_control('Section'));
    await tester.tap(_control('Refresh region'));
    await tester.pump(const Duration(seconds: 1));
    expect(view().source.width, 512);
    await tester.tap(_control('3D'));
    await tester.pump();
    expect(view().widthUnits, 1024);
    expect(view().source.width, lessThan(1024));
    await tester.pump(const Duration(milliseconds: 300));
    expect(view().source.width, 1024);
    await _close(tester);
  });

  testWidgets('the camera stays where it is when chunks replace an estimate', (tester) async {
    final _LandHost host = _LandHost();
    await _start(tester, host, (Creation(Foundation.blank)..key = 'fen'..name = 'Fen').build());
    await tester.pump();
    host.onKey!('5', false, false);
    await _appears(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final TerrainFrame Function() view = _view(tester);
    Future<void> generate(int top) async {
      host.deliver(top);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));
    }

    // The land is a block of stone, so its sides and its foot tell where the camera is.
    final Finder draft = find.textContaining('Estimate · ', findRichText: true);
    expect(draft, findsWidgets);
    final Raster low = view().source;
    final ({int left, int right, int top, int bottom}) first = _extent(low);
    await generate(60);
    expect(draft, findsNothing);
    expect(view().source, isNot(same(low)));
    final ({int left, int right, int top, int bottom}) sunk = _extent(view().source);
    expect((sunk.left, sunk.right, sunk.bottom), (first.left, first.right, first.bottom));
    expect(sunk.top, greaterThan(first.top));

    // Only land that would leave the picture moves a camera that nobody touched.
    await tester.tap(_control('Refresh region'));
    await tester.pump(const Duration(milliseconds: 100));
    await generate(380);
    final ({int left, int right, int top, int bottom}) high = _extent(view().source);
    expect(high.top, greaterThan(0));
    expect(high.left, greaterThan(first.left));

    final TestGesture mouse = await tester.startGesture(
      tester.getCenter(_terrain),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await mouse.moveBy(const Offset(40, 10));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 300));
    final ({int left, int right, int top, int bottom}) turned = _extent(view().source);
    await tester.tap(_control('Refresh region'));
    await tester.pump(const Duration(milliseconds: 100));
    await generate(90);
    final ({int left, int right, int top, int bottom}) lowered = _extent(view().source);
    expect((lowered.left, lowered.right, lowered.bottom), (turned.left, turned.right, turned.bottom));
    expect(lowered.top, greaterThan(turned.top));
    await _close(tester);
  });

  testWidgets('a region of the checks shows its chunks while the others are made', (tester) async {
    final _ChecksHost host = _ChecksHost();
    await _start(tester, host, (Creation(Foundation.blank)..key = 'fen'..name = 'Fen').build());
    await tester.pump();
    await tester.tap(find.text('Iris', findRichText: true).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Generate region 32 × 32', findRichText: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Loading terrain', findRichText: true), findsWidgets);
    expect(_terrain, findsNothing);
    unawaited(host.call.take(host._part(60, land: 64)));
    await _appears(tester);
    expect(_terrain, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Terrain · 64 / 1,024 chunks', findRichText: true), findsWidgets);
    final Raster first = _view(tester)().source;

    // What has come so far stays, and tells that it is only a part.
    final int before = host.cancelled;
    await tester.tap(find.text('Cancel', findRichText: true).first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(host.cancelled, before + 1);
    expect(_terrain, findsOneWidget);
    expect(find.text('Terrain · 64 / 1,024 chunks', findRichText: true), findsWidgets);
    host.call.result.completeError(const PreviewCancelled());
    await tester.pump();

    await tester.tap(find.text('Generate region 32 × 32', findRichText: true));
    await tester.pump(const Duration(milliseconds: 400));
    host.deliver(60);
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.textContaining('/ 1,024 chunks', findRichText: true), findsNothing);
    expect(_view(tester)().source, isNot(same(first)));
    await _close(tester);
  });

  // The rest is counted from the moving frame, so a slow one cannot use it up.
  testWidgets('a slow slider drag never draws a full frame', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    final Rect box = tester.getRect(_control('Sample slice'));
    final TestGesture mouse = await tester.startGesture(
      box.topCenter + const Offset(0, 14),
      kind: PointerDeviceKind.mouse,
    );
    final Set<Raster> frames = <Raster>{};
    // Pictures in time get larger after the sixth.
    for (int i = 0; i < 5; i++) {
      await mouse.moveBy(Offset(0, box.height * (i == 0 ? .35 : .07)));
      await tester.pump(const Duration(milliseconds: 100));
      if (frames.add(view().source) && frames.length > 1) {
        expect(view().source.width, lessThan(view().widthUnits));
      }
    }
    expect(frames, hasLength(5));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(view().source.width, view().widthUnits);
    await _close(tester);
  });

  testWidgets('a look around drops the sharp frame drawn for the old direction', (tester) async {
    final TerrainFrame Function() view = await _open(tester);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tap(find.bySemanticsLabel('Walk around').first);
    await tester.pump();
    final int small = view().source.width;
    view().orbit!(40, 4);
    for (int i = 0; i < 400; i++) {
      await tester.pump(Duration.zero);
      expect(view().source.width, small);
    }
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 200));
    expect(view().source.width, greaterThan(small));
    await _close(tester);
  });
}
