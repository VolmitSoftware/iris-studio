import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/host.dart';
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

void main() {
  testWidgets(
    'desktop starting preview, anchors, ranges, walking and camera recovery',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(2900, 1000);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final slots = nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(stillSlot, NativeStill.new)
        ..register(terrainSlot, NativeTerrain.new);
      final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
      await tester.pumpWidget(
        ArcaneApp(
          slots: slots,
          child: Studio(assets, _Host()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final still = find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region);
      expect(tester.widget<NativeStill>(still).data.name, 'standard');
      await tester.tapAt(tester.getCenter(still));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final preview = find.byType(NativeTerrain);
      TerrainFrame view() => tester.widget<NativeTerrain>(preview).data;
      expect(view().widthUnits, 1024);
      final initial = view().source;
      final mouse = await tester.startGesture(
        tester.getCenter(preview),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.moveBy(const Offset(12, 5));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 240));
      expect(view().source, isNot(same(initial)));
      for (final label in ['X range', 'Z range', 'Sample slice']) {
        final slider = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label,
        );
        expect(slider, findsOneWidget);
        final box = tester.getRect(slider);
        final delta = label == 'X range'
            ? Offset(-box.width * .2, 0)
            : Offset(0, box.height * .2);
        await tester.drag(slider, delta);
        await tester.pump(const Duration(milliseconds: 210));
        final before = view().source;
        final middle = await tester.startGesture(
          box.center + delta,
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await middle.moveBy(delta * -.25);
        await middle.up();
        await tester.pump(const Duration(milliseconds: 210));
        expect(view().source, isNot(same(before)));
      }
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == 'Surface',
            )
            .first,
      );
      await tester.pump();
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == 'Walk around',
            )
            .first,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(view().walkKey, isNotNull);
      final first = view().source;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      await tester.pump(const Duration(milliseconds: 60));
      final int small = view().source.width;
      expect(small, lessThan(first.width));
      for (int i = 0; i < 100 && view().source.width == small; i++) {
        await tester.pump(const Duration(milliseconds: 24));
      }
      expect(view().source.width, greaterThan(small), reason: 'steps get sharper while they are in time');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      await tester.pump(const Duration(milliseconds: 200));
      expect(view().source, isNot(same(first)));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(view().walkKey, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
