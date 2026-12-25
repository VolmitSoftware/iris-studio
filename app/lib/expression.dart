const Map<String, String> expressionTemplates = <String, String>{
  'Rings': '0.5 + sin(sqrt(x*x + y*y) / 16) * 0.5',
  'Ripples': '0.5 + sin(x/25) * cos(y/20) * 0.5',
  'Ridges': 'abs(sin(x/37 + cos(y/42)))',
  'Terraces': 'floor((1 + sin(x/48) * cos(y/48)) * 5) / 10',
  'Island': 'max(0, 1 - sqrt(x*x + y*y) / 195)',
};

/// How Iris writes an expression.
abstract final class Formula {
  static final RegExp space = RegExp(r'(?:\s|//[^\n]*|/\*[^]*?\*/)+');

  /// A minus in front of a digit belongs to the number: 2-3^2 is 11.
  static final RegExp lexeme = RegExp(
    r'-?(?:[0-9](?:_?[0-9])*(?:\.(?:_?[0-9])*)?|\.[0-9](?:_?[0-9])*)(?:[eE][+-]?[0-9](?:_?[0-9])*)?'
    r'|\p{L}[\p{L}0-9_]*|!=|<=|>=|\*\*|&&|\|\||[^]',
    unicode: true,
  );
  static const Map<String, int> precedence = <String, int>{
    '||': 1,
    '&&': 1,
    '=': 2,
    '!=': 2,
    '>': 2,
    '<': 2,
    '>=': 2,
    '<=': 2,
    '+': 3,
    '-': 3,
    '*': 4,
    '/': 4,
    '%': 4,
    '^': 5,
    '**': 5,
  };
  static const Map<String, double> _quantifiers = <String, double>{
    'n': 1e-9,
    'u': 1e-6,
    'm': 1e-3,
    'k': 1e3,
    'K': 1e3,
    'M': 1e6,
    'G': 1e9,
  };

  /// What a reader takes before it could run out of stack or time.
  static const int longest = 16384, deepest = 240;

  /// A variable with one of these names breaks the whole expression in Iris.
  static const Set<String> names = <String>{'x', 'y', 'z', 'pi', 'euler'};

  /// The value of a number and the letter behind it. Null for an unknown letter.
  static double? number(String digits, [String? quantifier]) {
    double value = double.parse(digits.replaceAll('_', ''));
    if (quantifier != null) {
      final double? times = _quantifiers[quantifier];
      if (times == null) return null;
      value = times < 1 ? value / (1 / times).roundToDouble() : value * times;
    }
    // Iris has no negative zero.
    return value == 0 ? 0 : value;
  }
}
