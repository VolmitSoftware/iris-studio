import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

import '../../app/test/smooth_iris.dart';
import 'repository_assets.dart';

class _Host extends StudioHost {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  @override
  Future<String?> read(String key) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LiveCatalog _server(String digest, Map<String, dynamic> blocks) => LiveCatalog(
  version: '4.4.0',
  minecraft: '26.4.1',
  digest: digest,
  registries: Registries(<String, dynamic>{'block': <String, dynamic>{'minecraft:stone': <String, dynamic>{}, ...blocks}}),
  specialEntities: const <String>[],
  terrainTransforms: const <String, List<String>>{},
);

void main() {
  testWidgets('blocks of a connected server are listed, marked and drawn without an image', (WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1550, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final _Host host = _Host();
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    final Pack pack = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test')
        .build()
        .write('blocks/gear.json', <String, dynamic>{'block': 'create:cogwheel', 'data': <String, String>{'axis': 'x'}});
    final slots = nativeSlots()
      ..register(surfaceSlot, desktopSurface)
      ..register(terrainSlot, NativeTerrain.new);
    await tester.pumpWidget(ArcaneApp(slots: slots, child: Studio(assets, host, initialPack: pack)));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }

    Finder text(String value) => find.text(value, findRichText: true);
    final LiveCatalog server = _server('a', <String, dynamic>{
      'create:cogwheel': <String, dynamic>{'axis': <String>['x', 'y', 'z']},
      'create:shaft': <String, dynamic>{},
    });
    await settle();
    await tester.tap(text('Pack').first);
    await settle();
    await tester.tap(text('Blocks').first);
    await settle();
    await tester.tap(text('Gear').first);
    await settle();
    await tester.tap(text('Design').first);
    await settle();
    expect(text('create:cogwheel[axis=x]'), findsWidgets);
    expect(text('Unknown'), findsOneWidget);
    assets.useCatalog(server);
    await settle();
    expect(text('Unknown'), findsNothing);

    await tester.tap(text('Edit block and states').first);
    await settle();
    expect(text('4 blocks'), findsOneWidget);
    expect(text('create:shaft'), findsOneWidget);
    expect(text('axis'), findsOneWidget);
    expect(text('z'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(text('Back').first);
    await settle();

    assets.useCatalog(null);
    await settle();
    expect(text('Unknown'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  });
}
