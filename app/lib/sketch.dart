import 'dart:convert' show jsonEncode;
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'bound_maps.dart';
import 'expression.dart' show Sample;
import 'host.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'materials.dart' show layersFor, resolveMaterial;
import 'noise.dart';
import 'pack.dart';
import 'pixels.dart';
import 'placement.dart';
import 'resources.dart';
import 'sketch_noise.dart';
import 'terrain_source.dart';
import 'water.dart';
import 'water_plan.dart';
import 'water_sketch.dart';

/// The water on an estimated map, by its code. Dams follow from the flow that only Iris computes.
final Map<int, MapSubject> waterFeatures = <int, MapSubject>{
  for (final HydrologyFeature feature in HydrologyFeatures.values)
    if (const <HydrologyFeature>{
      HydrologyFeatures.stream,
      HydrologyFeatures.river,
      HydrologyFeatures.majorRiver,
      HydrologyFeatures.cascade,
      HydrologyFeatures.waterfall,
      HydrologyFeatures.mouth,
      HydrologyFeatures.pond,
      HydrologyFeatures.lake,
      HydrologyFeatures.seaInlet,
      HydrologyFeatures.cavePool,
      HydrologyFeatures.grotto,
      HydrologyFeatures.sinkingRiver,
    }.contains(feature))
      feature.code: feature.subject,
};

Json readOrEmpty(Pack pack, String path) {
  if (!pack.files.containsKey(path)) return {};
  try {
    return pack.read(path);
  } on FormatException {
    return {};
  }
}

MapSubject subjectOf(int id, String path, Json doc) {
  int h = 0;
  for (final int c in path.codeUnits) {
    h = (h * 31 + c) & 0xffffff;
  }
  const fallback = [
    0x7c9b4a,
    0x53985b,
    0xc5ac61,
    0x375c9b,
    0xb29050,
    0x9886b6,
    0x51a6a7,
    0xd58766,
    0xb4ce8a,
  ];
  final int color =
      int.tryParse('${doc['color']}'.replaceAll('#', ''), radix: 16) ??
      fallback[h % fallback.length];
  return MapSubject(
    id,
    color,
    path,
    doc['name']?.toString() ?? loadKey(path),
  );
}

/// Steps around the color wheel by the golden angle, so neighbours in a list
/// of caves never look alike.
int _caveColor(int order) {
  final double hue = order * 137.508 % 360 / 60, light = const <double>[.56, .68, .44][order % 3];
  final double chroma = (1 - (2 * light - 1).abs()) * .42;
  int channel(int offset) {
    final double at = (hue + offset) % 6;
    final double ramp = math.min(1, math.max(0, (at - 3).abs() - 1));
    return ((light + chroma * (ramp - .5)) * 255).round();
  }

  return channel(0) << 16 | channel(4) << 8 | channel(2);
}

/// The load of [biome] as Iris measures it for a load view.
double _load(Pack pack, String layer, Json biome) {
  double sum(String list, double Function(Json row) weight) => layersFor(biome, list)
      .fold(0, (double total, dynamic entry) => switch (resolveMaterial(pack, entry)) { final Json row => total + weight(row), null => total });
  return switch (layer) {
    'OBJECT_LOAD' => sum('objects', (Json row) =>
        (numberOr(row['density'], IrisObjectPlacement.density) * numberOr(row['chance'], IrisObjectPlacement.chance)).toDouble()),
    'DECORATOR_LOAD' => sum('decorators', (Json row) =>
        (math.max(1, numberOr(row['stackMax'], IrisDecorator.stackMax)) * numberOr(row['chance'], IrisDecorator.chance)).toDouble()),
    _ => layersFor(biome, biome['layers'] == null ? '' : 'layers').length.toDouble(),
  };
}

const List<int> _loadColors = <int>[0x344151, 0x388a74, 0xc2954b, 0xc64b50];

/// The colour of a [share] of the heaviest biome.
int _loadColor(double share) {
  final double at = share.clamp(0, 1) * (_loadColors.length - 1);
  final int from = math.min(at.floor(), _loadColors.length - 2), low = _loadColors[from], high = _loadColors[from + 1];
  int channel(int shift) => ((low >> shift & 255) + ((high >> shift & 255) - (low >> shift & 255)) * (at - from)).round();
  return channel(16) << 16 | channel(8) << 8 | channel(0);
}

/// Offline assignment sketch. Uses the draft's linked regions, weights,
/// biome colours, generator ranges and loads. It does not execute Iris.
WorldMap sketch(
  Pack pack,
  MapRequest r,
  int seed, {
  Map<String, Json> overrides = const {},
  // Divides the land by the noise of the styles, as Iris does.
  NoiseAtlas? styles,
  void Function(int index, int biome, double altitude, WaterColumn? water)?
  sample,
  void Function(int index, int region)? sampleRegion,
  int Function(int index)? groundOffset,
  double Function(int index)? groundSlope,
  ({double x, double z})? sampleOrigin,
  // The blocks from a place to the sea.
  WaterColumn? Function(int index, Json scope)? courseAt,
  Map<String, Json>? sampleCache,
  // Terrain does not depend on names and colours, so its grids skip them.
  bool described = true,
}) {
  final n = r.size;
  // A fractional zoom can put a sub-tile's corner between blocks.
  final x0 = sampleOrigin?.x ?? r.x - n * r.scale / 2;
  final z0 = sampleOrigin?.z ?? r.z - n * r.scale / 2;
  final ids = ByteData(n * n * 2);
  late final result = Pixels(n, n);
  final labels = <int, MapSubject>{};
  final docs = sampleCache ?? <String, Json>{};
  Json read(String path) =>
      overrides[path] ??
      docs.putIfAbsent(path, () => readOrEmpty(pack, path));
  final dimension = read(pack.dimension);
  final records = <String, int>{};
  int record(String path) => records.putIfAbsent(path, () {
    final obj = read(path);
    final id = records.length;
    labels[id] = described
        ? subjectOf(id, path, obj)
        : MapSubject(id, 0, path, '');
    return id;
  });
  _AssignmentPool links(String kind, dynamic entries) {
    final refs = _AssignmentPool();
    if (entries is! List) return refs;
    final weighted = entries.any((v) => v is Json);
    for (final entry in entries) {
      final key = entry is String
          ? entry
          : entry is Json
          ? entry[kind == 'regions' ? 'region' : 'biome']
          : null;
      if (key is! String || key.isEmpty) continue;
      final path = '$kind/$key.json';
      final ({num min, num max}) rarities = kind == 'regions'
          ? IrisRegion.rarityRange
          : IrisBiome.rarityRange;
      final rarity = numberOr(
        read(path)['rarity'],
        kind == 'regions' ? IrisRegion.rarity : IrisBiome.rarity,
      ).clamp(rarities.min, rarities.max);
      final weight = entry is Json
          ? numberOr(
              entry['weight'],
              kind == 'regions' ? IrisRegionEntry.weight : IrisBiomeEntry.weight,
            ).clamp(Weighted.MIN_WEIGHT, Weighted.MAX_WEIGHT)
          : Weighted.MIN_WEIGHT;
      refs.add(record(path), weighted ? weight.toDouble() : 1 / rarity);
    }
    return refs;
  }

  final focus = r.region == null ? dimension['focus'] : null;
  final named = dimension['focusRegion'];
  final hasFocus =
      focus is String &&
      focus.isNotEmpty &&
      pack.files.containsKey('biomes/$focus.json');
  final regionKey = hasFocus
      ? focusedRegion(dimension, focus, read)
      : r.region ??
            (named is String &&
                    named.isNotEmpty &&
                    pack.files.containsKey('regions/$named.json')
                ? named
                : null);
  // A detached biome inherits only the dimension policy.
  final regions = links(
    'regions',
    regionKey != null
        ? [regionKey]
        : hasFocus
        ? []
        : dimension['regions'],
  );
  if (regions.isEmpty) regions.add(record(pack.dimension), 1);
  final BoundMaps? maps = r.region == null && !hasFocus ? BoundMaps.of(pack, dimension) : null;
  Map<String, int> placed(String kind, Iterable<String> keys) => <String, int>{
        for (final String key in keys)
          if (pack.files.containsKey('$kind/$key.json')) key: record('$kind/$key.json'),
      };
  final Map<String, int> mappedRegions = maps == null || regionKey != null ? const <String, int>{} : placed('regions', maps.regions);
  final land = <int, _AssignmentPool>{},
      sea = <int, _AssignmentPool>{},
      shore = <int, _AssignmentPool>{},
      cave = <int, _AssignmentPool>{};
  final scales = <int, Map<String, double>>{};
  for (final id in <int>{...regions.ids, ...mappedRegions.values}) {
    final doc = read(labels[id]!.path);
    scales[id] = {
      for (final (String key, num fallback, ({num min, num max}) range)
          in const <(String, num, ({num min, num max}))>[
            ('landBiomeZoom', IrisRegion.landBiomeZoom, IrisRegion.landBiomeZoomRange),
            ('seaBiomeZoom', IrisRegion.seaBiomeZoom, IrisRegion.seaBiomeZoomRange),
            ('shoreBiomeZoom', IrisRegion.shoreBiomeZoom, IrisRegion.shoreBiomeZoomRange),
            ('caveBiomeZoom', IrisRegion.caveBiomeZoom, IrisRegion.caveBiomeZoomRange),
          ])
        key: math.max(range.min, numberOr(doc[key], fallback)).toDouble(),
    };
    land[id] = links('biomes', doc['landBiomes']);
    sea[id] = links('biomes', doc['seaBiomes']);
    shore[id] = links('biomes', doc['shoreBiomes']);
    cave[id] = links('biomes', doc['caveBiomes']);
  }
  double number(dynamic value, double fallback) =>
      value is num ? value.toDouble() : fallback;
  final Map<String, int> mappedBiomes = maps == null ? const <String, int>{} : placed('biomes', maps.biomes);
  final Map<int, ({_AssignmentPool pool, Sample? pick, double shrink})> rooms =
      <int, ({_AssignmentPool pool, Sample? pick, double shrink})>{};
  // Finds the children that the biomes of [pools] divide into.
  Set<int> family(Iterable<_AssignmentPool> pools) {
    Set<int> parents = <int>{for (final _AssignmentPool pool in pools) ...pool.ids};
    final Set<int> all = <int>{...parents};
    for (int hop = 0; hop < IrisBiome.CHILD_HOPS; hop++) {
      final Set<int> next = <int>{};
      for (final int id in parents) {
        final Json doc = read(labels[id]!.path);
        final Object? children = doc['children'];
        final _AssignmentPool pool = links('biomes', children);
        if (pool.isEmpty) continue;
        if (!(children as List<dynamic>).any((dynamic child) => child is Json)) {
          pool.add(id, 1 / numberOr(doc['rarity'], IrisBiome.rarity).clamp(IrisBiome.rarityRange.min, IrisBiome.rarityRange.max));
        }
        final Object style = doc['childStyle'] ?? IrisBiome.childStyle;
        rooms[id] = (
          pool: pool,
          pick: _choice(pack, styles, seed + 123, style),
          shrink: style is Json && style['seed'] != null ? 1 : number(doc['childShrinkFactor'], IrisBiome.childShrinkFactor),
        );
        next.addAll(pool.ids.where(all.add));
      }
      parents = next;
    }
    return all;
  }

  // The views of one pool show the biomes that a region lists.
  final bool divided = !const <String>{'CAVE_LAND', 'BIOME_LAND', 'BIOME_SEA', 'REGION', 'CONTINENT'}.contains(r.layer);
  if (divided) family(land.values.followedBy(sea.values).followedBy(shore.values));
  final bool weighs = r.layer.endsWith('_LOAD');
  if (r.layer == 'CAVE_LAND' || r.structure != null || weighs) {
    final Set<int> shown = family(cave.values);
    if (!weighs) {
      for (final (int i, int id) in shown.indexed) {
        final MapSubject subject = labels[id]!;
        if (read(subject.path)['color'] == null) labels[id] = MapSubject(id, _caveColor(i), subject.path, subject.name);
      }
    }
  }
  double zoomOf(String key, num fallback, ({num min, num max}) range) =>
      number(dimension[key], fallback.toDouble()).clamp(range.min, range.max).toDouble();
  final double continents = zoomOf('continentZoom', IrisDimension.continentZoom, IrisDimension.continentZoomRange);
  final double provinces = zoomOf('regionZoom', IrisDimension.regionZoom, IrisDimension.regionZoomRange);
  final double biomes = zoomOf('biomeZoom', IrisDimension.biomeZoom, IrisDimension.biomeZoomRange);
  final _Choice regionChoice = _Choice(pack, styles, seed, 1, dimension['regionStyle'] ?? IrisDimension.regionStyle);
  final _Choice continentChoice = _Choice(pack, styles, seed, 2, dimension['continentalStyle'] ?? IrisDimension.continentalStyle);
  final Map<String, ({_Choice choice, double zoom})> biomeChoices = <String, ({_Choice choice, double zoom})>{
    'landBiomeZoom': (
      choice: _Choice(pack, styles, seed, 4, dimension['landBiomeStyle'] ?? IrisDimension.landBiomeStyle, ranked: true),
      zoom: biomes * zoomOf('landZoom', IrisDimension.landZoom, IrisDimension.landZoomRange),
    ),
    'seaBiomeZoom': (
      choice: _Choice(pack, styles, seed, 5, dimension['seaBiomeStyle'] ?? IrisDimension.seaBiomeStyle, ranked: true),
      zoom: biomes * zoomOf('seaZoom', IrisDimension.seaZoom, IrisDimension.seaZoomRange),
    ),
    'shoreBiomeZoom': (
      choice: _Choice(pack, styles, seed, 6, dimension['shoreBiomeStyle'] ?? IrisDimension.shoreBiomeStyle, ranked: true),
      zoom: biomes,
    ),
    'caveBiomeZoom': (
      choice: _Choice(pack, styles, seed, 3, dimension['caveBiomeStyle'] ?? IrisDimension.caveBiomeStyle, ranked: true),
      zoom: biomes,
    ),
  };
  final hydro = objectOrEmpty(dimension['hydrology']);
  final waterDensity = numberOr(
    hydro['density'],
    IrisHydrology.density,
  ).clamp(IrisHydrology.densityRange.min, IrisHydrology.densityRange.max).toDouble();
  final rainfall = flagOr(hydro['enabled'], IrisHydrology.enabled) && waterDensity > 0;
  late final WaterRaster currents = WaterCourses(pack, seed, dimension, <String, Json>{pack.dimension: dimension}, styles, x0, z0, n * r.scale).raster(x0, z0, r.scale, n);
  final scopes = <(int, int), Json>{};
  Json scope = const <String, dynamic>{};
  int scopeRegion = -1, scopeBiome = -1;
  final focused = hasFocus ? record('biomes/$focus.json') : null;
  // Inland banks can reference a biome outside the land, sea and shore
  // pools. Register it after normal assignments so their IDs remain stable.
  if (sample != null && groundOffset == null && rainfall) {
    for (final doc in [dimension, ...labels.values.map((v) => read(v.path))]) {
      final keys = objectOrEmpty(doc['hydrologyPolicy'])['shoreBiomes'];
      if (keys is! List) continue;
      for (final key in keys.whereType<String>()) {
        final path = 'biomes/$key.json';
        if (pack.files.containsKey(path)) record(path);
      }
    }
  }
  final threshold = number(dimension['landChance'], IrisDimension.landChance);
  final heights = <int, (double, double)>{};
  for (final entry in labels.entries) {
    final doc = read(entry.value.path);
    final gen = doc['generators'];
    final g = gen is List && gen.firstOrNull is Json
        ? gen.first as Json
        : <String, dynamic>{};
    heights[entry.key] = (
      number(g['min'], IrisBiomeGeneratorLink.min.toDouble()),
      number(g['max'], IrisBiomeGeneratorLink.max.toDouble()),
    );
  }
  final Map<int, double> loads = <int, double>{
    if (weighs)
      for (final MapEntry<int, MapSubject>(key: int id, value: MapSubject subject) in labels.entries)
        if (subject.path.startsWith('biomes/')) id: _load(pack, r.layer, read(subject.path)),
  };
  final double heaviest = loads.values.fold(0, math.max);
  final SketchNoise noise = SketchNoise(seed);

  int settle(int biome, double blockX, double blockZ, double u, double v) {
    for (int hop = 0; hop < IrisBiome.CHILD_HOPS; hop++) {
      final ({_AssignmentPool pool, Sample? pick, double shrink})? inside = rooms[biome];
      if (inside == null) break;
      final double shrink = inside.shrink;
      final int room = inside.pool.pick(inside.pick?.call(blockX * shrink, blockZ * shrink) ??
          noise(u * _standIn * shrink, v * _standIn * shrink, 11));
      if (room == biome) break;
      biome = room;
    }
    return biome;
  }

  int pickBiome(_AssignmentPool pool, int region, String key, double blockX, double blockZ, double u, double v) {
    if (pool.ids.length == 1) return pool.ids.first;
    final (:_Choice choice, :double zoom) = biomeChoices[key]!;
    final double size = zoom * scales[region]![key]!;
    return pool.pick(choice.at(blockX / size, blockZ / size) ?? noise(u * _standIn / size, v * _standIn / size, 3));
  }

  (double, double, int, int, double, bool) assignment(
    double blockX,
    double blockZ,
    String layer,
  ) {
    final double x = blockX / waterCell, z = blockZ / waterCell;
    final (double u, double v, double detail) = noise.bend(x, z);
    // A noise tile is coarser than a block, so its borders are frayed here.
    final int thread = (blockZ.floor() & _fringe - 1) * _fringe + (blockX.floor() & _fringe - 1);
    final double wildX = blockX + _frayX[thread], wildZ = blockZ + _frayZ[thread];
    final int region = mappedRegions[maps?.region(blockX, blockZ)] ?? (regions.ids.length == 1
        ? regions.ids.first
        : regions.pick(regionChoice.at(wildX / provinces, wildZ / provinces) ??
              noise(u * _standIn / provinces, v * _standIn / provinces, 1)));
    final bool seaPool = focused == null &&
        (continentChoice.at(wildX / continents, wildZ / continents) ??
                noise(u * _standIn / continents, v * _standIn / continents, 0)) >=
            threshold;
    if (mappedBiomes.isNotEmpty && divided) {
      final int? mapped = mappedBiomes[maps!.biome(blockX, blockZ)];
      if (mapped != null) return (u, v, region, mapped, detail, seaPool);
    }
    final candidates = switch (layer) {
      'BIOME_LAND' => land[region]!,
      'BIOME_SEA' => sea[region]!,
      'CAVE_LAND' => cave[region]!,
      _ => seaPool ? sea[region]! : land[region]!,
    };
    final pool = candidates.isEmpty ? land[region]! : candidates;
    final bool caves = layer == 'CAVE_LAND' && identical(pool, cave[region]);
    int biome = layer == 'REGION' && r.region == null
        ? region
        : focused ??
              (pool.isEmpty
                  ? region
                  : pickBiome(pool, region, identical(pool, sea[region])
                      ? 'seaBiomeZoom'
                      : caves || identical(pool, cave[region])
                      ? 'caveBiomeZoom'
                      : 'landBiomeZoom', caves ? blockX : wildX, caves ? blockZ : wildZ, u, v));
    if ((caves || divided) && biome != region && focused == null) {
      biome = settle(biome, caves ? blockX : wildX, caves ? blockZ : wildZ, u, v);
    }
    return (u, v, region, biome, detail, seaPool);
  }

  // Apply the shore band to the generated surface, before cutting inland
  // channels. Keep submerged wetlands and explicit biome focus intact.
  late final bands = {
    for (final int region in <int>{...regions.ids, ...mappedRegions.values})
      region: (
        min: numberOr(read(labels[region]!.path)['shoreHeightMin'], IrisRegion.shoreHeightMin).toDouble(),
        max: numberOr(read(labels[region]!.path)['shoreHeightMax'], IrisRegion.shoreHeightMax).toDouble(),
        zoom: math.max(
          IrisRegion.shoreHeightZoomRange.min,
          numberOr(
            read(labels[region]!.path)['shoreHeightZoom'],
            IrisRegion.shoreHeightZoom,
          ),
        ).toDouble(),
        width: numberOr(
          read(labels[region]!.path)['shoreMinimumWidth'],
          IrisRegion.shoreMinimumWidth,
        ).clamp(IrisRegion.shoreMinimumWidthRange.min, IrisRegion.shoreMinimumWidthRange.max).toDouble(),
      ),
  };
  int resolveCoast(
    int index,
    int region,
    int biome,
    bool oceanPool,
    double blockX,
    double blockZ,
    double u,
    double v,
    int height,
  ) {
    final floor = heights[biome]!.$1;
    if (focused != null || mappedBiomes.isNotEmpty && mappedBiomes[maps!.biome(blockX, blockZ)] != null || !oceanPool && floor < 0 && height >= floor) {
      return biome;
    }
    int pick(_AssignmentPool pool, String key) {
      return pool.isEmpty ? biome : settle(pickBiome(pool, region, key, blockX, blockZ, u, v), blockX, blockZ, u, v);
    }

    if (height < -1) {
      return oceanPool ? biome : pick(sea[region]!, 'seaBiomeZoom');
    }
    final band = bands[region]!;
    if (height <= band.max + 3 * band.width && !shore[region]!.isEmpty) {
      final top =
          band.min +
          (band.max - band.min) *
              noise(u * 6 / band.zoom, v * 6 / band.zoom, 87);
      if (height <= top ||
          band.width > 0 &&
              height <=
                  top +
                      band.width *
                          (groundSlope?.call(index) ?? 0).clamp(0, 3)) {
        return pick(shore[region]!, 'shoreBiomeZoom');
      }
    }
    if (height < 0) {
      return oceanPool ? biome : pick(sea[region]!, 'seaBiomeZoom');
    }
    return oceanPool ? pick(land[region]!, 'landBiomeZoom') : biome;
  }

  final prior = List.filled(n, -1);
  final heightsForLight = sample == null && (r.shading || r.layer == 'HEIGHT')
      ? Float32List(n * n)
      : null;
  final seaLevel = WorldHeight.read(dimension, pack).sea;
  for (int j = 0; j < n; j++) {
    int left = -1;
    for (int i = 0; i < n; i++) {
      final double blockX = x0 + i * r.scale, blockZ = z0 + j * r.scale;
      final (u, v, region, initial, detail, seaPool) = assignment(
        blockX,
        blockZ,
        r.layer,
      );
      final index = j * n + i;
      final offset = groundOffset?.call(index);
      final biome = offset == null
          ? initial
          : resolveCoast(index, region, initial, seaPool, blockX, blockZ, u, v, offset);
      ids.setInt16(2 * index, biome);
      final (min, max) = heights[initial]!;
      final altitude =
          offset?.toDouble() ?? min + (max - min) * noise(u * 2, v * 2, 9);
      // A sea assignment picks a biome. Its generator can still put the
      // ground above the fluid line, especially in single-biome packs.
      final ocean = altitude.round() < 0;
      WaterColumn? course;
      if (rainfall &&
          (r.layer == 'RIVER' || r.layer == 'BIOME' && r.water) &&
          r.scale <= 16 &&
          !ocean) {
        if (region != scopeRegion || biome != scopeBiome) {
          scopeRegion = region;
          scopeBiome = biome;
          scope = scopes[(region, biome)] ??= <String, dynamic>{
            ...objectOrEmpty(dimension['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[region]!.path)['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[biome]!.path)['hydrologyPolicy']),
          };
        }
        course = courseAt == null ? currents.column(index, scope) : courseAt(index, scope);
      }
      if (sample != null) {
        sampleRegion?.call(j * n + i, region);
        sample(j * n + i, biome, altitude, course);
        continue;
      }
      final feature = course?.feature.code ?? -1;
      final river = course != null;
      int color = labels[biome]!.color;
      if (r.layer == 'CONTINENT') {
        // The land chance comparison visualizes the choice of biome pool,
        // even when the same biome is assigned to both pools.
        color = seaPool ? 0x346899 : 0x7c9b4a;
      } else if (r.layer == 'HEIGHT') {
        color = ocean
            ? 0x376c96
            : altitude > 72
            ? 0xdbddd7
            : altitude > 35
            ? 0xa2906b
            : 0x598354;
      } else if (r.layer.endsWith('_LOAD')) {
        color = heaviest <= 0 ? _loadColors.first : _loadColor((loads[biome] ?? 0) / heaviest);
      } else if (r.layer == 'RIVER') {
        ids.setInt16(2 * (j * n + i), feature);
        color = waterFeatures[feature]?.color ?? 0x1c1f26;
      } else if (r.water && r.layer == 'BIOME' && (ocean || river)) {
        color = river ? 0x4a91ba : 0x346899;
      }
      final border =
          r.borders &&
          ((left != -1 && left != region) ||
              (prior[i] != -1 && prior[i] != region));
      left = prior[i] = region;
      heightsForLight?[j * n + i] = seaLevel + altitude;
      final light = border ? 0.38 : 1.0;
      final emphasis =
          r.highlight == null ||
              r.layer == 'RIVER' &&
                  waterFeatures[feature]?.path == r.highlight ||
              labels[biome]!.path == r.highlight ||
              labels[region]!.path == r.highlight
          ? 1
          : .29;
      int channel(int shift) =>
          (((color >> shift) & 255) * light * emphasis).round().clamp(0, 255);
      result.rgba[j * n + i] = Pixels.channels(channel(16), channel(8), channel(0));
    }
  }
  // Use Iris MapTile's northwest light. A level surface retains its
  // original color, independent of its absolute elevation.
  if (heightsForLight != null && r.shading) {
    final gain = .6 / r.scale;
    final rgba = result.rgba;
    for (int i = 0; i < rgba.length; i++) {
      final x = i % n, y = i ~/ n, color = rgba[i];
      final dx =
          (heightsForLight[x == n - 1 ? i : i + 1] -
              heightsForLight[x == 0 ? i : i - 1]) *
          gain;
      final dz =
          (heightsForLight[y == n - 1 ? i : i + n] -
              heightsForLight[y == 0 ? i : i - n]) *
          gain;
      final light = ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz)))
          .clamp(.55, 1.25);
      int shade(int shift) =>
          ((color >>> shift & 255) * light).round().clamp(0, 255);
      rgba[i] = Pixels.channels(shade(0), shade(8), shade(16));
    }
  }
  return WorldMap(
    r,
    sample == null ? result : Pixels(0, 0),
    ids,
    r.layer == 'RIVER' ? waterFeatures : labels,
    heights: heightsForLight != null && r.layer == 'HEIGHT'
        ? Int16List.fromList([
            for (final y in heightsForLight) y.round().clamp(-32768, 32767),
          ])
        : null,
    starts: r.structure == null
        ? const []
        : estimateStarts(
            r,
            seed,
            pack.dimension,
            [pack.dimension, ...records.keys.where((f) => f != pack.dimension)],
            read,
            (bx, bz) {
              final double x = bx.toDouble(), z = bz.toDouble();
              final (_, _, region, biome, _, _) = assignment(x, z, 'BIOME');
              final caveId = cave[region]!.isEmpty
                  ? null
                  : assignment(x, z, 'CAVE_LAND').$4;
              return (
                region: labels[region]!.path,
                biome: labels[biome]!.path,
                cave: labels[caveId]?.path,
              );
            },
          ),
    exact: false,
  );
}

/// The blocks after which the frayed edge of a patch repeats.
const int _fringe = 128;
final Float32List _frayX = _fray(5), _frayZ = _fray(8);

Float32List _fray(int salt) {
  final Float32List offsets = Float32List(_fringe * _fringe);
  final math.Random random = math.Random(salt);
  for (final (int cell, double reach) in const <(int, double)>[(32, 10), (8, 3)]) {
    final int count = _fringe ~/ cell;
    final List<double> corners = <double>[for (int i = 0; i < count * count; i++) (random.nextDouble() * 2 - 1) * reach];
    double corner(int i, int j) => corners[j % count * count + i % count];
    for (int k = 0; k < offsets.length; k++) {
      final int x = k % _fringe, z = k ~/ _fringe, i = x ~/ cell, j = z ~/ cell;
      final double u = x % cell / cell, v = z % cell / cell;
      final double a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v);
      offsets[k] += (corner(i, j) * (1 - a) + corner(i + 1, j) * a) * (1 - b) +
          (corner(i, j + 1) * (1 - a) + corner(i + 1, j + 1) * a) * b;
    }
  }
  return offsets;
}

/// How many patches fit in [waterCell] at zoom 1, where the noise of the
/// styles is not loaded.
const double _standIn = 3.4;

/// The noise that picks a region, a continent or a biome. Null where the
/// styles are not loaded.
class _Choice {
  final Pack _pack;
  final NoiseAtlas? _styles;
  final int _seed;
  final Object _style;
  final bool _ranked;
  _Choice(this._pack, this._styles, int seed, int salt, this._style, {this._ranked = false}) : _seed = seed + salt;

  late final Sample? _field = _kept();

  // One grid is drawn in many tiles, and ranking a style reads thousands of places.
  static final Expando<Map<(int, bool, String), Sample?>> _fields = Expando<Map<(int, bool, String), Sample?>>();
  static final Expando<(NoiseAtlas, int)> _drawn = Expando<(NoiseAtlas, int)>();

  Sample? _kept() {
    final NoiseAtlas? styles = _styles;
    if (styles == null || styles.names.isEmpty) return null;
    if (_drawn[_pack] != (styles, styles.revision)) {
      _drawn[_pack] = (styles, styles.revision);
      _fields[_pack] = <(int, bool, String), Sample?>{};
    }
    return _fields[_pack]!.putIfAbsent((_seed, _ranked, jsonEncode(_style)),
        () => _choice(_pack, styles, _seed, _style, ranked: _ranked));
  }

  double? at(double x, double z) => _field?.call(x, z);
}

/// The noise that picks from a pool, or null for a style that only Iris can sample.
Sample? _choice(Pack pack, NoiseAtlas? styles, int seed, Object style, {bool ranked = false}) {
  if (styles == null) return null;
  try {
    return NoiseSketch.choice(pack, styles, seed, style, ranked: ranked);
  } on FormatException {
    return null;
  }
}

class _AssignmentPool {
  final ids = <int>[];
  final stops = <double>[];
  bool get isEmpty => ids.isEmpty;
  void add(int id, double weight) {
    ids.add(id);
    stops.add((stops.lastOrNull ?? 0) + weight);
  }

  int pick(double value) {
    final point = value * stops.last;
    int lo = 0, hi = ids.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (point < stops[mid]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return ids[lo];
  }
}
