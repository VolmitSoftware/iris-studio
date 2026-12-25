import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_scene.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/resources.dart' show loadKey;
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio_desktop/sketch_isolate.dart';

import '../../app/test/object_fixture.dart';
import '../../app/test/smooth_iris.dart';
import '../../app/test/water_fixture.dart';
import 'smooth_maps.dart';

/// Leaves the first request without an answer.
class _SlowWorlds extends SmoothWorlds {
  final Completer<Completer<String?>> asked = Completer<Completer<String?>>();
  final Completer<void> forgotten = Completer<void>();
  @override
  Future<String?> maps(int pack, Uint8List request) {
    final Completer<String?> answer = Completer<String?>();
    asked.complete(answer);
    return answer.future;
  }

  @override
  void forget(Iterable<int> packs) => forgotten.complete();
}

void main() {
  final LocalSketches local = smoothSketches();
  late SmoothWorlds worlds;
  late RemoteSketches remote;
  int refused = 0;
  setUp(() {
    worlds = SmoothWorlds();
    remote = RemoteSketches(smoothSketches(), () => SketchThread(sketchIsolate(worlds), onRefused: () => refused++));
  });
  tearDown(() {
    remote.stop();
    expect(refused, 0);
  });

  test('a region from an isolate matches the one drawn on the page', () async {
    final Pack pack = mixedWaterPack();
    final RegionInput input = (pack: pack, seed: 1337, x: 0, z: 0);
    final RegionSketch a = await remote.region(input).result, b = await local.region(input).result;
    expect(a.volume.runs, b.volume.runs);
    expect(a.volume.offsets, b.volume.offsets);
    expect(a.volume.palette, b.volume.palette);
    expect(a.pools?.columns, b.pools?.columns);
  });

  test('maps from an isolate match those drawn on the page', () async {
    final Pack pack = mixedWaterPack();
    for (final MapRequest request in const <MapRequest>[
      MapRequest('RIVER', size: 48, scale: 1),
      MapRequest('BIOME', size: 32, scale: 8),
      MapRequest('BIOME', size: 32, scale: 256),
    ]) {
      final WorldMap map = await remote.map(pack, 1337, request).result;
      final WorldMap page = await local.map(pack, 1337, request).result;
      expect(map.image.pixels().rgba, page.image.pixels().rgba);
      expect(map.shares.map((Share e) => (e.subject.path, e.fraction)),
          page.shares.map((Share e) => (e.subject.path, e.fraction)));
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('unsaved edits and colors reach the isolate', () async {
    final Pack pack = mixedWaterPack();
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    final Json edited = pack.read(field)..['zoom'] = 3.5;
    final NoiseRequest request = NoiseRequest(field, size: 48);
    final SketchJob<NoiseGrid> job = remote.noise(pack, 7, request, override: edited);
    final NoiseGrid grid = await job.result;
    expect(grid.data, (await local.noise(pack, 7, request, override: edited).result).data);
    expect(job.inputs, isNotNull);
    final NoiseLook look = (colours: NoiseColours.values.first, fit: true, relief: true, turn: 1, elevation: 1);
    final Pixels shade = await remote.shade(grid, look).result;
    expect(shade.rgba, (await local.shade(grid, look).result).rgba);
  });

  test('caves from an isolate keep their cells', () async {
    final Pack pack = create();
    final Json doc = <String, dynamic>{...caveTemplates['Pillar halls']!, 'biome': 'deep'};
    const CavePosition at = CavePosition('caves/a.json', x: 3, y: -20, z: 9, offset: 4);
    final CaveVolume a = await remote.cave(pack, 5, at, doc).result;
    final CaveVolume b = await local.cave(pack, 5, at, doc).result;
    expect(a.cells, b.cells);
    expect(a.labels, b.labels);
    expect(a.biomes, b.biomes);
    final String region = loadKey(pack.files.keys.firstWhere((String path) => path.startsWith('regions/')));
    for (final (CaveVolume? shape, CaveHome? home) in <(CaveVolume?, CaveHome?)>[
      (a, null),
      (null, (biome: 'deep', region: region)),
    ]) {
      final CaveScene dressed = await remote.dress(pack, 5, shape, home: home).result;
      final CaveScene drawn = await local.dress(pack, 5, shape, home: home).result;
      expect(dressed.open, isTrue);
      expect(dressed.palette, drawn.palette);
      expect(dressed.blocks, drawn.blocks);
    }
  });

  test('an isolate reports a broken file and goes on', () async {
    final Pack pack = create();
    await expectLater(remote.noise(pack, 1, const NoiseRequest('generators/missing.json', size: 16)).result,
        throwsA(isA<NoiseProblem>().having((NoiseProblem it) => it.file, 'file', 'generators/missing.json')));
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    expect((await remote.noise(pack, 1, NoiseRequest(field, size: 16)).result).size, 16);
  });

  test('an isolate goes on when the process of Iris ends', () async {
    final Pack pack = create();
    const MapRequest request = MapRequest('HEIGHT', size: 64, scale: 8, water: false);
    await remote.map(pack, 3, request).result;
    worlds.iris.end();
    final MapRequest next = MapRequest('HEIGHT', x: 4096, size: 64, scale: 8, water: false);
    expect((await remote.map(pack, 3, next).result).heights, (await local.map(pack, 3, next).result).heights);
  });

  test('a stopped isolate frees its packs', () async {
    final Pack pack = create();
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    await remote.noise(pack, 1, NoiseRequest(field, size: 16)).result;
    expect(worlds.iris.packs, 1);
    remote.stop();
    await pumpEventQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(worlds.iris.packs, 0);
  });

  test('an isolate that waits for Iris ends with its answer and leaves the page running', () async {
    final Pack pack = create();
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    for (int i = 0; i < 8; i++) {
      final _SlowWorlds slow = _SlowWorlds();
      final RemoteSketches sketches = RemoteSketches(smoothSketches(), () => SketchThread(sketchIsolate(slow)));
      final Future<NoiseGrid> grid = sketches.noise(pack, 1, NoiseRequest(field, size: 16)).result;
      final Completer<String?> answer = await slow.asked.future;
      expect(grid, throwsA(isA<SketchCancelled>()));
      sketches.stop();
      await pumpEventQueue();
      expect(slow.forgotten.isCompleted, isFalse);
      answer.complete();
      await slow.forgotten.future.timeout(const Duration(seconds: 20));
    }
  });

  test('closing a busy isolate ends its job', () async {
    final Completer<void> open = Completer<void>();
    int broken = 0, answers = 0;
    final SketchPort port = (await sketchIsolate(SmoothWorlds())((String op, int id, Parcel parcel) {
      answers++;
      if (!open.isCompleted) open.complete();
    }, () => broken++))!;
    port.post('start', 0, const Parcel(<String, dynamic>{}));
    await open.future;
    port
      ..post('ping', 1, const Parcel(<String, dynamic>{}))
      ..close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((answers, broken), (1, 0));
  });

  test('closing an isolate that waits for Iris leaves the page free', () async {
    for (int i = 0; i < 20; i++) {
      final _LateWorlds late = _LateWorlds();
      int broken = 0;
      final RemoteSketches sketches =
          RemoteSketches(smoothSketches(), () => SketchThread(sketchIsolate(late), onRefused: () => broken++));
      final Future<void> map = expectLater(
          sketches.map(create(), 3, const MapRequest('HEIGHT', size: 16, scale: 8, water: false)).result,
          throwsA(isA<SketchCancelled>()));
      await late.asked.future;
      sketches.stop();
      await map;
      late.answer.complete();
      await late.forgotten.future;
      expect(broken, 0);
    }
  });

  test('an isolate that waits for a slow Iris is not taken for broken', () async {
    final _LateWorlds late = _LateWorlds();
    const Duration beat = Duration(milliseconds: 250);
    int opened = 0;
    final RemoteSketches sketches = RemoteSketches(smoothSketches(), () => SketchThread((SketchPost receive, void Function() broken) {
      opened++;
      return sketchIsolate(late, sign: beat)(receive, broken);
    }, beat: beat, onRefused: () => refused++));
    const MapRequest request = MapRequest('HEIGHT', size: 16, scale: 8, water: false);
    final Future<WorldMap> map = sketches.map(create(), 3, request).result;
    await late.asked.future;
    final int before = opened;
    await Future<void>.delayed(beat * 10);
    late.answer.complete();
    expect((await map).heights, (await local.map(create(), 3, request).result).heights);
    expect(opened, before);
    sketches.stop();
  });

  test('an Iris that never answers ends the job', () async {
    final _LateWorlds late = _LateWorlds();
    const Duration beat = Duration(milliseconds: 250);
    final RemoteSketches sketches = RemoteSketches(smoothSketches(),
        () => SketchThread(sketchIsolate(late, sign: beat, patience: beat * 4), beat: beat, onRefused: () => refused++));
    await expectLater(sketches.map(create(), 3, const MapRequest('HEIGHT', size: 16, scale: 8, water: false)).result,
        throwsA(isA<SketchStopped>()));
    late.answer.complete();
    sketches.stop();
  });
}

/// Answers once the test allows it.
class _LateWorlds extends SmoothWorlds {
  final Completer<void> asked = Completer<void>(), answer = Completer<void>(), forgotten = Completer<void>();

  @override
  Future<String?> maps(int pack, Uint8List line) async {
    if (!asked.isCompleted) asked.complete();
    await answer.future;
    return super.maps(pack, line);
  }

  @override
  void forget(Iterable<int> packs) {
    super.forget(packs);
    if (!forgotten.isCompleted) forgotten.complete();
  }
}
