import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';

import '../../app/test/region_parts.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

class _Terrain implements RegionWorker {
  int regions = 0, cancelled = 0;
  bool hold = false;
  late Pack pack;
  @override
  bool get hasEngine => true;
  @override
  void cancelLiveRegion() => cancelled++;

  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) async {
    regions++;
    this.pack = pack;
    final doc = pack.read('regions/starter.json');
    final placed = doc['objects'] != null;
    final block = placed ? 'minecraft:gold_block' : 'minecraft:stone';
    await take(regionPart(x, z, block, land: chunksFrom(0, 1024)));
    if (hold) return Completer<void>().future;
    await take(regionPart(x, z, block, complete: chunksFrom(0, 1024)));
  }
}

class _Host extends DeskHost {
  final workers = <_Terrain>[];
  @override
  RegionWorker createBiomeWorker() {
    final worker = _Terrain();
    workers.add(worker);
    return worker;
  }
}

/// Studio with the editor of a tree on screen.
Future<(Desk, _Host)> _open(WidgetTester tester) async {
  final _Host host = _Host();
  final Desk desk = Desk(tester, host: host);
  final Pack pack = (Creation(Foundation.blank)
        ..key = 'test'
        ..name = 'Test'
        ..trees = true)
      .build();
  await desk.start(pack, size: const Size(1600, 950));
  await desk.design(pack.files.keys.firstWhere((String file) => file.startsWith('procedural/')));
  return (desk, host);
}

void main() {
  testWidgets(
    'Placement compares independent complete regions, retains the original, and stops with the window',
    (tester) async {
      final (Desk desk, _Host host) = await _open(tester);
      Future<void> tap(String name) => desk.press(name);

      await tap('Place');
      await tap('Starter');
      final placed = host.workers.last;
      expect(placed.regions, 1);
      await tap('Original');
      final original = host.workers.last;
      expect(original, isNot(same(placed)));
      expect(original.regions, 1);
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        find.textContaining('4194304 changed blocks', findRichText: true),
        findsOneWidget,
      );
      placed.hold = true;
      await tap('STILT');
      await tester.pump(const Duration(milliseconds: 60));
      expect(placed.regions, 2);
      expect(original.regions, 1);
      expect(original.cancelled, 0);
      await tap('Cancel');
      expect(placed.cancelled, 1);
      expect(original.cancelled, 1);
      expect(desk.pack.read('regions/starter.json')['objects'], isNull);
      await desk.close();
    },
  );

  testWidgets('settings with a few values are picked without leaving the placement', (WidgetTester tester) async {
    final (Desk desk, _Host host) = await _open(tester);
    for (final String name in <String>['Place', 'Starter']) {
      await desk.press(name);
    }
    final _Terrain placed = host.workers.last;
    for (final String name in <String>['#0', 'RANDOM', 'In caves', 'CEILING', 'STILT']) {
      await desk.press(name);
    }
    expect((placed.pack.read('regions/starter.json')['objects'] as List<dynamic>).single, allOf(
      containsPair('place', <Matcher>[endsWith('#0')]),
      containsPair('mirror', 'RANDOM'),
      containsPair('caveAnchorMode', 'CEILING'),
      containsPair('mode', 'STILT'),
    ));
    await desk.close();
  });
}
