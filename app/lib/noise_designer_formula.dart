import 'expression.dart';

/// A formula as a tree. Equal formulas are equal trees.
sealed class Term {
  /// How many numbers, names and operations it holds.
  final int size;
  const Term(int size) : size = size < _endless ? size : _endless;

  /// A term that contains another one twice can grow beyond any number.
  static const int _endless = 1 << 30;

  /// Reads what [Formula] reads.
  static Term parse(String source) => _TermReader(source).read();

  /// The shortest text that [parse] turns into this tree again.
  @override
  String toString() {
    final StringBuffer out = StringBuffer();
    _write(out, 0);
    return out.toString();
  }

  void _write(StringBuffer out, int min);
}

class Num extends Term {
  final double value;
  const Num(this.value) : super(1);

  @override
  void _write(StringBuffer out, int min) => out.write(numberText(value));
  @override
  bool operator ==(Object other) => other is Num && other.value == value;
  @override
  int get hashCode => value.hashCode;
}

class Name extends Term {
  final String name;
  const Name(this.name) : super(1);

  @override
  void _write(StringBuffer out, int min) => out.write(name);
  @override
  bool operator ==(Object other) => other is Name && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class Call extends Term {
  final String name;
  final List<Term> arguments;
  @override
  final int hashCode;
  Call(this.name, this.arguments)
    : hashCode = Object.hash(name, Object.hashAll(arguments)),
      super(1 + arguments.fold(0, (int sum, Term term) => sum + term.size));

  @override
  void _write(StringBuffer out, int min) {
    out.write('$name(');
    for (final (int i, Term term) in arguments.indexed) {
      if (i > 0) out.write(', ');
      term._write(out, 0);
    }
    out.write(')');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Call &&
          other.hashCode == hashCode &&
          other.name == name &&
          other.arguments.length == arguments.length &&
          other.arguments.indexed.every(((int, Term) term) => term.$2 == arguments[term.$1]);
}

class Binary extends Term {
  final String operator;
  final Term left, right;
  @override
  final int hashCode;
  Binary(this.operator, this.left, this.right)
    : hashCode = Object.hash(operator, left, right),
      super(1 + left.size + right.size);

  @override
  void _write(StringBuffer out, int min) {
    final int binds = Formula.precedence[operator]!;
    if (binds < min) out.write('(');
    left._write(out, binds);
    // Without the space a minus would belong to the number behind it.
    out.write(' $operator ');
    right._write(out, binds + 1);
    if (binds < min) out.write(')');
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Binary &&
          other.hashCode == hashCode &&
          other.operator == operator &&
          other.left == left &&
          other.right == right;
}

class Negative extends Term {
  final Term of;
  Negative(this.of) : super(1 + of.size);

  @override
  void _write(StringBuffer out, int min) {
    final bool bare = of is Name || of is Call;
    out.write(bare ? '-' : '-(');
    of._write(out, 0);
    if (!bare) out.write(')');
  }

  @override
  bool operator ==(Object other) => other is Negative && other.of == of;
  @override
  int get hashCode => Object.hash('-', of);
}

/// A number as a formula and a field show it.
String numberText(double value) {
  if (value.isInfinite) return value < 0 ? '-1e999' : '1e999';
  final String text = '$value';
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

class _TermReader {
  final String source;
  int _offset = 0;
  String _token = '';
  _TermReader(this.source);

  static final RegExp _numeric = RegExp(r'-?\.?[0-9]');
  static final RegExp _name = RegExp(r'\p{L}', unicode: true);
  bool get _isNumber => _numeric.matchAsPrefix(_token) != null;
  bool get _isName => _name.matchAsPrefix(_token) != null;

  Term read() {
    _next();
    final Term term = _read(1, 0);
    if (_token.isNotEmpty) throw FormatException('Unexpected $_token near column $_offset.');
    return term;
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

  void _expect(String token) {
    if (!_take(token)) throw FormatException('Expected $token near column $_offset.');
  }

  Term _read(int min, int depth) {
    if (depth > Formula.deepest) throw const FormatException('This formula is nested too deeply.');
    Term result = _atom(depth + 1);
    while (true) {
      final bool joined = _isNumber && _token.startsWith('-');
      final String operator = joined ? '+' : _token;
      final int binds = Formula.precedence[operator] ?? 0;
      if (binds < min || binds == 0) return result;
      if (!joined) _next();
      final Term right = _read(binds + 1, depth + 1);
      result = switch (right) {
        Num(:final double value) when joined && value < 0 => Binary('-', result, Num(-value)),
        _ => Binary(operator == '**' ? '^' : operator, result, right),
      };
    }
  }

  Term _atom(int depth) {
    if (depth > Formula.deepest) throw const FormatException('This formula is nested too deeply.');
    if (_token.isEmpty) throw const FormatException('A formula needs a value.');
    if (_take('-')) return Negative(_atom(depth + 1));
    if (_take('+') && !_isNumber && _token != '(') {
      throw FormatException('Expected a number near column $_offset.');
    }
    if (_isNumber) return _number();
    if (_take('(')) return _closed(')', depth);
    if (_take('|')) return Call('abs', <Term>[_closed('|', depth)]);
    if (!_isName) throw FormatException('Unexpected $_token near column $_offset.');
    final String name = _token;
    _next();
    if (!_take('(')) return Name(name);
    final List<Term> arguments = <Term>[];
    if (_take(')')) return Call(name, arguments);
    do {
      arguments.add(_read(1, depth + 1));
    } while (_take(','));
    _expect(')');
    return Call(name, arguments);
  }

  Term _closed(String end, int depth) {
    final Term term = _read(1, depth + 1);
    _expect(end);
    return term;
  }

  Term _number() {
    final String digits = _token;
    _next();
    final double? value = Formula.number(digits, _isName ? _token : null);
    if (value == null) throw FormatException('Unexpected $_token near column $_offset.');
    if (_isName) _next();
    return Num(value);
  }
}
