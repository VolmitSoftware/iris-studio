import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'iris_data.dart';
import 'iris_engine.dart' show SpringProfile;
import 'iris_options.dart';
import 'iris_values.dart';
import 'sketch_noise.dart';
import 'turn.dart';
import 'water.dart';

/// A shared, approximate surface plan for offline maps and terrain. Iris
/// computes real catchment and flow from the terrain on desktop.
typedef WaterColumn = ({
  HydrologyFeature feature,
  int waterfallMinDrop,
  int depth,
  String fluid,
  Json? bed,
  WaterBank bank,
  List? decorators,

  /// Blocks that a rock stands above the water.
  int rock,
});

/// A place in a channel, in cells of [waterCell], for the settings that change along it.
class ChannelPlace {
  final SketchNoise noise;
  final double x, z;
  const ChannelPlace(this.noise, this.x, this.z);

  /// Between -1 and 1, over about 85 blocks and over about 5.
  double get sway => noise(x * 4, z * 4, 71) * 2 - 1;
  double get grain => noise(x * 68, z * 68, 72) * 2 - 1;
}

class WaterSketch {
  final Json hydro;
  final List<Json> tiers;
  final Json ponds, seeded, natural;
  final banks = <Json, WaterBank>{};
  WaterSketch(this.hydro)
    : tiers = waterRows(hydro, 'tiers')
        ..sort((a, b) => tierCatchment(a).compareTo(tierCatchment(b))),
      ponds = objectOrEmpty(hydro['ponds']),
      seeded = objectOrEmpty(objectOrEmpty(hydro['ponds'])['seeded']),
      natural = objectOrEmpty(objectOrEmpty(hydro['ponds'])['natural']);

  // A map asks for a basin at every sample.
  late final bool _zoned = flagOr(
    objectOrEmpty(hydro['climate'])['enabled'],
    IrisHydrologyClimate.enabled,
  );
  late final bool _lakes = flagOr(
    objectOrEmpty(hydro['lakes'])['enabled'],
    IrisHydrologyLakes.enabled,
  );
  late final bool _naturals = flagOr(
    natural['enabled'],
    IrisPondNatural.enabled,
  );
  late final bool _seeds = flagOr(seeded['enabled'], IrisPondSeeded.enabled);
  late final double deepest = numberOr(
    objectOrEmpty(ponds['shore'])['maxDepth'],
    IrisPondShore.maxDepth,
  ).toDouble();
  late final num _naturalDepth = numberOr(
    natural['minDepth'],
    IrisPondNatural.minDepth,
  );
  late final double _freeboard = middle(
    ponds['freeboard'],
    IrisHydrologyPonds.freeboard,
  ).toDouble();
  late final double _drawdown = numberOr(
    ponds['dryDrawdown'],
    IrisHydrologyPonds.dryDrawdown,
  ).toDouble();
  late final double _keep = numberOr(natural['keep'], IrisPondNatural.keep).toDouble(),
      _digs = numberOr(seeded['density'], IrisPondSeeded.density).toDouble(),
      pondSlope = numberOr(seeded['maxSlope'], IrisPondSeeded.maxSlope).toDouble();
  late final (num, num) _hollow = (numberOr(natural['minArea'], IrisPondNatural.minArea), numberOr(natural['maxArea'], IrisPondNatural.maxArea)),
      _lake = (numberOr(objectOrEmpty(hydro['lakes'])['minArea'], IrisHydrologyLakes.minArea), numberOr(objectOrEmpty(hydro['lakes'])['maxArea'], IrisHydrologyLakes.maxArea));

  String _fluid(Json section) =>
      section == ponds ? IrisHydrologyPonds.fluid : IrisHydrologyTier.fluid;

  WaterColumn column(
    Json scope,
    Json section,
    HydrologyFeature feature,
    num depth, {
    int rock = 0,
  }) {
    final _Section parsed = _sections[section] ??= _Section(section, section == ponds, _fluid(section), banks);
    final Object? fluid = ofTheSea(feature) ? seaFluid : scope['fluid'] ?? parsed.fluid, plants = scope['decorators'] ?? parsed.plants;
    return (
      feature: feature,
      waterfallMinDrop: parsed.fall,
      depth: depth.round().clamp(1, 128),
      rock: rock,
      fluid: fluid is String ? fluid : _fluid(section),
      bed: parsed.bed,
      decorators: plants is List && plants.isNotEmpty ? plants : null,
      bank: parsed.bank,
    );
  }

  final Map<Json, _Section> _sections = Map<Json, _Section>.identity();
  final Map<Json, _Scope> _scopes = Map<Json, _Scope>.identity();
  Json? _asked;
  late _Scope _answer;

  // Neighbouring samples ask for the same policy.
  _Scope _scope(Json scope) {
    if (identical(scope, _asked)) return _answer;
    _asked = scope;
    return _answer = _scopes[scope] ??= _Scope(scope);
  }

  late final Json _climate = objectOrEmpty(hydro['climate']);
  late final double _climateZoom = math.max(
    IrisGeneratorStyle.zoomRange.min,
    numberOr(objectOr(_climate['style'], IrisHydrologyClimate.style)['zoom'], IrisGeneratorStyle.zoom),
  ).toDouble();
  late final double _dry = numberOr(_climate['dryness'], IrisHydrologyClimate.dryness).toDouble(),
      _dryRain = numberOr(_climate['dryRainfall'], IrisHydrologyClimate.dryRainfall).toDouble(),
      _transition = numberOr(_climate['transition'], IrisHydrologyClimate.transition).toDouble();

  /// How wet the dry and wet zones leave a place, in cells of [waterCell].
  num wetness(Json scope, SketchNoise noise, double x, double z) {
    if (!_zoned) return 1;
    final _Scope limits = _scope(scope);
    if (!limits.zoned) return 1;
    return zoneWetness(noise(x * 18 / _climateZoom, z * 18 / _climateZoom, 29), _dry, _transition, _dryRain).clamp(limits.driest, limits.wettest);
  }

  /// The share of the rain that a place sends into its streams.
  double rainfall(Json scope) {
    final _Scope policy = _scope(scope);
    return policy.streams ? policy.rainfall : 0;
  }

  int rankOf(double catchment) {
    int rank = _tiers.length - 1;
    while (rank >= 0 && _tiers[rank].catchment > catchment) {
      rank--;
    }
    return rank;
  }

  late final List<_Tier> _tiers = <_Tier>[for (final (int rank, Json tier) in tiers.indexed) _Tier(tier, featureOf(rank))];

  /// Iris keeps each source of a stream with this chance.
  late final double density = numberOr(hydro['density'], IrisHydrology.density).toDouble();

  /// The land in square blocks from which a stream starts.
  late final double firstCatchment = _tiers.isEmpty ? double.infinity : math.max(1, _tiers.first.catchment).toDouble();

  /// Blocks that the ground has to fall where a stream starts.
  late final double headRelief = numberOr(objectOrEmpty(hydro['drainage'])['headRelief'], IrisHydrologyDrainage.headRelief).toDouble();

  /// The length in blocks under which Iris leaves a river out.
  double shortest(int rank) => _tiers[rank].shortest;
  late final bool dropsShort = _tiers.any((_Tier tier) => tier.shortest > 0);

  /// The share of its full width that a channel has [walked] blocks below its source.
  double grown(int rank, double walked) => math.min(1, walked / _tiers[rank].growth);

  /// The blocks from the middle to the edge of a channel of the tier at [rank].
  double halfWidth(int rank, double catchment, [double grown = 1]) {
    final _Tier tier = _tiers[rank];
    final double full = (tier.narrow + tier.factor * math.sqrt(catchment / 2500)).clamp(tier.narrow, tier.wide);
    if (grown == 1) return full;
    // The offline sketch uses the middle of the engine's range of spring shapes.
    final double spring = SpringProfile.minimumHalfWidth(grown * tier.growth, tier.growth, .5, tier.water, tier.wide);
    final double channel = math.max(grown * full, math.min(full, .75));
    return math.max(channel, spring);
  }

  /// How far a channel swings to both sides of its way and the blocks between two swings to one side, on ground that rises [steep] blocks per block.
  (double most, double length) bends(int rank, double catchment, double steep) {
    final Json meander = _tiers[rank].meander;
    final double half = halfWidth(rank, catchment);
    final Object shape = meander['shape'] ?? IrisHydrologyMeander.shape;
    if (shape == 'SINE') {
      final double t = math.min(1, steep / .2);
      return ((2.5 * (half + 1)).clamp(2, 16) * (1 - .6 * t * t * (3 - 2 * t)), (24 * (half + 1)).clamp(24, 192).toDouble());
    }
    double length = math.max(24, numberOr(meander['wavelength'], IrisHydrologyMeander.wavelength) * 2 * half);
    if (shape == 'WINDING') length = length.clamp(between(meander['bendLength'], IrisHydrologyMeander.bendLength, 0), between(meander['bendLength'], IrisHydrologyMeander.bendLength, 1));
    final double size = (1 - steep / numberOr(meander['steepSlope'], IrisHydrologyMeander.steepSlope)).clamp(.3, 1);
    final double turn = .85 * size * numberOr(meander['angle'], IrisHydrologyMeander.angle) * math.pi / 180;
    return (length / (2 * math.pi) * (turn - turn * turn * turn / 8), length * (1 - turn * turn / 4));
  }

  /// The most blocks from the middle of a channel to the edge of its water, and to the last column that belongs to it.
  (double water, double bed) reachOf(int rank, double catchment, double tide, double grown) {
    final _Tier tier = _tiers[rank];
    final double bed = halfWidth(rank, catchment, grown) * (1 + tier.sway);
    final double water = bed * tier.water * (1 + math.max(0, tier.flare - 1) * tide * tide);
    return (water, tier.rocky ? math.max(water, bed + 2) : water);
  }

  double estuary(int rank) => _tiers[rank].length;

  /// How far the water of a channel lies in the ground, the blocks between two of its heights and the quarters of a stretch over which its drops gather.
  (int inset, int step, int run) falls(int rank, double catchment) {
    final _Tier tier = _tiers[rank];
    final double run = tier.cascades ? (7.5 * halfWidth(rank, catchment)).clamp(6, 32).toDouble() : 0;
    return (tier.inset.round().clamp(0, 64), tier.step, (run / 8).round().clamp(1, 4));
  }

  HydrologyFeature featureOf(int rank) => switch (tiers[rank]['name']) {
        'stream' => HydrologyFeatures.stream,
        'river' => HydrologyFeatures.river,
        'major' || 'major_river' => HydrologyFeatures.majorRiver,
        _ => rank == 0
            ? HydrologyFeatures.stream
            : rank == tiers.length - 1
                ? HydrologyFeatures.majorRiver
                : HydrologyFeatures.river,
      };

  /// The highest ground above the sea on which an estuary opens.
  late final double fill = numberOr(objectOrEmpty(hydro['deformation'])['maxFill'], IrisHydrologyDeformation.maxFill).toDouble();

  /// The channel at [distance] blocks from its middle. The sea has a share of [mouth] in its water.
  WaterColumn? channel(Json scope, double distance, int rank, double catchment, double mouth, double grown, ChannelPlace place, {bool joins = false}) {
    if (!_scope(scope).streams) return null;
    final _Tier tier = _tiers[rank];
    double bed = halfWidth(rank, catchment, grown);
    if (tier.sway > 0 && distance < bed * (1 + tier.sway)) bed *= 1 + tier.sway * place.sway;
    double width = bed * tier.water;
    if (mouth > 0) width = math.min(width * (1 + (tier.flare - 1) * mouth * mouth), HydrologySettings.MAX_HALF_WIDTH.toDouble());
    final int rock = !tier.rocky || joins || mouth > 0 || distance > bed + 2 ? 0 : _rock(tier, bed, distance, place);
    if (distance >= width && rock == 0) return null;
    final double across = math.min(1, distance / width);
    final double depth = width * tier.ratio * (1 - (tier.shallow ? across * across * (3 - 2 * across) : across * across)) + (tier.uneven > 0 ? tier.uneven * place.grain : 0);
    return column(scope, tier.row, mouth > 0 ? HydrologyFeatures.mouth : tier.feature, depth + (1 - depth) * mouth, rock: rock);
  }

  /// The blocks above the water of the rock group at a place, one group or none for every square of [rockCell] blocks.
  int _rock(_Tier tier, double bed, double distance, ChannelPlace place) {
    if (distance < .35 * bed) return 0;
    final double x = place.x * waterCell / rockCell, z = place.z * waterCell / rockCell, i = x.floorToDouble(), j = z.floorToDouble();
    if (place.noise.point(i, j, 73) >= tier.rockDensity) return 0;
    final double dx = (x - i - .3 - .4 * place.noise.point(i, j, 74)) * rockCell, dz = (z - j - .3 - .4 * place.noise.point(i, j, 75)) * rockCell;
    final double size = tier.rockSize * (1 + place.noise.point(i, j, 76));
    return math.max(0, (size - math.sqrt(dx * dx + dz * dz)) * (1 + .4 * place.grain)).ceil();
  }

  /// Blocks between the rim of a pond and its water.
  double freeboard(Json scope, num wet) {
    final _Scope policy = _scope(scope);
    return _freeboard + _drawdown * (1 - (_zoned && policy.zoned ? wet : policy.rainfall.clamp(0, 1)));
  }

  /// What stays in a hollow of [area] square blocks that is [depth] blocks deep.
  HydrologyFeature? fills(int area, double depth) {
    if (depth < _naturalDepth) return null;
    if (_lakes && area >= _lake.$1 && area <= _lake.$2) return HydrologyFeatures.lake;
    return _naturals && area >= _hollow.$1 && area <= _hollow.$2 ? HydrologyFeatures.pond : null;
  }

  /// The chance that a hollow keeps its water.
  double keeps(Json scope, num wet) => _keep * math.min(1, 1.6 * density) * _scope(scope).ponds * wet;

  /// The chance that a pond is dug at one of the places that are [pondPitch] blocks apart.
  double digs(Json scope, num wet) => density * _scope(scope).ponds * wet;
  late final double pondPitch = _seeds && _digs > 0 ? math.max(48, 256 / math.sqrt(_digs)) : double.infinity;
  late final bool pondsOnRivers = flagOr(seeded['alongChannels'], IrisPondSeeded.alongChannels);
  double pondSpacing(double share) => math.max(1, between(seeded['channelSpacing'], IrisPondSeeded.channelSpacing, share));
  double pondRadius(double share) => between(seeded['radius'], IrisPondSeeded.radius, share);
  double pondDepth(double share) => math.min(deepest, between(seeded['depth'], IrisPondSeeded.depth, share));

  WaterColumn? basin(Json scope, HydrologyFeature feature, double depth) => _scope(scope).ponds > 0 ? column(scope, ponds, feature, depth) : null;
}

/// The part of a hydrology policy that every sample asks for.
class _Scope {
  final bool streams, zoned;
  final double rainfall, ponds, driest, wettest;
  _Scope._(this.streams, this.zoned, this.rainfall, this.ponds, this.driest, this.wettest);
  factory _Scope(Json policy) {
    final Json limits = objectOrEmpty(policy['wetness']);
    final num driest = numberOr(limits['min'], IrisHydrologyWetness.min).clamp(IrisHydrologyWetness.MIN_WETNESS, IrisHydrologyWetness.MAX_WETNESS);
    return _Scope._(
      policy['streams'] != 'BLOCK',
      policy['climateZones'] != false,
      numberOr(policy['rainfall'], 1).toDouble(),
      policy['ponds'] == 'BLOCK' ? 0 : numberOr(policy['pondDensity'], 1).toDouble(),
      driest.toDouble(),
      numberOr(limits['max'], IrisHydrologyWetness.max).clamp(driest, IrisHydrologyWetness.MAX_WETNESS).toDouble(),
    );
  }
}

/// What every column of a tier or of the ponds has in common.
class _Section {
  final int fall;
  final Object? fluid, plants;
  final Json? bed;
  final WaterBank bank;
  _Section._(this.fall, this.fluid, this.plants, this.bed, this.bank);
  factory _Section(Json section, bool pond, String usual, Map<Json, WaterBank> banks) {
    final Json materials = objectOrEmpty(section['materials']);
    return _Section._(
      math.max(HydrologySettings.MIN_WATERFALL_DROP, numberOr(section['waterfallMinDrop'], IrisHydrologyTier.waterfallMinDrop).round()),
      section['fluid'] ?? usual,
      section['decorators'],
      materials['bed'] is Json ? materials['bed'] as Json : null,
      banks.putIfAbsent(section, () => WaterBank(section, materials, pond)),
    );
  }
}

/// The settings of a tier that a sample of its channels asks for.
class _Tier {
  final Json row;
  final HydrologyFeature feature;
  final num catchment, inset;
  final int step;
  final double narrow, wide, factor, sway, water, length, flare, growth, shortest, ratio, uneven, rockDensity, rockSize;
  final Json meander;
  final bool shallow, cascades, rocky;
  _Tier._(this.row, this.feature, this.catchment, this.inset, this.step, this.narrow, this.wide, this.factor, this.sway, this.water, this.length, this.flare,
      this.growth, this.shortest, this.meander, this.ratio, this.uneven, this.rockDensity, this.rockSize, this.shallow, this.cascades, this.rocky);
  factory _Tier(Json row, HydrologyFeature feature) {
    final Object? widths = row['halfWidth'];
    const List<num> usual = IrisHydrologyTier.halfWidth;
    final bool valid = widths is List && widths.length == 2;
    final num narrow = (valid ? numberOr(widths[0], usual[0]) : usual[0]).clamp(.1, HydrologySettings.MAX_HALF_WIDTH);
    final Json bed = objectOrEmpty(row['bed']), rocks = objectOrEmpty(row['rocks']), source = objectOrEmpty(row['source']);
    return _Tier._(
      row,
      feature,
      tierCatchment(row),
      numberOr(row['inset'], IrisHydrologyTier.inset),
      numberOr(row['stepHeight'], IrisHydrologyTier.stepHeight).round().clamp(1, 2),
      narrow.toDouble(),
      (valid ? numberOr(widths[1], usual[1]) : usual[1]).clamp(narrow, HydrologySettings.MAX_HALF_WIDTH).toDouble(),
      numberOr(row['widthFactor'], IrisHydrologyTier.widthFactor).toDouble(),
      numberOr(row['widthVariation'], IrisHydrologyTier.widthVariation).toDouble(),
      ChannelShape(row, narrow).water,
      estuaryLength(row),
      estuaryFlare(row),
      math.max(1, numberOr(source['growth'], IrisHydrologySource.growth)).toDouble(),
      numberOr(source['minLength'], IrisHydrologySource.minLength).toDouble(),
      objectOrEmpty(row['meander']),
      numberOr(row['depthRatio'], IrisHydrologyTier.depthRatio).toDouble(),
      numberOr(bed['noise'], IrisHydrologyBed.noise).toDouble(),
      numberOr(rocks['density'], IrisHydrologyRocks.density).toDouble(),
      numberOr(rocks['size'], IrisHydrologyRocks.size).toDouble(),
      (bed['shape'] ?? IrisHydrologyBed.shape) == 'SHALLOW',
      flagOr(row['cascades'], IrisHydrologyTier.cascades),
      flagOr(rocks['enabled'], IrisHydrologyRocks.enabled) && contoured(row),
    );
  }
}

double estuaryLength(Json tier) => numberOr(objectOrEmpty(tier['estuary'])['length'], IrisHydrologyEstuary.length)
    .clamp(IrisHydrologyEstuary.lengthRange.min, IrisHydrologyEstuary.lengthRange.max)
    .toDouble();

double estuaryFlare(Json tier) => numberOr(objectOrEmpty(tier['estuary'])['flare'], IrisHydrologyEstuary.flare)
    .clamp(IrisHydrologyEstuary.flareRange.min, IrisHydrologyEstuary.flareRange.max)
    .toDouble();

Map<String, String> _seams(Json hydro) => <String, String>{
  for (final row in waterRows(hydro, 'fluids'))
    if (row['seam'] is String && row['seam'].isNotEmpty)
      '${row["name"] ?? IrisFluidProfile.name}': row['seam'],
};

/// Blocks from one group of rocks to the next.
const int rockCell = 34;

/// The name under which the fluid of the sea stands among the fluids of the hydrology.
const String seaFluid = '@sea';

/// Whether the sea runs into the water and brings its own fluid.
bool ofTheSea(HydrologyFeature feature) =>
    feature == HydrologyFeatures.mouth || feature == HydrologyFeatures.seaInlet || feature == HydrologyFeatures.grotto;

/// Whether the water stands, as a pond or a lake.
bool isBasin(HydrologyFeature? feature) =>
    feature == HydrologyFeatures.pond || feature == HydrologyFeatures.lake;

/// Preserve the basin identity at a pond edge. The upstream channel
/// sets the split between a cascade and a waterfall. One block is a riffle.
HydrologyFeature dropFeature(
  WaterColumn upstream,
  WaterColumn landing,
  int drop,
) {
  if (drop < 2 || isBasin(landing.feature) || isBasin(upstream.feature)) {
    return landing.feature;
  }
  return drop >= upstream.waterfallMinDrop
      ? HydrologyFeatures.waterfall
      : HydrologyFeatures.cascade;
}

/// The highest cardinal neighbor spills into a lower wet column. Read
/// original profiles before sealing, so a crust on the landing does not
/// replace the falling water. Each drop stops at the source waterline.
typedef WaterFall = ({int source, String fluid});

Map<int, WaterFall> sketchFalls(
  List<WaterColumn?> courses,
  Int32List water,
  Json hydro, {
  double scale = 1,
}) {
  final seams = _seams(hydro);
  final falls = <int, WaterFall>{};
  final width = math.sqrt(courses.length).round();
  final step = (1 / scale).round().clamp(1, width);
  final stride = step * width;
  for (int i = 0; i < courses.length; i++) {
    final landing = courses[i];
    if (landing == null) continue;
    var source = i;
    void consider(int j) {
      if (courses[j] != null && water[j] > water[source]) source = j;
    }

    final x = i % width;
    if (x + step < width) consider(i + step);
    if (x >= step) consider(i - step);
    if (i + stride < courses.length) consider(i + stride);
    if (i >= stride) consider(i - stride);
    if (source == i) continue;
    final fluid = courses[source]!.fluid;
    falls[i] = (
      source: source,
      fluid: fluid == landing.fluid ? fluid : seams[fluid] ?? fluid,
    );
  }
  return falls;
}

/// Keep the feature and its measurements intact when the material changes.
/// Iris seals all eight contacts and spreads at most one more block. Sketch
/// spread uses a stable world-coordinate sample, independent of camera order.
void sealWaterEdges(
  List<WaterColumn?> courses,
  Int32List water,
  Int32List ground,
  Json hydro,
  int seed,
  num left,
  num top, {
  double scale = 1,
}) {
  final seams = _seams(hydro);
  if (seams.isEmpty) return;
  final width = math.sqrt(courses.length).round();
  final contact = Uint8List(courses.length);
  final radius = (1 / scale).round().clamp(1, width);
  bool touches(int i, String fluid, String seam, bool spread) {
    final x = i % width, z = i ~/ width;
    for (
      int dz = -math.min(z, radius);
      dz <= math.min(width - 1 - z, radius);
      dz++
    ) {
      for (
        int dx = -math.min(x, radius);
        dx <= math.min(width - 1 - x, radius);
        dx++
      ) {
        final j = i + dz * width + dx;
        final other = courses[j]?.fluid;
        if (spread) {
          if (contact[j] == 1 && other == fluid) return true;
        } else if (other == null
            ? water[j] > ground[j]
            : other != fluid && other != seam) {
          return true;
        }
      }
    }
    return false;
  }

  for (int i = 0; i < courses.length; i++) {
    final name = courses[i]?.fluid;
    final seam = seams[name];
    if (seam != null && touches(i, name!, seam, false)) contact[i] = 1;
  }
  for (int i = 0; i < courses.length; i++) {
    final c = courses[i];
    if (c == null) continue;
    final seam = seams[c.fluid];
    if (seam == null) continue;
    if (contact[i] == 0) {
      final hash =
          seed ^
          ((left + (i % width) * scale).floor() * 73856093) ^
          ((top + (i ~/ width) * scale).floor() * 19349663);
      if ((hash & 0xffff) >= .6 * 65536 || !touches(i, c.fluid, seam, true)) {
        continue;
      }
      contact[i] = 2;
    }
  }
  for (int i = 0; i < courses.length; i++) {
    if (contact[i] == 0) continue;
    final c = courses[i]!;
    courses[i] = (
      feature: c.feature,
      waterfallMinDrop: c.waterfallMinDrop,
      depth: c.depth,
      fluid: seams[c.fluid]!,
      bed: c.bed,
      bank: c.bank,
      decorators: null,
      rock: c.rock,
    );
  }
}

/// Match the transition in Iris HydrologySettings.Climate before applying
/// the policy bounds. A zero transition uses a hard threshold.
double zoneWetness(num value, num dry, num transition, num dryRain) {
  if (dry <= 0) return 1;
  if (transition <= 0) return value < dry ? dryRain.toDouble() : 1;
  final t = ((value - dry) / transition + .5).clamp(0.0, 1.0);
  return dryRain + (1 - dryRain) * t * t * (3 - 2 * t);
}

class WaterBank {
  final int width, depth;
  final String style;
  final Json? shore, bank, rock;
  WaterBank(Json section, Json materials, bool pond)
    : width =
          (pond
                  ? numberOr(
                      objectOrEmpty(section['shore'])['taper'],
                      IrisPondShore.taper,
                    )
                  : contoured(section)
                  ? ChannelShape(section, middle(section['halfWidth'], IrisHydrologyTier.halfWidth)).reach
                  : numberOr(section['bankBand'], IrisHydrologyTier.bankBand))
              .round()
              .clamp(0, HydrologySettings.MAX_BANK_BAND),
      depth =
          numberOr(materials['shoreDepth'], IrisHydrologyMaterials.shoreDepth)
              .round()
              .clamp(
                IrisHydrologyMaterials.shoreDepthRange.min,
                IrisHydrologyMaterials.shoreDepthRange.max,
              )
              .toInt(),
      style = !pond && contoured(section) ? 'SMOOTH' : '${section['bankStyle'] ?? IrisHydrologyTier.bankStyle}',
      shore = materials['shore'] is Json ? materials['shore'] : null,
      bank = materials['bank'] is Json ? materials['bank'] : null,
      rock = materials['rock'] is Json ? materials['rock'] : null;
}

/// The most blocks from the water at which it still shapes the ground, and the blocks over which a cut runs out beside a bank.
const int bankReach = 64, bankRunout = 24;

/// Shapes the ground around the water, which may go on beyond the ground. A
/// [grade] is the level of a water with the drops of its river spread along it.
Future<void> sketchBanks(
  List<WaterColumn?> courses,
  Int32List water,
  Int32List ground,
  Json hydro,
  bool Function() active, {
  required double scale,
  double Function(int index)? grade,
  void Function(int index, Json palette, int depth)? paint,
  void Function(int index, List decorators)? shorePlants,
  void Function(int index, double distance)? shoreBiome,
}) async {
  final int width = math.sqrt(courses.length).round(), across = math.sqrt(ground.length).round(), margin = (width - across) ~/ 2;
  final Float32List reach = Float32List(courses.length), bank = Float32List(courses.length);
  for (int i = 0; i < courses.length; i++) {
    final WaterColumn? column = courses[i];
    if (column == null) continue;
    reach[i] = scale * scale / (bankReach * bankReach);
    if (column.bank.width > 0) bank[i] = scale * scale / (column.bank.width * column.bank.width);
  }
  final Int32List near = await _nearest(reach, water, width, active), carver = await _nearest(bank, water, width, active);
  double square(int at, int source) {
    final int dx = source % width - at % width, dz = source ~/ width - at ~/ width;
    return (dx * dx + dz * dz) * scale * scale;
  }

  final num slope = numberOr(objectOrEmpty(hydro['deformation'])['bankSlope'], IrisHydrologyDeformation.bankSlope)
      .clamp(IrisHydrologyDeformation.bankSlopeRange.min, IrisHydrologyDeformation.bankSlopeRange.max);
  // Next to its water the ground stands as high, whatever the land behind it does.
  final Float32List dam = Float32List(near.length);
  for (int i = 0; i < near.length; i++) {
    dam[i] = near[i] == i || near[i] >= 0 && square(i, near[i]) <= 9 ? water[near[i]].toDouble() : -1000;
  }
  _spread(dam, width, 1.5 * scale);
  // How deep the banks are cut into the land.
  final Float32List cuts = Float32List(ground.length);
  int around(int i) => (i ~/ across + margin) * width + i % across + margin;
  for (int i = 0; i < ground.length; i++) {
    final int at = around(i), source = near[at];
    if (source < 0 || source == at || ground[i] < water[at]) continue;
    final WaterColumn column = courses[source]!;
    final double blocks = math.sqrt(square(at, source));
    if (blocks <= 31) shoreBiome?.call(i, blocks);
    final bool inside = blocks <= column.bank.width;
    if ((inside || blocks <= 2) && column.decorators != null) shorePlants?.call(i, column.decorators!);
    if (carver[at] case final int from when from >= 0) {
      final WaterBank profile = courses[from]!.bank;
      final double beside = from == source ? blocks : math.sqrt(square(at, from)), u = beside / profile.width;
      // Only the ground next to a drop follows it.
      final double level = grade == null || beside <= 2 ? water[from].toDouble() : water[from] + (grade(from) - water[from]) * math.min(1, (beside - 2) / 12);
      final double rise = math.max(0, ground[i] - level), limit = math.min(rise, profile.width * slope.toDouble());
      final int cut = (level + bankClimb(profile.style, u, limit * bankCurve(profile.style, u) + (rise - limit) * u * u)).round();
      if (cut < ground[i]) {
        cuts[i] = (ground[i] - cut).toDouble();
        ground[i] = cut;
      }
    }
    if (blocks <= 2) {
      if (column.bank.shore case final Json shore?) paint?.call(i, shore, column.bank.depth);
    } else if (inside && column.bank.bank != null) {
      paint?.call(i, column.bank.bank!, 1);
    }
  }
  // Where a bank ends beside another water or at a drop, the cut runs out into the land.
  final Float32List wide = Float32List.fromList(cuts);
  _spread(wide, across, scale / 2, math.pow(.88, scale).toDouble());
  for (int i = 0; i < ground.length; i++) {
    final int at = around(i);
    if (near[at] == at || ground[i] < water[at]) continue;
    ground[i] = math.max(ground[i] - (wide[i] - cuts[i]).floor(), water[at]);
    ground[i] = math.max(ground[i], dam[at].ceil());
  }
}

/// The water that every sample belongs to, or -1 beyond the reach of all. A water that reaches twice as far holds a place at twice the distance.
/// Its [weight] is 1 over the square of its reach. Two sweeps cost the same for a wide bank and a narrow shore, with no search around each column.
Future<Int32List> _nearest(Float32List weight, Int32List water, int width, bool Function() active) async {
  final Int32List near = Int32List(weight.length)..fillRange(0, weight.length, -1);
  final Float32List share = Float32List(weight.length)..fillRange(0, weight.length, 1.0001);
  for (final int step in const <int>[1, -1]) {
    for (int z = step > 0 ? 0 : width - 1; z >= 0 && z < width; z += step) {
      if (z % 128 == 0) {
        await nextTurn();
        if (!active()) throw const FormatException('Estimate cancelled');
      }
      final int row = z * width, back = z - step >= 0 && z - step < width ? row - step * width : -1;
      for (int x = step > 0 ? 0 : width - 1; x >= 0 && x < width; x += step) {
        final int i = row + x;
        if (weight[i] > 0) {
          share[i] = 0;
          near[i] = i;
          continue;
        }
        for (int side = 0; side < 4; side++) {
          final int u = side == 0 ? x - step : x + side - 2;
          if (u < 0 || u >= width || side > 0 && back < 0) continue;
          final int source = near[side == 0 ? row + u : back + u];
          if (source < 0 || source == near[i]) continue;
          final int dx = source % width - x, dz = source ~/ width - z;
          final double apart = (dx * dx + dz * dz) * weight[source];
          // Between two waters the ground holds the higher one.
          if (apart < share[i] || apart == share[i] && near[i] >= 0 && water[source] > water[near[i]]) {
            share[i] = apart;
            near[i] = source;
          }
        }
      }
    }
  }
  return near;
}

/// Raises every sample to the share [keep] of its highest neighbour less [fall].
void _spread(Float32List heights, int width, double fall, [double keep = 1]) {
  final double corner = fall * math.sqrt2, less = math.pow(keep, math.sqrt2).toDouble();
  for (final int step in const <int>[1, -1]) {
    for (int z = step > 0 ? 0 : width - 1; z >= 0 && z < width; z += step) {
      for (int x = step > 0 ? 0 : width - 1; x >= 0 && x < width; x += step) {
        final int i = z * width + x, row = i - width * step;
        double height = heights[i];
        if (x - step >= 0 && x - step < width) height = math.max(height, heights[i - step] * keep - fall);
        if (row >= 0 && row < heights.length) {
          height = math.max(height, heights[row] * keep - fall);
          if (x > 0) height = math.max(height, heights[row - 1] * less - corner);
          if (x < width - 1) height = math.max(height, heights[row + 1] * less - corner);
        }
        heights[i] = height;
      }
    }
  }
}
