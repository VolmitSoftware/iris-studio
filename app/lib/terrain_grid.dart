import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'bound_maps.dart';
import 'cave_water.dart';
import 'height_fields.dart';
import 'host.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'sketch.dart';
import 'turn.dart';
import 'water.dart';
import 'water_plan.dart';
import 'water_sketch.dart';

part 'terrain_tiles.dart';

typedef _FallingColumn = ({int top, int base, HydrologyFeature feature});

/// The terrain map and the 3D preview use identical generator coordinates,
/// biome blending, channel beds and pond levels. Heights are floor-relative
/// here and converted to world Y at the boundary of each renderer.
typedef TerrainGrid = ({
  Uint16List surface,
  Uint16List regions,
  Map<int, Json> docs,
  Map<int, MapSubject> subjects,
  Int32List heights,
  Int32List water,
  List<WaterColumn?> courses,
  WaterMaterials? waterMaterials,
  Map<int, _FallingColumn> falls,
  WaterPlan? plan,

  /// The caves that hold water under dry ground, by their feature.
  Map<int, int> hidden,
});

/// The land before water, shores and single blocks are worked out.
typedef TerrainShape = ({Int32List heights, int Function(int u, int v) biome, Map<int, String> biomes});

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
  NoiseAtlas? noise,
  bool includeMaterials = false,
  Future<void> Function(TerrainShape shape)? onShape,
  void Function(int index, Json palette, int depth)? paintBank,
  void Function(int index, List decorators)? shorePlants,
}) async {
  final width = request.size;
  if (width < 4 || width % 4 != 0) {
    throw ArgumentError.value(width, 'size', 'Use a multiple of four');
  }
  final n = width ~/ 4;
  final x0 = request.x - request.scale * width / 2;
  final z0 = request.z - request.scale * width / 2;
  // Neighbouring biomes often use very different generator ranges. Feather
  // the estimates across these boundaries before interpolating block heights.
  // Keep the smoothing radius in world blocks, independent of the camera.
  final radius = (4 / request.scale).round().clamp(0, 16);
  final hydrology = objectOrEmpty(dimension['hydrology']);
  final inland =
      request.scale <= 16 &&
      flagOr(hydrology['enabled'], IrisHydrology.enabled) &&
      numberOr(hydrology['density'], IrisHydrology.density) > 0;
  // A margin lets the next grid smooth and cut the same ground along the border.
  final bool meets = inland && width * request.scale <= 512;
  final int skirt = meets ? (bankRunout / request.scale).ceil() : 0;
  // Iris widens beaches using the local rise over a three-block run.
  final int run = math.max(1, (3 / request.scale).round());
  final int margin = radius + 1 + (math.max(skirt, run) + 3) ~/ 4, span = n + 2 * margin;
  int anchor(int u, int v) => ((v + 4 * margin) >> 2) * span + ((u + 4 * margin) >> 2);
  final double cell = 4 * request.scale, westX = x0 - margin * cell, northZ = z0 - margin * cell;
  final elevation = Float32List(span * span);
  final anchors = Uint16List(span * span);
  final regionAnchors = Uint16List(span * span);
  final courses = List<WaterColumn?>.filled(width * width, null);
  final sea = bounds.sea - bounds.floor, top = bounds.span - 1;
  // Only sample generators every four blocks. Resolve water and shore
  // assignments at block resolution once the blended land heights are known.
  final cache = <String, Json>{pack.dimension: dimension};
  await nextTurn();
  if (!active()) throw const FormatException('Estimate cancelled');
  final map = sketch(
    pack,
    MapRequest('BIOME', size: span, scale: cell, water: false, region: request.region),
    seed,
    styles: noise,
    described: false,
    sampleCache: cache,
    sampleOrigin: (x: westX, z: northZ),
    sampleRegion: (i, region) => regionAnchors[i] = region,
    sample: (i, biome, altitude, _) {
      anchors[i] = biome;
      elevation[i] = sea + altitude;
    },
  );
  final docs = <int, Json>{};
  final Map<int, List<HeightField>> shapes = <int, List<HeightField>>{};
  final HeightFields? fields = noise == null ? null : HeightFields(pack, noise, seed);
  for (final id in anchors.toSet()) {
    final path = map.subjects[id]!.path;
    final doc = docs[id] = cache[path] ?? {};
    shapes[id] = fields?.of(doc) ?? const <HeightField>[];
  }
  for (int i = 0; i < anchors.length; i++) {
    if (i % 2048 == 0) {
      await nextTurn();
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final fields = shapes[anchors[i]]!;
    if (fields.isEmpty) continue;
    final double height = HeightFields.at(fields, westX + (i % span) * cell, northZ + (i ~/ span) * cell);
    if (!height.isFinite) continue;
    elevation[i] = sea + height;
  }
  final weight = (radius + 1) * (radius + 1);
  void blend(Float32List src, Float32List dst, int stride) {
    for (int i = 0; i < src.length; i++) {
      final k = (i ~/ stride) % span;
      double sum = 0;
      for (int offset = -radius; offset <= radius; offset++) {
        sum +=
            src[i + offset.clamp(-k, span - 1 - k) * stride] *
            (radius + 1 - offset.abs());
      }
      dst[i] = sum / weight;
    }
  }

  if (radius > 0) {
    final row = Float32List(span * span);
    blend(elevation, row, 1);
    blend(row, elevation, span);
  }
  final BoundMaps? maps = request.region == null ? BoundMaps.of(pack, dimension) : null;
  final BoundMaps? relief = maps != null && maps.shapesGround ? maps : null;
  double exactHeight(int u, int v) {
    final i = anchor(u, v);
    final a = (u & 3) * .25, b = (v & 3) * .25;
    double height = (elevation[i] * (1 - a) + elevation[i + 1] * a) * (1 - b) + (elevation[i + span] * (1 - a) + elevation[i + span + 1] * a) * b;
    if (relief != null) height = relief.height(x0 + u * request.scale, z0 + v * request.scale, height + bounds.floor) - bounds.floor;
    return height;
  }

  int baseHeight(int u, int v) => exactHeight(u, v).round().clamp(0, top);

  final heights = Int32List(width * width);
  final surface = Uint16List(heights.length),
      regions = Uint16List(heights.length);
  // A single surface biome needs no second assignment pass on dry maps.
  final resolveSurface =
      inland ||
      map.subjects.values
              .where((subject) => subject.path.startsWith('biomes/'))
              .take(2)
              .length >
          1;
  for (int i = 0; i < heights.length; i++) {
    if (i % 32768 == 0) {
      await nextTurn();
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final x = i % width, z = i ~/ width;
    heights[i] = baseHeight(x, z);
    if (!resolveSurface) {
      final loc = anchor(x, z);
      surface[i] = anchors[loc];
      regions[i] = regionAnchors[loc];
    }
  }
  await onShape?.call((heights: heights, biome: (int u, int v) => anchors[anchor(u, v)], biomes: <int, String>{for (final int id in docs.keys) id: map.subjects[id]!.path}));
  final double blocks = width * request.scale;
  final WaterCourses? currents = inland ? WaterCourses(pack, seed, dimension, cache, noise, x0, z0, blocks) : null;
  // The water around the map shapes the ground along its edge.
  final int edge = meets ? (bankReach / request.scale).ceil() : 0, wide = width + 2 * edge;
  final double wideX = x0 - edge * request.scale, wideZ = z0 - edge * request.scale;
  int around(int i) => (i ~/ width + edge) * wide + i % width + edge;
  final WaterRaster? raster = currents?.raster(wideX, wideZ, request.scale, wide);
  final WaterPlan? plan = currents == null || request.scale > _planned
      ? null
      : WaterPlan.of(currents, pack, seed, dimension, cache, bounds, noise, x0, z0, blocks);
  // Coastal water follows the policy of the place that it reaches.
  final List<Json>? policies = plan == null || plan.lines.isEmpty && plan.caves.isEmpty ? null : List<Json>.filled(width * width, const <String, dynamic>{});
  if (resolveSurface) {
    double slope(int i) {
      final int x = i % width, z = i ~/ width;
      final double dx = exactHeight(x + run, z) - exactHeight(x - run, z), dz = exactHeight(x, z + run) - exactHeight(x, z - run);
      return math.sqrt(dx * dx + dz * dz) / (2 * run * request.scale);
    }

    for (int v = 0; v < width; v += n) {
      for (int u = 0; u < width; u += n) {
        await nextTurn();
        if (!active()) throw const FormatException('Estimate cancelled');
        int pixel(int i) => (v + i ~/ n) * width + u + i % n;
        sketch(
          pack,
          MapRequest('BIOME', size: n, scale: request.scale, water: inland, region: request.region),
          seed,
          styles: noise,
          described: false,
          sampleCache: cache,
          sampleOrigin: (x: x0 + u * request.scale, z: z0 + v * request.scale),
          courseAt: raster == null
              ? null
              : (int i, Json scope) {
                  final int k = pixel(i);
                  policies?[k] = scope;
                  return raster.column(around(k), scope);
                },
          groundOffset: (i) => heights[pixel(i)] - sea,
          groundSlope: (i) => slope(pixel(i)),
          sampleRegion: (i, region) => regions[pixel(i)] = region,
          sample: (i, biome, altitude, course) {
            final k = pixel(i);
            surface[k] = biome;
            courses[k] = course;
          },
        );
      }
    }
  }
  final List<int> rocks = <int>[];
  final water = Int32List(width * width)
    ..fillRange(0, width * width, sea.clamp(0, top));
  for (int i = 0; i < heights.length; i++) {
    final base = heights[i];
    final course = courses[i];
    if (course == null) continue;
    final int level = water[i] = (sea + raster!.levels[around(i)]).clamp(1, top);
    if (course.rock > 0) rocks.add(i);
    heights[i] = math.min(base, level - course.depth).clamp(0, top);
  }
  final Map<int, int> hidden = <int, int>{};
  if (plan != null) {
    final WaterSketch rivers = plan.courses.rivers;
    for (final WaterLine line in plan.lines) {
      line.cut(x0, z0, request.scale, width, (int i, double depth) {
        if (heights[i] < sea || isBasin(courses[i]?.feature)) return;
        courses[i] = rivers.column(policies![i], line.section, line.feature, depth);
        water[i] = sea;
        heights[i] = math.max(0, sea - courses[i]!.depth);
      });
    }
    for (final WaterCave cave in plan.caves) {
      cave.cut(x0, z0, request.scale, width, plan.noise, (int i, int low, int level, int high, _) {
        final WaterColumn? course = courses[i];
        if (heights[i] < math.min(level, sea) || isBasin(course?.feature)) return;
        if (heights[i] > high + 1) {
          if (course == null) hidden[i] = cave.feature.code;
          return;
        }
        heights[i] = math.max(0, math.min(heights[i], low - 1));
        if (low > level) return;
        courses[i] = rivers.column(policies![i], cave.section, cave.feature, level - low + 1);
        water[i] = level;
      });
    }
  }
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
    final scopes = {
      for (final entry in cache.entries)
        if (entry.value['hydrologyPolicy'] case final Json policy)
          entry.key: policy,
    };
    final hasShore = scopes.values.any(
      (policy) => numberOr(policy['shoreBiomeWidth'], 0) > 0,
    );
    // Width and biome list inherit independently at the dry bank, not at
    // the nearest river cell. An explicit empty list clears the band.
    final bands = <(int, int), (num, List<int>)>{};
    final ids = {for (final s in map.subjects.values) s.path: s.id};
    (num, List<int>) band(int region, int biome) {
      final scope = <String, dynamic>{
        ...?scopes[pack.dimension],
        ...?scopes[map.subjects[region]!.path],
        ...?scopes[map.subjects[biome]!.path],
      };
      final keys = scope['shoreBiomes'];
      return (
        numberOr(scope['shoreBiomeWidth'], 0),
        [
          if (keys is List)
            for (final key in keys.whereType<String>())
              ?ids['biomes/$key.json'],
        ],
      );
    }

    void assign(int i, double distance) {
      final key = (regions[i], surface[i]);
      final (limit, choices) = bands.putIfAbsent(
        key,
        () => band(key.$1, key.$2),
      );
      if (distance > limit || choices.isEmpty) return;
      // Match the engine's 64-block patches, anchored to world coordinates.
      final x = ((x0 + (i % width) * request.scale) / 64).floor();
      final z = ((z0 + (i ~/ width) * request.scale) / 64).floor();
      final patch = seed ^ (x * 73856093) ^ (z * 19349663);
      surface[i] = choices[patch % choices.length];
    }

    for (int v = 0; v < width && edge > 0; v++) {
      shores.setRange(around(v * width), around(v * width) + width, courses, v * width);
      levels.setRange(around(v * width), around(v * width) + width, water, v * width);
    }
    final int tall = width + 2 * skirt;
    final Int32List ground = Int32List(tall * tall);
    int inner(int i) {
      final int u = i % tall - skirt, v = i ~/ tall - skirt;
      return u >= 0 && v >= 0 && u < width && v < width ? v * width + u : -1;
    }

    for (int v = -skirt; v < width + skirt; v++) {
      final int row = (v + skirt) * tall + skirt;
      final bool crosses = v >= 0 && v < width;
      if (crosses) ground.setRange(row, row + width, heights, v * width);
      for (int u = -skirt; u < width + skirt; u++) {
        if (crosses && u == 0) u = width;
        if (u < width + skirt) ground[row + u] = baseHeight(u, v);
      }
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
  if (resolveSurface) {
    for (final id in surface.toSet()) {
      docs[id] ??= cache[map.subjects[id]!.path] ?? {};
    }
  }
  final TerrainGrid grid = (
    surface: surface,
    regions: regions,
    docs: docs,
    subjects: map.subjects,
    heights: heights,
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

/// Match MapTileRenderer's default water, lowland, upland, rock and snow bands.
int _heightColor(int y, WorldHeight bounds) {
  int blend(int left, int right, double fraction) {
    final t = fraction.clamp(0.0, 1.0);
    int channel(int shift) {
      final a = (left >> shift) & 255, b = (right >> shift) & 255;
      return (a + (b - a) * t).round();
    }

    return channel(16) << 16 | channel(8) << 8 | channel(0);
  }

  if (y <= bounds.sea) {
    final range = (bounds.sea - bounds.floor).clamp(1, 48);
    return blend(0x14305c, 0x32709a, 1 + (y - bounds.sea) / range);
  }
  final t = (y - bounds.sea) / (bounds.ceiling - bounds.sea).clamp(1, 160);
  if (t < .45) return blend(0x4e804c, 0x978b5c, t / .45);
  if (t < .78) return blend(0x978b5c, 0x7e7770, (t - .45) / .33);
  return blend(0x7e7770, 0xe2e6e8, (t - .78) / .22);
}

bool usesTerrainGrid(Pack pack, MapRequest request) => switch (request.layer) {
  'HEIGHT' || 'BIOME' => request.structure == null,
  'RIVER' =>
    flagOr(
      objectOrEmpty(pack.read(pack.dimension)['hydrology'])['enabled'],
      IrisHydrology.enabled,
    ),
  _ => false,
};

/// The field has one sample per pixel and shares its floor and origin with
/// the block renderer. Avoid constructing the caves or decorating the world.
Future<WorldMap> estimateTerrainMap(
  Pack pack,
  int seed,
  MapRequest request,
  bool Function() active, {
  NoiseAtlas? noise,
  CaveWater? pools,
}) async {
  final dimension = pack.read(pack.dimension);
  final bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final issue?) throw FormatException(issue);
  final grid = await _mapTile(
    pack,
    seed,
    request,
    bounds,
    dimension,
    active,
    noise,
  );
  final n = request.size;
  final pixels = Pixels(n, n);
  final labels = ByteData(n * n * 2);
  final rivers = request.layer == 'RIVER';
  final overlay =
      request.layer == 'BIOME' && request.water && request.display == 'PICKS';
  // Test this against null where it is read. Behind a flag, compiled code
  // reads its fields ahead of the loop, also when there are no pools.
  final CaveWater? underground =
      (rivers || overlay) && request.scale <= 16 ? pools : null;
  final Map<int, MapSubject> subjects = rivers
      ? waterFeatures
      : <int, MapSubject>{
          for (final MapSubject s in grid.subjects.values)
            s.id: subjectOf(s.id, s.path, readOrEmpty(pack, s.path)),
        };
  var materials = rivers ? grid.waterMaterials : null;
  // A completed 3D volume contributes its own pool history. Keep those
  // additions out of cached surface tiles and other preview windows.
  if (underground != null && materials != null && underground.columns.isNotEmpty) {
    materials = WaterMaterials(
      ByteData.sublistView(
        Uint8List.fromList(materials.indices.buffer.asUint8List()),
      ),
      [...materials.palette],
    );
  }
  final poolIds = <String, int>{};
  final startX = request.x - n * request.scale / 2;
  final startZ = request.z - n * request.scale / 2;
  final overview = underground != null && request.scale > 1
      ? underground.overview(startX, startZ, n, request.scale)
      : null;
  final levels = request.layer == 'HEIGHT' ? Int16List(n * n) : null;
  late final colors = [
    for (int i = 0; i < bounds.span; i++)
      _heightColor(bounds.floor + i, bounds),
  ];
  final h = grid.heights;
  // Shade the exposed surface. Relief under a level pond belongs in Height.
  final radius = (2 / request.scale).round().clamp(1, n - 1);
  final gain = .6 / (radius * request.scale);
  int lightY(int index) =>
      levels != null ? h[index] : math.max(h[index], grid.water[index]);
  final palette = resolveMaterial(pack, dimension['fluidPalette'])?['palette'];
  final lava =
      palette is List &&
      palette.isNotEmpty &&
      resolveMaterial(
            pack,
            palette.first,
          )?['block']?.toString().split(':').last ==
          'lava';
  for (int z = 0; z < n; z++) {
    if (z % 32 == 0) {
      await nextTurn();
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    for (int x = 0; x < n; x++) {
      final i = z * n + x;
      final biome = grid.surface[i], region = grid.regions[i];
      int? feature = grid.features[i] < 0 ? null : grid.features[i];
      if (underground != null && feature == null) {
        final block = overview != null
            ? overview[i]
            : underground.at(
                (request.x + (x - n / 2) * request.scale).floor(),
                (request.z + (z - n / 2) * request.scale).floor(),
              );
        if (block != null) {
          feature = HydrologyFeatures.cavePool.code;
          if (rivers && request.scale <= 2) {
            final samples = materials ??= WaterMaterials(
              ByteData(n * n * 2),
              [],
            );
            final id = poolIds.putIfAbsent(block, () {
              final found = samples.palette.indexOf(block);
              if (found >= 0) return found + 1;
              samples.palette.add(block);
              return samples.palette.length;
            });
            samples.indices.setUint16(i * 2, id);
          }
        }
      }
      final label = rivers ? feature ?? -1 : biome;
      labels.setInt16(i * 2, label);
      levels?[i] = bounds.floor + h[i];
      final color = switch (request.layer) {
        'HEIGHT' => colors[h[i]],
        'RIVER' when feature != null => subjects[feature]!.color,
        'RIVER' when grid.water[i] > h[i] => lava ? 0x4a3025 : 0x1e344b,
        'RIVER' => 0x1c1f26,
        _ when overlay && feature != null => _overlayWater(
          subjects[biome]!.color,
          waterFeatures[feature]!.color,
        ),
        _ when overlay && grid.water[i] > h[i] => lava ? 0xb95326 : 0x346899,
        _ => subjects[biome]!.color,
      };
      var light = 1.0;
      if (request.shading) {
        final dx =
            (lightY(i + math.min(radius, n - 1 - x)) -
                lightY(i - math.min(radius, x))) *
            gain;
        final dz =
            (lightY(i + n * math.min(radius, n - 1 - z)) -
                lightY(i - n * math.min(radius, z))) *
            gain;
        light = ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz)))
            .clamp(.55, 1.25);
      }
      if (request.borders &&
          (x > 0 && grid.regions[i - 1] != region ||
              z > 0 && grid.regions[i - n] != region)) {
        light *= .38;
      }
      if (request.highlight != null &&
          subjects[label]?.path != request.highlight &&
          (rivers || subjects[region]?.path != request.highlight)) {
        light *= .29;
      }
      int shade(int shift) =>
          (((color >> shift) & 255) * light).round().clamp(0, 255);
      pixels.rgba[i] = Pixels.channels(shade(16), shade(8), shade(0));
    }
  }
  return WorldMap(
    request,
    pixels,
    labels,
    subjects,
    heights: levels,
    waterMaterials: materials,
    exact: false,
  );
}

// Iris keeps 28% of the biome color beneath the hydrology overlay.
int _overlayWater(int base, int feature) {
  int channel(int shift) =>
      ((base >> shift & 255) * .28 + (feature >> shift & 255) * .72).round();
  return channel(16) << 16 | channel(8) << 8 | channel(0);
}
