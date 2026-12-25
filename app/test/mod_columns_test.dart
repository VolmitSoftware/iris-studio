import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_columns.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

Json _layer(Object height, String block) => <String, dynamic>{
  'height': height, 'provider': <String, dynamic>{'type': 'minecraft:simple', 'state': <String, dynamic>{'id': block}},
};
Json _column(List<Json> layers, [String direction = 'up']) =>
    <String, dynamic>{'type': 'minecraft:block_column', 'direction': direction, 'layers': layers};
Json _range(String type, int low, int high) => <String, dynamic>{'type': 'minecraft:$type', 'min_inclusive': low, 'max_inclusive': high};
Json _tile(String block) => <String, dynamic>{'block': 'minecraft:$block'};

void main() {
  test('a column ends in its last layer', () {
    final Stand vine = standsOf(_column(<Json>[_layer(_range('uniform', 0, 6), 'cave_vines_plant'), _layer(1, 'cave_vines')], 'down')).single;
    expect(vine.share, closeTo(1, 1e-9));
    expect(vine.what, <String, dynamic>{
      'stackMin': 1, 'stackMax': 7, 'palette': <Json>[_tile('cave_vines_plant')], 'topPalette': <Json>[_tile('cave_vines')],
    });
  });

  test('an end that only some have gives two decorators', () {
    final Json flower = <String, dynamic>{
      'type': 'minecraft:weighted_list',
      'distribution': <Json>[<String, dynamic>{'data': 0, 'weight': 3}, <String, dynamic>{'data': 1, 'weight': 1}],
    };
    final List<Stand> cactus = standsOf(_column(<Json>[_layer(_range('uniform', 1, 3), 'cactus'), _layer(flower, 'cactus_flower')]));
    expect(cactus.map((Stand each) => each.share), <Matcher>[closeTo(0.25, 1e-9), closeTo(0.75, 1e-9)]);
    expect((cactus.first.what['stackMin'], cactus.first.what['stackMax']), (2, 4));
    expect((cactus.last.what['stackMin'], cactus.last.what['stackMax']), (1, 3));
    expect(cactus.last.what, isNot(contains('topPalette')));
  });

  test('uneven heights keep their mean with an exponent', () {
    for (final (Object height, double mean) in <(Object, double)>[
      (_range('biased_to_bottom', 1, 13), 4),
      (_range('very_biased_to_bottom', 1, 25), 4),
      (<String, dynamic>{'type': 'minecraft:clamped_normal', 'mean': 9, 'deviation': 2, 'min_inclusive': 1, 'max_inclusive': 10}, 8),
    ]) {
      final Json what = standsOf(_column(<Json>[_layer(height, 'cobweb')])).single.what;
      final double exponent = (what['heightVariance'] as Json)['exponent'] as double;
      final int least = what['stackMin'] as int, most = what['stackMax'] as int;
      final math.Random random = math.Random(3);
      double sum = 0;
      for (int i = 0; i < 40000; i++) {
        sum += (least + (most - least) * math.pow(random.nextDouble(), exponent)).round();
      }
      expect(sum / 40000, closeTo(mean, 0.35), reason: '$height');
    }
  });

  test('a pillar goes on by chance', () {
    final Stand pillar = standsOf(<String, dynamic>{
      'type': 'minecraft:single_block_pillar', 'block': 'minecraft:basalt', 'chance_to_continue': 0.5, 'direction': 'down',
    }).single;
    expect(pillar.share, closeTo(0.5, 0.01));
    expect(pillar.what['stackMin'], 1);
    expect(pillar.what['stackMax'], greaterThan(5));
  });

  test('neighbours of the same block are one layer, and more than two are refused', () {
    expect(standsOf(_column(<Json>[_layer(2, 'bone_block'), _layer(3, 'bone_block')])).single.what['stackMax'], 5);
    expect(
      () => standsOf(_column(<Json>[_layer(1, 'stone'), _layer(1, 'dirt'), _layer(1, 'grass_block')])),
      throwsA(isA<Refusal>()),
    );
    expect(() => growsDown(<String, dynamic>{'direction': 'east'}), throwsA(isA<Refusal>()));
  });
}
