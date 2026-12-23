import 'dart:math' as math;

import 'atlas.dart';
import 'iris_values.dart';
import 'water_config.dart';

bool contoured(Json tier) => (tier['edge'] ?? IrisHydrologyTier.edge) == 'CONTOUR';

/// Blocks that the bank band and the floodplain of [tier] reach together.
int bandReach(Json tier) {
  final num bends = numberOr(tier['bendAsymmetry'], IrisHydrologyTier.bendAsymmetry);
  return (numberOr(tier['bankBand'], IrisHydrologyTier.bankBand) * (1 + HydrologyTier.BEND_BAND_SWING * bends) +
          numberOr(tier['floodplain'], IrisHydrologyTier.floodplain) * (1 + bends) * (1 + HydrologyTier.FLOODPLAIN_SWING))
      .ceil();
}

/// The cross-section of a tier's channels, for sketches. Iris varies all of it along the river.
class ChannelShape {
  /// Share of the half-width that holds water. The rest is dry bed.
  final double water;

  /// Blocks of flat ground beside the bed, and then blocks over which the ground eases into the land.
  final double plain, banks;

  /// Blocks the sides of a valley rise per block, or null without a valley.
  final double? slope;

  const ChannelShape._(this.water, this.plain, this.banks, this.slope);

  factory ChannelShape(Json tier, num halfWidth) {
    final num band = numberOr(tier['bankBand'], IrisHydrologyTier.bankBand),
        floodplain = numberOr(tier['floodplain'], IrisHydrologyTier.floodplain);
    if (!contoured(tier)) return ChannelShape._(1, floodplain.toDouble(), band.toDouble(), null);
    final Json bed = objectOrEmpty(tier['riverbed']),
        valley = objectOrEmpty(tier['valley']),
        contour = objectOrEmpty(tier['contour']);
    final double water = flagOr(bed['enabled'], IrisHydrologyRiverbed.enabled)
        ? numberOr(bed['water'], IrisHydrologyRiverbed.water).clamp(.05, 1).toDouble()
        : 1;
    if (flagOr(valley['enabled'], IrisHydrologyValley.enabled)) {
      final double plain =
          (numberOr(valley['plain'], IrisHydrologyValley.plain) +
                  numberOr(valley['plainPerWidth'], IrisHydrologyValley.plainPerWidth) * halfWidth)
              .toDouble();
      final num reach =
          numberOr(valley['reach'], IrisHydrologyValley.reach) +
          numberOr(valley['reachPerWidth'], IrisHydrologyValley.reachPerWidth) * halfWidth;
      return ChannelShape._(
        water,
        plain,
        math.max(1, reach - plain).toDouble(),
        numberOr(valley['slope'], IrisHydrologyValley.slope).toDouble(),
      );
    }
    final num eased =
        numberOr(contour['cutReach'], IrisHydrologyContour.cutReach) +
        numberOr(contour['cutReachPerWidth'], IrisHydrologyContour.cutReachPerWidth) * halfWidth;
    return ChannelShape._(water, floodplain.toDouble(), eased.toDouble(), null);
  }

  double get reach => plain + banks;
}
