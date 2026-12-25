import 'dart:math' as math;

import 'package:iris_studio/expression.dart';

/// The two horizontal arguments of an Iris 2D expression are x and y.
/// Engine streams are sampled by Iris, because they need a world.
typedef Sample = double Function(double x, double y);

/// Reads what the parser of Iris reads, with the same results.
class FormulaSample {
  final String source;
  final Map<String, Sample> variables;

  /// The functions of the expression that take two arguments.
  final Map<String, Sample> functions;

  /// Iris passes -1 for z where a formula has only two arguments.
  final Sample z;
  int _offset = 0;
  String _token = '';
  static final RegExp _name = RegExp(r'\p{L}', unicode: true);
  FormulaSample(this.source, [this.variables = const <String, Sample>{}, this.z = _flat, this.functions = const <String, Sample>{}]);
  static double _flat(double x, double y) => -1;

  Sample parse() {
    _offset = 0;
    if (source.length > Formula.longest) {
      throw const FormatException('Use Iris to sample long expressions.');
    }
    _next();
    final Sample value = _read(1, 0);
    if (_token.isNotEmpty) {
      throw FormatException('Unexpected $_token near column $_offset.');
    }
    return value;
  }

  void _next() {
    _offset = Formula.space.matchAsPrefix(source, _offset)?.end ?? _offset;
    final Match? found = Formula.lexeme.matchAsPrefix(source, _offset);
    _token = found?[0] ?? '';
    _offset = found?.end ?? source.length;
  }

  bool _take(String token) {
    if (_token != token) return false;
    _next();
    return true;
  }

  void _expect(String expected) {
    if (!_take(expected)) {
      throw FormatException('Expected $expected near column $_offset.');
    }
  }

  static final RegExp _numeric = RegExp(r'-?\.?[0-9]');
  bool get _isNumber => _numeric.matchAsPrefix(_token) != null;

  Sample _read(int min, int depth) {
    if (depth > Formula.deepest) {
      throw const FormatException(
        'Use Iris to sample deeply nested expressions.',
      );
    }
    Sample result = _atom(depth + 1);
    while (true) {
      final bool joined = _isNumber && _token.startsWith('-');
      final String op = joined ? '+' : _token;
      final int binds = Formula.precedence[op] ?? 0;
      if (binds < min || binds == 0) return result;
      if (!joined) _next();
      final Sample a = result, b = _read(binds + 1, depth + 1);
      // In Iris anything is greater than NaN, and nothing is less.
      result = switch (op) {
        '+' => (double x, double y) => a(x, y) + b(x, y),
        '-' => (double x, double y) => a(x, y) - b(x, y),
        '*' => (double x, double y) => a(x, y) * b(x, y),
        '/' => (double x, double y) => a(x, y) / b(x, y),
        '%' => (double x, double y) => a(x, y).remainder(b(x, y)),
        '^' || '**' => (double x, double y) => _power(a(x, y), b(x, y)),
        '>' => (double x, double y) => a(x, y) <= b(x, y) ? 0 : 1,
        '<' => (double x, double y) => a(x, y) < b(x, y) ? 1 : 0,
        '>=' => (double x, double y) => a(x, y) < b(x, y) ? 0 : 1,
        '<=' => (double x, double y) => a(x, y) <= b(x, y) ? 1 : 0,
        '=' => (double x, double y) => a(x, y) == b(x, y) ? 1 : 0,
        '!=' => (double x, double y) => a(x, y) != b(x, y) ? 1 : 0,
        '&&' => (double x, double y) => a(x, y) != 0 && b(x, y) != 0 ? 1 : 0,
        _ => (double x, double y) => a(x, y) != 0 || b(x, y) != 0 ? 1 : 0,
      };
    }
  }

  Sample _number() {
    final String digits = _token;
    _next();
    final bool sized = _name.matchAsPrefix(_token) != null;
    final double? value = Formula.number(digits, sized ? _token : null);
    if (value == null) {
      throw FormatException('Unexpected $_token near column $_offset.');
    }
    if (sized) _next();
    return (double _, double _) => value;
  }

  Sample _atom(int depth) {
    if (_token.isEmpty) {
      throw const FormatException('An expression needs a value.');
    }
    if (_take('-')) {
      if (depth > Formula.deepest) {
        throw const FormatException(
          'Use Iris to sample deeply nested expressions.',
        );
      }
      final Sample a = _atom(depth + 1);
      return (double x, double y) => -a(x, y);
    }
    if (_take('+') && !_isNumber && _token != '(') {
      throw FormatException('Expected a number near column $_offset.');
    }
    if (_isNumber) return _number();
    final String name = _token;
    _next();
    if (name == '(' || name == '|') {
      final Sample a = _read(1, depth);
      _expect(name == '(' ? ')' : '|');
      return name == '(' ? a : (double x, double y) => a(x, y).abs();
    }
    if (!_take('(')) {
      return switch (name) {
        'x' => (double x, double _) => x,
        'y' => (double _, double y) => y,
        'z' => z,
        'pi' => (double _, double _) => math.pi,
        'euler' => (double _, double _) => math.e,
        _ => variables[name] ?? (throw FormatException('Unknown variable $name.')),
      };
    }
    final Sample a = _read(1, depth);
    if (_take(',')) {
      final Sample b = _read(1, depth);
      if (name == 'if') {
        _expect(',');
        final Sample c = _read(1, depth);
        _expect(')');
        return (double x, double y) => a(x, y) != 0 ? b(x, y) : c(x, y);
      }
      if (_token == ',') throw FormatException('Use Iris to sample $name with three arguments.');
      _expect(')');
      return switch (name) {
        'min' => (double x, double y) => math.min(a(x, y), b(x, y)),
        'max' => (double x, double y) => math.max(a(x, y), b(x, y)),
        'pow' => (double x, double y) => _power(a(x, y), b(x, y)),
        'atan2' => (double x, double y) => math.atan2(a(x, y), b(x, y)),
        'sigmoid' => (double x, double y) => 1 / math.exp(-a(x, y) * b(x, y)),
        _ => switch (functions[name]) {
          final Sample call? => (double x, double y) => call(a(x, y), b(x, y)),
          null => throw FormatException('Use Iris to sample $name with two arguments.'),
        },
      };
    }
    _expect(')');
    final double Function(double) f = switch (name) {
      'sin' => math.sin,
      'cos' => math.cos,
      'tan' => math.tan,
      'asin' => math.asin,
      'acos' => math.acos,
      'atan' => math.atan,
      'sinh' => (double n) => (math.exp(n) - math.exp(-n)) / 2,
      'cosh' => (double n) => (math.exp(n) + math.exp(-n)) / 2,
      'tanh' => (double n) => 2 / (1 + math.exp(-2 * n)) - 1,
      'sqrt' => math.sqrt,
      'abs' => (double n) => n.abs(),
      'sign' => (double n) => n.sign,
      'floor' => (double n) => n.floorToDouble(),
      'ceil' => (double n) => n.ceilToDouble(),
      'round' => _round,
      'rad' => (double n) => n * math.pi / 180,
      'deg' => (double n) => n * 180 / math.pi,
      'ln' => math.log,
      'log' => _log10,
      'exp' => math.exp,
      _ => throw FormatException('Use Iris to sample $name with one argument.'),
    };
    return (double x, double y) => f(a(x, y));
  }

  /// Java answers NaN where C and Dart answer 1.
  static double _power(double base, double exponent) =>
      exponent.isNaN || base.abs() == 1 && exponent.isInfinite
      ? double.nan
      : math.pow(base, exponent).toDouble();

  /// Java rounds halves up, into a 64 bit integer.
  static double _round(double n) {
    if (n.isNaN) return 0;
    final double whole = n.floorToDouble();
    return (n - whole >= .5 ? whole + 1 : whole).clamp(-9223372036854775808.0, 9223372036854775808.0);
  }

  /// A power of ten has a whole logarithm.
  static double _log10(double n) {
    final double value = math.log(n) / math.ln10;
    if (!value.isFinite) return value;
    final double whole = value.roundToDouble();
    return math.pow(10, whole) == n ? whole : value;
  }
}
