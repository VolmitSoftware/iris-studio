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
  static const Duration _pause = Duration(milliseconds: 360);
  final RegionWorker host;
  final void Function() refresh;
  final Sketches sketches;
  SketchJob<RegionSketch>? _job;
  LiveRegion(this.host, this.refresh, this.sketches);
  PreviewLink? _link;
  bool get _engine => host.hasEngine || _link != null;

  RegionInput? input;
  RegionVolume? _lastFrame;
  // Whether a sketch shows in it, and whether its caves are still missing.
  bool _rough = false, _bare = false;

  /// The chunks of Iris so far, and what stands in for the others.
  RegionVolume? _iris;
  ({RegionVolume volume, bool rough, bool bare})? _behind;
  // Retain the previous frame across rapid edits and coordinate changes.
  // Only display it when it actually belongs to the requested region.
  RegionVolume? get area =>
      _lastFrame?.x == input?.x && _lastFrame?.z == input?.z
      ? _lastFrame
      : null;

  /// The caves of [area], once it has them.
  RegionVolume? get cavities => _bare ? null : area?.cavities;
  RegionVolume? get caveFluids => _bare ? null : area?.caveFluids;
  SliceCamera? terrainSlice, caveSlice, sideCamera;

  /// The zoom of each view of the region.
  final Map<String, TerrainLens> lenses = <String, TerrainLens>{};
  Timer? _timer;
  int _version = 0;
  bool _closed = false;
  // Rivers, caves and all that stands on the ground come from Studio.
  static const String _ground = 'Iris ground · sketched details';
  String _status = '';
  String get status => _rough && !ready && _engine && area != null ? 'Draft · $_status' : _status;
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

  /// The group that Iris works on. A request beside it would restart Iris.
  Future<void>? _busy;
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
    // An open Iris engine can go on, also with the water plan of a neighboring MCA.
    final bool moved = !first && _link == link && input?.pack == pack && input?.seed == seed;
    final KeptSketches memory = KeptSketches.of(sketches);
    final KeptRegion? kept = force ? null : memory.region(next);
    if (!force && link == null) {
      final RegionVolume? done = host.hasEngine ? memory.finished(next, host) : kept?.value.volume;
      if (done != null) {
        final bool shown = ready && identical(_lastFrame, done);
        if (!first && !ready && !moved && _engine) _stop();
        input = next;
        _link = null;
        if (shown) return;
        _version++;
        _timer?.cancel();
        _job?.cancel();
        host.hasEngine ? _finish(done) : _show(kept!.value, kept.inputs);
        return;
      }
    }
    // An edit renews the last picture of Iris group by group. A sketch shows
    // other land, so it never takes the place of such a picture.
    final bool pictured = !_rough && input?.pack.key == pack.key && _lastFrame?.x == next.x && _lastFrame?.z == next.z;
    final RegionVolume? last = pictured && input?.seed == seed ? _lastFrame : null;
    if (!first && _engine && (!moved || force || _link != null && !ready)) _stop();
    input = next;
    final id = ++_version;
    _timer?.cancel();
    _job?.cancel();
    _link = link;
    waterChanged = false;
    _pools = null;
    _inputs = null;
    exact = ready = false;
    error = null;
    problem = null;
    _iris = null;
    _behind = pictured
        ? last == null ? null : (volume: last, rough: false, bare: false)
        : kept == null ? null : (volume: kept.value.volume, rough: true, bare: false);
    if (_behind != null) _draw();
    _status = area == null ? 'Preparing terrain…' : 'Updating…';
    void start() {
      if (!_engine || kept == null && !pictured) unawaited(_sketch(next, id));
      if (!_engine) return;
      moved && !force ? _timer = Timer(_pause, () => _render(next, id)) : unawaited(_render(next, id));
    }

    _timer = Timer(first || force || moved ? Duration.zero : _pause, start);
  }

  void _stop() {
    _busy = null;
    host.cancelLiveRegion();
  }

  void _draw() {
    final RegionVolume? behind = _behind?.volume;
    _lastFrame = behind == null ? _iris : _iris?.over(behind) ?? behind;
    _rough = _behind?.rough ?? false;
    _bare = _behind?.bare ?? false;
  }

  void _settle(RegionVolume volume, {required bool generated}) {
    _iris = _behind = null;
    _lastFrame = volume;
    _bare = false;
    _rough = !generated;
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
      _ground,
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
    _status = 'Generated by Iris';
  }

  /// Draws the whole region offline. With Iris it shows until the first group
  /// arrives. The two would not fit together.
  Future<void> _sketch(RegionInput source, int id) async {
    final bool alone = !_engine;
    bool current() => !_closed && id == _version && !ready && (alone || _iris == null);
    try {
      // An earlier picture of this region says more than its bare land.
      final SketchJob<RegionSketch> job = _job = sketches.region(source, onLand: area != null ? null : (RegionVolume land) {
        if (!current()) return;
        _behind = (volume: land, rough: true, bare: true);
        _draw();
        if (alone) _status = '$_ground · Updating…';
        refresh();
      });
      final RegionSketch estimate = await job.result;
      if (job.inputs case final PreviewInputs inputs?) {
        KeptSketches.of(sketches).addRegion(source.seed, estimate, inputs);
      }
      if (!current()) return;
      if (alone) {
        _show(estimate, job.inputs);
      } else {
        _behind = (volume: estimate.volume, rough: true, bare: false);
        _draw();
      }
      refresh();
    } catch (e) {
      if (!current() || !alone) return;
      error = problemText(e);
      problem = e is NoiseProblem ? e : null;
      _status = 'Estimate unavailable';
      refresh();
    }
  }

  Future<void> _render(RegionInput source, int id) async {
    bool current() => !_closed && id == _version;
    final watch = Stopwatch()..start();
    void report(String activity, [double? fraction]) {
      if (!current() || watch.elapsedMilliseconds < 200) return;
      watch.reset();
      _status = activity;
      refresh();
    }

    try {
      final RegionVolume volume;
      if (_link case final remote?) {
        final raw = await remote.generateRegion(
          source.pack,
          source.seed,
          source.x,
          source.z,
          report,
        );
        if (!current()) return;
        volume = RegionVolume.read(raw);
        if (volume.chunks != 32 ||
            volume.x != source.x ||
            volume.z != source.z) {
          throw const FormatException('Iris returned a different region');
        }
      } else {
        await _busy;
        if (!current()) return;
        final RegionStream stream = RegionStream(source.x, source.z);
        // Start at the centre. Keep a single Iris engine open for all groups.
        const order = [5, 6, 10, 9, 8, 4, 0, 1, 2, 3, 7, 11, 15, 14, 13, 12];
        for (final (i, tile) in order.indexed) {
          final x = source.x + tile ~/ 4 * 8, z = source.z + tile % 4 * 8;
          final Future<Uint8List> group = host.liveRegion(source.pack, source.seed, x, z, (
            text, [
            fraction,
          ]) {
            if (i == 0 && !text.startsWith('Generated ')) {
              report(text, fraction);
            }
          }, chunks: 8);
          _busy = group.then<void>((_) {}, onError: (_) {});
          final raw = await group;
          if (!current()) return;
          final result = RegionVolume.read(raw);
          if (result.x != x || result.z != z) {
            throw const FormatException('Wrong Iris tile');
          }
          _iris = stream.append(result);
          if (_behind?.rough == true) _behind = null;
          if (i == order.length - 1) break;
          _status = 'Iris · ${(i + 1) * 64} / 1,024 chunks';
          _draw();
          refresh();
          if (!current()) return;
        }
        volume = _iris!;
        KeptSketches.of(sketches).addFinished(source, volume, host);
      }
      _job?.cancel();
      _finish(volume);
      waterChanged = _link == null;
    } catch (e) {
      if (!current()) return;
      error = problemText(e);
      _status = area == null
          ? 'Generation failed'
          : 'Update failed · Incomplete region';
    }
    refresh();
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    _job?.cancel();
    if (_engine) host.cancelLiveRegion();
  }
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
    RegionInput source, Json dimension, WorldHeight bounds, CaveStyles styles, TerrainShape shape, bool Function() active) {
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
  final Map<int, SurfaceLayers> layers = <int, SurfaceLayers>{
    for (final MapEntry<int, String>(key: int id, value: String path) in shape.biomes.entries)
      id: SurfaceLayers(pack, _document(pack, path), dimension, styles, top, (Object? layer, CaveField? _) {
        final int block = first(layer, 'minecraft:stone');
        return (int x, int y, int z) => block;
      }),
  };
  // The depth and the block of every layer in a cell, from the ground down.
  final List<List<(int, int)>> cells = List<List<(int, int)>>.generate(n * n, (int i) {
    final int u = i % n * 4, v = i ~/ n * 4, height = shape.height(u, v);
    final SurfaceLayers stack = layers[shape.biome(u, v)]!;
    final int count = stack.lay(source.x * 16 + u, source.z * 16 + v, height, 0);
    return <(int, int)>[for (int k = 0; k < count; k++) (height + 1 - stack.starts[k], stack.blocks[k])];
  });
  return RegionVolume.estimate(source.x, source.z, bounds.floor, bounds.span, names.keys.toList(), (int u, int v, void Function(int y, int id) emit) {
    final int height = shape.height(u, v);
    final List<(int, int)> cell = cells[(v >> 2) * n + (u >> 2)];
    emit(0, stone);
    for (int k = cell.length - 1, last = 0; k >= 0; k--) {
      final (int depth, int block) = cell[k];
      if (height + 1 - depth <= last) continue;
      last = height + 1 - depth;
      emit(last, block);
    }
    if (height < sea) emit(height + 1, fluid);
    if (math.max(height, sea) < top) emit(math.max(height, sea) + 1, 0);
  }, active);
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
  bool outlined = false;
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
              onLand(await _outline(source, dimension, bounds, styles, shape, active));
              outlined = true;
            },
      paintBank: (int index, Json palette, int depth) => banks[index] = (palette, depth),
      shorePlants: flagOr(dimension['decorate'], IrisDimension.decorate)
          ? (int index, List<dynamic> rows) => shores[index] = rows
          : null,
    );
    return (grid: grid, banks: banks, shores: shores);
  });
  final (:TerrainGrid grid, :Map<int, (Json, int)> banks, :Map<int, List<dynamic>> shores) = land;
  final surface = grid.surface, regions = grid.regions;
  final Map<int, Json> docs = <int, Json>{
    for (final int id in grid.docs.keys) id: _document(pack, grid.subjects[id]!.path),
  };
  final water = grid.water, heights = grid.heights, courses = grid.courses;
  final top = bounds.span - 1;
  final names = <String, int>{'minecraft:air': 0};
  int register(String key) => names.putIfAbsent(key, () => names.length);
  math.Random dice() => math.Random(source.seed ^ source.x * 65537 ^ source.z);
  math.Random rng = dice();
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
    layers[id] = strata(doc);
  }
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
        final cells = props[v * 512 + u];
        final bool aloft = islands != null && islands.over(v * 512 + u);
        final emit = cells == null && !aloft ? output : record;
        final i = (v >> 2) * n + (u >> 2), h = ground(u, v);
        final int column = v * 512 + u, wx = source.x * 16 + u, wz = source.z * 16 + v;
        final SurfaceLayers stack = layers[surface[column]]!;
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
        final wet = water[column];
        var air = (wet > h ? wet : h) + 1;
        if (wet > h) {
          final id = waterMaterials?.indices.getUint16(column * 2) ?? 0;
          final fall = grid.falls[column];
          final liquid = id == 0 ? fluid(wx, 0, wz) : fluids[fall?.base ?? id];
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
  if (onLand != null && (!outlined || watch.elapsedMilliseconds > 1000)) {
    onLand(await build());
    rng = dice();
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
      (props[column] ??= <int>[]).add(y << 16 | register(block));
      changed.add(column);
    });
    for (final int column in changed) {
      props[column]!.sort(_ascending);
    }
  }
  final RegionVolume volume = await build(props: props, dug: dug, islands: islands, skins: skins);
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
