import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_geography.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

class _Worker implements MapWorker, RegionWorker {
  @override
  bool hasEngine = true;
  int closed = 0;
  final calls =
      <
        ({Pack source, int seed, MapRequest grid, Completer<WorldMap> result})
      >[];
  @override
  void cancel() => closed++;
  @override
  void cancelLiveRegion() => cancel();
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) =>
      throw StateError('Unexpected native terrain');
  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    final result = Completer<WorldMap>();
    calls.add((source: pack, seed: seed, grid: request, result: result));
    return result.future;
  }

  WorldMap reply(int index, {bool complete = true}) {
    final call = calls[index];
    final frame = WorldMap(call.grid, Pixels(512, 512), ByteData(2 * 512 * 512), {
      0: const MapSubject(0, 0x3388bb, 'water/stream', 'Stream'),
    }, complete: complete);
    call.result.complete(frame);
    return frame;
  }
}

/// Finds land one square further east each time.
class _Isles extends LocalSketches {
  final List<(int, int, int)> asked = <(int, int, int)>[];
  Object? failure;
  _Isles() : super(() async => SmoothIris());

  @override
  SketchJob<(int, int)> nearestLand(Pack pack, int seed, int x, int z) {
    asked.add((seed, x, z));
    return SketchJob<(int, int)>(failure == null ? Future<(int, int)>.value((x + 1, z)) : Future<(int, int)>.error(failure!), () {});
  }
}

void main() {
  final pack =
      (Creation(Foundation.blank)
            ..key = 'water'
            ..name = 'Water')
          .build();
  const file = 'regions/starter.json';
  late _Worker worker;
  late LiveGeography preview;
  final LocalSketches sketches = smoothSketches();
  Future<void> pump() => Future<void>.delayed(Duration.zero);
  setUp(() {
    worker = _Worker();
    preview = LiveGeography(worker, file, -1, -33, sketches: sketches, delay: Duration.zero);
  });
  tearDown(() => preview.dispose());

  test(
    'biome materials, Rivers and 3D share the selected seed and region',
    () async {
      preview.dispose();
      preview = LiveGeography(
        worker,
        'biomes/starter.json',
        -1,
        -33,
        sketches: sketches,
        delay: Duration.zero,
      );
      preview.follow(pack, 7);
      expect(preview.in3D, isTrue);
      final terrain = preview.terrain.input!;
      expect((terrain.x, terrain.z), (-32, -64));
      expect(terrain.pack.read(pack.dimension)['focus'], 'starter');
      preview.select(GeographyLayer.layers);
      await pumpEventQueue();
      expect(preview.materialLayers!.voxels, isNotEmpty);
      expect(preview.availableLayers, isNot(contains(GeographyLayer.biomes)));
      preview.nextSeed();
      preview.select(GeographyLayer.rivers);
      await pump();
      expect(preview.materialLayers, isNull);
      final call = worker.calls.single;
      expect(call.source, same(terrain.pack));
      expect((call.grid.x, call.grid.z, call.seed), (-256, -768, 8));
      worker.reply(0);
      await pump();
      preview.select(GeographyLayer.terrain);
      expect(preview.terrain.input, (
        pack: terrain.pack,
        seed: 8,
        x: -32,
        z: -64,
      ));
      preview.select(GeographyLayer.layers);
      preview.follow(pack.remove('biomes/starter.json'), 7);
      expect(preview.materialLayers, isNull);
      expect(preview.error, contains('Missing preview resource'));
    },
  );
  group('a biome with 3D terrain', () {
    const String starter = 'biomes/starter.json';
    final Pack isles = pack.write(starter, <String, dynamic>{...pack.read(starter), 'terrain3D': <String, dynamic>{'amplitude': 40}});
    late _Isles sketches;
    LiveGeography open(String path) => LiveGeography(worker, path, -1, -33, sketches: sketches, delay: Duration.zero);
    (int, int, int)? shown() => switch (preview.terrain.input) {
          final input? => (input.seed, input.x, input.z),
          null => null,
        };
    setUp(() {
      preview.dispose();
      sketches = _Isles();
      preview = open(starter);
    });

    test('opens at the nearest region with land', () async {
      preview.follow(isles, 7);
      expect((preview.pending, preview.status, shown()), (true, 'Finding land', null));
      await pumpEventQueue();
      expect(sketches.asked, <(int, int, int)>[(7, -1, -2)]);
      expect((preview.rx, preview.rz), (0, -2));
      expect(shown(), (7, 0, -64));
    });

    test('stays where it is after an edit or a move, and looks again for another seed', () async {
      preview.follow(isles, 7);
      await pumpEventQueue();
      preview.follow(isles.write(starter, <String, dynamic>{...isles.read(starter), 'rarity': 2}), 7);
      preview.move(preview.grid.area(5, 5));
      await pumpEventQueue();
      expect(sketches.asked, hasLength(1));
      expect(shown(), (7, 160, 160));
      preview.nextSeed();
      await pumpEventQueue();
      preview.follow(isles, 20);
      await pumpEventQueue();
      expect(sketches.asked.skip(1), <(int, int, int)>[(8, 5, 5), (21, 6, 5)]);
      expect(shown(), (21, 224, 160));
    });

    test('takes a move during the search', () async {
      preview.follow(isles, 7);
      preview.move(preview.grid.area(5, 5));
      await pumpEventQueue();
      expect(shown(), (7, 160, 160));
    });

    test('opens at its place where the search fails', () async {
      sketches.failure = const FormatException('No noise');
      preview.follow(isles, 7);
      await pumpEventQueue();
      expect(shown(), (7, -32, -64));
    });

    test('is the only one that looks for land', () async {
      preview.follow(pack, 7);
      expect(shown(), (7, -32, -64));
      expect(sketches.asked, isEmpty);
    });
  });
  test('cave biomes open in a room, regions add a cave map', () async {
    preview.dispose();
    preview = LiveGeography(worker, 'biomes/starter.json', -1, -33, sketches: sketches, delay: Duration.zero);
    preview.follow(pack, 7, underground: true);
    expect(preview.layer, GeographyLayer.room);
    expect(preview.pending, isFalse);
    expect(worker.calls, isEmpty);
    preview.select(GeographyLayer.terrain);
    preview.follow(pack, 7, underground: true);
    expect(preview.layer, GeographyLayer.terrain);

    preview.dispose();
    preview = LiveGeography(worker, file, -1, -33, sketches: sketches, delay: Duration.zero);
    preview.follow(pack, 7);
    expect(preview.availableLayers, contains(GeographyLayer.caves));
    expect(preview.availableLayers, isNot(contains(GeographyLayer.room)));
    preview.select(GeographyLayer.caves);
    await pump();
    expect(worker.calls.last.grid.layer, 'CAVE_LAND');
  });
  test('switching between biome and region retains the map and ignores stale water', () async {
    preview.dispose();
    preview = LiveGeography(
      worker,
      'biomes/starter.json',
      -1,
      1,
      sketches: sketches,
      delay: Duration.zero,
    );
    preview.follow(pack, 13);
    preview.select(GeographyLayer.rivers);
    await pump();
    preview.follow(pack, 13, region: file);
    await pump();
    final context = worker.calls.last;
    expect(context.source.read(pack.dimension)['focusRegion'], 'starter');
    expect(context.source.read(pack.dimension)['focus'], isNull);
    expect(context.grid.matches(worker.calls.first.grid), isTrue);
    final frame = worker.reply(1);
    await pump();
    worker.reply(0);
    await pump();
    expect(preview.frame, same(frame));
    expect(preview.availableLayers, contains(GeographyLayer.biomes));
    preview.select(GeographyLayer.biomes);
    preview.follow(pack, 13);
    expect(preview.in3D, isTrue);
    expect(
      preview.terrain.input!.pack.read(pack.dimension)['focus'],
      'starter',
    );
    expect(pack.read(pack.dimension)['focus'], isNull);
  });
  test(
    'pan and layer changes ignore old results and use one focused source',
    () async {
      preview.follow(pack, 1337);
      await pump();
      expect(preview.area, (x: -256, z: -768, span: 2048.0));
      final source = worker.calls.single.source;
      expect(source.read(source.dimension)['focusRegion'], 'starter');
      preview.move((x: 0, z: 0, span: 32768));
      preview.select(GeographyLayer.rivers);
      await pump();
      final call = worker.calls.last;
      expect(call.source, same(source));
      expect(
        (call.grid.layer, call.grid.scale, call.grid.water),
        ('RIVER', 16.0, true),
      );
      final frame = worker.reply(1);
      await pump();
      worker.calls.first.result.completeError(StateError('stale error'));
      await pump();
      expect(preview.frame, same(frame));
      expect(preview.error, isNull);
      preview.select(GeographyLayer.rivers);
      preview.follow(pack, 1337);
      await pump();
      expect(worker.calls, hasLength(2));
      preview.move((x: 1048, z: -518, span: 512));
      expect(preview.target(null), (2, -2));
      expect(preview.target(const MapBounds(255, 255, 256, 256)), (-1, -1));
      preview.select(
        GeographyLayer.terrain,
        selection: const MapBounds(255, 255, 256, 256),
      );
      expect(preview.area, (x: -256, z: -256, span: 512.0));
      expect(preview.terrain.input!.pack, same(source));
      preview.select(GeographyLayer.rivers);
      await pump();
      expect(worker.calls.last.grid.scale, 1);
      expect(worker.calls.last.grid.x, -256);
      expect(worker.closed, 1);
    },
  );
  test(
    'an unfinished map continues by itself and a deleted resource rejects late results',
    () async {
      preview.follow(pack, 7);
      await pump();
      final WorldMap part = worker.reply(0, complete: false);
      await pump();
      expect(preview.frame, same(part));
      expect(preview.pending, isTrue);
      expect(worker.calls, hasLength(2));
      preview.follow(pack.remove(file), 7);
      worker.reply(1);
      await pump();
      expect(preview.error, contains('Missing preview resource'));
      expect(preview.frame, isNull);
      preview.follow(pack, 7);
      await pump();
      worker.reply(2);
      await pump();
      expect(preview.frame!.complete, isTrue);
      expect(preview.error, isNull);
    },
  );
  test(
    'changing seed during a progressive frame stops the old poll loop',
    () async {
      preview.follow(pack, 11);
      preview.select(GeographyLayer.rivers);
      await pump();
      final frame = worker.reply(0, complete: false);
      await pump();
      expect(preview.frame, same(frame));
      expect(preview.pending, isTrue);
      preview.nextSeed();
      worker.reply(1, complete: false);
      await pump();
      expect(worker.calls.map((c) => c.seed), [11, 11, 12]);
      final current = worker.reply(2);
      await pump();
      expect(preview.frame, same(current));
      expect(preview.pending, isFalse);
    },
  );
  test(
    'offline previews report estimates and keep negative world coordinates',
    () async {
      worker.hasEngine = false;
      preview.follow(pack, 19);
      preview.select(GeographyLayer.rivers);
      while (preview.pending) {
        await pump();
      }
      expect(preview.frame!.exact, isFalse);
      expect(preview.frame!.regionAt(null), (-1, -2));
      expect(preview.frame!.shares, isEmpty);
      expect(worker.calls, isEmpty);
    },
  );
}
