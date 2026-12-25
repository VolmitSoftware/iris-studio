import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:test/test.dart';

import 'formula_sample.dart';

void main() {
  test('expressions give what Iris gives', () {
    final List<Object?> cases =
        jsonDecode(File('../build/iris/golden/expressions.json').readAsStringSync()) as List<Object?>;
    expect(cases.length, greaterThan(100));
    for (final Json item in cases.cast<Json>()) {
      final String expression = item['expression'] as String;
      if (item['error'] == true) {
        expect(() => FormulaSample(expression).parse(), throwsFormatException, reason: expression);
        continue;
      }
      expect(item['z'], -1, reason: 'the third value of a noise expression');
      final double value = FormulaSample(expression).parse()(
        (item['x'] as num).toDouble(),
        (item['y'] as num).toDouble(),
      );
      final double wanted = (item['value'] as num).toDouble();
      expect(value, closeTo(wanted, 1e-12 * (1 + wanted.abs())), reason: expression);
    }
  });

  test('a minus before a digit belongs to the number', () {
    double at(String expression) => FormulaSample(expression).parse()(.75, .25);
    expect(at('2-3^2'), 11);
    expect(at('2 - 3^2'), -7);
    expect(at('x-3'), -2.25);
    expect(at('2-3-4'), -5);
    expect(at('1---2'), -1);
    expect(at('x-.5^2'), 1);
    expect(at('(x)-1'), -.25);
  });

  test('comments, signs and powers of ten', () {
    double at(String expression) => FormulaSample(expression).parse()(.75, .25);
    expect(at('x // width\n + 1'), 1.75);
    expect(at('x /* width */ + 1'), 1.75);
    expect(at('+3 + +(2)'), 5);
    expect(at('floor(log(1000))'), 3);
    expect(at('round(-1.5)'), -1);
    expect(at('round(0/0)'), 0);
    expect(at('pow(1, 0/0)'), isNaN);
    expect(at('sqrt(x - 1) > y'), 1);
    expect(at('sqrt(x - 1) < y'), 0);
    expect(at('1 / -0'), double.infinity);
    for (final String bad in <String>['1 == 1', '3g', '1_', '2.5.5', '|x|||y|', 'x /*', 'sin x', '1 -']) {
      expect(() => FormulaSample(bad).parse(), throwsFormatException, reason: bad);
    }
  });
}
