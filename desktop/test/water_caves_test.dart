import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/choice_box.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'desktop_widgets.dart';
import 'repository_assets.dart';

class _Host extends StudioHost implements MapWorker {
  Pack? pack;

  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) {
    this.pack = pack;
    throw const PreviewCancelled();
  }

  @override
  bool get hasEngine => true;
  @override
  Future<String?> read(String key) async => null;
  @override
  MapWorker createMapWorker() => this;
  @override
  void cancelLiveRegion() {}
  @override
  void cancel() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('sinking rivers and grottos lead on into a cave of the pack', (WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1460, 1400);
    addTearDown(tester.view.reset);
    final _Host host = _Host();
    final Pack pack = (Creation(Foundation.overworld)
          ..key = 'water'
          ..name = 'Water'
          ..rivers = true)
        .build()
        .write('caves/tube.json', <String, dynamic>{'tunnel': <String, dynamic>{}})
        .write('caves/holes.json', <String, dynamic>{'noise': <String, dynamic>{}});
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    await tester.pumpWidget(
      ArcaneApp(
        slots: nativeSlots()
          ..register(surfaceSlot, desktopSurface)
          ..registerLayout(choiceSlot, nativeChoices)
          ..register(terrainSlot, NativeTerrain.new),
        child: Studio(assets, host, initialPack: pack),
      ),
    );
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
    }

    Finder named(String text) => find.text(text, findRichText: true);
    Future<void> tap(String text) async {
      await tester.ensureVisible(named(text).last);
      await tester.tap(named(text).last);
      await settle();
    }

    host.onKey!('H', false, false);
    await settle();
    await tap('Caves');
    for (final String text in <String>[
      'Sinking rivers', 'Sink side rivers', 'Drop', 'Lowest Y', 'Fall height', 'Hall radius', 'Passages', //
    ]) {
      expect(named(text), findsOneWidget, reason: text);
    }
    await tap('Passages');
    expect(named('holes'), findsNothing);
    await tap('tube');
    await tap('Coasts');
    expect(named('Arms'), findsOneWidget);
    expect(named('tube'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
