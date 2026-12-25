import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/choice_box.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

class _Host extends StudioHost {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  @override
  Future<String?> read(String key) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a fixed number is known however it is written', (WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1550, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final _Host host = _Host();
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    Pack pack = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test')
        .build();
    pack = pack.write(pack.dimension, <String, dynamic>{
      'terrainSamplingStep': 2.0,
      ...pack.read(pack.dimension),
    });
    final slots = nativeSlots()
      ..register(surfaceSlot, desktopSurface)
      ..register(terrainSlot, NativeTerrain.new)
      ..registerLayout(choiceSlot, nativeChoices);
    await tester.pumpWidget(ArcaneApp(slots: slots, child: Studio(assets, host, initialPack: pack)));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    Finder text(String value) => find.text(value, findRichText: true);
    host.onKey!('E', true, false);
    await settle();
    await tester.tap(text('Settings').last);
    await settle();
    expect(text('2.0'), findsOneWidget);
    expect(text('Unknown'), findsNothing);
    await tester.tap(text('2.0'));
    await settle();
    // The picker opens on the value and adds no row for it.
    expect(text('2.0'), findsOneWidget);
    expect(text('Unknown'), findsNothing);
    expect(text('4'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
