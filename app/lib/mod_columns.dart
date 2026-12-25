/// What stands or hangs at one spot of a feature: a block, or a column of them in the words of a decorator.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_values.dart';

/// [what] a decorator places, and the [share] of the spots that get it.
typedef Stand = ({double share, Json what});

/// Features with one spot, which decorators place.
const Set<String> standTypes = <String>{'simple_block', 'block_column', 'bamboo', 'single_block_pillar'};

/// The parts of a column that nearly none has are not worth a taller decorator.
const double _rare = 0.002;

/// Whether [feature] grows down from its spot. Throws a [Refusal] when it grows to a side.
bool growsDown(Json feature) => switch ('${feature['direction'] ?? 'up'}'.toLowerCase()) {
  'up' => false,
  'down' => true,
  _ => throw const Refusal('It grows to a side'),
};

/// What [feature] can place. Throws a [Refusal] for what a decorator cannot say.
List<Stand> standsOf(Json feature) {
  switch (typeOf(feature)) {
    case 'simple_block':
      return <Stand>[(share: 1, what: <String, dynamic>{'palette': irisPalette(feature['to_place'])})];
    case 'bamboo':
      Json stalk(String leaves, int stage) => <String, dynamic>{
        'block': 'minecraft:bamboo', 'data': <String, String>{'age': '1', 'leaves': leaves, 'stage': '$stage'},
      };
      return <Stand>[
        (share: 1, what: <String, dynamic>{
          'stackMin': 6, 'stackMax': 17, 'topThreshold': 0.85, 'palette': <Json>[stalk('none', 0)], 'topPalette': <Json>[stalk('large', 1)],
        }),
      ];
    case 'single_block_pillar':
      if (feature['cap_feature'] != null) throw const Refusal('It ends in a feature of its own');
      final double onward = numberOf(feature['chance_to_continue'], 0).clamp(0, 0.999).toDouble();
      final Map<int, double> heights = <int, double>{};
      double left = 1;
      for (int height = 0; left > _rare && height < 512; height++) {
        heights[height] = left * (1 - onward);
        left *= onward;
      }
      return _column(<(Map<int, double>, Object?)>[(heights, feature['block'])]);
    case 'block_column':
      return _column(<(Map<int, double>, Object?)>[
        for (final Object? each in asList(feature['layers']))
          if (asJson(each) case final Json layer) (chancesOf(layer['height']), layer['provider']),
      ]);
    case final String type:
      throw Refusal('It is not a plant: ${titleOf(type.split(':').last).toLowerCase()}');
  }
}

Map<int, double> _both(Map<int, double> below, Map<int, double> above) {
  final Map<int, double> sum = <int, double>{};
  below.forEach((int low, double chance) => above.forEach((int high, double other) => sum[low + high] = (sum[low + high] ?? 0) + chance * other));
  return sum;
}

List<Stand> _column(List<(Map<int, double> heights, Object? provider)> all) {
  final List<(Map<int, double>, Object?)> layers = <(Map<int, double>, Object?)>[];
  for (final (Map<int, double> heights, Object? provider) in all) {
    if (heights.keys.every((int height) => height <= 0)) continue;
    if (layers.lastOrNull case (final Map<int, double> below, final Object? same) when jsonEncode(same) == jsonEncode(provider)) {
      layers.last = (_both(below, heights), provider);
    } else {
      layers.add((heights, provider));
    }
  }
  if (layers.isEmpty) throw const Refusal('It places nothing');
  if (layers.length > 2) throw const Refusal('Its column has more than two parts');
  final List<Json> body = irisPalette(layers.first.$2);
  if (layers.length == 1) return <Stand>[?_stack(layers.first.$1, body, null, 1)];
  final (Map<int, double> tips, Object? provider) = layers.last;
  if (tips.keys.any((int height) => height > 1)) throw const Refusal('The end of its column has more than one block');
  return <Stand>[
    ?_stack(layers.first.$1, body, irisPalette(provider), tips[1] ?? 0),
    ?_stack(layers.first.$1, body, null, tips[0] ?? 0),
  ];
}

/// Columns of [heights] of [body], with one more of [tip] on the end.
Stand? _stack(Map<int, double> heights, List<Json> body, List<Json>? tip, double share) {
  double all = 0, sum = 0;
  int least = 1 << 20, most = 0;
  heights.forEach((int height, double chance) {
    final int blocks = height + (tip == null ? 0 : 1);
    if (blocks < 1 || chance <= 0) return;
    all += chance;
    sum += chance * blocks;
    least = math.min(least, blocks);
  });
  if (all * share <= 0) return null;
  double above = 0;
  for (final int height in heights.keys.toList()..sort((int a, int b) => b - a)) {
    above += heights[height]!;
    if (above <= _rare * all) continue;
    most = height + (tip == null ? 0 : 1);
    break;
  }
  if (most <= 1) return (share: all * share, what: <String, dynamic>{'palette': tip ?? body});
  final double exponent = _exponentFor(most - least, sum / all - least);
  return (
    share: all * share,
    what: <String, dynamic>{
      'stackMin': least,
      'stackMax': most,
      if (exponent != 1) 'heightVariance': <String, dynamic>{'style': 'STATIC', 'exponent': exponent},
      'palette': body,
      'topPalette': ?tip,
    },
  );
}

/// The exponent that makes even noise over [range] heights come out at [mean] on average, as Iris rounds it.
double _exponentFor(int range, double mean) {
  double meanWith(double exponent) {
    double sum = 0;
    for (int k = 1; k <= range; k++) {
      sum += 1 - math.pow((k - 0.5) / range, 1 / exponent);
    }
    return sum;
  }

  if (range == 0 || (mean - range / 2).abs() <= range * 0.05) return 1;
  double low = 1 / 16, high = 16;
  for (int i = 0; i < 40; i++) {
    final double middle = math.sqrt(low * high);
    meanWith(middle) > mean ? low = middle : high = middle;
  }
  return math.max(0.07, (low * 100).round() / 100);
}
