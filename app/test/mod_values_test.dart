import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

Json _of(String type, Map<String, Object> settings) => <String, dynamic>{'type': 'minecraft:$type', ...settings};

void main() {
  final Map<String, Object> kinds = <String, Object>{
    'a number': 4,
    'constant': _of('constant', <String, Object>{'value': 3}),
    'uniform': _of('uniform', <String, Object>{'min_inclusive': -2, 'max_inclusive': 5}),
    'biased_to_bottom': _of('biased_to_bottom', <String, Object>{'min_inclusive': 1, 'max_inclusive': 9}),
    'very_biased_to_bottom': _of('very_biased_to_bottom', <String, Object>{'min_inclusive': 1, 'max_inclusive': 9}),
    'trapezoid': _of('trapezoid', <String, Object>{'min': -4, 'max': 6, 'plateau': 3}),
    'clamped_normal': _of('clamped_normal', <String, Object>{'mean': 0.5, 'deviation': 2.5, 'min_inclusive': -3, 'max_inclusive': 4}),
    'clamped': _of('clamped', <String, Object>{
      'source': _of('uniform', <String, Object>{'min_inclusive': -3, 'max_inclusive': 2}),
      'min_inclusive': 0,
      'max_inclusive': 9,
    }),
    'weighted_list': _of('weighted_list', <String, Object>{
      'distribution': <Json>[
        <String, dynamic>{'data': 0, 'weight': 3},
        <String, dynamic>{'data': _of('uniform', <String, Object>{'min_inclusive': 2, 'max_inclusive': 3}), 'weight': 1},
      ],
    }),
  };
  kinds.forEach((String name, Object provider) {
    test('$name is as likely as it is rolled', () {
      const int rolls = 60000;
      final math.Random random = math.Random(7);
      final Map<int, int> counted = <int, int>{};
      double sum = 0;
      for (int i = 0; i < rolls; i++) {
        final int value = rollOf(provider, random);
        counted[value] = (counted[value] ?? 0) + 1;
        sum += value;
      }
      final Spread spread = spreadOf(provider);
      expect(counted.keys.reduce(math.min), greaterThanOrEqualTo(spread.least));
      expect(counted.keys.reduce(math.max), lessThanOrEqualTo(spread.most));
      expect(sum / rolls, closeTo(spread.mean, 0.05));
      final Map<int, double> chances = chancesOf(provider);
      expect(chances.values.fold<double>(0, (double sum, double each) => sum + each), closeTo(1, 1e-9));
      for (int value = spread.least - 1; value <= spread.most + 1; value++) {
        expect(chances[value] ?? 0, closeTo((counted[value] ?? 0) / rolls, 0.01), reason: '$value');
      }
    });
  });

  test('a normal number is limited first and then loses its fraction', () {
    Json still(double mean) => _of('clamped_normal', <String, Object>{'mean': mean, 'deviation': 0, 'min_inclusive': -5, 'max_inclusive': 5});
    expect(rollOf(still(2.9), math.Random(1)), 2);
    expect(rollOf(still(-2.9), math.Random(1)), -2);
    expect(spreadOf(still(2.9)).mean, 2);
    expect(chancesOf(still(-2.9)), <int, double>{-2: 1});
    expect(rollNumber(_of('clamped_normal', <String, Object>{'mean': 0.4, 'deviation': 0, 'min': 0.1, 'max': 0.9}), math.Random(1)), closeTo(0.4, 1e-9));
  });
}
