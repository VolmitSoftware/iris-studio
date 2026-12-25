import 'dart:async';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_inputs.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/surface.dart' show TerrainLens;
import 'package:test/test.dart';

import 'region_parts.dart';
import 'smooth_iris.dart';

const String _dirt = 'minecraft:dirt', _stone = 'minecraft:stone', _air = 'minecraft:air';

class _Iris implements RegionWorker {
  final List<({Pack pack, int x, int z, RegionTake take, Completer<void> result})> calls =
      <({Pack pack, int x, int z, RegionTake take, Completer<void> result})>[];
  int cancelled = 0;
  @override
  bool get hasEngine => true;
  @override
  void cancelLiveRegion() => cancelled++;
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) {
    final Completer<void> result = Completer<void>();
    calls.add((pack: pack, x: x, z: z, take: take, result: result));
    return result.future;
  }

  /// Hands over the first [land] chunks without and the first [complete] ones with their content.
  Future<void> deliver(String block, {int first = 0, int land = 0, int complete = 0}) async {
    final ({Pack pack, int x, int z, RegionTake take, Completer<void> result}) call = calls.last;
    call.take(regionPart(call.x, call.z, block, land: chunksFrom(first, land), complete: chunksFrom(first, complete))).ignore();
    await pumpEventQueue();
  }

  Future<void> finish([String block = _stone, int first = 0]) async {
    await deliver(block, first: first, complete: 1024 - first);
    calls.last.result.complete();
    await pumpEventQueue();
  }
}

class _Offline implements RegionWorker {
  @override
  bool get hasEngine => false;
  @override
  void cancelLiveRegion() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Call = ({
  RegionInput input,
  SketchJob<RegionSketch> job,
  Completer<RegionSketch> result,
  void Function(RegionVolume land)? onLand,
});

class _Drawn extends LocalSketches {
  _Drawn(super.atlas);
  final List<_Call> calls = <_Call>[];
  int cancelled = 0;
  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) {
    final Completer<RegionSketch> result = Completer<RegionSketch>();
    final SketchJob<RegionSketch> job = SketchJob<RegionSketch>(result.future, () => cancelled++);
    calls.add((input: input, job: job, result: result, onLand: onLand));
    return job;
  }

  /// The first [chunks] are of [block] and the others of dirt.
  RegionVolume _drawn(RegionInput input, String block, int chunks, ChunkStage stage) {
    final RegionStream land = RegionStream(input.x, input.z);
    if (chunks < 1024) land.add(regionPart(input.x, input.z, _dirt, land: chunksFrom(chunks, 1024 - chunks)));
    final RegionVolume volume = land.add(regionPart(input.x, input.z, block, land: chunksFrom(0, chunks))).volume;
    return RegionVolume.arrays(volume.x, volume.z, volume.floor, volume.height, volume.palette, volume.runs, volume.offsets,
        stages: RegionVolume.staged(stage))
      ..sign(stage == ChunkStage.outline ? ChunkPrint.outline : ChunkPrint.estimate);
  }

  /// The outline that each sketch began with.
  final Map<Completer<RegionSketch>, RegionVolume> _begun = <Completer<RegionSketch>, RegionVolume>{};

  Future<void> begin([String block = _dirt, int chunks = 1024]) async {
    calls.last.onLand!(_begun[calls.last.result] = _drawn(calls.last.input, block, chunks, ChunkStage.outline));
    await pumpEventQueue();
  }

  /// What the next sketches read of their packs.
  bool readsAll = false;

  Future<void> finish([String block = _dirt, int chunks = 1024]) async {
    final _Call call = calls.last;
    final PackTrace reads = PackTrace(call.input.pack);
    if (readsAll) reads.useAll();
    call.job.inputs = reads.inputs;
    final RegionVolume volume = _drawn(call.input, block, chunks, ChunkStage.estimate);
    if (_begun[call.result] case final RegionVolume land?) volume.learn(land);
    call.result.complete((volume: volume, pools: null, sampled: false, missing: const <String>[]));
    await pumpEventQueue();
  }
}

void main() {
  final Pack pack = (Creation(Foundation.blank)
        ..key = 'live'
        ..name = 'Live')
      .build();
  late _Drawn sketches;
  late LiveRegion live;
  late int frames;
  setUp(() {
    frames = 0;
    sketches = _Drawn(() async => SmoothIris());
  });
  tearDown(() => live.dispose());

  /// How many of the 32 by 32 chunks are made of [block].
  int chunksOf(String block) {
    int count = 0;
    for (int x = 0; x < 512; x += 16) {
      for (int z = 0; z < 512; z += 16) {
        if (live.area!.block(x, z, 3) == block && live.area!.block(x + 15, z + 15, 3) == block) count++;
      }
    }
    return count;
  }

  group('with an engine', () {
    late _Iris iris;
    setUp(() {
      iris = _Iris();
      live = LiveRegion(iris, () => frames++, sketches);
    });

    /// Longer than an edit waits for the next one.
    Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 300));
    Json biome(String name) => pack.read('biomes/starter.json')..['name'] = name;
    Pack edited(String name) => pack.write('biomes/starter.json', biome(name));
    Future<void> open() async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await sketches.finish();
    }

    /// The land of every chunk and then its content. A region from the disk comes without the first.
    Future<void> generate([String block = _stone]) async {
      if (iris.calls.length < sketches.calls.length) await rest();
      await iris.deliver(block, land: 1024);
      await iris.finish(block);
    }

    test('chunks take the place of the estimate, first bare, then with their content', () async {
      live.follow(pack, 1, 0, 32);
      await pumpEventQueue();
      expect(live.area, isNull);
      expect(live.status, 'Loading terrain');
      expect(iris.calls, hasLength(1));
      await sketches.begin();
      expect(chunksOf(_dirt), 1024);
      expect(live.cavities, isNull);
      await sketches.finish();
      expect(live.cavities, isNotNull);
      expect((live.ready, live.exact, live.status), (false, false, 'Estimate · Loading terrain'));
      await iris.deliver(_stone, land: 64);
      expect((chunksOf(_stone), chunksOf(_dirt)), (64, 960));
      expect(live.status, 'Estimate · Terrain · 64 / 1,024 chunks');
      await iris.deliver(_stone, first: 64, land: 936);
      expect(live.status, 'Estimate · Terrain · 1,000 / 1,024 chunks');
      await iris.deliver(_stone, first: 1000, land: 24);
      expect((chunksOf(_stone), live.status), (1024, 'Details · 0 / 1,024 chunks'));
      await iris.deliver('minecraft:sand', complete: 2);
      expect((chunksOf('minecraft:sand'), chunksOf(_stone)), (2, 1022));
      expect((live.ready, live.status), (false, 'Details · 2 / 1,024 chunks'));
      await iris.finish('minecraft:sand', 2);
      expect(chunksOf('minecraft:sand'), 1024);
      expect(live.area!.palette, <String>['minecraft:sand']);
      expect((live.ready, live.exact, live.status), (true, true, '1,024 chunks'));
      expect(live.waterChanged, isTrue);
      expect(frames, 7);
    });

    test('a late estimate only fills what is missing', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await iris.deliver(_stone, land: 64);
      expect(chunksOf('minecraft:air'), 960);
      expect(live.status, 'Terrain · 64 / 1,024 chunks');
      await sketches.finish();
      expect((chunksOf(_stone), chunksOf(_dirt)), (64, 960));
      expect(live.status, 'Estimate · Terrain · 64 / 1,024 chunks');
    });

    test('another seed shows its estimate at once', () async {
      await open();
      await iris.finish();
      live.follow(pack, 2, 0, 0);
      expect(chunksOf(_stone), 1024);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      await sketches.begin('minecraft:sand');
      expect(chunksOf('minecraft:sand'), 1024);
      expect(live.status, 'Estimate · Loading terrain');
    });

    test('an edit shows at once where the estimate changed', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await sketches.finish();
      await generate();
      live.follow(edited('One'), 1, 0, 0);
      expect((live.ready, live.status), (false, 'Loading terrain'));
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      await sketches.begin(_air, 90);
      expect((chunksOf(_air), chunksOf(_stone)), (90, 934));
      expect(live.cavities, isNotNull);
      expect(live.status, 'Estimate · Loading terrain');
      await sketches.finish('minecraft:sand', 100);
      expect((chunksOf('minecraft:sand'), chunksOf(_stone)), (100, 924));
      expect(live.status, 'Estimate · Loading terrain');
      await rest();
      expect(iris.calls, hasLength(2));
      await iris.deliver('minecraft:gravel', land: 200);
      expect((chunksOf('minecraft:gravel'), chunksOf('minecraft:sand'), chunksOf(_stone)), (200, 0, 824));
      expect(live.status, 'Terrain · 200 / 1,024 chunks');
    });

    test('chunks that an edit leaves alone keep their blocks when the engine was faster than the estimate', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await iris.finish();
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      // The first sketch only shows what the land of the finished region looks like as an outline.
      expect(sketches.calls.last.input.pack, same(pack));
      expect(sketches.cancelled, 1);
      await sketches.begin();
      expect((sketches.calls.length, sketches.cancelled, chunksOf(_stone)), (3, 2, 1024));
      await sketches.begin(_air, 90);
      expect((chunksOf(_air), chunksOf(_stone)), (90, 934));
      expect(live.status, 'Estimate · Loading terrain');
      await sketches.finish('minecraft:sand', 90);
      expect((chunksOf('minecraft:sand'), chunksOf(_stone)), (90, 934));
      await rest();
      await iris.deliver('minecraft:gravel', land: 200);
      expect((chunksOf('minecraft:gravel'), chunksOf(_stone)), (90, 934));
      await iris.finish('minecraft:gravel');
      expect((chunksOf('minecraft:gravel'), live.exact), (1024, true));
    });

    test('an edit that changes no chunk leaves the picture as it is', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await iris.finish();
      // The estimate goes on for the next edit, but nobody sees it.
      final RegionVolume? shown = live.area;
      await sketches.finish();
      expect(live.area, same(shown));
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      await sketches.begin();
      await sketches.finish();
      expect(chunksOf(_stone), 1024);
      expect(live.status, 'Loading terrain');
    });

    test('without an estimate of the land before, the edit only replaces what its outline changed', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await iris.finish();
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      await sketches.begin(_air, 90);
      await sketches.finish('minecraft:sand');
      expect((chunksOf('minecraft:sand'), chunksOf(_stone)), (90, 934));
    });

    test('a second edit is compared with what its chunks still show', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await generate();
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin(_air, 90);
      await generate('minecraft:gravel');
      // Back to the first land, whose finished region has been left behind.
      live.follow(edited('Two'), 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      expect((chunksOf(_dirt), chunksOf('minecraft:gravel')), (90, 934));
    });

    test('an edit under the ground keeps the last caves until the next ones are there', () async {
      sketches.readsAll = true;
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      expect(live.cavities, isNull);
      await sketches.finish();
      await iris.finish();
      final RegionVolume caves = live.cavities!, fluids = live.caveFluids!;
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin(_air, 90);
      expect(chunksOf(_air), 90);
      expect(live.cavities, same(caves));
      expect(live.caveFluids, same(fluids));
      await sketches.finish('minecraft:sand', 90);
      expect(live.cavities, same(live.area!.cavities));
    });

    test('edits one after the other ask the engine once and keep the picture complete', () async {
      await open();
      await generate();
      live.follow(edited('One'), 1, 0, 0);
      await pumpEventQueue();
      live.follow(edited('Two'), 1, 0, 0);
      await rest();
      expect((iris.calls.length, iris.cancelled), (2, 0));
      expect(iris.calls.last.pack.read('biomes/starter.json')['name'], 'Two');
      await iris.deliver('minecraft:sand', land: 64);
      live.follow(edited('Three'), 1, 0, 0);
      expect((iris.cancelled, live.status, live.ready), (1, 'Loading terrain', false));
      expect(chunksOf('minecraft:sand') + chunksOf(_stone), 1024);
      await rest();
      await iris.deliver('minecraft:gravel', land: 64);
      expect((chunksOf('minecraft:gravel'), chunksOf(_stone)), (64, 960));
    });

    test('another project starts with its own estimate', () async {
      await open();
      await iris.finish();
      final Pack other = (Creation(Foundation.blank)
            ..key = 'other'
            ..name = 'Other')
          .build();
      live.follow(other, 1, 0, 0);
      await pumpEventQueue();
      await sketches.finish();
      expect(chunksOf(_dirt), 1024);
      expect(live.status, 'Estimate · Loading terrain');
    });

    test('a finished region never goes back to its estimate, which still tells what the next edit changes', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await iris.finish();
      expect(sketches.cancelled, 0);
      final RegionVolume shown = live.area!;
      await sketches.begin();
      expect(shown.knows(ChunkPrint.outline), isTrue);
      await sketches.finish();
      expect(shown.knows(ChunkPrint.estimate), isTrue);
      expect(live.area, same(shown));
      expect(live.exact, isTrue);
    });

    test('an estimate from before helps the next edit when the engine was faster than the outline', () async {
      final Pack one = edited('One');
      live.follow(one, 1, 0, 0);
      await pumpEventQueue();
      await sketches.finish();
      live.follow(pack, 1, 0, 0);
      await rest();
      await iris.finish();
      expect(live.exact, isTrue);
      live.follow(one, 1, 0, 0);
      await rest();
      expect(sketches.calls.last.input.pack, same(pack));
      await iris.finish('minecraft:gravel');
      final RegionVolume shown = live.area!;
      await sketches.begin();
      expect(live.area, same(shown));
      expect(shown.knows(ChunkPrint.estimate), isTrue);
    });

    test('bare land stays back while nobody knows whether the edit changed it', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      // A region from the disk comes without its bare land.
      await iris.finish();
      sketches.readsAll = true;
      live.follow(edited('One'), 1, 0, 0);
      await rest();
      await iris.deliver('minecraft:gravel', land: 200);
      expect((chunksOf(_stone), live.status), (1024, 'Terrain · 200 / 1,024 chunks'));
      await sketches.begin('minecraft:sand', 90);
      expect((chunksOf('minecraft:gravel'), chunksOf(_stone), live.status), (90, 934, 'Terrain · 200 / 1,024 chunks'));
    });

    test('a failed estimate does not stop the engine', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      sketches.calls.last.result.completeError(const FormatException('No sketch'));
      await pumpEventQueue();
      expect(live.error, isNull);
      await iris.deliver(_stone, land: 64);
      expect(live.error, isNull);
      expect(chunksOf(_stone), 64);
    });

    test('the estimate stays when the engine fails', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      iris.calls.last.result.completeError(const FormatException('Broken pack'));
      await pumpEventQueue();
      expect(live.error, contains('Broken pack'));
      await sketches.finish();
      expect(chunksOf(_dirt), 1024);
      expect(live.error, contains('Broken pack'));
      expect(live.ready, isFalse);
    });

    test('a region without all of its chunks is no region', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await iris.deliver(_stone, complete: 1000);
      iris.calls.last.result.complete();
      await pumpEventQueue();
      expect((live.ready, live.exact, live.status), (false, false, 'Update failed · Incomplete region'));
    });

    test('an estimate of an earlier edit is dropped', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      final Completer<RegionSketch> old = sketches.calls.last.result;
      live.follow(pack, 2, 0, 0, force: true);
      await pumpEventQueue();
      expect(sketches.cancelled, 1);
      expect(sketches.calls, hasLength(2));
      old.complete((volume: RegionVolume.read(filledRegion(0, 0, _dirt)), pools: null, sampled: false, missing: const <String>[]));
      await pumpEventQueue();
      expect(live.area, isNull);
    });

    test('returning to a finished region does not ask the engine again', () async {
      await open();
      await iris.finish();
      final RegionVolume? first = live.area;
      live.follow(pack, 1, 32, 0);
      await rest();
      expect(live.ready, isFalse);
      expect(iris.calls, hasLength(2));
      live.follow(pack, 1, 0, 0);
      expect(iris.cancelled, 1);
      expect(live.area, same(first));
      expect((live.exact, live.ready, live.status), (true, true, '1,024 chunks'));
      await rest();
      expect(iris.calls, hasLength(2));
      live.follow(pack, 1, 0, 0, force: true);
      expect(live.ready, isFalse);
    });

    test('another worker builds the region itself', () async {
      await open();
      await iris.finish();
      final _Iris second = _Iris();
      final LiveRegion editor = LiveRegion(second, () {}, sketches);
      addTearDown(editor.dispose);
      editor.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      expect(second.calls, hasLength(1));
      expect(editor.ready, isFalse);
    });

    test('leaving a region stops its chunks at once', () async {
      await open();
      final RegionTake take = iris.calls.single.take;
      live.follow(pack, 1, 32, 0);
      expect(iris.cancelled, 1);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      live.follow(pack, 1, 64, 0);
      await rest();
      expect((iris.cancelled, iris.calls.length, iris.calls.last.x), (1, 2, 64));
      await take(regionPart(0, 0, _stone, land: chunksFrom(0, 64)));
      expect(live.area, isNull);
      live.dispose();
      expect(iris.cancelled, 2);
    });

    test('an edit outside the estimate replaces the last region chunk by chunk', () async {
      await open();
      await generate();
      live.follow(pack.write('structures/new.json', <String, Object>{}), 1, 0, 0);
      expect(chunksOf(_stone), 1024);
      expect(live.ready, isFalse);
      await rest();
      expect(sketches.calls, hasLength(1));
      await iris.deliver('minecraft:sand', land: 64);
      expect((chunksOf('minecraft:sand'), chunksOf(_stone)), (64, 960));
      expect(live.status, 'Terrain · 64 / 1,024 chunks');
    });

    test('an edit that places no blocks keeps the finished region', () async {
      await open();
      await iris.finish();
      final RegionVolume? first = live.area;
      final Pack looted = pack.write('loot/chest.json', <String, Object>{'name': 'Chest'});
      live.follow(looted, 1, 0, 0);
      expect(live.ready, isTrue);
      expect(live.area, same(first));
      expect(live.input!.pack, same(looted));
      expect(iris.calls, hasLength(1));
      live.follow(looted.write('biomes/starter.json', biome('Other')), 1, 0, 0);
      expect(live.ready, isFalse);
    });
  });

  group('without an engine', () {
    setUp(() => live = LiveRegion(_Offline(), () => frames++, sketches));

    test('the first look at a region shows before its caves and objects', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      expect(chunksOf(_dirt), 1024);
      expect(live.ready, isFalse);
      expect(live.cavities, isNull);
      expect(live.status, 'Estimate · Loading terrain');
      await sketches.finish(_stone);
      expect(chunksOf(_stone), 1024);
      expect(live.ready, isTrue);
      expect(live.cavities, isNotNull);
      expect(live.status, 'Estimate');
    });

    test('an edit shows its outline where the land changed, then the whole region', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      await sketches.finish();
      live.follow(pack, 1, 0, 0, force: true);
      await pumpEventQueue();
      expect(chunksOf(_dirt), 1024);
      await sketches.begin(_stone, 40);
      expect((chunksOf(_stone), chunksOf(_dirt)), (40, 984));
      expect((live.ready, live.status), (false, 'Estimate · Loading terrain'));
      await sketches.finish(_stone);
      expect(chunksOf(_stone), 1024);
      expect(live.ready, isTrue);
    });

    test('the next region and another seed start without a pause', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.finish();
      live.follow(pack, 1, 32, 0);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(2));
      live.follow(pack, 2, 32, 0);
      await pumpEventQueue();
      expect(sketches.calls, hasLength(3));
    });

    test('a region that rests keeps its cameras and their zoom', () async {
      live.follow(pack, 1, 0, 0);
      await pumpEventQueue();
      await sketches.begin();
      final SliceCamera land = SliceCamera.read(<String, Object?>{
        'x': 0, 'z': 0, 'yaw': 1, 'pitch': .5, 'axis': 'Y', 'section': false, 'level': null,
        'bounds': live.area!.limits.coordinates, 'limits': live.area!.limits.coordinates,
      })!;
      live.terrainSlice = land;
      live.lenses['land'] = TerrainLens()..keep(800, 600, 4, -1200, -700);
      final LiveRegion rested = live.rested();
      live.dispose();
      live = rested;
      expect((live.input, live.area, live.ready), (null, null, false));
      expect(live.terrainSlice, same(land));
      expect((live.lenses['land']!.zoom, live.lenses['land']!.shift(800, 600)), (4, (-1200, -700)));
    });
  });
}
