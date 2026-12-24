import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

class _Terrain implements RegionWorker {
  int groups = 0, cancelled = 0;
  late Pack pack;
  @override
  bool get hasEngine => true;
  @override
  void cancelLiveRegion() => cancelled++;

  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) async {
    groups++;
    this.pack = pack;
    expect(chunks, 8);
    final doc = pack.read('regions/starter.json');
    final placed = doc['objects'] != null;
    final block = placed ? 'minecraft:gold_block' : 'minecraft:stone';
    // A single run from the floor to the roof for each column.
    final data = ByteData(26 + block.length + chunks * chunks * 256 * 4)
      ..setUint32(0, 0x49525331)
      ..setInt32(4, x)
      ..setInt32(8, z)
      ..setUint16(16, 16)
      ..setUint16(18, chunks)
      ..setUint32(20, 1)
      ..setUint16(24, block.length);
    return data.buffer.asUint8List()..setAll(26, block.codeUnits);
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
    'Placement compares independent complete regions, retains the original, and cancels both',
    (tester) async {
      final (Desk desk, _Host host) = await _open(tester);
      Future<void> tap(String name) => desk.press(name);

      await tap('Placement');
      await tap('Place object');
      await tap('Starter');
      final placed = host.workers.last;
      expect(placed.groups, 16);
      await tap('Original');
      final original = host.workers.last;
      expect(original, isNot(same(placed)));
      expect(original.groups, 16);
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        find.textContaining('4194304 changed blocks', findRichText: true),
        findsOneWidget,
      );
      await tap('STILT');
      await tester.pump(const Duration(milliseconds: 60));
      expect(placed.groups, 32);
      expect(original.groups, 16);
      expect(original.cancelled, 0);
      await tap('Cancel');
      expect(placed.cancelled, 2);
      expect(original.cancelled, 1);
      expect(desk.pack.read('regions/starter.json')['objects'], isNull);
      await desk.close();
    },
  );

  testWidgets('settings with a few values are picked without leaving the placement', (WidgetTester tester) async {
    final (Desk desk, _Host host) = await _open(tester);
    for (final String name in <String>['Placement', 'Place object', 'Starter']) {
      await desk.press(name);
    }
    final _Terrain placed = host.workers.last;
    for (final String name in <String>['RANDOM', 'In caves', 'CEILING', 'STILT']) {
      await desk.press(name);
    }
    expect((placed.pack.read('regions/starter.json')['objects'] as List<dynamic>).single, allOf(
      containsPair('mirror', 'RANDOM'),
      containsPair('caveAnchorMode', 'CEILING'),
      containsPair('mode', 'STILT'),
    ));
    await desk.close();
  });
}
