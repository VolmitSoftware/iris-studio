import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/block_file_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';

import '../../app/test/smooth_iris.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

/// Keeps what Studio saves, in the order in which it does.
class _Host extends DeskHost {
  final List<(String, Uint8List)> files = <(String, Uint8List)>[];

  @override
  Future<bool> save(String name, Uint8List data) async {
    files.add((name, data));
    return true;
  }

  @override
  Future<Uint8List> writeBlocks(RegionVolume area, SliceBox box, BlockFormat format) async => packBlocks(area.cut(box), format);

  @override
  Sketches createSketches() => _Sketches();

  bool answers = true;

  @override
  void cancelLiveRegion() {}

  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async =>
      answers ? _land(x, z, chunks, 'minecraft:stone', closed: closed) : throw const FormatException('No answer.');

  bool closed = false;
}

class _Sketches extends LocalSketches {
  _Sketches() : super(() async => SmoothIris());
  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) => SketchJob<RegionSketch>(
      Future<RegionSketch>.value((volume: RegionVolume.read(_land(input.x, input.z, 32, 'minecraft:dirt')), pools: null, sampled: false, missing: const <String>[])), () {});
}

/// Land 20 blocks high in a world of 32, with a gap inside if it is [closed].
Uint8List _land(int x, int z, int chunks, String block, {bool closed = false}) {
  final BytesBuilder region = BytesBuilder()
    ..add((ByteData(24)
          ..setUint32(0, 0x49525331)
          ..setInt32(4, x)
          ..setInt32(8, z)
          ..setUint16(16, 32)
          ..setUint16(18, chunks)
          ..setUint32(20, 2))
        .buffer
        .asUint8List());
  for (final String name in <String>['minecraft:air', block]) {
    region.add(<int>[0, name.length, ...name.codeUnits]);
  }
  return (region
        ..add(Uint8List.sublistView(Uint32List.fromList(<int>[
          for (int i = 0; i < chunks * chunks * 256; i++) ...<int>[1 << 16, if (closed) ...<int>[6, 1 << 16 | 14], 20],
        ]))))
      .takeBytes();
}

final Uint8List _box = encodeFixedObject(3, 5, 3, <Voxel>[
  for (int x = -1; x < 2; x++)
    for (int y = -2; y < 3; y++)
      for (int z = -1; z < 2; z++) (x: x, y: y, z: z, block: y == 2 ? 'minecraft:oak_stairs[facing=west]' : 'minecraft:stone'),
]);

Pack _pack(Map<String, Object> files) {
  Pack pack = (Creation(Foundation.blank)
        ..key = 'fen'
        ..name = 'Fen')
      .build();
  files.forEach((String file, Object document) => pack = pack.write(file, document));
  return pack;
}

/// Opens the menu, and picks [kind] in it.
Future<void> _save(Desk desk, String kind) async {
  await desk.tap(desk.named('Download'));
  await desk.tap(desk.text(kind));
}

void main() {
  testWidgets('an object leaves as its own file until something is cut off', (WidgetTester tester) async {
    final _Host host = _Host();
    final Desk desk = Desk(tester, host: host);
    await desk.start(_pack(<String, Object>{'objects/camp/box.iob': _box}));
    await desk.design('objects/camp/box.iob');
    expect(desk.has('Save file'), isFalse);
    await desk.tap(desk.named('Download'));
    expect(desk.text('3 × 5 × 3 blocks'), findsNWidgets(3), reason: 'Beside the model it stands too.');
    await desk.tap(desk.text('Iris object'));
    await _save(desk, 'Picture');
    await _save(desk, 'Schematic');
    expect(host.files.map(((String, Uint8List) file) => file.$1), <String>['box-0.iob', 'box-0.png', 'box-0.schem']);
    expect(host.files.first.$2, _box);
    expect(host.files.last.$2.take(2), <int>[0x1f, 0x8b]);
    host.files.clear();

    tester.widget<Semantics>(desk.named('Object layer').first).properties.onDecrease!();
    await desk.settle();
    await desk.tap(desk.named('Download'));
    expect(desk.text('3 × 4 × 3 blocks'), findsNWidgets(2));
    await desk.tap(desk.text('Iris object'));
    final FixedObject cut = FixedObject.read(host.files.single.$2);
    expect((cut.width, cut.height, cut.depth), (3, 4, 3));
    expect(cut.model.voxels.map((Voxel block) => block.block).toSet(), <String>{'minecraft:stone'});
    await desk.close();
  });

  testWidgets('land of Iris and land of a sketch have different names', (WidgetTester tester) async {
    for (final (bool engine, String name) in <(bool, String)>[(true, 'r.0.0'), (false, 'r.0.0-sketch')]) {
      final _Host host = _Host();
      final Desk desk = Desk(tester, engine: engine, host: host);
      await desk.start(_pack(const <String, Object>{}));
      host.onKey!('5', false, false);
      await desk.settle();
      await tester.pump(const Duration(seconds: 2));
      await desk.tap(desk.named('Download'));
      expect(desk.text('512 × 32 × 512 blocks'), findsNWidgets(2));
      await desk.tap(desk.text('Schematic'));
      expect(host.files.single.$1, '$name.schem');
      expect(gzip.decode(host.files.single.$2).length, greaterThan(512 * 512 * 32));
      await _save(desk, 'Picture');
      expect(host.files.last.$1, 'r.0.0.png');
      await desk.close();
    }
  });

  testWidgets('land that Iris has not finished cannot be saved', (WidgetTester tester) async {
    final _Host host = _Host()..answers = false;
    final Desk desk = Desk(tester, host: host);
    await desk.start(_pack(const <String, Object>{}));
    host.onKey!('5', false, false);
    await desk.settle();
    await tester.pump(const Duration(seconds: 2));
    expect(desk.named('Z range'), findsOneWidget);
    expect(desk.named('Download'), findsNothing);
    await desk.close();
  });

  testWidgets('a view of openings only has a picture', (WidgetTester tester) async {
    final _Host host = _Host()..closed = true;
    final Desk desk = Desk(tester, host: host);
    await desk.start(_pack(const <String, Object>{}));
    host.onKey!('C', false, false);
    await desk.settle();
    await tester.pump(const Duration(seconds: 2));
    expect(desk.named('Download'), findsNothing);
    await desk.press('Save picture');
    expect(host.files.single.$1, 'r.0.0-caves.png');
    await desk.close();
  });
}
