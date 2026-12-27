import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio_desktop/native_columns.dart';
import 'package:iris_studio_desktop/paint_pool.dart';
import 'package:iris_studio_desktop/region_isolate.dart';

import '../../app/test/region_parts.dart';
import '../../app/test/render_scene.dart';

const String _dirt = 'minecraft:dirt', _stone = 'minecraft:stone', _air = 'minecraft:air';

/// Stone with a gap that is another one in every column.
Uint8List _part({int land = 0, int first = 0, int complete = 0}) => regionPart(32, -32, _stone,
    land: chunksFrom(first, land), complete: chunksFrom(first, complete), height: 64, others: const <String>[_air],
    runs: (int column) => <int>[0, 1 << 16 | 5 + column % 7, 20, 1 << 16 | 40]);

void _same(RegionStep a, RegionStep b, {bool caves = false}) {
  void volume(RegionVolume a, RegionVolume b) {
    expect((a.x, a.z, a.floor, a.height), (b.x, b.z, b.floor, b.height));
    expect(a.palette, b.palette);
    expect(a.runs, b.runs);
    expect(a.offsets, b.offsets);
  }

  expect((a.land, a.complete, a.estimated), (b.land, b.complete, b.estimated));
  volume(a.volume, b.volume);
  expect(a.volume.stages, b.volume.stages);
  expect(a.volume.prints, b.volume.prints);
  if (!caves) return;
  volume(a.volume.cavities, b.volume.cavities);
  expect(a.volume.cavities.hasOpenings, isTrue);
}

void main() {
  tearDown(() => PaintHost.current = null);
  RegionVolume earlier() => RegionVolume.read(filledRegion(32, -32, _dirt));

  test('a thread puts a region together as the interface would', () async {
    final RegionStream here = RegionStream(32, -32, behind: earlier());
    final RegionIsolate thread = RegionIsolate(32, -32, earlier());
    _same(await thread.add(_part(land: 40), caves: false), here.add(_part(land: 40)));
    final RegionVolume sketch = RegionStream(32, -32).add(_part(complete: 1024)).volume;
    _same(await thread.estimate(sketch, caves: true), here.estimate(sketch), caves: true);
    _same(await thread.add(_part(complete: 1024), caves: true), here.add(_part(complete: 1024)), caves: true);
    thread.close();
  });

  test('a thread knows which chunks an edit changed', () async {
    final RegionVolume before = earlier()..sign(ChunkPrint.estimate);
    final RegionVolume sketch = RegionStream(32, -32, behind: earlier()).add(regionPart(32, -32, _stone, complete: chunksFrom(0, 90))).volume;
    final RegionVolume edited = RegionVolume.arrays(32, -32, sketch.floor, sketch.height, sketch.palette, sketch.runs, sketch.offsets,
        stages: RegionVolume.staged(ChunkStage.estimate))
      ..sign(ChunkPrint.estimate);
    final RegionIsolate thread = RegionIsolate(32, -32, earlier());
    final RegionStep step = await thread.estimate(edited, before: before.prints, caves: false);
    _same(step, RegionStream(32, -32, behind: earlier()).estimate(edited, before: before.prints));
    expect(step.volume.stages!.where((int stage) => stage == ChunkStage.estimate.index), hasLength(90));
    thread.close();
  });

  test('a thread joins the fences, and the interface only takes them over', () async {
    final Uint8List part = regionPart(32, -32, _stone, complete: chunksFrom(0, 1024), height: 64,
        others: const <String>[_air, 'minecraft:oak_fence', 'minecraft:poppy'],
        runs: (int column) => <int>[0, (column % 3 == 0 ? 3 : 2) << 16 | 20, 1 << 16 | 22]);
    final RegionIsolate thread = RegionIsolate(32, -32, null);
    final RegionVolume volume = (await thread.add(part, caves: false)).volume;
    final RegionVolume here = RegionStream(32, -32).add(part).volume.joined, joined = volume.joined;
    expect(joined.palette, here.palette);
    expect(joined.palette, contains(contains('east=true')));
    expect(joined.runs, here.runs);
    expect(joined.offsets, here.offsets);
    expect(joined.roots, here.roots);
    expect(joined.plain, same(volume));
    final Uint32List runs = joined.runs;
    NativeColumns.of(joined);
    expect(joined.runs, same(runs));
    thread.close();
    final RegionIsolate other = RegionIsolate(32, -32, null);
    final RegionVolume bare = (await other.add(_part(complete: 1024), caves: false)).volume;
    expect(bare.joined, same(bare));
    other.close();
  });

  test('a broken part fails alone', () async {
    final RegionIsolate thread = RegionIsolate(32, -32, null);
    await expectLater(thread.add(Uint8List(0), caves: false), throwsFormatException);
    expect((await thread.add(_part(land: 1), caves: false)).land, 1);
    thread.close();
  });

  test('the last picture brings its caves without being asked', () async {
    final RegionIsolate thread = RegionIsolate(32, -32, null);
    final RegionVolume volume = (await thread.add(_part(complete: 1024), caves: false)).volume;
    thread.close();
    final Uint32List runs = volume.cavities.runs;
    NativeColumns.of(volume.cavities);
    expect(volume.cavities.runs, same(runs));
  });

  test('closing answers what was asked before', () async {
    final RegionIsolate thread = RegionIsolate(32, -32, null);
    final Future<RegionStep> step = thread.add(_part(complete: 1024), caves: true);
    thread.close();
    final RegionStep done = await step;
    expect(done.complete, 1024);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(done.volume.block(17, 33, 25), _stone);
    RegionIsolate(0, 0, null).close();
  });

  test('threads paint its pictures without another copy', () async {
    final RegionIsolate thread = RegionIsolate(32, -32, null);
    final RegionVolume volume = (await thread.add(_part(complete: 1024), caves: true)).volume;
    thread.close();
    for (final RegionVolume area in <RegionVolume>[volume, volume.cavities]) {
      final Uint32List runs = area.runs, offsets = area.offsets;
      PaintHost.current = PaintPool(2);
      final RegionRenderer region = area.renderer(sceneAtlas())..hold();
      PaintHost.current = null;
      expect(area.runs, same(runs));
      expect(area.offsets, same(offsets));
      expect((await RegionOrbit(region).finish(() => true))!.rgba, RegionOrbit(area.renderer(sceneAtlas())).render().rgba);
      region.release();
    }
  });
}
