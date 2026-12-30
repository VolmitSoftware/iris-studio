import 'dart:async';
import 'dart:typed_data';

import 'atlas.dart' show Atlas, Json;
import 'block_request.dart';
import 'cave_scene.dart';
import 'cave_spot.dart';
import 'cave_water.dart';
import 'caves.dart';
import 'geography.dart' show biomeSketch;
import 'host.dart';
import 'iris_noise.dart';
import 'land_map.dart';
import 'land_source.dart';
import 'leaf_fix.dart' show LeafFix;
import 'live_region.dart';
import 'map_drawing.dart';
import 'materials.dart' show PaletteSample;
// Workers do this, so the page only loads the code where none starts.
import 'noise_meter.dart' deferred as costing show measureCosts;
import 'noise_meter.dart' show CostRequest, OnCost;
import 'noise_graph.dart';
import 'noise_grid.dart';
import 'object_build.dart' show ObjectBuild;
// Workers do this, so the page only loads the code where none starts.
import 'leaf_fix.dart' deferred as leaf_fix show fixLeaves, leafSeed;
import 'object_build.dart' deferred as builds show readBuild;
import 'object_jobs.dart' deferred as schematics show objectSchematic;
import 'object_jobs.dart' show growVariant, objectImage;
import 'pack.dart';
import 'pack_noise.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'region_steps.dart';
import 'schema.dart' show Schemas;
import 'sketch_codec.dart' show Parcel;
import 'region_grid.dart';
import 'shaped_ground.dart' show shapedTerrain, squareWithLand;
import 'terrain_grid.dart';
import 'turn.dart';

/// [missing] is what the ground leaves out.
typedef RegionSketch = ({RegionVolume volume, CaveWater? pools, bool sampled, List<String> missing});
typedef NoiseLook = ({NoiseColours colours, bool fit, bool relief, int turn, double elevation});

/// Block models a job needs, by pack path. Missing files are left out.
typedef ModelSource = Future<Map<String, Uint8List>> Function(Set<String> paths);

/// Loads the noise code of Iris. Fails with AssetsUnavailable.
typedef OpenNoise = Future<IrisNoise> Function();

class SketchCancelled implements Exception {
  const SketchCancelled();
  @override
  String toString() => 'Sketch cancelled';
}

/// A thread died twice under the same job.
class SketchStopped implements Exception {
  const SketchStopped();
  @override
  String toString() => 'The sketch stopped. Change a setting or reload the page.';
}

/// [result] fails with [SketchCancelled] once [cancel] has run.
class SketchJob<T> {
  final Future<T> result;
  final void Function() cancel;

  /// Known once [result] is. Without it the result fits only its own [Pack].
  PreviewInputs? inputs;
  SketchJob(this.result, this.cancel);

  /// One job that is done once [parts] are. The first one that fails stops the others.
  static SketchJob<T> all<P, T>(List<SketchJob<P>> parts, T Function(List<P> results) join) {
    void cancel() {
      for (final SketchJob<P> part in parts) {
        part.cancel();
      }
    }

    late final SketchJob<T> whole;
    Future<T> run() async {
      try {
        final List<P> results = await Future.wait(<Future<P>>[for (final SketchJob<P> part in parts) part.result], eagerError: true);
        whole.inputs = parts.first.inputs;
        return join(results);
      } catch (_) {
        cancel();
        rethrow;
      }
    }

    return whole = SketchJob<T>(run(), cancel);
  }

  SketchJob<R> map<R>(R Function(T value) change) =>
      SketchJob.all(<SketchJob<T>>[this], (List<T> values) => change(values.single));
}

/// The jobs that one result needs after each other.
class SketchSteps {
  final PackTrace? _reads;
  SketchJob<Object?>? _step;
  bool _active = true;
  SketchSteps._(this._reads);

  /// Stops at the step that runs when the job is cancelled. [reads] is what
  /// [body] reads besides its steps.
  static SketchJob<T> job<T>(Future<T> Function(SketchSteps steps) body, {PackTrace? reads}) {
    final SketchSteps steps = SketchSteps._(reads);
    late final SketchJob<T> whole;
    Future<T> run() async {
      await steps.turn();
      final T value = await body(steps);
      steps._check();
      whole.inputs = reads?.inputs;
      return value;
    }

    return whole = SketchJob<T>(run(), () {
      steps._active = false;
      steps._step?.cancel();
    });
  }

  void _check() {
    if (!_active) throw const SketchCancelled();
  }

  Future<R> call<R>(SketchJob<R> job) async {
    _step = job;
    final R value;
    try {
      value = await job.result;
    } catch (_) {
      _reads?.useAll();
      rethrow;
    }
    _check();
    if (job.inputs case final PreviewInputs inputs?) _reads?.absorb(inputs);
    return value;
  }

  /// Lets the page draw before longer work on its thread.
  Future<void> turn() async {
    await nextTurn();
    _check();
  }
}

/// Draws the newest input. Inputs replaced while a job runs are skipped, but
/// that job still shows, so a moving slider keeps drawing frames.
class LatestSketch<T> {
  SketchJob<T>? _job;
  Future<void> Function()? _next;
  bool _closed = false;

  /// What the newest result was made from.
  PreviewInputs? inputs;
  bool get busy => _job != null;

  void ask(SketchJob<T> Function() start, void Function(T) show, void Function(Object) fail) {
    _next = () async {
      final SketchJob<T> job = _job = start();
      try {
        final T value = await job.result;
        _job = null;
        inputs = job.inputs;
        if (!_closed) show(value);
      } on SketchCancelled {
        _job = null;
      } catch (error) {
        _job = null;
        if (!_closed) fail(error);
      }
    };
    if (_job == null) unawaited(_run());
  }

  Future<void> _run() async {
    while (_next != null && _job == null) {
      final Future<void> Function() next = _next!;
      _next = null;
      await next();
    }
  }

  void close() {
    _closed = true;
    _next = null;
    _job?.cancel();
  }
}

/// Every offline estimate. Hosts choose the thread it runs on.
abstract interface class Sketches {
  /// [onLand] gets the land as soon as it is known, still without caves,
  /// objects and islands.
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand});

  /// The numbers of the square with land nearest to [x], [z] in the [RegionGrid] of [pack].
  SketchJob<(int, int)> nearestLand(Pack pack, int seed, int x, int z);

  /// [onPart] gets the map again and again while it becomes finer.
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request, {CaveWater? pools, void Function(WorldMap part)? onPart});

  /// [solo] is the place of the only layer to sample. [override] stands in for the document.
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override});
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look);

  /// Measures the wanted noises one after the other, as [measureCosts] does. True once all are done.
  SketchJob<bool> costs(Pack pack, CostRequest request, OnCost onCost);
  SketchJob<BlockSketch> blocks(Pack pack, int seed, BlockRequest request);

  /// The cave [doc] alone under flat ground.
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc);

  /// The cave [doc] of [file] from above, where it shows well. Null for one without an opening.
  SketchJob<Pixels?> cavePicture(Pack pack, int seed, String file, Json doc, int pixels);

  /// The rock, growth, objects and water around [cave]. Without a cave it is
  /// the room of [home], which holds one pool, one crevasse and one of each
  /// object, wherever Iris would put them.
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home});

  /// What surveyPack finds in [pack], or null where the page has to read it.
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas);

  /// One variant of the recipe [file] as an object file.
  SketchJob<Uint8List> variant(Pack pack, String file, int number);

  /// The picture of an object file, at most [pixels] wide and high. Null for one without blocks.
  SketchJob<Pixels?> objectPicture(Uint8List object, Atlas atlas, int pixels);
  SketchJob<Uint8List> schematic(Uint8List object);

  /// What [IrisPack.chests] says about the loot table [file].
  SketchJob<Int32List> chests(Pack pack, String file, int from, int to, List<int> sizes);

  /// The object with the [key] after fixLeaves.
  SketchJob<LeafFix> leaves(String key, Uint8List object, int reach);

  /// Reads a build as [readBuild] does.
  SketchJob<ObjectBuild> build(String name, Uint8List bytes, {required bool air, Map<String, String> renamed = const <String, String>{}});

  /// A terrain sketch is likely soon.
  void prepare();

  /// Hands over the land that regions take from other dimensions. After a change of it comes a [stop].
  set lands(LandSource? source);

  /// Drops the packs of earlier jobs and cancels running ones.
  void stop();
}

class LocalSketches with MapDrawing implements Sketches {
  final OpenNoise _open;

  /// Where object files come from. The pack has them without it.
  ModelSource? models;
  @override
  LandSource? lands;
  final RegionSteps _steps = RegionSteps();
  Future<PackNoise>? _noise;
  LocalSketches(this._open);

  Future<PackNoise> _ready() {
    Future<PackNoise> open() async {
      try {
        return PackNoise(await _open());
      } catch (_) {
        _noise = null;
        rethrow;
      }
    }

    return _noise ??= open();
  }

  SketchJob<T> _run<T>(Future<T> Function(bool Function() active) body, [PackTrace? reads]) {
    bool active = true;
    late final SketchJob<T> job;
    Future<T> guarded() async {
      try {
        await nextTurn();
        if (active) {
          final T value = await body(() => active);
          if (active) {
            job.inputs = reads?.inputs;
            return value;
          }
        }
      } catch (_) {
        if (active) rethrow;
      }
      throw const SketchCancelled();
    }

    return job = SketchJob<T>(guarded(), () => active = false);
  }

  SketchJob<T> _trace<T>(Pack source, Future<T> Function(PackTrace pack, PackNoise noise, bool Function() active) body) {
    final PackTrace pack = PackTrace(source);
    return _run((bool Function() active) async => body(pack, await _ready(), active), pack);
  }

  /// [_trace] for a job that opens the world.
  SketchJob<T> _world<T>(Pack source, Future<T> Function(PackTrace pack, PackNoise noise, bool Function() active) body) =>
      _trace(source, (PackTrace pack, PackNoise noise, bool Function() active) async {
        await noise.borrow(source, lands);
        return body(pack, noise, active);
      });

  /// Packs on a thread for sketches come without their block files.
  ModelSource _models(PackTrace pack) => (Set<String> paths) async {
        final ModelSource? source = models;
        if (source == null || paths.isEmpty) return pack.files;
        pack.use(paths);
        return source(paths);
      };

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) =>
      _world(input.pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
    CaveWater? pools;
    bool sampled = false;
    final RegionVolume volume = await estimateRegion(
      (pack: pack, seed: input.seed, x: input.x, z: input.z),
      active,
      noise: noise,
      models: _models(pack),
      steps: _steps,
      onLand: onLand,
      onSampled: () => sampled = true,
      onPools: (CaveWater value) => pools = value,
    );
    return (
      volume: volume,
      pools: pools,
      sampled: sampled,
      missing: <String>[
        for (final String gap in noise.land(pack, input.seed).world.missing)
          if (gap != shapedTerrain) gap,
      ],
    );
  });

  @override
  SketchJob<(int, int)> nearestLand(Pack pack, int seed, int x, int z) =>
      _world(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        final IrisWorld world = noise.land(pack, seed).world;
        if (!world.missing.contains(shapedTerrain)) return (x, z);
        return await squareWithLand(world, RegionGrid.of(pack), x, z, active) ?? (throw const SketchCancelled());
      });

  @override
  SketchJob<List<StartChunk>> land(Pack pack, int seed, MapRequest request,
          {required bool rough, required void Function(MapHead head) onHead, required void Function(MapRows rows) onRows, MapShare share = wholeMap}) =>
      _world(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        final LandMap map = LandMap(noise, pack, seed, request);
        onHead(map.head);
        for (final int cell in map.passes(rough: rough)) {
          for (final (int from, int to) in bandsOf(request.size, share)) {
            onRows(await map.draw(cell, from, to, active) ?? (throw const SketchCancelled()));
          }
        }
        return share.lane == 0 ? map.starts(seed) : const <StartChunk>[];
      });

  @override
  SketchJob<MapWater> water(Pack pack, int seed, MapRequest request, {CaveWater? pools}) => _world(
      pack, (PackTrace pack, PackNoise noise, bool Function() active) => estimateWater(pack, seed, request, active, noise: noise, pools: pools));

  @override
  SketchJob<WorldMap> rivers(Pack pack, int seed, MapRequest request, {CaveWater? pools}) => _world(
      pack, (PackTrace pack, PackNoise noise, bool Function() active) => estimateRiverMap(pack, seed, request, active, noise: noise, pools: pools));

  /// The rows [from] to [to] of a noise.
  SketchJob<Float32List> samples(Pack pack, int seed, NoiseRequest request, int from, int to, {List<int>? solo, Json? override}) =>
      _trace(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        final bool formula = request.path.startsWith('expressions/');
        final NoiseKind kind = request.path.startsWith('procedural/') ? NoiseKind.style : formula ? NoiseKind.expression : NoiseKind.generator;
        final Object source = switch (solo) {
          final List<int> node when !formula => () {
            final Json doc = override ?? pack.read(request.path);
            return <String, dynamic>{...doc, NoiseGraph.root: <dynamic>[NoiseGraph(doc).at(node)]};
          }(),
          _ => override ?? request.path.substring(request.path.indexOf('/') + 1, request.path.length - '.json'.length),
        };
        final IrisField field = noise.field(pack, kind, source, seed);
        final int size = request.size, half = size ~/ 2;
        final Float32List values = Float32List((to - from) * size);
        final NoiseArea area =
            NoiseArea(x: request.x.toDouble(), z: request.z.toDouble(), step: request.span / size, width: size, height: size, column: half, row: half);
        final bool done = await inPieces(from, to, noise.iris.rows, active,
            (int low, int high) => field.fill(Float32List.sublistView(values, (low - from) * size, (high - from) * size), area, low, high));
        return done ? values : throw const SketchCancelled();
      });

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) => SketchJob.all(
      <SketchJob<Float32List>>[samples(pack, seed, request, 0, request.size, solo: solo, override: override)],
      (List<Float32List> rows) => NoiseGrid(rows.single, request.size));

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) =>
      _run((bool Function() active) async => (look.fit ? grid.fitted() : grid).image(
          colours: look.colours, relief: look.relief, turn: look.turn, elevation: look.elevation));

  @override
  SketchJob<bool> costs(Pack pack, CostRequest request, OnCost onCost) => costsWith(pack, (PackNoise noise, bool Function() active) async {
    await costing.loadLibrary();
    await costing.measureCosts(noise, pack, request, active, onCost);
  });

  /// [costs] with the code of the caller.
  SketchJob<bool> costsWith(Pack pack, Future<void> Function(PackNoise noise, bool Function() active) measure) =>
      _run((bool Function() active) async {
        await measure(await _ready(), active);
        return true;
      });

  @override
  SketchJob<BlockSketch> blocks(Pack pack, int seed, BlockRequest request) =>
      _trace(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        if (request.biome case final Json biome?) {
          return (model: await biomeSketch(pack, biome, seed, noise, _models(pack)), unresolved: const <String>[]);
        }
        final PaletteSample sample = PaletteSample(pack, request.layers, seed, noise, isolate: request.layer, channel: request.channel);
        return (model: sample.model, unresolved: <String>[...sample.unresolved]);
      });

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) =>
      _trace(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        pack.use(<String>{?at.path});
        final IrisCarving cave = noise.cave(pack, at.path ?? '', doc, seed, offset: at.offset);
        final WorldHeight world = WorldHeight.read(pack.read(pack.dimension), pack);
        final CavePosition? place = at.open ? await caveSpot(cave, doc, world, active) : at;
        return (place == null ? null : await CaveVolume.carved(cave, place, world, active)) ?? (throw const SketchCancelled());
      });

  @override
  SketchJob<Pixels?> cavePicture(Pack pack, int seed, String file, Json doc, int pixels) =>
      _trace(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        pack.use(<String>{file});
        final IrisCarving cave = noise.cave(pack, file, doc, seed);
        final Uint8List? cells = await caveLayer(cave, doc, WorldHeight.read(pack.read(pack.dimension), pack), active);
        return cells == null ? null : caveFromAbove(cells, size: pixels);
      });

  @override
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home}) =>
      _world(pack, (PackTrace pack, PackNoise noise, bool Function() active) async {
        final CaveBuild build = await CaveBuild.of(pack, noise, seed, cave, active, home: home);
        build.objects.load(await _models(pack)(build.objects.files));
        return build.dress();
      });

  @override
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas) =>
      SketchJob<Parcel?>(Future<Parcel?>.value(), () {});

  @override
  SketchJob<Uint8List> variant(Pack pack, String file, int number) {
    final PackTrace trace = PackTrace(pack);
    return _run((bool Function() active) => growVariant(trace, file, number, _models(trace), fields: _ready), trace);
  }

  @override
  SketchJob<Pixels?> objectPicture(Uint8List object, Atlas atlas, int pixels) =>
      _run((bool Function() active) async => objectImage(object, atlas, pixels));

  @override
  SketchJob<Uint8List> schematic(Uint8List object) => _run((bool Function() active) async {
    await schematics.loadLibrary();
    return schematics.objectSchematic(object);
  });

  @override
  SketchJob<LeafFix> leaves(String key, Uint8List object, int reach) => _run((bool Function() active) async {
    await leaf_fix.loadLibrary();
    return leaf_fix.fixLeaves(object, leaf_fix.leafSeed(key), reach: reach);
  });

  @override
  SketchJob<ObjectBuild> build(String name, Uint8List bytes, {required bool air, Map<String, String> renamed = const <String, String>{}}) =>
      _run((bool Function() active) async {
    await builds.loadLibrary();
    return builds.readBuild(name, bytes, air: air, renamed: renamed);
  });

  @override
  SketchJob<Int32List> chests(Pack pack, String file, int from, int to, List<int> sizes) => _run((bool Function() active) async =>
      await (await _ready()).chests(pack, file, from, to, sizes, active) ?? (throw const SketchCancelled()));

  @override
  void prepare() {}

  @override
  void stop() => _noise = null;
}
