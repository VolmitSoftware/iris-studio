import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/java_numbers.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:test/test.dart';

void main() {
  test('Pillars are the ones of Iris', () {
    final Map<String, dynamic> golden =
        jsonDecode(File('../build/iris/golden/engine.json').readAsStringSync()) as Map<String, dynamic>;
    final Set<String> shapes = <String>{};
    for (final Map<String, dynamic> pillar in (golden['pillars'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      double of(String name) => (pillar[name] as num).toDouble();
      final String shape = pillar['shape'] as String;
      shapes.add(shape);
      final Map<String, dynamic> choice = pillar['choice'] as Map<String, dynamic>;
      PillarStandSpan span(String name) {
        final Map<String, dynamic> value = choice[name] as Map<String, dynamic>;
        return PillarStandSpan(least: (value['least'] as num).toDouble(), most: (value['most'] as num).toDouble());
      }

      final PillarStand stand = PillarStand.grown(
        CavePillarShape.values.byName(shape),
        of('x'),
        of('z'),
        of('floor'),
        of('height'),
        PillarStandChoice(thickness: span('thickness'), foot: span('foot'), head: span('head'), lean: span('lean'), roughness: span('roughness')),
        Long.parse(pillar['seed'] as String),
      );
      expect(stand.reach(), closeTo(of('reach'), 1e-9));
      for (final List<dynamic> block in (pillar['blocks'] as List<dynamic>).cast<List<dynamic>>()) {
        final List<double> at = <double>[for (final Object? value in block.take(5)) (value as num).toDouble()];
        expect(stand.outside(at[0], at[1], at[2], at[3]), closeTo(at[4], 1e-6), reason: shape);
        expect(stand.bears(at[0], at[1], at[2]), block[5], reason: shape);
      }
    }
    expect(shapes, IrisEnums.CavePillarShape.toSet());
  });

  test('A wall band and headroom are the ones of Iris', () {
    const IrisWallBandRule band = IrisWallBandRule(from: .5, floorGap: 2);
    expect(<bool>[for (final int above in <int>[0, 4, 5, 9]) band.allows(above, 10)], <bool>[false, false, true, true]);
    expect(const IrisHeadroomRule(min: 4).allows(3), isFalse);
    expect(const IrisHeadroomRule(min: 4).allows(400), isTrue);
  });

  test('Every block that Iris hangs on a wall names its turn', () {
    expect(wallTurns[wallBlocks['minecraft:shelf_mushroom']!].sides['east'], <String, String>{'facing': 'west'});
    expect(wallTurns[wallBlocks['minecraft:vine']!].manySided, isTrue);
    expect(wallBlocks['minecraft:icicle'], isNull);
  });
}
