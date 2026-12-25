import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/noise_designer_formula.dart';
import 'package:test/test.dart';

import 'formula_sample.dart';

const List<double> _numbers = <double>[0, 1, 2, .5, -.5, -3, 1e-7, 1.5e21, 12345.678];

Term randomTerm(math.Random random, int depth) {
  Term next() => randomTerm(random, depth - 1);
  if (depth <= 0 || random.nextInt(5) == 0) {
    return switch (random.nextInt(3)) {
      0 => Num(_numbers[random.nextInt(_numbers.length)]),
      1 => Name(const <String>['x', 'y', 'z', 'pi', 'euler'][random.nextInt(5)]),
      _ => Num((random.nextDouble() - .5) * 40),
    };
  }
  final List<String> operators = Formula.precedence.keys.where((String o) => o != '**').toList();
  return switch (random.nextInt(8)) {
    0 => Negative(next()),
    1 => Call(const <String>['sin', 'abs', 'floor'][random.nextInt(3)], <Term>[next()]),
    2 => Call(const <String>['min', 'max', 'pow'][random.nextInt(3)], <Term>[next(), next()]),
    3 => Call('if', <Term>[next(), next(), next()]),
    _ => Binary(operators[random.nextInt(operators.length)], next(), next()),
  };
}

/// [term] with a bracket around everything.
String bracketed(Term term) => switch (term) {
  Num(:final double value) => '(${numberText(value)})',
  Name(:final String name) => '($name)',
  Negative(:final Term of) => '(-${bracketed(of)})',
  Call(:final String name, :final List<Term> arguments) => '$name(${arguments.map(bracketed).join(',')})',
  Binary(:final String operator, :final Term left, :final Term right) =>
    '(${bracketed(left)} $operator ${bracketed(right)})',
};

Matcher same(double wanted) => wanted.isNaN
    ? isNaN
    : wanted.isInfinite
    ? equals(wanted)
    : closeTo(wanted, 1e-12 * (1 + wanted.abs()));

void main() {
  test('a formula in Iris has the same value after it was read and written', () {
    final List<Object?> cases =
        jsonDecode(File('../build/iris/golden/expressions.json').readAsStringSync()) as List<Object?>;
    for (final Json item in cases.cast<Json>()) {
      final String source = item['expression'] as String;
      if (item['error'] == true) continue;
      final Term term = Term.parse(source);
      expect(
        FormulaSample('$term').parse()((item['x'] as num).toDouble(), (item['y'] as num).toDouble()),
        same((item['value'] as num).toDouble()),
        reason: '$source as $term',
      );
      expect(Term.parse('$term'), term, reason: source);
    }
  });

  test('random formulas keep their tree and their value', () {
    final math.Random random = math.Random(71);
    for (int i = 0; i < 3000; i++) {
      final Term term = randomTerm(random, 1 + random.nextInt(6));
      final String text = '$term';
      final Term again = Term.parse(text);
      expect(again, term, reason: text);
      expect(again.hashCode, term.hashCode);
      expect(again.size, term.size);
      expect('$again', text);
      if (text.length > 4000) continue;
      expect(FormulaSample(text).parse()(.75, .25), same(FormulaSample(bracketed(term)).parse()(.75, .25)), reason: text);
    }
  });

  test('only the brackets that are needed are written', () {
    for (final (String source, String wanted) in const <(String, String)>[
      ('((x)+(y))', 'x + y'),
      ('(x+y)*2', '(x + y) * 2'),
      ('x-(y-1)', 'x - (y - 1)'),
      ('x-y-1', 'x - y - 1'),
      ('2-3^2', '2 + -3 ^ 2'),
      ('2 - 3^2', '2 - 3 ^ 2'),
      ('x-0.5', 'x - 0.5'),
      ('|x-2|', 'abs(x - 2)'),
      ('-(2)', '-(2)'),
      ('-x^2', '-x ^ 2'),
      ('x ** 2', 'x ^ 2'),
      ('.50 + 3m', '0.5 + 0.003'),
      ('x /* width */ + 1', 'x + 1'),
    ]) {
      expect('${Term.parse(source)}', wanted);
      expect(FormulaSample(wanted).parse()(.75, .25), same(FormulaSample(source).parse()(.75, .25)), reason: source);
    }
  });

  test('what Iris cannot read is refused', () {
    for (final String bad in <String>['', '1 +', '(1 + 2', '+x', '2x', '!x', '1 == 1', '3g', '|x|||y|', 'sin x', 'let a := 3 in a * a']) {
      expect(() => Term.parse(bad), throwsFormatException, reason: bad);
    }
    expect(() => Term.parse('${'(' * 9000}x'), throwsFormatException);
  });
}
