import 'dart:math' as math;

import 'atlas.dart';
import 'channel_shape.dart';
import 'iris_engine.dart' show CaveCrevasses, CavePoolUnset;
import 'iris_options.dart' show flowingBlocks, looseBlocks;
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'schema.dart';

const climates = <String, (double, double)>{
  'Temperate': (1, 1),
  'Tropical': (1.65, 2.3),
  'Polar': (.4, .25),
  'Arid': (.11, .16),
  'Volcanic': (.05, 0),
};

Json climatePolicy(String name) {
  final (rain, ponds) = climates[name]!;
  return {'rainfall': rain, 'pondDensity': ponds};
}

/// What sets the river tiers of Iris apart from each other. Their other
/// settings are the ones that every tier starts with.
final List<Json> riverTiers = <Json>[
  for (final Json tier in IrisHydrology.tiers)
    <String, dynamic>{
      for (final MapEntry<String, dynamic> entry in tier.entries)
        if (IrisHydrology.tiers.any((Json other) => other[entry.key] != entry.value)) entry.key: entry.value,
    },
];

Json waterFluid(String name, String block, [String? seam]) => {
  'name': name,
  'palette': {
    'palette': [
      {'block': 'minecraft:$block'},
    ],
  },
  'seam': ?seam,
};

Json objectOrEmpty(dynamic value) =>
    value is Json ? value : <String, dynamic>{};
num numberOr(dynamic value, num fallback) =>
    value is num && value.isFinite ? value : fallback;
bool flagOr(dynamic value, bool fallback) => value is bool ? value : fallback;

/// Without the object Iris builds [fallback]. An object that is there fills
/// its own gaps from its class instead.
Json objectOr(dynamic value, Json fallback) => value is Json ? value : fallback;

num middle(dynamic range, List<num> fallback) => range is List && range.length == 2
    ? (numberOr(range.first, fallback.first) + numberOr(range.last, fallback.last)) / 2
    : (fallback.first + fallback.last) / 2;

/// The value at a [share] of the way from the first to the last number of [range].
double between(Object? range, List<num> usual, double share) {
  final bool given = range is List && range.length == 2;
  final double low = numberOr(given ? range.first : null, usual.first).toDouble();
  return low + (math.max(low, numberOr(given ? range.last : null, usual.last)) - low) * share;
}

/// Iris adds falls and cave pools during the mantle pass. Channels
/// and ponds still have a surface plan when this component is off.
bool mantleWaterEnabled(Json dimension) {
  final disabled = dimension['disabledComponents'];
  return flagOr(dimension['useMantle'], IrisDimension.useMantle) &&
      !(disabled is List && disabled.contains('RIVER_HYDROLOGY'));
}

num tierCatchment(Json tier) => numberOr(tier['minCatchment'], IrisHydrologyTier.minCatchment);

List<Json> waterRows(Json hydro, String key) {
  final entries = hydro[key];
  if (entries is List) return entries.whereType<Json>().toList();
  return key == 'tiers'
      ? Schemas.copy(riverTiers).cast<Json>()
      : [waterFluid(IrisFluidProfile.name, 'water')];
}

Set<String> activeFluids(Json hydro) {
  final rows = waterRows(hydro, 'fluids');
  final seams = {for (final row in rows) row['seam']};
  return {
    for (final row in rows)
      if (row['name'] ?? IrisFluidProfile.name case final String name when !seams.contains(name)) name,
  };
}

typedef WaterProblem = ({List<dynamic> trail, String message});

List<String> waterIssues(Json hydro, [Json? policy]) => [
  for (final issue in waterProblems(hydro, policy)) issue.message,
];

/// Keep the trail in file order, even though Iris compares channel tiers
/// in catchment order. Missing defaults point back to the containing setting.
List<WaterProblem> waterProblems(Json hydro, [Json? policy]) {
  final issues = <WaterProblem>[];
  void report(List<dynamic> path, String message) =>
      issues.add((trail: ['hydrology', ...path], message: message));
  final tiers = waterRows(hydro, 'tiers'), fluids = waterRows(hydro, 'fluids');
  final names = activeFluids(hydro);
  final seen = <String>{};
  for (final (i, f) in fluids.indexed) {
    final name = '${f["name"] ?? IrisFluidProfile.name}';
    if (name.isEmpty || !seen.add(name)) {
      report(['fluids', i, 'name'], 'Give each fluid a unique name.');
    }
    final seam = f['seam'];
    if (seam is String &&
        seam.trim().isNotEmpty &&
        (!fluids.any((v) => (v['name'] ?? IrisFluidProfile.name) == seam) ||
            !names.contains(name))) {
      report(['fluids', i, 'seam'], 'Check the seam for $name.');
    }
    final palette = f['palette'];
    if (palette is Json &&
        (palette['palette'] is! List || palette['palette'].isEmpty)) {
      report(['fluids', i, 'palette'], 'Choose at least one block for $name.');
    }
  }
  if (names.isEmpty) {
    report(['fluids'], 'Supply a fluid profile for water features.');
  }
  void fluid(List<dynamic> trail, String where, dynamic id) {
    if (!names.contains(id)) {
      report(trail, '$where needs a fluid profile for $id.');
    }
  }

  if (tiers.isEmpty) report(['tiers'], 'Add at least one channel tier.');
  final limits = <num>{};
  final sorted = tiers.indexed.toList()
    ..sort(
      (a, b) => tierCatchment(a.$2).compareTo(tierCatchment(b.$2)),
    );
  num step = HydrologySettings.MIN_STEP_HEIGHT;
  for (final (i, t) in sorted) {
    final name = '${t["name"] ?? IrisHydrologyTier.name}';
    final path = <dynamic>['tiers', i];
    if (!limits.add(tierCatchment(t))) {
      report([
        ...path,
        'minCatchment',
      ], '$name needs a different catchment threshold.');
    }
    final height = numberOr(t['stepHeight'], IrisHydrologyTier.stepHeight);
    if (height < step && step > HydrologySettings.MIN_STEP_HEIGHT) {
      report([
        ...path,
        'stepHeight',
      ], '$name needs a step height at least as large as the previous tier.');
    }
    step = height;
    final Object channels = objectOrEmpty(t['delta'])['channels'] ?? IrisHydrologyDelta.channels;
    if (!IrisHydrologyDelta.channelsValues.contains(channels)) {
      report([
        ...path,
        'delta',
        'channels',
      ], 'Set $name delta channels to ${IrisHydrologyDelta.channelsValues.join(", ")}.');
    }
    final width = t['halfWidth'];
    if (width != null &&
        (width is! List ||
            width.length != 2 ||
            width.any((dynamic v) => v is! num || !v.isFinite) ||
            width.first <= 0 ||
            width.last > HydrologySettings.MAX_HALF_WIDTH ||
            width.first > width.last)) {
      report([...path, 'halfWidth'], 'Check the half-width range for $name.');
    }
    _limits(t, _tierLimits, path, report);
    _limits(t, _shapeLimits, path, report);
    _pairLimits(t, _tierPairs, path, report);
    if (bandReach(t) > HydrologySettings.MAX_BANK_BAND) {
      final num band = numberOr(t['bankBand'], IrisHydrologyTier.bankBand);
      if (band <= HydrologySettings.MAX_BANK_BAND) {
        report([
          ...path,
          band > 0 ? 'bankBand' : 'floodplain',
        ], 'Keep the banks and floodplain of $name within ${HydrologySettings.MAX_BANK_BAND} blocks.');
      }
    }
    final Json delta = objectOrEmpty(t['delta']);
    final num reach =
        numberOr(delta['length'], IrisHydrologyDelta.length) +
        HydrologySettings.DELTA_STEP +
        numberOr(width is List ? width.lastOrNull : null, IrisHydrologyTier.halfWidth.last).ceil() +
        numberOr(t['bankBand'], IrisHydrologyTier.bankBand) +
        HydrologySettings.DELTA_EDGE;
    if (channels != 0 && reach > HydrologySettings.MAX_REACH_EXTENT) {
      report([
        ...path,
        'delta',
        'length',
      ], 'Shorten the delta of $name to stay within ${HydrologySettings.MAX_REACH_EXTENT} blocks.');
    }
    fluid([...path, 'fluid'], name, t['fluid'] ?? IrisHydrologyTier.fluid);
    _decoratorProblems(t, path, report);
    _materialProblems(t, path, report);
  }
  final ponds = objectOrEmpty(hydro['ponds']),
      underground = objectOrEmpty(hydro['underground']);
  final pools = objectOrEmpty(underground['cavePools']),
      springs = objectOrEmpty(underground['caveSprings']),
      lava = objectOrEmpty(underground['lavaCaves']);
  const poolPath = ['underground', 'cavePools'];
  const List<String> lavaPath = <String>['underground', 'lavaCaves'];
  for (final (name, obj, min, max, path) in [
    (
      'Ponds',
      objectOrEmpty(ponds['natural']),
      IrisPondNatural.minArea,
      IrisPondNatural.maxArea,
      ['ponds', 'natural'],
    ),
    (
      'Lakes',
      objectOrEmpty(hydro['lakes']),
      IrisHydrologyLakes.minArea,
      IrisHydrologyLakes.maxArea,
      ['lakes'],
    ),
    ('Cave pools', pools, IrisCavePools.minArea, IrisCavePools.maxArea, poolPath),
  ]) {
    if (numberOr(obj['minArea'], min) > numberOr(obj['maxArea'], max)) {
      report([
        ...path,
        obj.containsKey('minArea') ? 'minArea' : 'maxArea',
      ], '$name minimum area exceeds the maximum.');
    }
  }
  _decoratorProblems(ponds, ['ponds'], report);
  _materialProblems(ponds, ['ponds'], report);
  fluid(['ponds', 'fluid'], 'Ponds', ponds['fluid'] ?? IrisHydrologyPonds.fluid);
  fluid([...poolPath, 'fluid'], 'Cave pools', pools['fluid'] ?? IrisCavePools.fluid);
  // Iris checks these settings also in a feature that is switched off.
  Object? setting(List<String> path) {
    Object? value = hydro;
    for (final String key in path) {
      value = objectOrEmpty(value)[key];
    }
    return value;
  }

  for (final MapEntry(:String key, value: rule) in hydrologyRanges.entries) {
    final List<String> path = key.split('.');
    final Object? pair = setting(path);
    if (pair == null) continue;
    if (pair is! List ||
        pair.length != 2 ||
        !pair.every(
          (Object? v) =>
              v is num &&
              v.isFinite &&
              (!rule.whole || v == v.truncate()) &&
              (rule.allowsZero ? v >= 0 : v > 0),
        ) ||
        (pair.first as num) > (pair.last as num)) {
      report(
        path,
        'Choose two ${rule.allowsZero ? "nonnegative" : "positive"} ${rule.whole ? 'whole numbers' : 'numbers'}, minimum first.',
      );
    } else if (_hydrologyLimits[key] case (final num low, final num high)
        when (pair.first as num) < low || (pair.last as num) > high) {
      report(path, _span(path.last, low, high));
    }
  }
  _limits(hydro, _hydrologyLimits, const <Object>[], report);
  final bool pooled = flagOr(pools['enabled'], IrisCavePools.enabled),
      springing = flagOr(springs['enabled'], IrisCaveSprings.enabled);
  if (pooled) _limits(pools, _poolLimits, poolPath, report);
  if (springing) {
    _limits(springs, _springLimits, const <Object>['underground', 'caveSprings'], report);
  }
  const List<String> mouthPath = <String>['underground', 'seaInlets', 'mouthHalfWidth'],
      headPath = <String>['underground', 'seaInlets', 'headHalfWidth'];
  final Object? mouth = setting(mouthPath), head = setting(headPath);
  final bool readable = !issues.any(
    (WaterProblem issue) => issue.trail.last == mouthPath.last || issue.trail.last == headPath.last,
  );
  if (readable && (mouth is List && mouth.length == 2
          ? numberOr(mouth.first, 0)
          : hydrologyRanges[mouthPath.join('.')]!.minimum) <
      (head is List && head.length == 2
          ? numberOr(head.last, 0)
          : hydrologyRanges[headPath.join('.')]!.maximum)) {
    report(
      mouth == null ? headPath : mouthPath,
      'Keep the mouth of sea inlets at least as wide as their head.',
    );
  }
  final Object density = hydro['density'] ?? IrisHydrology.density;
  if (density is! num || !(density >= HydrologySettings.MIN_DENSITY && density <= HydrologySettings.MAX_DENSITY)) {
    report(['density'], _span('water density', HydrologySettings.MIN_DENSITY, HydrologySettings.MAX_DENSITY));
  }
  final num inlet = _inletReach(objectOrEmpty(underground['seaInlets']));
  if (inlet > HydrologySettings.MAX_REACH_EXTENT) {
    report(const <String>['underground', 'seaInlets', 'length'],
        'Shorten the sea inlets to stay within ${HydrologySettings.MAX_REACH_EXTENT} blocks.');
  }
  if (numberOr(objectOrEmpty(hydro['drainage'])['fillEpsilon'], IrisHydrologyDrainage.fillEpsilon) <= 0) {
    report(['drainage', 'fillEpsilon'], 'Set fill epsilon above 0.');
  }
  final deep = pools['deepFluid'];
  if (deep is String && deep.trim().isNotEmpty) {
    fluid([...poolPath, 'deepFluid'], 'Deep pools', deep);
    if (pooled) _limits(pools, _deepLimits, poolPath, report);
  }
  if (springing) {
    fluid(
      ['underground', 'caveSprings', 'fluid'],
      'Cave springs',
      springs['fluid'] ?? IrisCaveSprings.fluid,
    );
  }
  if (flagOr(lava['enabled'], IrisLavaCaves.enabled)) {
    fluid(const <String>[...lavaPath, 'fluid'], 'Lava caves', lava['fluid'] ?? IrisLavaCaves.fluid);
  }
  if (lava['area'] case <dynamic>[final num least, final num most]
      when least > 0 && least <= most && most < HydrologySettings.MIN_LAVA_AREA) {
    report(const <String>[...lavaPath, 'area'], 'Set the largest area to ${HydrologySettings.MIN_LAVA_AREA} or more.');
  }
  if (lava['height'] case final Object height
      when height is! List || height.length != 2 || height.any((Object? y) => y is! int) || (height.first as int) > (height.last as int)) {
    report(const <String>[...lavaPath, 'height'], 'Choose two whole numbers, minimum first.');
  }
  final free = pools['freeboard'] ?? IrisCavePools.freeboard;
  if (pooled &&
      free is List &&
      free.length == 2 &&
      numberOr(free.last, IrisCavePools.freeboard.last) >= numberOr(pools['maxDepth'], IrisCavePools.maxDepth)) {
    report([
      ...poolPath,
      pools.containsKey('freeboard') ? 'freeboard' : 'maxDepth',
    ], 'Cave pool freeboard must stay below maximum depth.');
  }
  if (policy != null) issues.addAll(waterPolicyProblems(policy, names, dimension: policy, hydrology: hydro));
  return issues;
}

/// The most blocks that an inlet and its banks can reach from the coast.
num _inletReach(Json inlets) {
  num end(String key, List<num> fallback) => switch (inlets[key]) {
    [_, final num last] => last,
    _ => fallback.last,
  };
  final num meander = numberOr(inlets['meanderWidth'], IrisSeaInlets.meanderWidth);
  return end('length', IrisSeaInlets.length) +
      HydrologySettings.INLET_LAST_STEP +
      math.min(HydrologySettings.INLET_MEANDER_MAX, HydrologySettings.INLET_MEANDER_SCALE * (meander + 1)).ceil() +
      end('mouthHalfWidth', IrisSeaInlets.mouthHalfWidth).ceil() +
      numberOr(inlets['bankBand'], IrisSeaInlets.bankBand);
}

/// The bed of an inlet stays above the floor of the world.
WaterProblem? inletFloorProblem(Json hydro, WorldHeight world) {
  final Json inlets = objectOrEmpty(objectOrEmpty(hydro['underground'])['seaInlets']);
  final num depth = switch (inlets['depth']) {
    [_, final num last] => last,
    _ => IrisSeaInlets.depth.last,
  };
  final int water = world.sea - world.floor;
  if (!flagOr(inlets['enabled'], IrisSeaInlets.enabled) || water <= 0 || water - depth - HydrologySettings.INLET_FLOOR > 0) {
    return null;
  }
  return (
    trail: const <String>['hydrology', 'underground', 'seaInlets', 'depth'],
    message: 'Keep the sea inlets above the world floor at ${world.floor}.',
  );
}

/// The values that Iris accepts for a setting of the hydrology, or null where it sets no limit.
(num, num)? waterLimits(String path) => _hydrologyLimits[path];

const Map<String, (num, num)> _hydrologyLimits = <String, (num, num)>{
  'prefetchRings': (HydrologySettings.MIN_PREFETCH_RINGS, HydrologySettings.MAX_PREFETCH_RINGS),
  'climate.dryness': _climateShare,
  'climate.transition': _climateShare,
  'climate.dryRainfall': _climateShare,
  'ponds.seeded.density': (HydrologySettings.MIN_SEEDED_DENSITY, HydrologySettings.MAX_SEEDED_DENSITY),
  'ponds.materials.shoreDepth': (HydrologySettings.MIN_SHORE_DEPTH, double.infinity),
  'deformation.maxFill': (HydrologySettings.MIN_FILL, double.infinity),
  'lakes.maxArea': (double.negativeInfinity, HydrologySettings.MAX_LAKE_AREA),
  'underground.seaInlets.spacing': (HydrologySettings.MIN_INLET_SPACING, double.infinity),
  'underground.seaInlets.mouthHalfWidth': (
    HydrologySettings.MIN_INLET_MOUTH,
    HydrologySettings.MAX_INLET_MOUTH,
  ),
  'underground.seaInlets.headHalfWidth': (
    HydrologySettings.MIN_INLET_HEAD,
    HydrologySettings.MAX_INLET_HEAD,
  ),
  'underground.seaInlets.depth': (
    HydrologySettings.MIN_INLET_DEPTH,
    HydrologySettings.MAX_INLET_DEPTH,
  ),
  'underground.seaInlets.maximumBankHeight': (
    HydrologySettings.MIN_INLET_BANK_HEIGHT,
    HydrologySettings.MAX_INLET_BANK_HEIGHT,
  ),
  'underground.seaInlets.taper': (
    HydrologySettings.MIN_INLET_TAPER,
    HydrologySettings.MAX_INLET_TAPER,
  ),
  'underground.seaInlets.widthVariation': (
    HydrologySettings.MIN_INLET_WIDTH_VARIATION,
    HydrologySettings.MAX_INLET_WIDTH_VARIATION,
  ),
  'underground.seaInlets.meanderWidth': (
    HydrologySettings.MIN_INLET_MEANDER_WIDTH,
    HydrologySettings.MAX_INLET_MEANDER_WIDTH,
  ),
  'underground.seaInlets.bankBand': (
    HydrologySettings.MIN_INLET_BANK_BAND,
    HydrologySettings.MAX_INLET_BANK_BAND,
  ),
  'underground.grottos.spacing': (HydrologySettings.MIN_GROTTO_SPACING, double.infinity),
  'underground.grottos.radius': (
    HydrologySettings.MIN_GROTTO_RADIUS,
    HydrologySettings.MAX_GROTTO_RADIUS,
  ),
  'underground.grottos.headroom': (
    HydrologySettings.MIN_GROTTO_HEADROOM,
    HydrologySettings.MAX_GROTTO_HEADROOM,
  ),
  'underground.grottos.mouthWidth': (
    HydrologySettings.MIN_GROTTO_MOUTH,
    HydrologySettings.MAX_GROTTO_MOUTH,
  ),
  'underground.grottos.length': (
    HydrologySettings.MIN_GROTTO_LENGTH,
    HydrologySettings.MAX_GROTTO_LENGTH,
  ),
  'underground.grottos.roughness': (
    HydrologySettings.MIN_GROTTO_ROUGHNESS,
    HydrologySettings.MAX_GROTTO_ROUGHNESS,
  ),
  'underground.grottos.arms': (HydrologySettings.MIN_GROTTO_ARMS, HydrologySettings.MAX_GROTTO_ARMS),
  'underground.grottos.linkChance': _linkChance,
  'underground.cavePools.streamChance': _poolChance,
  'underground.cavePools.inletChance': _poolChance,
  'underground.lavaCaves.spacing': (HydrologySettings.MIN_LAVA_SPACING, HydrologySettings.MAX_LAVA_SPACING),
  'underground.lavaCaves.area': (1, HydrologySettings.MAX_LAVA_AREA),
  'underground.lavaCaves.floodArea': (HydrologySettings.MIN_LAVA_AREA, HydrologySettings.MAX_LAVA_AREA),
  'underground.lavaCaves.streams': (0, HydrologySettings.MAX_LAVA_WAYS),
  'underground.lavaCaves.falls': (0, HydrologySettings.MAX_LAVA_WAYS),
  'underground.lavaCaves.floodChance': (0, 1),
  'underground.lavaCaves.crustCover': (0, 1),
};

const (num, num) _climateShare = (HydrologySettings.MIN_CLIMATE_SHARE, HydrologySettings.MAX_CLIMATE_SHARE);
const (num, num) _linkChance = (HydrologySettings.MIN_LINK_CHANCE, HydrologySettings.MAX_LINK_CHANCE);
const (num, num) _poolChance = (HydrologySettings.MIN_CAVE_POOL_CHANCE, HydrologySettings.MAX_CAVE_POOL_CHANCE);

const Map<String, (num, num)> _tierLimits = <String, (num, num)>{
  'widthFactor': (HydrologySettings.MIN_WIDTH_FACTOR, double.infinity),
  'depthRatio': (HydrologySettings.MIN_DEPTH_RATIO, double.infinity),
  'stepHeight': (HydrologySettings.MIN_STEP_HEIGHT, WaterHeads.STANDING_STEP),
  'waterfallMinDrop': (HydrologySettings.MIN_WATERFALL_DROP, double.infinity),
  'bankBand': (HydrologySettings.MIN_BANK_BAND, HydrologySettings.MAX_BANK_BAND),
  'materials.shoreDepth': (HydrologySettings.MIN_SHORE_DEPTH, double.infinity),
  'estuary.length': (HydrologySettings.MIN_ESTUARY_LENGTH, HydrologySettings.MAX_ESTUARY_LENGTH),
  'estuary.flare': (HydrologySettings.MIN_ESTUARY_FLARE, HydrologySettings.MAX_ESTUARY_FLARE),
  'delta.spreadDegrees': (
    HydrologySettings.MIN_DELTA_SPREAD,
    HydrologySettings.MAX_DELTA_SPREAD,
  ),
  'delta.length': (HydrologySettings.MIN_DELTA_LENGTH, HydrologySettings.MAX_DELTA_LENGTH),
};

/// Iris holds these settings to the bounds of their schema.
final Map<String, (num, num)> _shapeLimits = <String, ({num min, num max})>{
  'widthVariation': IrisHydrologyTier.widthVariationRange,
  'bendAsymmetry': IrisHydrologyTier.bendAsymmetryRange,
  'floodplain': IrisHydrologyTier.floodplainRange,
  'contour.spread': IrisHydrologyContour.spreadRange,
  'contour.wobble': IrisHydrologyContour.wobbleRange,
  'contour.roughness': IrisHydrologyContour.roughnessRange,
  'contour.cutReach': IrisHydrologyContour.cutReachRange,
  'contour.cutReachPerWidth': IrisHydrologyContour.cutReachPerWidthRange,
  'bed.noise': IrisHydrologyBed.noiseRange,
  'meander.angle': IrisHydrologyMeander.angleRange,
  'meander.wavelength': IrisHydrologyMeander.wavelengthRange,
  'meander.irregularity': IrisHydrologyMeander.irregularityRange,
  'meander.skew': IrisHydrologyMeander.skewRange,
  'meander.fatness': IrisHydrologyMeander.fatnessRange,
  'meander.steepSlope': IrisHydrologyMeander.steepSlopeRange,
  'meander.smoothing': IrisHydrologyMeander.smoothingRange,
  'bars.minHalfWidth': IrisHydrologyBars.minHalfWidthRange,
  'bars.reach': IrisHydrologyBars.reachRange,
  'rocks.density': IrisHydrologyRocks.densityRange,
  'rocks.size': IrisHydrologyRocks.sizeRange,
  'falls.run': IrisHydrologyFalls.runRange,
  'falls.size': IrisHydrologyFalls.sizeRange,
  'falls.rocks': IrisHydrologyFalls.rocksRange,
  'riverbed.water': IrisHydrologyRiverbed.waterRange,
  'riverbed.lean': IrisHydrologyRiverbed.leanRange,
  'riverbed.wander': IrisHydrologyRiverbed.wanderRange,
  'riverbed.variation': IrisHydrologyRiverbed.variationRange,
  'riverbed.arms': IrisHydrologyRiverbed.armsRange,
  'riverbed.overgrown': IrisHydrologyRiverbed.overgrownRange,
  'valley.plain': IrisHydrologyValley.plainRange,
  'valley.plainPerWidth': IrisHydrologyValley.plainPerWidthRange,
  'valley.slope': IrisHydrologyValley.slopeRange,
  'valley.variation': IrisHydrologyValley.variationRange,
  'valley.outerSlope': IrisHydrologyValley.outerSlopeRange,
  'valley.reach': IrisHydrologyValley.reachRange,
  'valley.reachPerWidth': IrisHydrologyValley.reachPerWidthRange,
  'source.growth': IrisHydrologySource.growthRange,
  'source.minLength': IrisHydrologySource.minLengthRange,
}.map((String key, ({num min, num max}) range) => MapEntry<String, (num, num)>(key, (range.min, range.max)));

const Map<String, (num, num)> _tierPairs = <String, (num, num)>{
  'meander.bendLength': (HydrologySettings.MIN_BEND_LENGTH, HydrologySettings.MAX_BEND_LENGTH),
  'riverbed.armSize': (0, HydrologySettings.MAX_ARM_SIZE),
};

const Map<String, (num, num)> _poolLimits = <String, (num, num)>{
  'radius': (HydrologySettings.MIN_CAVE_POOL_RADIUS, HydrologySettings.MAX_CAVE_POOL_RADIUS),
  'maxDepth': (HydrologySettings.MIN_CAVE_POOL_DEPTH, double.infinity),
  'maxArea': (double.negativeInfinity, HydrologySettings.MAX_CAVE_POOL_AREA),
};

const Map<String, (num, num)> _deepLimits = <String, (num, num)>{
  'deepFluidMaxY': (HydrologySettings.MIN_DEEP_FLUID_Y, HydrologySettings.MAX_DEEP_FLUID_Y),
};

const Map<String, (num, num)> _springLimits = <String, (num, num)>{
  'density': (HydrologySettings.MIN_SPRING_DENSITY, HydrologySettings.MAX_SPRING_DENSITY),
  'minDepthBelowSurface': (HydrologySettings.MIN_SPRING_DEPTH, HydrologySettings.MAX_SPRING_DEPTH),
};

String _span(String field, num low, num high) {
  final String name = field.replaceAllMapped(
    RegExp('[A-Z]'),
    (Match m) => ' ${m[0]!.toLowerCase()}',
  );
  return !high.isFinite
      ? 'Set $name to ${plain(low)} or more.'
      : !low.isFinite
      ? 'Set $name to ${plain(high)} or less.'
      : 'Set $name between ${plain(low)} and ${plain(high)}.';
}

/// Single numbers only. The pairs have their own rules.
void _limits(
  Json group,
  Map<String, (num, num)> limits,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  for (final MapEntry(:String key, value: (num low, num high)) in limits.entries) {
    final List<String> path = key.split('.');
    Object? value = group;
    for (final String field in path) {
      value = objectOrEmpty(value)[field];
    }
    if (value is num && !(value >= low && value <= high)) {
      report(<dynamic>[...trail, ...path], _span(path.last, low, high));
    }
  }
}

/// Pairs of numbers above zero.
void _pairLimits(
  Json group,
  Map<String, (num, num)> limits,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  for (final MapEntry(:String key, value: (num low, num high)) in limits.entries) {
    final List<String> path = key.split('.');
    Object? value = group;
    for (final String field in path) {
      value = objectOrEmpty(value)[field];
    }
    if (value == null) continue;
    if (value case <Object?>[final num first, final num last] when first > 0 && first >= low && last <= high && first <= last) {
      continue;
    }
    report(<dynamic>[...trail, ...path], _span(path.last, low, high));
  }
}

/// A policy names fluid profiles provided by the dimension it runs in.
/// A shared biome can be valid in one dimension and broken in another.
List<WaterProblem> waterPolicyProblems(
  Json policy,
  Set<String> names, {
  required Json dimension,
  required Json hydrology,
}) {
  final issues = <WaterProblem>[];
  void report(List<dynamic> path, String message) =>
      issues.add((trail: ['hydrologyPolicy', ...path], message: message));
  for (final key in ['rainfall', 'pondDensity']) {
    final n = policy[key];
    if (n != null && (n is! num || !(n >= IrisHydrologyPolicy.MIN_MULTIPLIER && n <= IrisHydrologyPolicy.MAX_MULTIPLIER))) {
      report([key], _span(key, IrisHydrologyPolicy.MIN_MULTIPLIER, IrisHydrologyPolicy.MAX_MULTIPLIER));
    }
  }
  final wet = objectOrEmpty(policy['wetness']);
  const num least = IrisHydrologyWetness.MIN_WETNESS, most = IrisHydrologyWetness.MAX_WETNESS;
  final Object min = wet['min'] ?? IrisHydrologyWetness.min, max = wet['max'] ?? IrisHydrologyWetness.max;
  if (min is! num || !(min >= least && min <= most)) {
    report(['wetness', 'min'], _span('minimum wetness', least, most));
  } else if (max is! num || !(max >= least && max <= most)) {
    report(['wetness', 'max'], _span('maximum wetness', least, most));
  } else if (min > max) {
    report(['wetness', 'min'], 'Minimum wetness exceeds maximum wetness.');
  }
  final fluid = policy['fluid'];
  if (fluid != null && !names.contains(fluid)) {
    report(['fluid'], 'Area policy needs a fluid profile for $fluid.');
  }
  _decoratorProblems(policy, const [], report);
  if (policy['cavePools'] case final Json pools) {
    _cavePoolProblems(
      pools,
      objectOrEmpty(dimension['cavePools']),
      objectOrEmpty(objectOrEmpty(hydrology['underground'])['cavePools']),
      report,
    );
  }
  if (policy['crevasses'] case final Json crevasses) _crevasseProblems(crevasses, names, report);
  return issues;
}

final Map<String, (num, num)> _poolPolicyLimits = <String, ({num min, num max})>{
  'density': IrisCavePoolPolicy.densityRange,
  'streamChance': IrisCavePoolPolicy.streamChanceRange,
  'minArea': IrisCavePoolPolicy.minAreaRange,
  'maxArea': IrisCavePoolPolicy.maxAreaRange,
  'maxDepth': IrisCavePoolPolicy.maxDepthRange,
  'cut': IrisCavePoolPolicy.cutRange,
  'steps': IrisCavePoolPolicy.stepsRange,
  'rimWidth': IrisCavePoolPolicy.rimWidthRange,
  'crustCover': IrisCavePoolPolicy.crustCoverRange,
}.map((String key, ({num min, num max}) range) => MapEntry<String, (num, num)>(key, (range.min, range.max)));

final Map<String, (num, num)> _crevasseLimits = <String, ({num min, num max})>{
  'chance': IrisCrevasses.chanceRange,
  'forkChance': IrisCrevasses.forkChanceRange,
  'lidCover': IrisCrevasses.lidCoverRange,
}.map((String key, ({num min, num max}) range) => MapEntry<String, (num, num)>(key, (range.min, range.max)));

/// A pool takes the values that its policy leaves out from the dimension.
void _cavePoolProblems(
  Json pools,
  Json dimension,
  Json base,
  void Function(List<dynamic>, String) report,
) {
  bool clean = true;
  void refuse(List<dynamic> path, String message) {
    clean = false;
    report(<dynamic>['cavePools', ...path], message);
  }

  Object? of(String key) => pools[key] ?? dimension[key] ?? base[key];
  _limits(pools, _poolPolicyLimits, const <Object>[], refuse);
  _wholePair(pools, 'radius', (IrisCavePools.radiusRange.min, IrisCavePools.radiusRange.max), const <Object>[], refuse);
  _wholePair(pools, 'freeboard', const (0, double.infinity), const <Object>[], refuse);
  _emptyPalettes(pools, const <String>['bed', 'rim', 'crust'], const <Object>[], refuse);
  _decoratorProblems(pools, const <Object>[], refuse);
  if (!clean) return;
  if ((pools['minArea'] ?? pools['maxArea']) != null &&
      numberOr(of('minArea'), IrisCavePools.minArea) > numberOr(of('maxArea'), IrisCavePools.maxArea)) {
    refuse(<Object>[pools['minArea'] == null ? 'maxArea' : 'minArea'], 'Cave pools minimum area exceeds the maximum.');
  }
  final num free = switch (of('freeboard')) {
    <Object?>[_, final num last] => last,
    _ => IrisCavePools.freeboard.last,
  };
  if ((pools['maxDepth'] ?? pools['freeboard']) != null && free >= numberOr(of('maxDepth'), IrisCavePools.maxDepth)) {
    refuse(<Object>[pools['freeboard'] == null ? 'maxDepth' : 'freeboard'], 'Cave pool freeboard must stay below maximum depth.');
  }
  if ((pools['steps'] ?? pools['cut']) != null &&
      numberOr(of('cut'), CavePoolUnset.cut) == 0 &&
      numberOr(of('steps'), CavePoolUnset.steps) > CavePoolUnset.steps) {
    refuse(<Object>[pools['steps'] == null ? 'cut' : 'steps'], 'Cut pools into the floor to give them steps.');
  }
}

void _crevasseProblems(Json crevasses, Set<String> names, void Function(List<dynamic>, String) report) {
  bool clean = true;
  void refuse(List<dynamic> path, String message) {
    clean = false;
    report(<dynamic>['crevasses', ...path], message);
  }

  final Json bottom = objectOrEmpty(crevasses['bottom']);
  const List<Object> under = <Object>['bottom'];
  _limits(crevasses, _crevasseLimits, const <Object>[], refuse);
  _wholePair(crevasses, 'length', const (IrisCrevasses.MIN_LENGTH, IrisCrevasses.MAX_LENGTH), const <Object>[], refuse);
  _wholePair(crevasses, 'width', const (IrisCrevasses.MIN_WIDTH, IrisCrevasses.MAX_WIDTH), const <Object>[], refuse);
  _wholePair(crevasses, 'depth', const (IrisCrevasses.MIN_DEPTH, IrisCrevasses.MAX_DEPTH), const <Object>[], refuse);
  _wholePair(bottom, 'depth', const (IrisCrevasseBottom.MIN_DEPTH, IrisCrevasseBottom.MAX_DEPTH), under, refuse);
  _emptyPalettes(crevasses, const <String>['lid', 'walls'], const <Object>[], refuse);
  _emptyPalettes(bottom, const <String>['fill', 'floor'], under, refuse);
  final Object? fluid = bottom['fluid'];
  if (fluid != null && bottom['fill'] != null) {
    refuse(const <Object>['bottom', 'fill'], 'Keep the fluid or the fill at the bottom.');
  }
  if (fluid != null && !names.contains(fluid)) {
    refuse(const <Object>['bottom', 'fluid'], 'Crevasses need a fluid profile for $fluid.');
  }
  if (!clean) return;
  List<num> ends(Object? pair, List<num> usual) => pair is List ? pair.cast<num>() : usual;
  final num shallowest = ends(crevasses['depth'], IrisCrevasses.depth).first;
  final num run = shallowest * CaveCrevasses.RUN_PER_DEPTH;
  if (run > ends(crevasses['length'], IrisCrevasses.length).first) {
    refuse(
      <Object>[crevasses['length'] == null ? 'depth' : 'length'],
      'A crevasse $shallowest deep has to be ${run.ceil()} long or more.',
    );
  }
  if ((fluid ?? bottom['fill']) != null &&
      ends(bottom['depth'], IrisCrevasseBottom.depth).last > shallowest - CaveCrevasses.OPEN_ABOVE_FILL) {
    refuse(
      bottom['depth'] == null ? const <Object>['depth'] : const <Object>['bottom', 'depth'],
      'Keep the filling ${CaveCrevasses.OPEN_ABOVE_FILL} blocks below the shallowest crevasse.',
    );
  }
}

/// Two whole numbers, least first.
void _wholePair(
  Json group,
  String key,
  (num, num) limits,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  if (group[key] case final Object value) {
    if (value case <Object?>[final num first, final num last]
        when first <= last && first >= limits.$1 && last <= limits.$2 && first == first.truncate() && last == last.truncate()) {
      return;
    }
    report(<dynamic>[...trail, key], _span(key, limits.$1, limits.$2));
  }
}

void _emptyPalettes(Json group, List<String> keys, List<dynamic> trail, void Function(List<dynamic>, String) report) {
  for (final String key in keys) {
    if (group[key] case final Json palette when palette['palette'] is! List || (palette['palette'] as List<dynamic>).isEmpty) {
      report(<dynamic>[...trail, key], 'Choose at least one block for the $key.');
    }
  }
}

/// The blocks that Iris refuses to hold cave water with, the way that a fill
/// may at least be soft.
List<WaterProblem> looseCaveWater(Pack pack, Json policy) {
  final List<WaterProblem> found = <WaterProblem>[];
  void check(Object? group, List<String> path, List<String> keys, {bool soft = false}) {
    for (final String key in keys) {
      final Object? blocks = resolveMaterial(pack, objectOrEmpty(group)[key])?['palette'];
      if (blocks is! List<dynamic>) continue;
      for (final dynamic item in blocks) {
        final Json? block = resolveMaterial(pack, item);
        if (block == null || block['block'] is! String) continue;
        final BlockAppearance state = resolveBlock(pack, blockWithState(block));
        final bool refused = soft
            ? flowingBlocks.contains(state.id)
            : looseBlocks.contains(state.id) ||
                state.states.entries.any((MapEntry<String, String> value) => looseBlocks.contains('[${value.key}=${value.value}]'));
        if (!refused) continue;
        found.add((
          trail: <dynamic>['hydrologyPolicy', ...path, key],
          message: soft
              ? 'Choose a $key that neither flows nor falls instead of ${block['block']}.'
              : 'Choose a solid block for the $key instead of ${block['block']}.',
        ));
      }
    }
  }

  check(policy['cavePools'], const <String>['cavePools'], const <String>['bed', 'rim', 'crust']);
  check(policy['crevasses'], const <String>['crevasses'], const <String>['lid', 'walls']);
  final Object? bottom = objectOrEmpty(policy['crevasses'])['bottom'];
  check(bottom, const <String>['crevasses', 'bottom'], const <String>['floor']);
  check(bottom, const <String>['crevasses', 'bottom'], const <String>['fill'], soft: true);
  return found;
}

void _materialProblems(
  Json group,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  _emptyPalettes(
    objectOrEmpty(group['materials']),
    const <String>['bed', 'shore', 'bank', 'rock'],
    <dynamic>[...trail, 'materials'],
    report,
  );
}

void _decoratorProblems(
  Json group,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  final rows = group['decorators'];
  if (rows is! List) return;
  for (final (i, row) in rows.indexed) {
    if (row is! Json) continue;
    final path = [...trail, 'decorators', i];
    if (!const {
      'SEA_FLOOR',
      'SEA_SURFACE',
      'SHORE_LINE',
    }.contains(row['partOf'])) {
      report([
        ...path,
        'partOf',
      ], 'Place water plants on the bed, surface or shore.');
    }
    if (row['palette'] == null ||
        row['palette'] is List && row['palette'].isEmpty) {
      report([
        ...path,
        'palette',
      ], 'Choose at least one block for the water plant.');
    }
    final Object chance = row['chance'] ?? IrisDecorator.chance;
    if (chance is! num ||
        !(chance >= HydrologySettings.MIN_DECORATOR_CHANCE && chance <= HydrologySettings.MAX_DECORATOR_CHANCE)) {
      report([
        ...path,
        'chance',
      ], _span('chance', HydrologySettings.MIN_DECORATOR_CHANCE, HydrologySettings.MAX_DECORATOR_CHANCE));
    }
    final num low = numberOr(row['stackMin'], IrisDecorator.stackMin),
        high = numberOr(row['stackMax'], IrisDecorator.stackMax);
    if (low < HydrologySettings.MIN_DECORATOR_STACK || low > high) {
      report([
        ...path,
        row.containsKey('stackMin') ? 'stackMin' : 'stackMax',
      ], 'Set the stack from ${HydrologySettings.MIN_DECORATOR_STACK} up, minimum first.');
    }
    if (row['forceBlock'] != null) {
      report([
        ...path,
        'forceBlock',
      ], 'Remove forceBlock to keep the ground that holds the water.');
    }
  }
}
