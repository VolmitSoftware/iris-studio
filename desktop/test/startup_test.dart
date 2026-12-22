import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart' show terrainSlot;
import 'package:iris_studio_desktop/assets.dart';
import 'package:iris_studio_desktop/still.dart';
import 'package:iris_studio_desktop/surface.dart' show NativeTerrain;
import 'package:iris_studio_desktop/textures.dart';

/// Nothing arrives until a test completes it.
class _Held implements AssetSource {
  final Map<String, Completer<Map<String, Uint8List>>> bundles = <String, Completer<Map<String, Uint8List>>>{};
  Completer<StudioMedia> minecraft = Completer<StudioMedia>();
  bool asked = false;
  @override
  Future<Map<String, Uint8List>> bundle(String name) =>
      (bundles[name] = Completer<Map<String, Uint8List>>()).future;
  @override
  Future<Map<String, Uint8List>> noise(String style) => bundle('iris/noise');
  @override
  Future<StudioMedia> media() {
    asked = true;
    return minecraft.future;
  }

  @override
  Future<void> sketchCode() async {}
}

class _Host extends StudioHost {
  int chosen = 0, regions = 0;
  Completer<Uint8List> region = Completer<Uint8List>();
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<Uint8List> sampleRegion(String name) {
    regions++;
    return region.future;
  }

  @override
  Future<StudioMedia?> Function()? get chooseTextures => () async {
    if (++chosen == 1) throw const MediaProblem('Select a ZIP resource pack.');
    return const StudioMedia(<String, Uint8List>{}, <String, String>{}, 'Resource pack');
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A preview build was replaced while a draft was open.
class _Checkpoint extends _Host {
  @override
  DraftStore createDrafts() => _OneDraft();
  @override
  String? takeCheckpoint() => '{"id":"pack-1"}';
}

class _OneDraft extends MemoryDrafts {
  @override
  Future<Map<String, String>> list() async => const <String, String>{'pack-1': 'One'};
  @override
  Future<StoredDraft?> load(String id) async =>
      StoredDraft(Pack('one', <String, Uint8List>{}), '', null);
}

bool _focused(Element view) {
  bool inside = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((Element element) {
    inside = element == view;
    return !inside;
  });
  return inside;
}

void main() {
  late _Held source;
  late _Host host;
  late StudioAssets assets;

  final Finder still = find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region);
  Finder text(String value) => find.textContaining(value, findRichText: true);

  Future<void> start(WidgetTester tester, Size size, {_Host? studio}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    source = _Held();
    host = studio ?? _Host();
    assets = StudioAssets(source);
    await tester.pumpWidget(ArcaneApp(
      slots: nativeSlots()
        ..register(stillSlot, NativeStill.new)
        ..register(terrainSlot, NativeTerrain.new),
      child: Studio(assets, host),
    ));
    await tester.pump();
  }

  testWidgets('the first screen needs no app data and the picture asks for its region', (tester) async {
    await start(tester, const Size(1400, 900));
    expect(text('Use template'), findsWidgets);
    expect(text('Standard Overworld'), findsWidgets);
    expect(source.bundles, isEmpty);
    expect(host.regions, 0);
    await tester.tapAt(tester.getCenter(still));
    await tester.pump();
    expect(host.regions, 1);
    expect(text('Loading region'), findsWidgets);
    expect(still, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('pressing the chosen template again keeps its region on the way', (tester) async {
    await start(tester, const Size(1400, 900));
    await tester.tapAt(tester.getCenter(still));
    await tester.pump();
    await tester.tap(text(Foundation.standard.title).first);
    await tester.pump();
    expect(text('Loading region'), findsWidgets);
    await tester.tap(text(Foundation.desert.title).first);
    await tester.pump();
    expect(text('Loading region'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the terrain page asks for the images of its block icons', (tester) async {
    await start(tester, const Size(1400, 900));
    expect(source.asked, isFalse);
    await tester.tap(text('Terrain').first);
    await tester.pump();
    expect(source.asked, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final bool moved in <bool>[false, true]) {
    testWidgets('the region takes the keyboard from its picture${moved ? ' unless it went elsewhere' : ''}', (tester) async {
      await start(tester, const Size(1400, 900));
      // Focus history must not send the keyboard back to a control used before.
      for (int i = 0; i < 60 && !still.evaluate().any(_focused); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(still.evaluate().any(_focused), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(host.regions, 1);
      if (moved) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      final FocusNode? before = FocusManager.instance.primaryFocus;
      source.minecraft.complete(const StudioMedia(<String, Uint8List>{}, <String, String>{}, 'Minecraft'));
      source.bundles['shapes']!.complete(repositoryBundle('..', 'shapes'));
      host.region.complete(Uint8List.fromList(gzip.decode(File('../app/lib/assets/regions/standard.gz').readAsBytesSync())));
      for (int i = 0; i < 20 && still.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(still, findsNothing);
      expect(find.byType(NativeTerrain).evaluate().any(_focused), !moved);
      if (moved) expect(FocusManager.instance.primaryFocus, same(before));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  testWidgets('missing textures are reported, and a resource pack or a retry replaces them', (tester) async {
    await start(tester, const Size(420, 640));
    source.minecraft.completeError(const SocketException('offline'));
    await assets.media();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byWidgetPredicate(
      (Widget w) => w is Semantics && w.properties.label == 'Textures offline',
    ).first);
    await tester.pump();
    expect(text('could not reach Mojang'), findsOneWidget);
    final Finder panel = find.ancestor(of: text('could not reach Mojang'), matching: find.byType(Positioned));
    expect(tester.getSize(panel.first).height, lessThan(260));

    await tester.tap(text('Choose resource pack').first);
    await tester.pump();
    expect(text('Select a ZIP resource pack.'), findsOneWidget);

    source.minecraft = Completer<StudioMedia>();
    await tester.tap(text('Retry').first);
    await tester.pump();
    expect(text('Loading Minecraft Java'), findsOneWidget);
    source.minecraft.completeError(const SocketException('offline'));
    await tester.pump();
    await tester.pump();
    expect(text('could not reach Mojang'), findsOneWidget);

    await tester.tap(text('Choose resource pack').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(host.chosen, 2);
    expect(assets.atlas.sourceLabel, 'Resource pack');
    expect(text('could not reach Mojang'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a view that cannot resume because of missing files says so', (tester) async {
    await start(tester, const Size(1400, 900), studio: _Checkpoint());
    for (final Completer<Map<String, Uint8List>> bundle in source.bundles.values) {
      bundle.completeError(StateError('404'));
    }
    await tester.pump();
    await tester.pump();
    expect(text(AssetsUnavailable.text), findsOneWidget);
    expect(text('draft list'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('every bundle and picture is packed with the app', (tester) async {
    await tester.runAsync(() async {
      final DesktopAssets packed = DesktopAssets(
        TextureSource(Directory.systemTemp, (_) async => throw const SocketException('offline')),
        (_) {},
      );
      final StudioAssets loaded = StudioAssets(packed);
      await Future.wait(<Future<void>>[
        loaded.editor(),
        loaded.shapes(),
        loaded.landscapes(),
        for (final Foundation type in Foundation.values) loaded.samples(type),
      ]);
      expect(loaded.schemas.types, isNotEmpty);
      expect(loaded.atlas.blocks, contains('stone'));
      await loaded.styles(<String>{'IRIS'});
      expect(loaded.noise.tiles.keys, containsAll(loaded.schemas.values.noiseNames));
      expect(await packed.bundle('media'), contains('index.json'));
      for (final Foundation type in Foundation.values) {
        for (final String kind in <String>['', '-2x', '-places']) {
          await rootBundle.load('packages/iris_studio/assets/stills/${type.name}$kind.webp');
        }
      }
      await rootBundle.load('packages/iris_studio/assets/stills/templates.webp');
      loaded.dispose();
    });
  });
}
