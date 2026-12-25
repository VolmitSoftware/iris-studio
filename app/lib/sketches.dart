import 'dart:async';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_scene.dart';
import 'cave_water.dart';
import 'caves.dart';
import 'host.dart';
import 'live_region.dart';
import 'noise.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'region_steps.dart';
import 'schema.dart' show Schemas;
import 'sketch.dart';
import 'sketch_codec.dart' show Parcel;
import 'terrain_grid.dart';
import 'turn.dart';

typedef RegionSketch = ({RegionVolume volume, CaveWater? pools, bool sampled});
typedef NoiseLook = ({NoiseColours colours, bool fit, bool relief, int turn, double elevation});

/// Block models a job needs, by pack path. Missing files are left out.
typedef ModelSource = Future<Map<String, Uint8List>> Function(Set<String> paths);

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

  /// [overrides] replace whole files for this sketch only.
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
      {CaveWater? pools, Map<String, Json>? overrides});
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override});
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look);
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc);

  /// The rock, growth, objects and water around [cave]. Without a cave it is
  /// the room of [home], which holds one pool, one crevasse and one of each
  /// object, wherever Iris would put them.
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home});

  /// What surveyPack finds in [pack], or null where the page has to read it.
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas);

  /// A terrain sketch is likely soon.
  void prepare();

  /// Drops the packs of earlier jobs and cancels running ones.
  void stop();
}

class LocalSketches implements Sketches {
  final NoiseAtlas atlas;
  final ModelSource? models;
  final RegionSteps _steps = RegionSteps();
  LocalSketches(this.atlas, {this.models});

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

  SketchJob<T> _trace<T>(Pack source, Future<T> Function(PackTrace pack, bool Function() active) body) {
    final PackTrace pack = PackTrace(source, atlas);
    return _run((bool Function() active) => body(pack, active), pack);
  }

  /// Packs on a thread for sketches come without their block files.
  ModelSource _models(PackTrace pack) => (Set<String> paths) async {
        final ModelSource? source = models;
        if (source == null || paths.isEmpty) return pack.files;
        pack.use(paths);
        return source(paths);
      };

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) =>
      _trace(input.pack, (PackTrace pack, bool Function() active) async {
    CaveWater? pools;
    bool sampled = false;
    final RegionVolume volume = await estimateRegion(
      (pack: pack, seed: input.seed, x: input.x, z: input.z),
      active,
      noise: atlas,
      models: _models(pack),
      steps: _steps,
      onLand: onLand,
      onSampled: () => sampled = true,
      onPools: (CaveWater value) => pools = value,
    );
    return (volume: volume, pools: pools, sampled: sampled);
  });

  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
          {CaveWater? pools, Map<String, Json>? overrides}) =>
      _trace(pack, (PackTrace pack, bool Function() active) async => overrides == null && usesTerrainGrid(pack, request)
          ? await estimateTerrainMap(pack, seed, request, active, noise: atlas, pools: pools)
          : sketch(pack, request, seed, overrides: overrides ?? const <String, Json>{}, styles: atlas));

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) =>
      _trace(pack, (PackTrace pack, bool Function() active) async {
        final NoiseGrid? grid = await NoiseSketch(pack, atlas, seed)
            .refine(request, active, solo: solo, override: override);
        return grid ?? (throw const SketchCancelled());
      });

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) =>
      _run((bool Function() active) async => (look.fit ? grid.fitted() : grid).image(
          colours: look.colours, relief: look.relief, turn: look.turn, elevation: look.elevation));

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) =>
      _trace(pack, (PackTrace pack, bool Function() active) async {
        pack.use(<String>{?at.path});
        return caveSketch(doc, pack.read(pack.dimension), at, seed, pack: pack);
      });

  @override
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home}) =>
      _trace(pack, (PackTrace pack, bool Function() active) async {
        final CaveBuild build = CaveBuild(pack, atlas, seed, cave, home: home);
        build.objects.load(await _models(pack)(build.objects.files));
        return build.dress();
      });

  @override
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas) =>
      SketchJob<Parcel?>(Future<Parcel?>.value(), () {});

  @override
  void prepare() {}

  @override
  void stop() {}
}
