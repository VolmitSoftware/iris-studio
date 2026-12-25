/// How often a coherent style of Iris takes which values.
library;

import 'dart:math' as math;

/// The spread of [style], measured on Iris itself at a million places for each number of octaves.
abstract final class IrisSpread {
  static const String style = 'SIMPLEX';

  /// The values below which there are no, one fortieth, two fortieths and so on of all columns.
  static const List<List<double>> _flat = <List<double>>[
    <double>[
      0.1436, 0.2048, 0.2362, 0.2622, 0.2791, 0.2928, 0.3067, 0.3203, 0.3336, 0.3472, 0.3605, 0.3743, 0.3886, 0.4026, //
      0.4167, 0.4310, 0.4448, 0.4583, 0.4722, 0.4862, 0.5002, 0.5142, 0.5282, 0.5419, 0.5557, 0.5695, 0.5836, 0.5978,
      0.6118, 0.6259, 0.6397, 0.6531, 0.6664, 0.6798, 0.6935, 0.7072, 0.7209, 0.7377, 0.7635, 0.7949, 0.8564,
    ],
    <double>[
      0.1513, 0.2711, 0.2980, 0.3173, 0.3340, 0.3487, 0.3616, 0.3734, 0.3848, 0.3958, 0.4065, 0.4169, 0.4266, 0.4361, //
      0.4455, 0.4550, 0.4643, 0.4737, 0.4829, 0.4918, 0.5000, 0.5082, 0.5171, 0.5263, 0.5358, 0.5452, 0.5546, 0.5641,
      0.5736, 0.5835, 0.5937, 0.6045, 0.6154, 0.6267, 0.6385, 0.6514, 0.6660, 0.6826, 0.7015, 0.7281, 0.8471,
    ],
    <double>[
      0.1605, 0.2974, 0.3227, 0.3405, 0.3549, 0.3677, 0.3792, 0.3899, 0.4000, 0.4096, 0.4187, 0.4276, 0.4362, 0.4446, //
      0.4529, 0.4610, 0.4691, 0.4768, 0.4846, 0.4923, 0.5000, 0.5077, 0.5155, 0.5232, 0.5310, 0.5389, 0.5471, 0.5554,
      0.5639, 0.5726, 0.5815, 0.5907, 0.6002, 0.6101, 0.6208, 0.6324, 0.6449, 0.6595, 0.6772, 0.7024, 0.8409,
    ],
    <double>[
      0.1761, 0.3096, 0.3335, 0.3503, 0.3640, 0.3760, 0.3868, 0.3968, 0.4063, 0.4153, 0.4239, 0.4323, 0.4403, 0.4482, //
      0.4560, 0.4635, 0.4709, 0.4784, 0.4857, 0.4929, 0.5000, 0.5072, 0.5144, 0.5217, 0.5291, 0.5366, 0.5441, 0.5519,
      0.5598, 0.5679, 0.5763, 0.5849, 0.5938, 0.6032, 0.6132, 0.6240, 0.6359, 0.6497, 0.6664, 0.6903, 0.8362,
    ],
  ];

  /// The same for blocks. Iris samples them in three dimensions, which spreads the values further.
  static const List<List<double>> _solid = <List<double>>[
    <double>[
      0.0115, 0.1031, 0.1511, 0.1843, 0.2111, 0.2362, 0.2593, 0.2807, 0.3010, 0.3211, 0.3398, 0.3576, 0.3751, 0.3919, //
      0.4079, 0.4231, 0.4382, 0.4533, 0.4686, 0.4841, 0.4992, 0.5144, 0.5300, 0.5452, 0.5604, 0.5754, 0.5907, 0.6066,
      0.6234, 0.6407, 0.6588, 0.6776, 0.6977, 0.7186, 0.7402, 0.7631, 0.7881, 0.8152, 0.8483, 0.8961, 0.9891,
    ],
    <double>[
      0.0278, 0.1971, 0.2370, 0.2663, 0.2899, 0.3098, 0.3276, 0.3435, 0.3583, 0.3722, 0.3855, 0.3981, 0.4103, 0.4222, //
      0.4337, 0.4450, 0.4561, 0.4670, 0.4777, 0.4887, 0.4994, 0.5099, 0.5208, 0.5317, 0.5427, 0.5539, 0.5654, 0.5771,
      0.5890, 0.6013, 0.6139, 0.6272, 0.6411, 0.6559, 0.6721, 0.6897, 0.7096, 0.7330, 0.7622, 0.8023, 0.9734,
    ],
    <double>[
      0.0521, 0.2332, 0.2697, 0.2952, 0.3159, 0.3335, 0.3490, 0.3631, 0.3762, 0.3883, 0.3998, 0.4109, 0.4216, 0.4319, //
      0.4419, 0.4518, 0.4615, 0.4711, 0.4805, 0.4900, 0.4994, 0.5088, 0.5183, 0.5277, 0.5373, 0.5471, 0.5570, 0.5672,
      0.5776, 0.5883, 0.5995, 0.6111, 0.6233, 0.6365, 0.6505, 0.6660, 0.6834, 0.7040, 0.7294, 0.7661, 0.9551,
    ],
    <double>[
      0.0672, 0.2493, 0.2837, 0.3079, 0.3272, 0.3437, 0.3583, 0.3717, 0.3838, 0.3953, 0.4062, 0.4165, 0.4264, 0.4361, //
      0.4455, 0.4547, 0.4638, 0.4729, 0.4818, 0.4906, 0.4994, 0.5082, 0.5171, 0.5260, 0.5350, 0.5441, 0.5534, 0.5629,
      0.5727, 0.5828, 0.5933, 0.6043, 0.6156, 0.6279, 0.6412, 0.6557, 0.6721, 0.6914, 0.7151, 0.7496, 0.9431,
    ],
  ];

  /// The distance at which two places are half as much alike as they can be, with a zoom of 1.
  static const List<double> _flatReach = <double>[14.9, 12.62, 12.08, 11.96], _solidReach = <double>[18.05, 15.45, 14.85, 14.65];
  static const int mostOctaves = 4;

  /// The same distance for the noise that Iris takes for the thickness of a layer.
  static const double thickness = 13;

  /// The value below which [share] of all places lie.
  static double value(double share, int octaves, {bool solid = false}) {
    final List<double> values = (solid ? _solid : _flat)[octaves - 1];
    final double at = share.clamp(0.0, 1.0) * (values.length - 1);
    final int i = math.min(at.floor(), values.length - 2);
    return values[i] + (values[i + 1] - values[i]) * (at - i);
  }

  /// The ends of a range that a noise of one octave fills like [values]. It rarely comes near its ends.
  static ({double least, double most}) span(List<double> values) {
    final List<double> all = values.toList()..sort();
    double part(double share) => all[(share * (all.length - 1)).round()];
    final double low = value(.05, 1), high = value(.95, 1), start = part(.05), wide = (part(.95) - start) / (high - low);
    return (least: start - wide * low, most: start + wide * (1 - low));
  }

  static double reach(int octaves, {bool solid = false}) => (solid ? _solidReach : _flatReach)[octaves - 1];
}
