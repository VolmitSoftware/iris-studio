import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'block_map.dart';
import 'cave_region.dart';
import 'cave_styles.dart';
import 'cave_water.dart';
import 'floating_islands.dart';
import 'host.dart';
import 'iris_noise.dart' show NoiseProblem;
import 'iris_values.dart';
import 'kept_sketches.dart';
import 'land_ground.dart';
import 'materials.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'placed_objects.dart';
import 'preview.dart';
import 'preview_inputs.dart';
import 'preview_link.dart';
import 'problem.dart';
import 'region.dart';
import 'region_steps.dart';
import 'sketches.dart';
import 'surface.dart' show TerrainLens;
import 'surface_layers.dart';
import 'terrain_grid.dart';
import 'turn.dart';
import 'water.dart';
import 'water_plan.dart';
import 'water_sketch.dart';

export 'terrain_source.dart';

part 'object_sketch.dart';

/// Plants of a cave stay this far below the ground, clear of its layers.
const int _surfaceDepth = 8;

/// A named class keeps saved view state compatible across hot reloads.
class SliceCamera {
  final double yaw, pitch;
  final SliceBox bounds, limits;
  final SliceBox? pivot;
  final OrbitAnchor? anchor;
  final String axis;
  final bool section;
  final int? level;
  final int x, z;
  const SliceCamera({
    required this.yaw,
    required this.pitch,
    required this.bounds,
    required this.limits,
    this.pivot,
    this.anchor,
    required this.axis,
    required this.section,
    this.level,
    required this.x,
    required this.z,
  });

  Map<String, Object?> toJson() => {
    'x': x,
    'z': z,
    'yaw': yaw,
    'pitch': pitch,
    'axis': axis,
    'section': section,
    'level': level,
    'bounds': bounds.coordinates,
    'limits': limits.coordinates,
    if (pivot != null) 'pivot': pivot!.coordinates,
    if (anchor case final a?) 'anchor': [a.x, a.y, a.z, a.u, a.v],
  };

  /// View state is optional. A corrupt preference must never block the draft.
  static SliceCamera? read(Object? value) {
    if (value
        case {
          'x': int x,
          'z': int z,
          'yaw': num yaw,
          'pitch': num pitch,
          'axis': String axis,
          'section': bool section,
          'level': int? level,
          'bounds': Map bounds,
          'limits': Map limits,
        }
        when const ['X', 'Y', 'Z'].contains(axis) &&
            yaw.isFinite &&
            pitch.isFinite &&
            pitch.abs() <= math.pi / 2 &&
            limits.length == 3 &&
            bounds.length == 3) {
      const span = (-30000000, 30000000);
      const world = (x: span, y: span, z: span);
      try {
        final box = world.parse(limits);
        final pivot = value['pivot'];
        final anchor = switch (value['anchor']) {
          [num a, num b, num c, num u, num v]
              when [
                a,
                b,
                c,
                u,
                v,
              ].every((n) => n.isFinite && n.abs() <= 30000000) =>
            (
              x: a.toDouble(),
              y: b.toDouble(),
              z: c.toDouble(),
              u: u.toDouble(),
              v: v.toDouble(),
            ),
          _ => null,
        };
        return SliceCamera(
          x: x,
          z: z,
          yaw: yaw.toDouble(),
          pitch: pitch.toDouble(),
          axis: axis,
          section: section,
          level: level,
          limits: box,
          bounds: box.parse(bounds),
          pivot: pivot == null ? null : box.parse(pivot),
          anchor: anchor,
        );
      } on FormatException {
        return null;
      }
    }
    return null;
  }
}

typedef RegionInput = ({Pack pack, int seed, int x, int z});

/// One pending edit and one visible frame. All callbacks are scoped to the
/// request that started them, including errors and late engine progress.
class LiveRegion {
  // Moves and keystrokes follow each other quickly, and every request plans rivers anew.
  static const Duration _moving = Duration(milliseconds: 100), _typing = Duration(milliseconds: 200);
  final RegionWorker host;
  final void Function() refresh;
  final Sketches sketches;
  SketchJob<RegionSketch>? _job;
  LiveRegion(this.host, this.refresh, this.sketches);
  PreviewLink? _link;
  bool get _engine => host.hasEngine || _link != null;

  RegionInput? input;
  RegionVolume? _lastFrame;
  RegionIntake? _intake;

  /// The last picture that has its caves. An outline has none.
  RegionVolume? _deep;

  /// What [_lastFrame] was made from, unless it shows more than one pack.
  RegionInput? _drawn;
  // Whether an estimate shows in it.
  bool _rough = false;
  // Retain the previous frame across rapid edits and coordinate changes.
  // Only display it when it actually belongs to the requested region.
  RegionVolume? get area =>
      _lastFrame?.x == input?.x && _lastFrame?.z == input?.z
      ? _lastFrame
      : null;

  /// The caves of [area], or of the picture before it while they are still missing.
  RegionVolume? get cavities {
    _caved = true;
    return _deep?.cavities;
  }
  RegionVolume? get caveFluids => _deep?.caveFluids;

  /// A view asked for the caves of the last picture, so the next one brings its own.
  bool _caved = false;
  SliceCamera? terrainSlice, caveSlice, sideCamera;

  /// The zoom of each view of the region.
  final Map<String, TerrainLens> lenses = <String, TerrainLens>{};
  Timer? _timer;
  int _version = 0;
  bool _closed = false, _working = false;
  static const String _loading = 'Loading terrain';
  String _status = '';
  String get status => _rough && !ready && area != null ? 'Estimate · $_status' : _status;
  String? error;

  /// What Iris found, where [error] is about a file of the pack.
  NoiseProblem? problem;
  bool exact = false;
  bool ready = false;
  // Iris records cave pools while building the chunks. The completed
  // surface plan from before that build does not include those records.
  bool waterChanged = false;
  CaveWater? _pools;
  PreviewInputs? _inputs;
  CaveWater? poolsFor(Pack pack, int seed) =>
      ready &&
          !exact &&
          input?.seed == seed &&
          (input?.pack == pack || _inputs?.matches(pack) == true)
      ? _pools
      : null;

  /// The same cameras without a region.
  LiveRegion rested() => LiveRegion(host, refresh, sketches)
    ..terrainSlice = terrainSlice
    ..caveSlice = caveSlice
    ..sideCamera = sideCamera
    ..lenses.addAll(lenses);

  void follow(
    Pack pack,
    int seed,
    int cx,
    int cz, {
    bool force = false,
    PreviewLink? link,
  }) {
    if (link?.supportsRegions != true || host.hasEngine) link = null;
    final RegionInput next = (pack: pack, seed: seed, x: cx - cx % 32, z: cz - cz % 32);
    if (_closed ||
        input == next && _link == link && !force && !(exact && area == null)) {
      return;
    }
    final bool first = input == null;
    final bool moved = !first && _link == link && input?.pack == pack && input?.seed == seed;
    final KeptSketches memory = KeptSketches.of(sketches);
    final KeptRegion? kept = force ? null : memory.region(next);
    if (!force && link == null) {
      final RegionVolume? done = host.hasEngine ? memory.finished(next, host) : kept?.value.volume;
      if (done != null) {
        // An estimate for the next edit can still be on its way.
        final bool shown = ready && identical(_lastFrame, done);
        if (!shown) _stop();
        input = next;
        _link = null;
        if (shown) return;
        _version++;
        if (kept != null) done.learn(kept.value.volume);
        host.hasEngine ? _finish(done) : _show(kept!.value, kept.inputs);
        return;
      }
    }
    // After an edit the last picture stays where the land did not change.
    final bool same = input?.seed == seed && input?.pack.key == pack.key && _lastFrame?.x == next.x && _lastFrame?.z == next.z;
    final RegionVolume? last = same ? _lastFrame : null;
    if (last == null) _deep = null;
    _stop();
    input = next;
    final int id = ++_version;
    _link = link;
    waterChanged = false;
    _pools = null;
    _inputs = null;
    exact = ready = false;
    error = null;
    problem = null;
    _status = _loading;
    if (_engine || last != null) _intake = RegionIntake.open(next.x, next.z, last);
    void start() {
      unawaited(_sketch(next, id, last, kept?.value.volume));
      if (!_engine) return;
      first || force ? unawaited(_render(next, id)) : _timer = Timer(moved ? _moving : _typing, () => _render(next, id));
    }

    _timer = Timer(Duration.zero, start);
  }

  void _stop() {
    _timer?.cancel();
    _job?.cancel();
    _intake?.close();
    _intake = null;
    if (!_working) return;
    _working = false;
    _link == null ? host.cancelLiveRegion() : _link!.cancel();
  }

  void _frame(RegionVolume volume, {required bool rough}) {
    _lastFrame = volume;
    _rough = rough;
    _drawn = null;
    if (volume.caveless < RegionStream.chunks && volume.caveless <= (_deep ?? volume).caveless) _deep = volume;
  }

  void _settle(RegionVolume volume, {required bool generated}) {
    _frame(volume, rough: !generated);
    _drawn = input;
    exact = generated;
    ready = true;
    error = null;
  }

  void _show(RegionSketch estimate, PreviewInputs? inputs) {
    _inputs = inputs;
    _pools = estimate.pools;
    _settle(estimate.volume, generated: false);
    waterChanged = _pools != null;
    _status = <String>[
      'Estimate',
      for (final String gap in estimate.missing)
        if (gap != 'rivers') gapName(gap),
      if (estimate.sampled) 'sampled objects',
    ].join(' · ');
  }

  void _finish(RegionVolume volume) {
    _inputs = null;
    _pools = null;
    _settle(volume, generated: true);
    waterChanged = false;
    _status = '1,024 chunks';
  }

  /// Draws the whole region offline. With an engine it shows where no chunk has come yet, and afterwards it stays for
  /// the next edit. [last] is the picture from before this one, and [kept] an estimate that still fits.
  Future<void> _sketch(RegionInput source, int id, RegionVolume? last, RegionVolume? kept) async {
    final bool alone = !_engine;
    bool current() => !_closed && id == _version;
    try {
      final RegionInput? drawn = last == null || last.knows(ChunkPrint.outline) ? null : _drawn;
      final Uint32List? before = drawn == null ? null : await _outlined(drawn);
      if (!current()) return;
      if (kept != null) return await _estimate(kept, id, before);
      final SketchJob<RegionSketch> job = _job = sketches.region(source, onLand: (RegionVolume land) {
        // The last picture says more than its ground alone.
        if (!current() || last != null && !land.outline) return;
        if (ready || _intake != null) return _estimate(land, id, before).ignore();
        _frame(land, rough: true);
        refresh();
      });
      final RegionSketch estimate = await job.result;
      if (job.inputs case final PreviewInputs inputs?) {
        KeptSketches.of(sketches).addRegion(source.seed, estimate, inputs);
      }
      if (!current()) return;
      if (!alone) return await _estimate(estimate.volume, id, before);
      _intake?.close();
      _intake = null;
      _show(estimate, job.inputs);
      refresh();
    } catch (e) {
      if (!current() || ready || !alone) return;
      error = problemText(e);
      problem = e is NoiseProblem ? e : null;
      _status = 'Estimate unavailable';
      refresh();
    }
  }

  /// The prints of the outline of [drawn], where the generator was faster than its sketch.
  Future<Uint32List?> _outlined(RegionInput drawn) async {
    final Completer<Uint32List?> prints = Completer<Uint32List?>();
    final SketchJob<RegionSketch> job = _job = sketches.region(drawn, onLand: (RegionVolume land) {
      if (!prints.isCompleted) prints.complete(land.prints);
    });
    unawaited(job.result.then<void>((_) {}, onError: (Object _) {
      if (!prints.isCompleted) prints.complete(null);
    }));
    final Uint32List? found = await prints.future;
    job.cancel();
    return found;
  }

  /// Shows [sketch] where nothing better is. A finished region only learns what it looks like.
  Future<void> _estimate(RegionVolume sketch, int id, Uint32List? before) async {
    final RegionStep? step = ready ? null : await _intake!.estimate(sketch, before: before, caves: _asked());
    if (_closed || id != _version) return;
    if (step == null || ready) return _lastFrame!.learn(sketch);
    _frame(step.volume, rough: step.estimated);
    refresh();
  }

  bool _asked() {
    final bool caved = _caved;
    _caved = false;
    return caved;
  }

  Future<void> _render(RegionInput source, int id) async {
    bool current() => !_closed && id == _version;
    try {
      _working = true;
      final RegionStep step = await joinRegion(
        _intake!,
        (RegionTake take) => _link == null
            ? host.liveRegion(source.pack, source.seed, source.x, source.z, take)
            : _link!.liveRegion(source.pack, source.seed, source.x, source.z, take),
        active: current,
        caves: _asked,
        show: (RegionStep step) {
          _frame(step.volume, rough: step.estimated);
          _status = step.progress;
          refresh();
        },
      );
      if (!current()) return;
      _working = false;
      _intake!.close();
      _intake = null;
      if (_link == null) KeptSketches.of(sketches).addFinished(source, step.volume, host);
      _finish(step.volume);
      waterChanged = _link == null;
    } catch (e) {
      if (!current()) return;
      _working = false;
      error = problemText(e);
      _status = area == null
          ? 'Generation failed'
          : 'Update failed · Incomplete region';
    }
    refresh();
  }

  void dispose() {
    _closed = true;
    // The worker can also be sampling a map for the same window.
    _working |= host.hasEngine;
    _stop();
  }
}

/// Puts the parts that [load] brings into [chunks] and shows each picture but the last one, which it returns.
Future<RegionStep> joinRegion(
  RegionIntake chunks,
  Future<void> Function(RegionTake take) load, {
  required bool Function() active,
  required void Function(RegionStep step) show,
  bool Function()? caves,
}) async {
  const Duration shortest = Duration(milliseconds: 120), longest = Duration(seconds: 1);
  RegionStep? last;
  final Stopwatch since = Stopwatch();
  await load((Uint8List part) async {
    if (!active()) return;
    final RegionStep step = last = await chunks.add(part, caves: caves?.call() ?? false);
    if (!active() || step.complete == RegionStream.chunks) return;
    since.start();
    show(step);
    // The first chunks count most. Later pictures would only take time from the generator.
    final Duration pause = since.elapsed * .1;
    await Future<void>.delayed(pause < shortest ? shortest : pause > longest ? longest : pause);
  });
  if (last?.complete != RegionStream.chunks) throw const FormatException('Incomplete region');
  return last!;
}

/// Opens the caves of [grid] that hold water and returns the lowest and the highest open block of each. A column of [dug] stands for four by four blocks.
Map<int, (int, int)> _flood(TerrainGrid grid, Map<int, List<(int, int)>> dug, Pack pack, Json dimension, double west, double north, int Function(String block) register) {
  const int n = 128;
  final WaterPlan? plan = grid.plan;
  if (plan == null || plan.caves.isEmpty) return const <int, (int, int)>{};
  final Map<int, (int, int)> opened = <int, (int, int)>{};
  final Map<Object?, String> fluids = <Object?, String>{
    for (final (Object? name, Object? palette) in <(Object?, Object?)>[
      (seaFluid, dimension['fluidPalette']),
      for (final Json profile in waterRows(objectOrEmpty(dimension['hydrology']), 'fluids')) (profile['name'] ?? IrisFluidProfile.name, profile['palette']),
    ])
      if (resolveMaterial(pack, layersFor(resolveMaterial(pack, palette) ?? const <String, dynamic>{}, 'palette').firstOrNull) case final Json block when block['block'] is String)
        name: resolveBlock(pack, blockWithState(block)).key,
  };
  for (final WaterCave cave in plan.caves) {
    final String fluid = fluids[ofTheSea(cave.feature) ? seaFluid : cave.section['fluid'] ?? IrisHydrologyTier.fluid] ?? 'minecraft:water';
    final int still = register(fluid), falling = register(isWaterSource(fluid) || fluid.endsWith('lava') ? '${fluid.split('[').first}[level=8]' : fluid);
    cave.cut(west, north, 4, n, plan.noise, (int i, int low, int level, int high, int spill) {
      final int column = (i ~/ n * 4 + 1) * 512 + i % n * 4 + 1;
      if (grid.heights[column] < math.min(level, plan.sea) && grid.courses[column] == null) return;
      final int from = math.max(1, low), roof = math.max(high, spill);
      opened[i] = (from, roof);
      dug[i] = hollowed(dug[i] ?? const <(int, int)>[], from, roof, <(int, int)>[
        if (from <= level) (from, still),
        if (spill > level) (math.max(from, level + 1), falling),
        if (roof > math.max(level, spill)) (math.max(from, math.max(level, spill) + 1), 0),
      ]);
    });
  }
  return opened;
}

Json _document(Pack pack, String path) => pack.files.containsKey(path) ? pack.read(path) : <String, dynamic>{};

/// The bare land in steps of four blocks, for a first look at a region.
Future<RegionVolume> _outline(
    RegionInput source, Json dimension, WorldHeight bounds, CaveStyles styles, TerrainShape shape, PackNoise noise, bool Function() active) async {
  const int n = 128;
  final Pack pack = source.pack;
  final int sea = bounds.sea - bounds.floor, top = bounds.span - 1;
  final Map<String, int> names = <String, int>{'minecraft:air': 0};
  int first(Object? raw, String fallback) {
    final Object? palette = resolveMaterial(pack, raw)?['palette'];
    final Json? block = palette is List<dynamic> ? resolveMaterial(pack, palette.firstOrNull) : null;
    final String key = block?['block'] is String ? resolveBlock(pack, blockWithState(block!)).key : fallback;
    return names.putIfAbsent(key, () => names.length);
  }

  final int stone = first(dimension['rockPalette'], 'minecraft:stone'), fluid = first(dimension['fluidPalette'], 'minecraft:water');
  SurfaceLayers strata(Json doc) => SurfaceLayers(pack, doc, dimension, styles, top, (Object? layer, CaveField? _) {
    final int block = first(layer, 'minecraft:stone');
    return (int x, int y, int z) => block;
  });
  final LandGrounds lent = LandGrounds(noise, pack, source.seed, shape.biomes,
      x: source.x * 16, z: source.z * 16, step: 4, sea: sea, biome: shape.biome, height: shape.height);
  final Map<int, SurfaceLayers> layers = <int, SurfaceLayers>{
    for (final MapEntry<int, String>(key: int id, value: String path) in shape.biomes.entries)
      id: strata(lent.dry[id]?.biome ?? _document(pack, path)),
  };
  final Map<int, SurfaceLayers> flooded = <int, SurfaceLayers>{
    for (final MapEntry<int, LandGround>(key: int id, value: LandGround ground) in lent.wet.entries) id: strata(ground.biome),
  };
  final Map<int, int> seas = <int, int>{
    for (final MapEntry<int, LandGround>(key: int id, value: LandGround ground) in lent.wet.entries)
      if (ground.fluid.isNotEmpty) id: names.putIfAbsent(ground.fluid, () => names.length),
  };
  int surface(int u, int v) => lent.hollow(shape.biome(u, v), shape.height(u, v)) ? -1 : shape.height(u, v);
  int level(int id) => lent.sealess(id) ? -1 : sea;
  // The depth and the block of every layer in a cell, from the ground down.
  final List<List<(int, int)>> cells = List<List<(int, int)>>.generate(n * n, (int i) {
    final int u = i % n * 4, v = i ~/ n * 4, height = surface(u, v), id = shape.biome(u, v);
    final SurfaceLayers stack = (height < sea ? flooded[id] : null) ?? layers[id]!;
    final int count = stack.lay(source.x * 16 + u, source.z * 16 + v, height, 0);
    return <(int, int)>[for (int k = 0; k < count; k++) (height + 1 - stack.starts[k], stack.blocks[k])];
  });
  final RegionVolume out = await RegionVolume.estimate(source.x, source.z, bounds.floor, bounds.span, names.keys.toList(), (int u, int v, void Function(int y, int id) emit) {
    final int height = surface(u, v), id = shape.biome(u, v), sea = level(id);
    final List<(int, int)> cell = cells[(v >> 2) * n + (u >> 2)];
    if (height >= 0 && (cell.isEmpty || cell.last.$1 <= height)) emit(0, stone);
    for (int k = cell.length - 1, last = -1; k >= 0; k--) {
      final (int depth, int block) = cell[k];
      if (height + 1 - depth <= last) continue;
      last = height + 1 - depth;
      emit(last, block);
    }
    if (height < sea) emit(height + 1, seas[id] ?? fluid);
    if (math.max(height, sea) < top) emit(math.max(height, sea) + 1, 0);
  }, active, stage: ChunkStage.outline);
  final Map<int, int> biomes = <int, int>{
    for (final MapEntry<int, String>(key: int id, value: String path) in shape.biomes.entries) id: path.hashCode & 0x1fffffff,
  };
  // Without the blocks, because an edit of the layers keeps the land and draws no outline.
  return out
    ..mark(ChunkPrint.outline, (int chunk) => <int>[
      sea,
      for (int i = 0; i < 256; i++) shape.height((chunk >> 5 << 4) + (i >> 4), (chunk & 31) << 4 | i & 15),
      for (int i = 0; i < 16; i++) biomes[shape.biome((chunk >> 5 << 4) + (i >> 2 << 2), (chunk & 31) << 4 | (i & 3) << 2)]!,
    ]);
}

/// Approximate the linked biome surfaces locally. Java is authoritative for
/// noise, cave carving, decoration, structure placement and final block states.
Future<RegionVolume> estimateRegion(
  RegionInput source,
  bool Function() active, {
  required PackNoise noise,
  ModelSource? models,
  RegionSteps? steps,
  void Function(RegionVolume land)? onLand,
  void Function()? onSampled,
  void Function(CaveWater)? onPools,
}) async {
  final PackTrace pack = PackTrace.of(source.pack);
  source = (pack: pack, seed: source.seed, x: source.x, z: source.z);
  final dimension = pack.read(pack.dimension);
  final bool decorated = flagOr(dimension['decorate'], IrisDimension.decorate);
  final bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final issue?) throw FormatException(issue);
  const n = 128;
  final Stopwatch watch = Stopwatch()..start();
  final CaveStyles styles = CaveStyles.seeded(pack, noise, source.seed);
  final RegionSteps parts = steps ?? RegionSteps();
  Uint32List? outline;
  final RegionLand land = await parts.land(source, pack, (PackTrace pack) async {
    final Json dimension = pack.read(pack.dimension);
    final Map<int, (Json, int)> banks = <int, (Json, int)>{};
    final Map<int, List<dynamic>> shores = <int, List<dynamic>>{};
    final TerrainGrid grid = await sampleTerrainGrid(
      pack,
      source.seed,
      MapRequest('HEIGHT', size: 512, scale: 1, x: source.x * 16 + 256, z: source.z * 16 + 256),
      WorldHeight.read(dimension, pack),
      dimension,
      active,
      noise: noise,
      includeMaterials: true,
      onShape: onLand == null
          ? null
          : (TerrainShape shape) async {
              final RegionVolume bare = await _outline(source, dimension, bounds, styles, shape, noise, active);
              outline = Uint32List.fromList(bare.prints);
              onLand(bare);
            },
      paintBank: (int index, Json palette, int depth) => banks[index] = (palette, depth),
      shorePlants: flagOr(dimension['decorate'], IrisDimension.decorate)
          ? (int index, List<dynamic> rows) => shores[index] = rows
          : null,
    );
    return (grid: grid, banks: banks, shores: shores, prints: outline);
  });
  final (:TerrainGrid grid, :Map<int, (Json, int)> banks, :Map<int, List<dynamic>> shores, :Uint32List? prints) = land;
  final surface = grid.surface, regions = grid.regions;
  final Map<int, Json> docs = <int, Json>{
    for (final int id in grid.docs.keys) id: _document(pack, grid.subjects[id]!.path),
  };
  final water = grid.water, heights = grid.heights, courses = grid.courses;
  final top = bounds.span - 1;
  final names = <String, int>{'minecraft:air': 0};
  int register(String key) => names.putIfAbsent(key, () => names.length);
  late math.Random rng;
  BlockPick material(Object? raw, String fallback, [CaveField? pattern]) {
    final Object? palette = resolveMaterial(pack, raw)?['palette'];
    final List<(int, int)> choices = <(int, int)>[];
    int total = 0;
    if (palette is List) {
      for (final item in palette) {
        final block = resolveMaterial(pack, item);
        if (block == null || block['block'] is! String) continue;
        total += weightOf(block);
        choices.add((
          total,
          register(resolveBlock(pack, blockWithState(block)).key),
        ));
      }
    }
    if (choices.length < 2) {
      final id = choices.isEmpty ? register(fallback) : choices.first.$2;
      return (int x, int y, int z) => id;
    }
    if (pattern != null) return (int x, int y, int z) => palettePick(choices, pattern(x, y, z, 0));
    return (int x, int y, int z) {
      final roll = rng.nextInt(total);
      for (final pair in choices) {
        if (roll < pair.$1) return pair.$2;
      }
      return choices.last.$2;
    };
  }

  // Iris reads the rock and the fluid without their zoom, and other palettes with it.
  CaveField? plain(Object? raw) => styles.pattern(resolveMaterial(pack, raw)?['style']);
  BlockPick coat(Json palette, String fallback) => material(palette, fallback,
      styles.pattern(palette['style'], zoom: numberOr(palette['zoom'], IrisMaterialPalette.zoom)));
  final BlockPick rock = material(dimension['rockPalette'], 'minecraft:stone', plain(dimension['rockPalette']));
  final BlockPick fluid = material(dimension['fluidPalette'], 'minecraft:water', plain(dimension['fluidPalette']));
  final LandGrounds lent = LandGrounds(noise, pack, source.seed, <int, String>{for (final int id in grid.docs.keys) id: grid.subjects[id]!.path},
      x: source.x * 16, z: source.z * 16, sea: bounds.sea - bounds.floor,
      biome: (int u, int v) => surface[v * 512 + u], height: (int u, int v) => heights[v * 512 + u]);
  final Map<int, SurfaceLayers> layers = <int, SurfaceLayers>{};
  final Map<int, List<GroundCover>> cover = <int, List<GroundCover>>{};
  final Map<int, List<PlacementRule>> placements = <int, List<PlacementRule>>{};
  SurfaceLayers strata(Json doc) => SurfaceLayers(pack, doc, dimension, styles, top,
      (Object? layer, CaveField? pattern) => material(layer, 'minecraft:stone', pattern));
  bool Function(int x, int z) sown(Json row) {
    final num chance = numberOr(row['chance'], IrisDecorator.chance);
    final Object? style = row['style'];
    // Iris divides by the zoom of the style once more here.
    final CaveField? pattern = styles.pattern(style,
        zoom: numberOr(resolveMaterial(pack, style)?['zoom'], IrisGeneratorStyle.zoom), seed: 41 + (row['palette'] as List<dynamic>).length);
    return pattern == null ? (int x, int z) => rng.nextDouble() < chance : (int x, int z) => pattern(x, 0, z, 0) <= chance;
  }

  List<GroundCover> growth(Json doc) => <GroundCover>[
        for (final Object? item in layersFor(doc, 'decorators'))
          if (resolveMaterial(pack, item) case final Json row when row['palette'] is List)
            if ((row['partOf'] ?? IrisDecorator.partOf) == IrisDecorator.partOf) (grows: sown(row), pick: material(row, 'minecraft:air')),
      ];
  void collect(int id, Json doc) => placements[id] = PlacementRule.of(pack, doc);

  for (final id in regions.toSet()) {
    final path = grid.subjects[id]!.path;
    if (pack.files.containsKey(path)) collect(id, pack.read(path));
  }
  for (final id in docs.keys) {
    final doc = docs[id]!;
    collect(id, doc);
    cover[id] = decorated ? growth(doc) : const <GroundCover>[];
    layers[id] = strata(lent.dry[id]?.biome ?? doc);
  }
  final Map<int, SurfaceLayers> flooded = <int, SurfaceLayers>{
    for (final MapEntry<int, LandGround>(key: int id, value: LandGround ground) in lent.wet.entries) id: strata(ground.biome),
  };
  final Map<int, int> seas = <int, int>{
    for (final MapEntry<int, LandGround>(key: int id, value: LandGround ground) in lent.wet.entries)
      if (ground.fluid.isNotEmpty) id: register(ground.fluid),
  };
  // Register channel palettes before freezing the region palette.
  final Map<Json, BlockPick> beds = <Json, BlockPick>{};
  final waterMaterials = grid.waterMaterials;
  final fluids = [
    0,
    for (final block in waterMaterials?.palette ?? const <String>[])
      register(block),
  ];
  final falling = [
    0,
    for (final block in waterMaterials?.palette ?? const <String>[])
      if (const {
        'water',
        'lava',
      }.contains(block.split('[').first.split(':').last))
        register('${block.split('[').first}[level=8]')
      else
        register(block),
  ];
  final vegetation = <List, WaterPlants<int>>{};
  for (final course in courses) {
    if (course == null) continue;
    if (course.bed case final palette?) {
      beds.putIfAbsent(palette, () => coat(palette, 'minecraft:gravel'));
    }
    if (decorated && course.decorators != null) {
      final rows = course.decorators!;
      vegetation.putIfAbsent(
        rows,
        () => WaterPlants<int>(pack, rows, register),
      );
    }
  }
  final Map<Json, BlockPick> coatings = <Json, BlockPick>{};
  for (final (palette, _) in banks.values) {
    coatings.putIfAbsent(palette, () => coat(palette, 'minecraft:stone'));
  }
  // The blocks that an image map lays on the ground.
  Int32List? painted;
  if (BlockMap.of(pack, dimension) case final BlockMap map) {
    final Map<String?, int> marks = <String?, int>{null: -1};
    painted = Int32List(heights.length);
    for (int i = 0; i < painted.length; i++) {
      final String? block = map.at(source.x * 16.0 + i % 512, source.z * 16.0 + i ~/ 512);
      painted[i] = marks[block] ??= register(resolveBlock(pack, block!).key);
    }
  }
  int ground(int u, int v) => heights[v * 512 + u];

  final dryMaterials = <int, int>{};
  bool still(int column, int level) {
    bool calm(int next) => water[next] == level || heights[next] >= water[next];
    return (column < 512 || calm(column - 512)) &&
        (column >= water.length - 512 || calm(column + 512)) &&
        (column % 512 == 0 || calm(column - 1)) &&
        (column % 512 == 511 || calm(column + 1));
  }

  // Iris measures over three blocks to the east and the south.
  double slope(int u, int v) {
    final int here = ground(u, v), east = ground(math.min(511, u + 3), v) - here, south = ground(u, math.min(511, v + 3)) - here;
    return math.sqrt(east * east + south * south);
  }

  Future<RegionVolume> build({
    Map<int, List<int>> props = const <int, List<int>>{},
    Map<int, List<(int, int)>> dug = const <int, List<(int, int)>>{},
    FloatingIslands? islands,
    List<IslandSkin> skins = const <IslandSkin>[],
  }) {
    final waterIds = <int>{
      for (final entry in names.entries)
        if (entry.key.split('[').first.split(':').last == 'water') entry.value,
    };
    final sources = <int>{
      for (final entry in names.entries)
        if (isWaterSource(entry.key)) entry.value,
    };
    final groundRuns = <int>[];
    void record(int y, int id) => groundRuns.add(y << 16 | id);
    return RegionVolume.estimate(
      source.x,
      source.z,
      bounds.floor,
      bounds.span,
      names.keys.toList(),
      (u, v, output) {
        // Each chunk rolls for itself, so an edit only changes the chunks that it is about.
        if (u & 15 | v & 15 == 0) rng = math.Random(source.seed ^ (source.x + (u >> 4)) * 65537 ^ source.z + (v >> 4));
        final cells = props[v * 512 + u];
        final bool aloft = islands != null && islands.over(v * 512 + u);
        final emit = cells == null && !aloft ? output : record;
        final int column = v * 512 + u, wx = source.x * 16 + u, wz = source.z * 16 + v, biome = surface[column];
        final int i = (v >> 2) * n + (u >> 2), h = lent.hollow(biome, ground(u, v)) ? -1 : ground(u, v);
        final int wet = lent.sealess(biome) ? -1 : water[column];
        final SurfaceLayers stack = (h < water[column] ? flooded[biome] : null) ?? layers[biome]!;
        final course = courses[column];
        final bed = beds[course?.bed];
        final bank = banks[column];
        final coating = bed ?? coatings[bank?.$1];
        final thickness = bank?.$2 ?? 1;
        final int drawn = painted?[column] ?? -1, crest = drawn < 0 ? h + 1 : h;
        final int base = coating == null ? crest : math.min(crest, math.max(0, h + 1 - thickness));
        int count = stack.lay(wx, wz, h, stack.sloped ? slope(u, v) : 0);
        final int y = math.min(base, count == 0 ? crest : stack.starts[count - 1]);
        if (y > 0) {
          final int stone = rock(wx, 0, wz);
          emit(0, stone);
          for (final (int from, int id) in dug[i] ?? const <(int, int)>[]) {
            if (from >= y) break;
            emit(from, id < 0 ? stone : id);
          }
        }
        while (count > 0) {
          count--;
          if (stack.starts[count] < base) emit(stack.starts[count], stack.blocks[count]);
        }
        if (coating != null) {
          for (int layer = base; layer < crest; layer++) {
            emit(layer, coating(wx, layer + bounds.floor, wz));
          }
        }
        if (drawn >= 0) emit(h, drawn);
        var air = (wet > h ? wet : h) + 1;
        if (wet > h) {
          final id = waterMaterials?.indices.getUint16(column * 2) ?? 0;
          final fall = grid.falls[column];
          final liquid = id == 0 ? seas[biome] ?? fluid(wx, 0, wz) : fluids[fall?.base ?? id];
          final plants = course == null || !sources.contains(liquid)
              ? null
              : vegetation[course.decorators];
          final start =
              plants?.place('SEA_FLOOR', rng, h + 1, wet, emit) ?? h + 1;
          emit(start, liquid);
          if (fall != null) {
            emit(wet + 1, falling[id]);
            air = fall.top + 1;
          } else if (plants != null && still(column, wet)) {
            air = plants.place('SEA_SURFACE', rng, air, top + 1, emit);
          }
        }
        if (wet <= h && air <= top) {
          air =
              vegetation[shores[column]]?.place(
                'SHORE_LINE',
                rng,
                air,
                top + 1,
                emit,
              ) ??
              air;
          if (air == h + 1) {
            for (final (:grows, :pick) in cover[surface[column]]!) {
              if (!grows(wx, wz)) continue;
              emit(air++, pick(wx, air, wz));
              break;
            }
          }
        }
        if (air <= top) emit(air, 0);
        if (aloft) {
          final int wetTop = course == null ? -1 : wet;
          for (final (IslandSkin skin, int low, int high) in islands.at(column, skins)) {
            if (high <= wetTop) continue;
            _raise(groundRuns, high + 1, top, (void Function(int y, int id) lay) {
              skin.paint(wx, wz, math.max(low, wetTop + 1), high, skin.sloped ? slope(u, v) : 0, lay);
              for (final GroundCover plant in skin.cover) {
                if (plant.grows(wx, wz)) return plant.pick(wx, high + 1, wz);
              }
              return 0;
            });
          }
        }
        if (cells != null) {
          _overlayObject(groundRuns, cells, top, output, waterIds, dryMaterials);
        } else if (aloft) {
          for (final int run in groundRuns) {
            output(run >> 16, run & 65535);
          }
        }
        groundRuns.clear();
      },
      active,
    );
  }

  // Kept land has no outline. Where the first steps were slow, the caves and objects take longer still.
  if (onLand != null && (outline == null || watch.elapsedMilliseconds > 1000)) {
    final RegionVolume bare = await build();
    if (prints != null) bare.prints.setAll(0, prints);
    onLand(bare);
  }

  final RegionCaves? caves = await parts.caves(land, pack, models, (PackTrace pack) => RegionCaves.sample(
      pack, source.seed, source.x * 16, source.z * 16, active,
      noise: noise,
      models: models,
      ground: (int x, int z) => ground(x - source.x * 16, z - source.z * 16) + bounds.floor));
  if (caves != null && caves.sampled) onSampled?.call();
  final Map<int, List<(int, int)>> dug = caves?.runs(register) ?? <int, List<(int, int)>>{};
  final Map<int, (int, int)> opened = _flood(grid, dug, pack, dimension, source.x * 16 + 1.5, source.z * 16 + 1.5, register);
  final FloatingIslands? islands = await FloatingIslands.sample(
      pack, source.seed, source.x * 16, source.z * 16, bounds, noise, surface, docs, active);
  // Decorate does not reach the islands.
  final List<IslandSkin> skins = <IslandSkin>[
    for (final IslandKind kind in islands?.kinds ?? const <IslandKind>[])
      IslandSkin(kind, strata, register('minecraft:stone'), flagOr(kind.row['inheritDecorators'], IrisFloatingChildBiomes.inheritDecorators) ? growth(kind.biome) : const <GroundCover>[]),
  ];
  final Map<int, List<PlacementRule>> onIslands = <int, List<PlacementRule>>{
    for (final (int i, IslandKind kind) in (islands?.kinds ?? const <IslandKind>[]).indexed) i + 1: kind.objects(pack),
  };
  final Map<String, Uint8List> files = models == null
      ? pack.files
      : await models(PlacementRule.files(<PlacementRule>[
          for (final List<PlacementRule> rules in placements.values.followedBy(onIslands.values))
            for (final PlacementRule rule in rules)
              if (rule.onSurface) rule,
        ]));
  if (!active()) throw const FormatException('Estimate cancelled');
  final props = await _placeObjects(
    source,
    files,
    active,
    placements,
    surface,
    regions,
    water,
    ground,
    register,
    top,
    bounds.floor,
    dryMaterials,
    onSampled,
  );
  for (final IslandSheet sheet in islands?.sheets ?? const <IslandSheet>[]) {
    final Map<int, List<int>> more = await _placeObjects(source, files, active, onIslands, surface, regions, Int32List(water.length),
        (int u, int v) => sheet.high[v * 512 + u], register, top, bounds.floor, dryMaterials, onSampled,
        sheet, <double>[for (final IslandKind kind in islands!.kinds) kind.shrink]);
    more.forEach((int column, List<int> cells) => props[column] = <int>[...?props[column], ...cells]..sort(_ascending));
  }
  if (caves != null) {
    final Set<int> changed = <int>{};
    caves.contents((int u, int y, int v, String block) {
      final (int, int)? hall = opened[(v >> 2) * n + (u >> 2)];
      if (y + _surfaceDepth >= ground(u, v) || hall != null && y >= hall.$1 && y <= hall.$2) return;
      final int column = v * 512 + u;
      if (lent.has(surface[column])) return;
      (props[column] ??= <int>[]).add(y << 16 | register(block));
      changed.add(column);
    });
    for (final int column in changed) {
      props[column]!.sort(_ascending);
    }
  }
  final RegionVolume volume = await build(props: props, dug: dug, islands: islands, skins: skins)..sign(ChunkPrint.estimate);
  if (prints != null) RegionStream.note(prints, volume.prints);
  if (caves != null && onPools != null) {
    final snapshot = CaveWater(volume.startX, volume.startZ);
    for (final MapEntry<int, (int, String)>(key: int column, value: (int y, String block)) in caves.pools.entries) {
      final u = column % n * 4, v = column ~/ n * 4;
      final fluidName = block.split(':').last;
      for (int z = v; z < v + 4; z++) {
        for (int x = u; x < u + 4; x++) {
          if (volume.caveFluids.block(x, z, bounds.floor + y) == fluidName) snapshot.columns[z * 512 + x] = block;
        }
      }
    }
    if (snapshot.columns.isNotEmpty) onPools(snapshot);
  }
  parts.report(pack);
  return volume;
}
