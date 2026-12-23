import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'expression.dart' show Sample;
import 'host.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'noise.dart';
import 'pack.dart';
import 'pixels.dart';
import 'placement.dart';
import 'resources.dart';
import 'terrain_source.dart';
import 'water.dart';
import 'water_sketch.dart';

/// The water on an estimated map, by its code. The other features of Iris
/// follow from the flow that only Iris computes.
final Map<int, MapSubject> waterFeatures = <int, MapSubject>{
  for (final HydrologyFeature feature in HydrologyFeatures.values)
    if (const <HydrologyFeature>{
      HydrologyFeatures.stream,
      HydrologyFeatures.river,
      HydrologyFeatures.majorRiver,
      HydrologyFeatures.cascade,
      HydrologyFeatures.waterfall,
      HydrologyFeatures.pond,
      HydrologyFeatures.lake,
      HydrologyFeatures.cavePool,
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

/// Offline assignment sketch. Uses the draft's linked regions, weights,
/// biome colours, generator ranges and layer counts. It does not execute Iris.
WorldMap sketch(
  Pack pack,
  MapRequest r,
  int seed, {
  Map<String, Json> overrides = const {},
  // Gives the cave map the noise of its styles.
  NoiseAtlas? styles,
  void Function(int index, int biome, double altitude, WaterColumn? water)?
  sample,
  void Function(int index, int region)? sampleRegion,
  int Function(int index)? groundOffset,
  double Function(int index)? groundSlope,
  ({double x, double z})? sampleOrigin,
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
  final land = <int, _AssignmentPool>{},
      sea = <int, _AssignmentPool>{},
      shore = <int, _AssignmentPool>{},
      cave = <int, _AssignmentPool>{};
  final scales = <int, Map<String, double>>{};
  for (final id in regions.ids.toSet()) {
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
  // The rooms a cave biome is divided into. Only maps that show caves read them.
  final Map<int, ({_AssignmentPool pool, Sample? pick, double shrink})> rooms =
      <int, ({_AssignmentPool pool, Sample? pick, double shrink})>{};
  final bool showsCaves = r.layer == 'CAVE_LAND' || r.structure != null;
  Set<int> parents = <int>{if (showsCaves) for (final _AssignmentPool pool in cave.values) ...pool.ids};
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
        pick: styles == null ? null : NoiseSketch.choice(pack, styles, seed + 123, style),
        shrink: style is Json && style['seed'] != null ? 1 : number(doc['childShrinkFactor'], IrisBiome.childShrinkFactor),
      );
      next.addAll(pool.ids.where((int child) => !rooms.containsKey(child)));
    }
    parents = next;
  }
  if (showsCaves) {
    final Set<int> shown = <int>{
      for (final _AssignmentPool pool in cave.values) ...pool.ids,
      for (final ({_AssignmentPool pool, Sample? pick, double shrink}) inside in rooms.values) ...inside.pool.ids,
    };
    for (final (int i, int id) in shown.indexed) {
      final MapSubject subject = labels[id]!;
      if (read(subject.path)['color'] == null) labels[id] = MapSubject(id, _caveColor(i), subject.path, subject.name);
    }
  }
  final Sample? families = !showsCaves || styles == null
      ? null
      : NoiseSketch.choice(pack, styles, seed + 3, dimension['caveBiomeStyle'] ?? IrisDimension.caveBiomeStyle, ranked: true);
  final zoom = number(dimension['continentZoom'], IrisDimension.continentZoom)
      .clamp(IrisDimension.continentZoomRange.min, IrisDimension.continentZoomRange.max)
      .toDouble();
  final hydro = objectOrEmpty(dimension['hydrology']);
  final waterDensity = numberOr(
    hydro['density'],
    IrisHydrology.density,
  ).clamp(IrisHydrology.densityRange.min, IrisHydrology.densityRange.max).toDouble();
  final rainfall = flagOr(hydro['enabled'], IrisHydrology.enabled) && waterDensity > 0;
  late final plan = WaterSketch(hydro);
  final climate = objectOrEmpty(hydro['climate']);
  final dry = numberOr(climate['dryness'], IrisHydrologyClimate.dryness).toDouble();
  final dryRain = numberOr(climate['dryRainfall'], IrisHydrologyClimate.dryRainfall).toDouble();
  final transition = numberOr(climate['transition'], IrisHydrologyClimate.transition).toDouble();
  final style = objectOr(climate['style'], IrisHydrologyClimate.style);
  final scale = math.max(
    IrisGeneratorStyle.zoomRange.min,
    numberOr(style['zoom'], IrisGeneratorStyle.zoom),
  ).toDouble();
  final scopes = <(int, int), Json>{};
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
  int length(dynamic v) => v is List ? v.length : 0;
  final heights = <int, (double, double)>{};
  final load = <int, int>{};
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
    load[entry.key] = length(
      doc[{
        'OBJECT_LOAD': 'objects',
        'DECORATOR_LOAD': 'decorators',
        'LAYER_LOAD': 'layers',
      }[r.layer]],
    );
  }
  double point(double i, double j, int salt) {
    final double wave =
        math.sin(i * 12.9898 + j * 78.233 + (seed + salt) * .731) *
        43758.5453;
    return wave - wave.floorToDouble();
  }

  // Neighbouring pixels share a lattice cell. Keep its corners per salt.
  final Float64List lattice = Float64List(88 * 6)..fillRange(0, 88 * 6, double.nan);
  double noise(double x, double z, int salt) {
    final double i = x.floorToDouble(), j = z.floorToDouble();
    final int k = salt * 6;
    if (lattice[k] != i || lattice[k + 1] != j) {
      lattice[k] = i;
      lattice[k + 1] = j;
      lattice[k + 2] = point(i, j, salt);
      lattice[k + 3] = point(i + 1, j, salt);
      lattice[k + 4] = point(i, j + 1, salt);
      lattice[k + 5] = point(i + 1, j + 1, salt);
    }
    final double u = x - i, v = z - j;
    final double a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v);
    return (lattice[k + 2] * (1 - a) + lattice[k + 3] * a) * (1 - b) +
        (lattice[k + 4] * (1 - a) + lattice[k + 5] * a) * b;
  }

  final regionScale = number(dimension['regionZoom'], IrisDimension.regionZoom)
      .clamp(IrisDimension.regionZoomRange.min, IrisDimension.regionZoomRange.max)
      .toDouble();
  final biomeScale = number(dimension['biomeZoom'], IrisDimension.biomeZoom)
      .clamp(IrisDimension.biomeZoomRange.min, IrisDimension.biomeZoomRange.max)
      .toDouble();
  (double, double, int, int, double, bool) assignment(
    double x,
    double z,
    String layer,
  ) {
    final detail = noise(x * 6, z * 6, 5);
    final u = x + .38 * noise(x * 2, z * 2, 4) + .06 * detail;
    final v = z + .31 * noise(x * 2, z * 2, 7) + .08 * detail;
    final region = regions.pick(
      noise(u * .69 / regionScale, v * .69 / regionScale, 1),
    );
    final t = noise(u, v, 0);
    final seaPool = focused == null && t > threshold;
    final candidates = switch (layer) {
      'BIOME_LAND' => land[region]!,
      'BIOME_SEA' => sea[region]!,
      'CAVE_LAND' => cave[region]!,
      _ => seaPool ? sea[region]! : land[region]!,
    };
    final pool = candidates.isEmpty ? land[region]! : candidates;
    final scaleKey = identical(pool, sea[region])
        ? 'seaBiomeZoom'
        : identical(pool, cave[region])
        ? 'caveBiomeZoom'
        : 'landBiomeZoom';
    final localScale = biomeScale * scales[region]![scaleKey]!;
    final bool caves = layer == 'CAVE_LAND' && identical(pool, cave[region]);
    final double blockX = x * 340 * zoom, blockZ = z * 340 * zoom;
    int biome = layer == 'REGION' && r.region == null
        ? region
        : focused ??
              (pool.isEmpty
                  ? region
                  : pool.pick(caves && families != null
                      ? families(blockX / localScale, blockZ / localScale)
                      : noise(u * 1.5 / localScale, v * 1.5 / localScale, 3)));
    if (caves) {
      for (int hop = 0; hop < IrisBiome.CHILD_HOPS; hop++) {
        final ({_AssignmentPool pool, Sample? pick, double shrink})? inside = rooms[biome];
        if (inside == null) break;
        final double shrink = inside.shrink;
        final int room = inside.pool.pick(inside.pick?.call(blockX * shrink, blockZ * shrink) ??
            noise(u * 1.5 * shrink, v * 1.5 * shrink, 11));
        if (room == biome) break;
        biome = room;
      }
    }
    return (u, v, region, biome, detail, seaPool);
  }

  // Apply the shore band to the generated surface, before cutting inland
  // channels. Keep submerged wetlands and explicit biome focus intact.
  late final bands = {
    for (final region in regions.ids)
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
    double u,
    double v,
    int height,
  ) {
    final floor = heights[biome]!.$1;
    if (focused != null || !oceanPool && floor < 0 && height >= floor) {
      return biome;
    }
    int pick(_AssignmentPool pool, String key) {
      if (pool.isEmpty) return biome;
      if (pool.ids.length == 1) return pool.ids.first;
      final zoom = biomeScale * scales[region]![key]!;
      return pool.pick(noise(u * 1.5 / zoom, v * 1.5 / zoom, 3));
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
      final x = (x0 + i * r.scale) / (340 * zoom);
      final z = (z0 + j * r.scale) / (340 * zoom);
      final (u, v, region, initial, detail, seaPool) = assignment(
        x,
        z,
        r.layer,
      );
      final index = j * n + i;
      final offset = groundOffset?.call(index);
      final biome = offset == null
          ? initial
          : resolveCoast(index, region, initial, seaPool, u, v, offset);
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
        final scope = scopes.putIfAbsent(
          (region, biome),
          () => <String, dynamic>{
            ...objectOrEmpty(dimension['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[region]!.path)['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[biome]!.path)['hydrologyPolicy']),
          },
        );
        final limits = objectOrEmpty(scope['wetness']);
        final min = numberOr(limits['min'], IrisHydrologyWetness.min).clamp(IrisHydrologyWetness.MIN_WETNESS, IrisHydrologyWetness.MAX_WETNESS),
            max = numberOr(limits['max'], IrisHydrologyWetness.max).clamp(min, IrisHydrologyWetness.MAX_WETNESS);
        final wet =
            !flagOr(climate['enabled'], IrisHydrologyClimate.enabled) ||
                scope['climateZones'] == false
            ? 1.0
            : zoneWetness(
                noise(x * 18 / scale, z * 18 / scale, 29),
                dry,
                transition,
                dryRain,
              ).clamp(min, max);
        // A lake keeps one surface even when a channel crosses its footprint.
        // Otherwise the higher channel splits the basin into two pools.
        if (noise(x * 2, z * 2, 33) < waterDensity) {
          course = plan.basin(scope, noise(u * 4, v * 4, 57), wet);
        }
        if (course == null && noise(x * 1.8, z * 1.8, 39) < waterDensity) {
          final band = (noise(u * 1.22, v * 1.22, 13) - .5).abs();
          course = plan.channel(scope, band * 340 * zoom, detail, wet);
        }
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
        final k = load[biome] ?? 0;
        color = k == 0
            ? 0x344151
            : k < 4
            ? 0x388a74
            : k < 10
            ? 0xc2954b
            : 0xc64b50;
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
              final x = bx / (340 * zoom), z = bz / (340 * zoom);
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
