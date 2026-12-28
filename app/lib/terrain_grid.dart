import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'cave_water.dart';
import 'host.dart';
import 'iris_data.dart';
import 'iris_noise.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'land_docs.dart';
import 'land_map.dart' show MapWater, dryGround;
import 'map_colours.dart';
import 'materials.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'turn.dart';
import 'water.dart';
import 'water_plan.dart';
import 'water_sketch.dart';

part 'river_map.dart';
part 'terrain_tiles.dart';

typedef _FallingColumn = ({int top, int base, HydrologyFeature feature});

/// The ground of Iris with estimated rivers, for the river map and the 3D
/// preview. Both get the same beds and pond levels. Heights are floor-relative
/// here and converted to world Y at the boundary of each renderer.
typedef TerrainGrid = ({
  Uint16List surface,
  Uint16List regions,
  Map<int, Json> docs,
  Map<int, MapSubject> subjects,
  Int32List heights,

  /// The heights before their water, the same list where the map has no rivers.
  Int32List natural,
  Int32List water,
  List<WaterColumn?> courses,
  WaterMaterials? waterMaterials,
  Map<int, _FallingColumn> falls,
  WaterPlan? plan,

  /// The caves that hold water under dry ground, by their feature.
  Map<int, int> hidden,
});

/// The same land with other [heights], which has -1 for a column without ground, and without water where it is [dry].
TerrainGrid raised(TerrainGrid grid, int Function(int column) heights, bool Function(int column) dry) => (
  surface: grid.surface,
  regions: grid.regions,
  docs: grid.docs,
  subjects: grid.subjects,
  heights: Int32List.fromList(<int>[for (int column = 0; column < grid.heights.length; column++) heights(column)]),
  natural: grid.natural,
  water: Int32List.fromList(<int>[for (int column = 0; column < grid.water.length; column++) dry(column) ? -1 : grid.water[column]]),
  courses: grid.courses,
  falls: grid.falls,
  waterMaterials: grid.waterMaterials,
  plan: grid.plan,
  hidden: grid.hidden,
);

/// The land before its water, for a first look. Heights are floor-relative.
typedef TerrainShape = ({int Function(int u, int v) height, int Function(int u, int v) biome, Map<int, String> biomes});

// Weighted palettes must make the same choice at a block on the map and
// in 3D, independent of how many decorators or layers were sampled first.
WaterMaterials _waterMaterials(
  Pack pack,
  Json dimension,
  List<WaterColumn?> courses,
  MapRequest request,
  int seed,
  Map<int, WaterFall> drops,
  Map<int, _FallingColumn> falls,
) {
  final width = request.size, scale = request.scale;
  final left = request.x - width * scale / 2;
  final top = request.z - width * scale / 2;
  final palette = <String, int>{};
  int encode(String key) => palette.putIfAbsent(key, () => palette.length + 1);
  final profiles = <String, List<(int, int)>>{};
  void add(String name, Object? fluid) {
    final rows = resolveMaterial(pack, fluid)?['palette'];
    if (rows is! List) return;
    final choices = <(int, int)>[];
    var total = 0;
    for (final item in rows) {
      final block = resolveMaterial(pack, item);
      if (block == null || block['block'] is! String) continue;
      final key = resolveBlock(pack, blockWithState(block)).key;
      total += weightOf(block);
      choices.add((total, encode(key)));
    }
    if (choices.isNotEmpty) profiles[name] = choices;
  }

  add(seaFluid, dimension['fluidPalette']);
  for (final Json profile in waterRows(objectOrEmpty(dimension['hydrology']), 'fluids')) {
    add('${profile["name"] ?? IrisFluidProfile.name}', profile['palette']);
  }
  int material(int i, String fluid) {
    final choices = profiles[fluid];
    if (choices == null) return encode('minecraft:water');
    if (choices.length == 1) return choices.first.$2;
    final hash =
        seed ^
        ((left + (i % width) * scale).floor() * 73856093) ^
        ((top + (i ~/ width) * scale).floor() * 19349663);
    final roll = (hash & 0x7fffffff) % choices.last.$1;
    return choices.firstWhere((e) => roll < e.$1).$2;
  }

  final ids = ByteData(courses.length * 2);
  for (int i = 0; i < courses.length; i++) {
    final c = courses[i];
    if (c == null) continue;
    final base = material(i, c.fluid);
    final drop = drops[i];
    if (drop == null) {
      ids.setUint16(i * 2, base);
    } else {
      final column = falls[i]!;
      falls[i] = (top: column.top, base: base, feature: column.feature);
      ids.setUint16(i * 2, material(drop.source, drop.fluid));
    }
  }
  return WaterMaterials(ids, palette.keys.toList());
}

/// The most blocks per sample at which inlets, deltas and caves are laid out.
const double _planned = 4;

Future<TerrainGrid> sampleTerrainGrid(
  Pack pack,
  int seed,
  MapRequest request,
  WorldHeight bounds,
  Json dimension,
  bool Function() active, {
  required PackNoise noise,
  bool includeMaterials = false,
  Future<void> Function(TerrainShape shape)? onShape,
  void Function(int index, Json palette, int depth)? paintBank,
  void Function(int index, List decorators)? shorePlants,
}) async {
  final int width = request.size;
  final double scale = request.scale;
  final double x0 = request.x - scale * width / 2, z0 = request.z - scale * width / 2;
  final LandDocs docs = LandDocs.open(noise, pack, seed, region: request.region);
  final IrisWorld world = docs.land.world;
  final Json hydrology = objectOrEmpty(dimension['hydrology']);
  final bool inland = _flows(hydrology, scale);
  // A margin lets the next grid cut the same ground along the border.
  final bool meets = inland && width * scale <= 512;
  final int skirt = meets ? (bankRunout / scale).ceil() : 0, tall = width + 2 * skirt;
  final int sea = bounds.sea - bounds.floor, top = bounds.span - 1;
  int level(double height) => (height - bounds.floor).round().clamp(0, top);

  Future<void> fill(Map<Ground, TypedData> rows, NoiseArea area) async {
    final bool done = await inPieces(0, area.height, docs.land.rows, active, (int from, int to) => world.fill(<Ground, TypedData>{
      for (final MapEntry<Ground, TypedData>(key: Ground ground, value: TypedData all) in rows.entries)
        ground: all is Uint16List
            ? Uint16List.sublistView(all, from * area.width, to * area.width)
            : Float32List.sublistView(all as Float32List, from * area.width, to * area.width),
    }, area, from, to));
    if (!done) throw const FormatException('Estimate cancelled');
  }

  if (onShape != null) {
    final int n = (width / 4).ceil();
    final Float32List high = Float32List(n * n);
    final Uint16List biomes = Uint16List(n * n);
    await fill(<Ground, TypedData>{Ground.biome: biomes, Ground.height: high}, NoiseArea(x: x0, z: z0, step: 4 * scale, width: n, height: n));
    int at(int u, int v) => v ~/ 4 * n + u ~/ 4;
    await onShape((
      height: (int u, int v) => level(high[at(u, v)]),
      biome: (int u, int v) => biomes[at(u, v)],
      biomes: <int, String>{for (final int id in biomes.toSet()) id: docs.path(id)},
    ));
  }
  final Float32List high = Float32List(tall * tall);
  final Uint16List biomes = Uint16List(tall * tall), around = Uint16List(tall * tall);
  await fill(<Ground, TypedData>{Ground.region: around, Ground.surface: biomes, Ground.height: high},
      NoiseArea(x: x0, z: z0, step: scale, width: tall, height: tall, column: skirt, row: skirt));
  final Int32List ground = Int32List(tall * tall);
  for (int i = 0; i < ground.length; i++) {
    ground[i] = level(high[i]);
  }
  final Int32List heights = Int32List(width * width);
  final Uint16List surface = Uint16List(heights.length), regions = Uint16List(heights.length);
  for (int v = 0; v < width; v++) {
    final int row = v * width, from = (v + skirt) * tall + skirt;
    heights.setRange(row, row + width, ground, from);
    surface.setRange(row, row + width, biomes, from);
    for (int u = 0; u < width; u++) {
      regions[row + u] = around[from + u] + docs.regions;
    }
  }
  final Int32List natural = inland ? Int32List.fromList(heights) : heights;
  // The water around the map shapes the ground along its edge.
  final int edge = meets ? (bankReach / scale).ceil() : 0, wide = width + 2 * edge;
  final double wideX = x0 - edge * scale, wideZ = z0 - edge * scale;
  final _Water laid = inland
      ? await _layWater(docs, seed, request, heights, (int i) => docs.policy(regions[i], surface[i]), edge, sea, top, active)
      : _Water.none(width * width, sea.clamp(0, top));
  final (:List<WaterColumn?> courses, :Int32List water, :Map<int, int> hidden, :WaterCourses? currents, :WaterRaster? raster, :WaterPlan? plan) = laid.parts;
  final List<int> rocks = laid.rocks;
  int inside(int i) => (i ~/ width + edge) * wide + i % width + edge;
  WaterMaterials? waterMaterials;
  final falls = <int, _FallingColumn>{};
  final bool wet = courses.any((WaterColumn? c) => c != null);
  final List<WaterColumn?> shores = edge == 0 ? courses : List<WaterColumn?>.filled(wide * wide, null);
  final Int32List levels = edge == 0 ? water : (Int32List(shores.length)..fillRange(0, shores.length, sea.clamp(0, top)));
  bool near = wet;
  if (currents != null && meets) {
    final WaterLand land = plan?.land ?? currents.land;
    for (int v = 0; v < wide; v++) {
      for (int u = 0; u < wide; u++) {
        if (u == edge && v >= edge && v < wide - edge) u += width;
        final int i = v * wide + u;
        final WaterColumn? column = raster!.near(i, land);
        if (column == null) continue;
        near = true;
        shores[i] = column;
        levels[i] = (sea + raster.levels[i]).clamp(1, top);
      }
    }
    for (final WaterLine line in plan?.lines ?? const <WaterLine>[]) {
      line.cut(wideX, wideZ, request.scale, wide, (int i, double depth) {
        final int u = i % wide, v = i ~/ wide;
        if (u >= edge && u < wide - edge && v >= edge && v < wide - edge || isBasin(shores[i]?.feature)) return;
        final double x = wideX + u * request.scale, z = wideZ + v * request.scale;
        if (land.height(x, z) < -.5) return;
        near = true;
        shores[i] = currents.rivers.column(land.policy(land.at(x, z)), line.section, line.feature, depth);
        levels[i] = sea;
      });
    }
  }
  if (near) {
    final materials = request.layer == 'RIVER' || includeMaterials;
    final overlay =
        request.layer == 'BIOME' && request.water && request.display == 'PICKS';
    if (wet && request.scale <= 2 && (materials || overlay)) {
      final drops = !mantleWaterEnabled(dimension)
          ? const <int, WaterFall>{}
          : sketchFalls(courses, water, hydrology, scale: request.scale);
      drops.forEach((i, drop) {
        final level = water[drop.source];
        falls[i] = (
          top: level,
          base: 0,
          feature: dropFeature(
            courses[drop.source]!,
            courses[i]!,
            level - water[i],
          ),
        );
      });
      if (materials) {
        sealWaterEdges(
          courses,
          water,
          heights,
          hydrology,
          seed,
          x0,
          z0,
          scale: request.scale,
        );
        waterMaterials = _waterMaterials(
          pack,
          dimension,
          courses,
          request,
          seed,
          drops,
          falls,
        );
      }
    }
    // Width and biome list inherit independently at the dry bank, not at
    // the nearest river cell. An explicit empty list clears the band.
    final Map<(int, int), (num, List<int>)> bands = <(int, int), (num, List<int>)>{};
    (num, List<int>) band(int region, int biome) {
      final Json scope = docs.policy(region, biome);
      final Object? keys = scope['shoreBiomes'];
      return (
        numberOr(scope['shoreBiomeWidth'], 0),
        <int>[
          if (keys is List<dynamic>)
            for (final String key in keys.whereType<String>()) ?docs.biome(key),
        ],
      );
    }

    final bool hasShore = <(int, int)>{for (int i = 0; i < surface.length; i++) (regions[i], surface[i])}
        .any(((int, int) place) => (bands[place] = band(place.$1, place.$2)).$1 > 0);
    void assign(int i, double distance) {
      final (int, int) key = (regions[i], surface[i]);
      final (num limit, List<int> choices) = bands[key] ??= band(key.$1, key.$2);
      if (distance > limit || choices.isEmpty) return;
      // Match the engine's 64-block patches, anchored to world coordinates.
      final x = ((x0 + (i % width) * request.scale) / 64).floor();
      final z = ((z0 + (i ~/ width) * request.scale) / 64).floor();
      final patch = seed ^ (x * 73856093) ^ (z * 19349663);
      surface[i] = choices[patch % choices.length];
    }

    for (int v = 0; v < width && edge > 0; v++) {
      shores.setRange(inside(v * width), inside(v * width) + width, courses, v * width);
      levels.setRange(inside(v * width), inside(v * width) + width, water, v * width);
    }
    int inner(int i) {
      final int u = i % tall - skirt, v = i ~/ tall - skirt;
      return u >= 0 && v >= 0 && u < width && v < width ? v * width + u : -1;
    }

    for (int v = 0; v < width; v++) {
      final int row = (v + skirt) * tall + skirt;
      ground.setRange(row, row + width, heights, v * width);
    }
    await sketchBanks(
      shores,
      levels,
      ground,
      hydrology,
      active,
      scale: request.scale,
      grade: (int i) => levels[i] == (sea + raster!.levels[i]).clamp(1, top) ? sea + raster.grades[i] : levels[i].toDouble(),
      paint: paintBank == null
          ? null
          : (int i, Json palette, int depth) {
              if (inner(i) case final int k when k >= 0) paintBank(k, palette, depth);
            },
      shorePlants: shorePlants == null
          ? null
          : (int i, List<dynamic> decorators) {
              if (inner(i) case final int k when k >= 0) shorePlants(k, decorators);
            },
      shoreBiome: !hasShore
          ? null
          : (int i, double distance) {
              if (inner(i) case final int k when k >= 0) assign(k, distance);
            },
    );
    for (int v = 0; v < width; v++) {
      heights.setRange(v * width, (v + 1) * width, ground, (v + skirt) * tall + skirt);
    }
    for (final int i in rocks) {
      final WaterColumn? course = courses[i];
      if (course == null || course.rock == 0) continue;
      heights[i] = math.min(top, water[i] + course.rock);
      courses[i] = null;
      waterMaterials?.indices.setUint16(i * 2, 0);
      falls.remove(i);
      if (course.bank.rock ?? course.bed case final Json palette) paintBank?.call(i, palette, course.rock + course.depth);
    }
  }
  final TerrainGrid grid = (
    surface: surface,
    regions: regions,
    docs: <int, Json>{for (final int id in surface.toSet()) id: docs.doc(id)},
    subjects: docs.subjects,
    heights: heights,
    natural: natural,
    water: water,
    courses: courses,
    falls: falls,
    waterMaterials: waterMaterials,
    plan: plan,
    hidden: hidden,
  );
  if (pack is PackTrace &&
      includeMaterials &&
      inland &&
      width == 512 &&
      request.scale == 1 &&
      request.x % 512 == 256 &&
      request.z % 512 == 256) {
    _remember((
      seed: seed,
      x: _region(request.x),
      z: _region(request.z),
      inputs: pack.inputs,
      tile: _TerrainTile(grid),
    ));
  }
  return grid;
}

/// The water that was laid on a map, and what it came from.
class _Water {
  final ({
    List<WaterColumn?> courses,
    Int32List water,
    Map<int, int> hidden,
    WaterCourses? currents,
    WaterRaster? raster,
    WaterPlan? plan,
  }) parts;

  /// Columns with a rock in the water.
  final List<int> rocks;
  _Water(this.parts, this.rocks);
  factory _Water.none(int columns, int level) => _Water((
    courses: List<WaterColumn?>.filled(columns, null),
    water: Int32List(columns)..fillRange(0, columns, level),
    hidden: <int, int>{},
    currents: null,
    raster: null,
    plan: null,
  ), <int>[]);

  /// The feature of every column, or -1.
  Int8List get features {
    final Int8List found = Int8List(parts.courses.length);
    for (int i = 0; i < found.length; i++) {
      found[i] = parts.courses[i]?.feature.code ?? parts.hidden[i] ?? -1;
    }
    return found;
  }
}

/// Whether rivers show at this scale.
bool _flows(Json hydrology, double scale) =>
    scale <= 16 &&
    flagOr(hydrology['enabled'], IrisHydrology.enabled) &&
    numberOr(hydrology['density'], IrisHydrology.density) > 0;

/// Cuts rivers, ponds and coastal water into [heights], which are floor-relative.
Future<_Water> _layWater(LandDocs docs, int seed, MapRequest request, Int32List heights, Json Function(int index) policy, int edge,
    int sea, int top, bool Function() active) async {
  final int width = request.size, wide = width + 2 * edge;
  final double scale = request.scale, x0 = request.x - scale * width / 2, z0 = request.z - scale * width / 2;
  final WaterCourses currents = await WaterCourses.of(docs, seed, x0, z0, width * scale, active);
  await nextTurn();
  if (!active()) throw const FormatException('Estimate cancelled');
  final WaterRaster raster = currents.raster(x0 - edge * scale, z0 - edge * scale, scale, wide);
  final WaterPlan? plan = scale > _planned ? null : await WaterPlan.of(currents, docs, seed, x0, z0, width * scale, active);
  int inside(int i) => (i ~/ width + edge) * wide + i % width + edge;
  final List<WaterColumn?> courses = List<WaterColumn?>.filled(width * width, null);
  final Int32List water = Int32List(width * width)..fillRange(0, width * width, sea.clamp(0, top));
  final List<int> rocks = <int>[];
  bool dry(int i) => heights[i] < sea || identical(policy(i), LandDocs.borrowed);
  for (int i = 0; i < heights.length; i++) {
    if (i % 65536 == 0) {
      await nextTurn();
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    if (!raster.wet(inside(i)) || dry(i)) continue;
    final WaterColumn? course = courses[i] = raster.column(inside(i), policy(i));
    if (course == null) continue;
    final int level = water[i] = (sea + raster.levels[inside(i)]).clamp(1, top);
    if (course.rock > 0) rocks.add(i);
    heights[i] = math.min(heights[i], level - course.depth).clamp(0, top);
  }
  final Map<int, int> hidden = <int, int>{};
  if (plan != null) {
    final WaterSketch rivers = currents.rivers;
    for (final WaterLine line in plan.lines) {
      line.cut(x0, z0, scale, width, (int i, double depth) {
        if (dry(i) || isBasin(courses[i]?.feature)) return;
        courses[i] = rivers.column(policy(i), line.section, line.feature, depth);
        water[i] = sea;
        heights[i] = math.max(0, sea - courses[i]!.depth);
      });
    }
    for (final WaterCave cave in plan.caves) {
      cave.cut(x0, z0, scale, width, plan.noise, sea, (int i, int low, int high) {
        final WaterColumn? course = courses[i];
        if (heights[i] < sea || isBasin(course?.feature) || identical(policy(i), LandDocs.borrowed)) return;
        if (heights[i] > high + 1) {
          if (course == null) hidden[i] = HydrologyFeatures.grotto.code;
          return;
        }
        heights[i] = math.max(0, math.min(heights[i], low - 1));
        if (low > sea) return;
        courses[i] = rivers.column(policy(i), cave.section, HydrologyFeatures.grotto, sea - low + 1);
        water[i] = sea;
      });
    }
  }
  return _Water((courses: courses, water: water, hidden: hidden, currents: currents, raster: raster, plan: plan), rocks);
}
