import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

void main() {
  testWidgets(
    'close-up tracks the camera and replaces transparent backing pixels',
    (tester) async {
      final base = Pixels(100, 100)..rgba.fillRange(0, 10000, 0xff0000ff);
      const crop = RegionCrop(45, 45, 10, 10, 8);
      final patch = Pixels(80, 80);
      for (int y = 0; y < 80; y++) {
        patch.rgba.fillRange(y * 80, y * 80 + 40, 0xff00ff00);
      }
      final key = GlobalKey();
      final views = <List<double>>[];
      final turns = <int>[];
      final data = TerrainFrame(
        base,
        100,
        'Terrain',
        1,
        (_) {},
        viewport: (w, h, s, x, y, r) => views.add([w, h, s, x, y]),
        widthUnits: 100,
        rotate:turns.add,
        heightUnits: 100,
        patch: (width: 100, height: 100, bounds: crop, pixels: patch),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: 100,
                child: NativeTerrain(data),
              ),
            ),
          ),
        ),
      );
      final camera = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      camera.value = Matrix4.identity()
        ..translateByDouble(-350, -350, 0, 1)
        ..scaleByDouble(8, 8, 1, 1);
      expect(views.last, [100, 100, 8, -350, -350]);
      Future<List<int>> row() async {
        await tester.pump();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          image.dispose();
          return [
            for (final x in [4, 26, 75, 96])
              pixels.getUint32((50 * 100 + x) * 4),
          ];
        }))!;
      }

      // Allow asynchronous image decoding to complete on the raster thread.
      for (int i = 0; i < 20; i++) {
        final pixels = await row();
        if (pixels[1] == 0x00ff00ff) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      expect(await row(), [0xff0000ff, 0x00ff00ff, 0, 0xff0000ff]);
      expect(terrainCaptures().single.name, 'Terrain');
      camera.value = Matrix4.identity();
      expect(await row(), List.filled(4, 0xff0000ff));
      await tester.tap(find.byType(NativeTerrain));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(views.last,[100,100,1,-32,128]);
      final point=tester.getCenter(find.byType(NativeTerrain));
      final mouse=await tester.startGesture(point,kind:PointerDeviceKind.mouse,buttons:kSecondaryMouseButton);
      await tester.pump(const Duration(milliseconds:535));
      await mouse.moveBy(const Offset(-53,0));
      await mouse.up();
      await tester.pump(const Duration(milliseconds:550));
      expect(turns,[1,-1]);
      expect(views.last,[100,100,1,-32,128]);
    },
  );

  testWidgets('a picture and its close-up change together, also while newer ones arrive', (WidgetTester tester) async {
    final GlobalKey key = GlobalKey();
    Pixels plain(int size, int color) => Pixels(size, size)..rgba.fillRange(0, size * size, color);
    Future<void> show(int base, int patch) => tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: RepaintBoundary(key: key, child: SizedBox.square(dimension: 100, child: NativeTerrain(TerrainFrame(
        plain(100, base), 100, 'Terrain', 1, (_) {},
        widthUnits: 100, heightUnits: 100, viewport: (_, _, _, _, _, _) {},
        patch: (width: 100, height: 100, bounds: const RegionCrop(45, 45, 10, 10, 8), pixels: plain(80, patch)),
      ))))),
    ));
    Future<(int, int)> seen() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      await tester.pump();
      final RenderRepaintBoundary boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        image.dispose();
        return (pixels.getUint32((50 * 100 + 4) * 4), pixels.getUint32((50 * 100 + 26) * 4));
      }))!;
    }

    const (int, int) first = (0xff0000ff, 0x00ff00ff), second = (0x0000ffff, 0xffff00ff), third = (0xff00ffff, 0x00ffffff);
    await show(0xff0000ff, 0xff00ff00);
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value = Matrix4.identity()
      ..translateByDouble(-350, -350, 0, 1)
      ..scaleByDouble(8, 8, 1, 1);
    final Set<(int, int)> shown = <(int, int)>{};
    for (int i = 0; i < 40 && !shown.contains(first); i++) {
      shown.add(await seen());
    }
    shown.clear();
    // The third arrives before the engine has read the second.
    await show(0xffff0000, 0xff00ffff);
    await show(0xffff00ff, 0xffffff00);
    for (int i = 0; i < 40 && !shown.contains(third); i++) {
      shown.add(await seen());
    }
    expect(shown.where(((int, int) pair) => pair != first), <(int, int)>[second, third]);
  });

  testWidgets('a close-up stays in its place while the camera waits for a frame of another size', (WidgetTester tester) async {
    final GlobalKey key = GlobalKey();
    final Pixels base = Pixels(100, 100)..rgba.fillRange(0, 10000, 0xff0000ff);
    final Pixels part = Pixels(40, 40)..rgba.fillRange(0, 1600, 0xff00ff00);
    Future<void> show(int width, int height, Object camera) => tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: RepaintBoundary(key: key, child: SizedBox.square(dimension: 100, child: NativeTerrain(TerrainFrame(
        base, 100, 'Terrain', camera, (_) {}, model: true,
        widthUnits: width, heightUnits: height, viewport: (_, _, _, _, _, _) {},
        patch: (width: 100, height: 100, bounds: const RegionCrop(40, 40, 20, 20, 2), pixels: part),
      ))))),
    ));
    Future<List<int>> row() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      final RenderRepaintBoundary boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      return (await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final ByteData pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        image.dispose();
        return <int>[for (final int x in const <int>[30, 42, 57, 70]) pixels.getUint32((50 * 100 + x) * 4)];
      }))!;
    }

    const List<int> expected = <int>[0xff0000ff, 0x00ff00ff, 0x00ff00ff, 0xff0000ff];
    await show(100, 100, 1);
    for (int i = 0; i < 40 && (await row())[1] != expected[1]; i++) {}
    expect(await row(), expected);
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value = Matrix4.identity()
      ..scaleByDouble(2, 2, 1, 1);
    await tester.pump();
    await show(160, 120, 2);
    expect(await row(), expected);
  });
}
