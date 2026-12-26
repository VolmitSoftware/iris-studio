part of 'terrain_grid.dart';

/// Whether the map shows the blocks of its water, and so needs the banks and falls of the 3D preview.
bool showsWaterBlocks(MapRequest request) => request.layer == 'RIVER' && request.scale <= 2;

/// Whether water has a place on the map, on its own or over the biomes.
bool showsRivers(MapRequest request) =>
    request.layer == 'RIVER' || request.layer == 'BIOME' && request.water && request.display == 'PICKS';

/// Whether the map shows what rivers do to the ground beside them.
bool showsBanks(MapRequest request) => request.layer == 'HEIGHT' || request.layer == 'BIOME' && _inTiles(request);

/// Whether estimated rivers change the map of [request].
bool hasRivers(Pack pack, MapRequest request) =>
    (showsRivers(request) || showsBanks(request)) &&
    _flows(objectOrEmpty(readOrEmpty(pack, pack.dimension)['hydrology']), request.scale);

/// The water of the map of [request]. [pools] are those of a finished region.
Future<MapWater> estimateWater(
  Pack pack,
  int seed,
  MapRequest request,
  bool Function() active, {
  required PackNoise noise,
  CaveWater? pools,
}) async {
  final Json dimension = pack.read(pack.dimension);
  final WorldHeight bounds = _bounds(dimension, pack);
  final int n = request.size;
  final Int8List features;
  Int16List? beds;
  Uint16List? surface;
  List<MapSubject> banks = const <MapSubject>[];
  if (!_flows(objectOrEmpty(dimension['hydrology']), request.scale)) {
    features = Int8List(n * n)..fillRange(0, n * n, -1);
  } else if (_inTiles(request)) {
    final _TerrainTile tile = await _mapTile(pack, seed, request, bounds, dimension, active, noise);
    features = Int8List.fromList(tile.features);
    if (showsBanks(request)) {
      final IrisWorld world = noise.land(pack, seed, region: request.region).world;
      surface = Uint16List.fromList(tile.surface);
      banks = <MapSubject>[
        for (final MapSubject subject in tile.subjects.values.skip(world.biomes.length + world.regions.length))
          subjectOf(subject.id, subject.path, readOrEmpty(pack, subject.path)),
      ];
    }
    if (request.layer == 'HEIGHT') {
      beds = Int16List(n * n);
      for (int i = 0; i < beds.length; i++) {
        beds[i] = tile.heights[i] + bounds.floor;
      }
    }
  } else {
    final LandDocs docs = LandDocs.open(noise, pack, seed, region: request.region);
    final double x0 = request.x - request.scale * n / 2, z0 = request.z - request.scale * n / 2;
    final int margin = 2, left = (x0 / WaterCourses.cell).floor() - margin, top = (z0 / WaterCourses.cell).floor() - margin;
    // From afar the height between the cells of the rivers is enough.
    final WaterLand land = await WaterLand.sample(
        docs, left, top, (n * request.scale / WaterCourses.cell).ceil() + 1 + 2 * margin, active, WaterCourses.cell);
    double east(int i) => x0 + i % n * request.scale;
    double south(int i) => z0 + i ~/ n * request.scale;
    final int sea = bounds.sea - bounds.floor, highest = bounds.span - 1;
    final Int32List heights = Int32List(n * n);
    for (int i = 0; i < heights.length; i++) {
      heights[i] = (sea + land.height(east(i), south(i))).round().clamp(0, highest);
    }
    final _Water laid =
        await _layWater(docs, seed, request, heights, (int i) => land.policy(land.at(east(i), south(i))), 0, sea, highest, active);
    features = laid.features;
    if (request.layer == 'HEIGHT') {
      beds = Int16List(n * n);
      for (int i = 0; i < beds.length; i++) {
        beds[i] = laid.parts.courses[i] == null ? dryGround : heights[i] + bounds.floor;
      }
    }
  }
  if (pools != null) {
    _eachPool(request, pools, (int i, String block) {
      if (features[i] < 0) features[i] = HydrologyFeatures.cavePool.code;
    });
  }
  return (features: features, heights: beds, surface: surface, banks: banks);
}

WorldHeight _bounds(Json dimension, Pack pack) {
  final WorldHeight bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final String issue?) throw FormatException(issue);
  return bounds;
}

/// Calls [visit] for every pixel over a pool of a cave.
void _eachPool(MapRequest request, CaveWater pools, void Function(int index, String block) visit) {
  final int n = request.size;
  final double startX = request.x - n * request.scale / 2, startZ = request.z - n * request.scale / 2;
  final Map<int, String>? overview = request.scale > 1 ? pools.overview(startX, startZ, n, request.scale) : null;
  for (int i = 0; i < n * n; i++) {
    final String? block = overview != null
        ? overview[i]
        : pools.at((startX + i % n * request.scale).floor(), (startZ + i ~/ n * request.scale).floor());
    if (block != null) visit(i, block);
  }
}

/// The rivers with the blocks of their water. The field has one sample per pixel and shares its floor and origin with
/// the block renderer. Avoid constructing the caves or decorating the world.
Future<WorldMap> estimateRiverMap(
  Pack pack,
  int seed,
  MapRequest request,
  bool Function() active, {
  required PackNoise noise,
  CaveWater? pools,
}) async {
  final Json dimension = pack.read(pack.dimension);
  final _TerrainTile grid = await _mapTile(pack, seed, request, _bounds(dimension, pack), dimension, active, noise);
  final int n = request.size;
  final Pixels pixels = Pixels(n, n);
  final ByteData labels = ByteData(n * n * 2);
  final Int8List features = Int8List.fromList(grid.features);
  WaterMaterials? materials = grid.waterMaterials;
  if (pools != null && pools.columns.isNotEmpty) {
    // A finished region brings its own pools. They stay out of the kept tiles.
    final WaterMaterials own = materials = materials == null
        ? WaterMaterials(ByteData(n * n * 2), <String>[])
        : WaterMaterials(ByteData.sublistView(Uint8List.fromList(Uint8List.sublistView(materials.indices))), <String>[...materials.palette]);
    final Map<String, int> ids = <String, int>{for (final (int i, String block) in own.palette.indexed) block: i + 1};
    _eachPool(request, pools, (int i, String block) {
      if (features[i] >= 0) return;
      features[i] = HydrologyFeatures.cavePool.code;
      own.indices.setUint16(i * 2, ids[block] ??= () {
        own.palette.add(block);
        return own.palette.length;
      }());
    });
  }
  // Shade the exposed surface. Relief under a level pond belongs in Height.
  final int radius = (2 / request.scale).round().clamp(1, n - 1);
  final double gain = .6 / (radius * request.scale);
  int lightY(int index) => math.max(grid.heights[index], grid.water[index]);
  final int deep = deepColour(isLava(pack, dimension));
  for (int z = 0; z < n; z++) {
    if (z % 32 == 0) {
      await nextTurn();
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    for (int x = 0; x < n; x++) {
      final int i = z * n + x, feature = features[i], region = grid.regions[i];
      labels.setInt16(i * 2, feature);
      final int color = feature >= 0 ? waterFeatures[feature]!.color : grid.water[i] > grid.heights[i] ? deep : emptyColour;
      double light = !request.shading
          ? 1
          : lightOf(
              (lightY(i + math.min(radius, n - 1 - x)) - lightY(i - math.min(radius, x))) * gain,
              (lightY(i + n * math.min(radius, n - 1 - z)) - lightY(i - n * math.min(radius, z))) * gain,
            );
      if (request.borders && (x > 0 && grid.regions[i - 1] != region || z > 0 && grid.regions[i - n] != region)) light *= .38;
      if (request.highlight != null && waterFeatures[feature]?.path != request.highlight) light *= .29;
      pixels.rgba[i] = Pixels.channels(shaded(color, 16, light), shaded(color, 8, light), shaded(color, 0, light));
    }
  }
  return WorldMap(request, pixels, labels, waterFeatures, waterMaterials: materials, exact: false,
      missing: noise.land(pack, seed, region: request.region).world.missingAt(request.scale));
}
