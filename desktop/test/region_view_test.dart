import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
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
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    final ByteData head = ByteData(24)
      ..setUint32(0, 0x49525331)
      ..setInt32(4, x)
      ..setInt32(8, z)
      ..setUint16(16, 32)
      ..setUint16(18, chunks)
      ..setUint32(20, 2);
    final Uint32List runs = Uint32List.fromList(<int>[
      for (int i = 0; i < chunks * chunks * 256; i++) ...<int>[1 << 16, 6, 1 << 16 | 14 + i % 5, 24],
    ]);
    final BytesBuilder region = BytesBuilder()..add(head.buffer.asUint8List());
    for (final String block in <String>['air', 'stone']) {
      region.add(<int>[0, block.length, ...block.codeUnits]);
    }
    return (region..add(Uint8List.sublistView(runs))).takeBytes();
  }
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
    expect(view().source.width, view().widthUnits ~/ 3);

    await mouse.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(view().source.width, view().widthUnits);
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
    expect(view().source.width, view().widthUnits ~/ 3);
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
    host.onKey!('F1', false, false);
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
    expect(view().source.width, 1024 ~/ 3);
    await tester.pump(const Duration(milliseconds: 300));
    expect(view().source.width, 1024);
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
    for (int i = 0; i < 12; i++) {
      await mouse.moveBy(Offset(0, box.height * .07));
      await tester.pump(const Duration(milliseconds: 100));
      if (frames.add(view().source) && frames.length > 1) {
        expect(view().source.width, view().widthUnits ~/ 3);
      }
    }
    expect(frames.length, greaterThan(6));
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
