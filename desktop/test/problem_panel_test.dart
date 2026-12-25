import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart' as arcane show SlotRegistry, Widget;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/studio_slots.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

const String _biome = 'biomes/starter.json';

class _Window extends PaneWindow {
  @override
  Future<bool> open(String title, double width, double height) async => true;
  @override
  void close() {}
}

/// Draws the window of a view over the main one.
class _Desk extends Desk {
  _Desk(super.tester, {super.host});
  @override
  arcane.SlotRegistry<Widget> get slots => studioSlots()
    ..registerLayout(paneSlot, (PaneContent pane, Widget Function(arcane.Widget) render) => OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: 0,
      minHeight: 0,
      maxWidth: 700,
      maxHeight: 600,
      child: SizedBox(key: _window, width: 700, height: 600, child: render(pane.child)),
    ));
}

const Key _window = ValueKey<String>('window');

/// Answers like Iris: a pack with something it refuses gets no chunks, any other gets flat land.
class _IrisHost extends DeskHost {
  /// What Iris has against a pack, or null.
  String? Function(Pack pack) refusal = (_) => null;

  /// The project that the folder chooser gives.
  Pack? folder;

  @override
  Future<Pack?> open({bool folder = false, void Function(Pack documents)? early}) async => this.folder;

  @override
  bool get canDetachRegion => true;

  @override
  PaneWindow createPaneWindow() => _Window();

  @override
  Future<List<Model>> models(Pack pack, String key, {Report? report}) async =>
      refusal(pack) == null ? await super.models(pack, key) : throw StateError(refusal(pack)!);

  @override
  void cancelLiveRegion() {}

  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    if (refusal(pack) case final String message?) throw StateError(message);
    final BytesBuilder region = BytesBuilder()
      ..add((ByteData(24)
            ..setUint32(0, 0x49525331)
            ..setInt32(4, x)
            ..setInt32(8, z)
            ..setUint16(16, 384)
            ..setUint16(18, chunks)
            ..setUint32(20, 2))
          .buffer
          .asUint8List());
    for (final String block in <String>['minecraft:air', 'minecraft:stone']) {
      region.add(<int>[0, block.length, ...block.codeUnits]);
    }
    return (region..add(Uint8List.sublistView(Uint32List.fromList(<int>[
          for (int i = 0; i < chunks * chunks * 256; i++) ...<int>[1 << 16, 80],
        ]))))
        .takeBytes();
  }
}

void main() {
  final Pack hills = (Creation(Foundation.standard)
        ..key = 'hills'
        ..name = 'Stone hills')
      .build();

  Pack write(Pack pack, String file, Json settings) => pack.write(file, <String, dynamic>{...pack.read(file), ...settings});

  Future<void> wait(Desk desk) async {
    await desk.tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await desk.settle();
  }

  Future<(Desk, _IrisHost)> open(WidgetTester tester, Pack pack, String? Function(Pack pack) refusal) async {
    final _IrisHost host = _IrisHost()..refusal = refusal;
    final Desk desk = _Desk(tester, host: host);
    await desk.start(pack);
    await desk.press('Views');
    await desk.press('3D world');
    await wait(desk);
    return (desk, host);
  }

  Future<void> edit(Desk desk, Pack next) async {
    expect(await desk.host.agent.draft!.edit!(desk.pack, next), isNull);
    await desk.settle();
    await wait(desk);
  }

  const String failed = 'Iris cannot use this pack', refused = 'Must be at least 0', warned = '-1 is below the minimum of 0';

  testWidgets('what Iris refuses is an error until it is mended', (WidgetTester tester) async {
    final Pack wrong = write(hills, _biome, <String, dynamic>{
      'objects': <Json>[
        <String, dynamic>{'place': <String>['trees/oak'], 'chance': -1},
      ],
    });
    final (Desk desk, _) = await open(tester, wrong, (Pack pack) =>
        identical(pack.files[_biome], wrong.files[_biome]) ? "Biome 'starter'.objects[0].chance must be at least 0." : null);
    expect(desk.text(failed), findsOneWidget);
    expect(desk.text(refused), findsOneWidget);
    expect(find.textContaining('Bad state', findRichText: true), findsNothing);

    await desk.press('Live region');
    expect(desk.text(failed), findsOneWidget, reason: 'both views show the same region');
    await desk.press('Close live region');

    await desk.press('Project issues');
    expect(find.textContaining(' error', findRichText: true), findsWidgets);
    expect(desk.text(refused), findsNWidgets(2), reason: 'one in the view and one in the list');
    expect(desk.text(warned), findsNothing, reason: 'the checks only warn of it, and Iris calls it an error');
    await desk.tap(desk.text(refused));
    expect(desk.host.agent.draft!.selection()['path'], _biome);
    expect(desk.text('Objects 1 › Chance'), findsWidgets, reason: 'the setting is open');
    expect(find.textContaining(refused.toLowerCase(), findRichText: true), findsNothing, reason: 'the preview beside it says it once');

    await desk.press('Views');
    await desk.press('3D world');
    await edit(desk, write(desk.pack, 'dimensions/hills.json', <String, dynamic>{'name': 'Green hills'}));
    expect(desk.text(failed), findsOneWidget, reason: 'another file does not mend it');
    await edit(desk, hills);
    expect(desk.text(failed), findsNothing);
    expect(desk.text(refused), findsNothing);
    await desk.close();
  });

  testWidgets('an unknown noise style is one error with every place', (WidgetTester tester) async {
    Pack old = hills;
    for (final String file in <String>['biomes/starter.json', 'biomes/coast/sea.json', 'biomes/coast/shore.json']) {
      old = write(old, file, <String, dynamic>{
        'terrain3D': <String, dynamic>{
          'densityStyle': <String, dynamic>{'style': 'STATIC_OLD'},
        },
      });
    }
    const String unknown = 'Unknown noise style “STATIC_OLD”';
    final (Desk desk, _) = await open(tester, old, (_) => "Biome 'starter' terrain3D.densityStyle.style is not a known noise style.");
    expect(desk.text(unknown), findsOneWidget);
    expect(desk.text('3 places in 3 files'), findsOneWidget);

    await desk.tap(desk.text(unknown));
    expect(desk.text('1 error · 0 warnings'), findsOneWidget, reason: 'the checks and Iris mean the same');
    expect(desk.text('Terrain 3D › Density style › Style'), findsNWidgets(3), reason: 'the row that was pressed is open');
    await desk.tap(desk.text(unknown));
    expect(desk.text('Terrain 3D › Density style › Style'), findsNothing);
    await desk.tap(desk.text(unknown));
    await desk.tap(desk.text('Shore'));
    expect(desk.host.agent.draft!.selection()['path'], 'biomes/coast/shore.json');
    await desk.close();
  });

  testWidgets('a group of warnings is ignored and restored as one', (WidgetTester tester) async {
    Pack rare = hills;
    for (final String file in <String>['biomes/starter.json', 'biomes/coast/shore.json']) {
      rare = write(rare, file, <String, dynamic>{'rarity': 0});
    }
    final (Desk desk, _) = await open(tester, rare, (_) => null);
    expect(desk.text(failed), findsNothing);
    await desk.press('Project issues');
    expect(desk.text('0 errors · 1 warning'), findsWidgets);
    await desk.press('Ignore warning');
    expect(desk.text('0 errors · 0 warnings'), findsOneWidget);
    expect(desk.text('No active issues.'), findsOneWidget);
    await desk.press('Show ignored (1)');
    await desk.press('Restore warning');
    expect(desk.text('0 errors · 1 warning'), findsWidgets);
    await desk.close();
  });

  testWidgets('a failure that names no file keeps its words', (WidgetTester tester) async {
    final (Desk desk, _) = await open(tester, hills, (_) => 'Iris ran out of memory');
    expect(desk.text('Preview failed'), findsOneWidget);
    expect(desk.text('Iris ran out of memory'), findsOneWidget);
    await desk.press('Project issues');
    expect(desk.text('1 error · 0 warnings'), findsOneWidget);
    await desk.close();
  });

  const String cycle = "Biome 'starter' has a cycle in its weighted children.", passed = 'Local reference checks passed.';

  testWidgets('what one editor hears from Iris stays when it is closed', (WidgetTester tester) async {
    final _IrisHost host = _IrisHost()..refusal = (Pack pack) => identical(pack.files[_biome], hills.files[_biome]) ? cycle : null;
    final Desk desk = Desk(tester, host: host);
    await desk.start(hills);
    await desk.press('Overview');
    expect(desk.text(passed), findsOneWidget);
    await desk.design('dimensions/hills.json', 'Water');
    await wait(desk);
    await desk.press('3D');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget);
    expect(desk.named('Project issues'), findsNWidgets(2), reason: 'in the panel and in the toolbar');

    await desk.press('Overview');
    expect(desk.text('1 error from Iris'), findsOneWidget);
    expect(desk.text('Has a cycle in its weighted children'), findsOneWidget);
    expect(desk.text(passed), findsNothing);
    await desk.press('Review issues');
    expect(desk.text('1 error · 0 warnings'), findsOneWidget);
    await desk.press('Close');

    await edit(desk, write(desk.pack, _biome, <String, dynamic>{'name': 'Mended'}));
    expect(desk.text('1 error from Iris'), findsNothing);
    expect(desk.text(passed), findsOneWidget);
    expect(desk.named('Project issues'), findsNothing);
    await desk.close();
  });

  testWidgets('another project starts without the errors of the last one', (WidgetTester tester) async {
    final (Desk desk, _IrisHost host) = await open(tester, hills, (_) => 'Iris ran out of memory');
    expect(desk.named('Project issues'), findsWidgets);
    host
      ..refusal = ((_) => null)
      ..folder = (Creation(Foundation.standard)..key = 'plains'..name = 'Plains').build();
    await desk.press('Projects');
    await desk.press('Open folder');
    for (int i = 0; i < 40 && desk.named('Project issues').evaluate().isNotEmpty; i++) {
      await wait(desk);
    }
    expect(desk.named('Project issues'), findsNothing);
    await desk.close();
  });

  testWidgets('a live region is silent only beside a view that shows the same', (WidgetTester tester) async {
    final (Desk desk, _) = await open(tester, hills, (_) => cycle);
    await desk.press('Live region');
    expect(desk.text(failed), findsOneWidget, reason: 'the 3D world says it');
    await desk.press('Caves');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget, reason: 'the caves say it');

    await desk.press('Pack');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget, reason: 'only the live region is left');

    await desk.press('Views');
    await desk.press('3D world');
    expect(desk.text(failed), findsOneWidget);
    await desk.tap(find.byWidgetPredicate((Widget it) => it is Semantics && (it.properties.label ?? '').startsWith('Pop out 3D')));
    await wait(desk);
    expect(find.descendant(of: find.byKey(_window), matching: desk.text(failed)), findsOneWidget);
    expect(desk.text(failed), findsNWidgets(2), reason: 'one in each window');
    await desk.close();
  });

  testWidgets('a picture keeps the reason why it is not up to date', (WidgetTester tester) async {
    final (Desk desk, _IrisHost host) = await open(tester, hills, (_) => null);
    expect(desk.text(failed), findsNothing);
    host.refusal = (_) => cycle;
    await desk.press('Refresh region');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget);
    expect(find.byType(NativeTerrain), findsOneWidget);

    await desk.tap(find.byWidgetPredicate((Widget it) => it is Semantics && (it.properties.label ?? '').startsWith('Pop out 3D')));
    await wait(desk);
    final Finder window = find.byKey(_window);
    final Finder panel = find.descendant(of: window, matching: desk.text(failed));
    final Finder terrain = find.descendant(of: window, matching: find.byType(NativeTerrain));
    expect(panel, findsOneWidget);
    expect(terrain, findsOneWidget);
    expect(tester.getRect(panel).bottom, lessThan(tester.getRect(terrain).top));
    expect(tester.getRect(terrain).bottom, lessThanOrEqualTo(tester.getRect(window).bottom));
    await desk.press('Dock');

    await desk.press('Export dimension');
    await desk.press('Region screenshot');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget);
    expect(find.byType(NativeTerrain), findsOneWidget);
    await desk.close();
  });

  testWidgets('the panel is as high as its problems, up to half of the view', (WidgetTester tester) async {
    final (Desk desk, _IrisHost host) = await open(tester, hills, (_) => null);
    for (final int height in <int>[1000, 640]) {
      tester.view.physicalSize = Size(1100, height.toDouble());
      for (final int count in <int>[1, 3, 5, 7]) {
        host.refusal = (_) => <String>[for (int i = 1; i <= count; i++) "Biome 'starter' problem $i"].join('\n');
        await desk.press('Refresh region');
        await wait(desk);
        final Rect terrain = tester.getRect(find.byType(NativeTerrain));
        final Rect button = tester.getRect(desk.text('Project issues'));
        final Rect first = tester.getRect(desk.text('Problem 1'));
        expect(first.top, lessThan(button.top), reason: '$count at $height');
        expect(button.bottom, lessThan(terrain.top), reason: '$count at $height');
        if (height == 1000) {
          final Rect last = tester.getRect(desk.text(count > 5 ? '2 more' : 'Problem $count'));
          expect(last.bottom, lessThan(button.top), reason: '$count at $height');
          expect(terrain.top - button.bottom, lessThan(40), reason: '$count at $height');
        } else {
          expect(terrain.height, greaterThan(150), reason: '$count at $height');
        }
      }
    }
    await desk.close();
  });

  testWidgets('a comparison says why Iris has no answer', (WidgetTester tester) async {
    final _IrisHost host = _IrisHost()..refusal = (_) => cycle;
    final Desk desk = Desk(tester, host: host);
    await desk.start((Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..trees = true)
        .build());
    host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    await desk.press(ObjectWall(host.agent.draft!.index()).objects.firstWhere((WallObject object) => object.variant != null).name);
    await desk.press('Compare');
    await wait(desk);
    expect(desk.text(failed), findsOneWidget);
    expect(desk.text('Has a cycle in its weighted children'), findsOneWidget);
    expect(find.byType(NativeTerrain), findsNWidgets(2));
    await desk.close();
  });
}
