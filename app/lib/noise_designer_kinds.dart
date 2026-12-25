import 'expression.dart';
import 'noise_designer_formula.dart';

/// One value that a node takes: a number or the output of another node.
class Port {
  /// How the formula of the node calls it.
  final String key;
  final String label;

  /// The number that is there before anything is connected.
  final double initial;

  /// What the slider offers. A field takes every number.
  final double low, high;
  final bool whole;
  const Port(this.key, this.label, this.initial, {this.low = 0, this.high = 1, this.whole = false});
}

/// Takes a noise that the node samples somewhere else.
class PatternPort extends Port {
  /// How many coordinates the noise is called with.
  final int coordinates;
  const PatternPort({this.coordinates = 2}) : super('f', 'Pattern', 0);
}

enum KindGroup {
  mix('Mix'),
  shape('Shape'),
  place('Position'),
  compare('Compare'),
  math('Math'),
  source('Source');

  final String title;
  const KindGroup(this.title);
}

/// What a node does.
class NodeKind {
  final String id, title;
  final KindGroup group;
  final List<Port> ports;

  /// The ways to write it. The first one is for new nodes.
  final List<String> formulas;

  /// How many of [formulas], from the first one on, only hold with plain
  /// numbers behind the first port. With nodes there they read as something else.
  final int plain;
  const NodeKind(this.id, this.title, this.group, this.ports, this.formulas, {this.plain = 0});

  bool _takes(int form, bool Function(int port) isNumber) =>
      form >= plain || <int>[for (int i = 1; i < ports.length; i++) i].every(isNumber);

  /// The way to write it when [isNumber] tells what the ports hold.
  int formFor(int form, bool Function(int port) isNumber) => _takes(form, isNumber) ? form : plain;

  static final Expando<List<Term>> _terms = Expando<List<Term>>();
  List<Term> get forms => _terms[this] ??= formulas.map(Term.parse).toList();

  bool get isSource => group == KindGroup.source;
  PatternPort? get pattern => ports.firstOrNull is PatternPort ? ports.first as PatternPort : null;
  int portOf(String key) => ports.indexWhere((Port port) => port.key == key);
}

const Port _a = Port('a', 'Value', 0);

/// The nodes that stand for something in the file, not for an operation.
abstract final class Sources {
  static const NodeKind noise = NodeKind('noise', 'Noise', KindGroup.source, <Port>[], <String>[]);
  static const NodeKind number = NodeKind('number', 'Number', KindGroup.source, <Port>[], <String>[]);
  static const NodeKind engine = NodeKind('engine', 'Engine value', KindGroup.source, <Port>[], <String>[]);
  static const NodeKind stream = NodeKind('stream', 'Engine stream', KindGroup.source, <Port>[], <String>[]);
  static const NodeKind x = NodeKind('x', 'Position X', KindGroup.source, <Port>[], <String>['x']);

  /// The second coordinate of a formula is Z in the world.
  static const NodeKind z = NodeKind('z', 'Position Z', KindGroup.source, <Port>[], <String>['y']);
  static const NodeKind third = NodeKind('third', 'Third coordinate', KindGroup.source, <Port>[], <String>['z']);
  static const NodeKind pi = NodeKind('pi', 'Pi', KindGroup.source, <Port>[], <String>['pi']);
  static const NodeKind euler = NodeKind('euler', 'Euler', KindGroup.source, <Port>[], <String>['euler']);

  static const List<NodeKind> named = <NodeKind>[noise, number, engine, stream];
  static const List<NodeKind> fixed = <NodeKind>[x, z, third, pi, euler];
}

NodeKind _call(String name, [List<Port> ports = const <Port>[_a]]) => NodeKind(
  name,
  name,
  KindGroup.math,
  ports,
  <String>['$name(${ports.map((Port port) => port.key).join(', ')})'],
);

NodeKind _compare(String id, String title, String operator) => NodeKind(
  id,
  title,
  KindGroup.compare,
  const <Port>[_a, Port('b', 'Other', .5)],
  <String>['a $operator b'],
);

/// Everything that Iris can calculate. Operations it has no name for are
/// written with the ones it has.
final List<NodeKind> operations = List<NodeKind>.unmodifiable(<NodeKind>[
  const NodeKind('add', 'Add', KindGroup.mix, <Port>[Port('a', 'A', 0), Port('b', 'B', 0, low: -1)], <String>['a + b']),
  const NodeKind('subtract', 'Subtract', KindGroup.mix, <Port>[Port('a', 'A', 0), Port('b', 'B', 0, low: -1)], <String>['a - b']),
  const NodeKind('multiply', 'Multiply', KindGroup.mix, <Port>[Port('a', 'A', 1), Port('b', 'B', 1, high: 4)], <String>['a * b']),
  const NodeKind('divide', 'Divide', KindGroup.mix, <Port>[Port('a', 'A', 1), Port('b', 'B', 1, low: .1, high: 10)], <String>['a / b']),
  const NodeKind('average', 'Average', KindGroup.mix, <Port>[Port('a', 'A', .5), Port('b', 'B', .5)], <String>['(a + b) / 2']),
  const NodeKind('minimum', 'Minimum', KindGroup.mix, <Port>[Port('a', 'A', 1), Port('b', 'B', 1)], <String>['min(a, b)']),
  const NodeKind('maximum', 'Maximum', KindGroup.mix, <Port>[Port('a', 'A', 0), Port('b', 'B', 0)], <String>['max(a, b)']),
  const NodeKind(
    'blend',
    'Blend',
    KindGroup.mix,
    <Port>[Port('a', 'A', 0), Port('b', 'B', 1), Port('t', 'Amount', .5)],
    // The other way needs A twice, so a chain of blends doubles with each one.
    <String>['a * (1 - t) + b * t', 'a + (b - a) * t'],
  ),
  const NodeKind(
    'power',
    'Power',
    KindGroup.shape,
    <Port>[_a, Port('b', 'Exponent', 2, low: .1, high: 8)],
    <String>['pow(a, b)', 'a ^ b'],
  ),
  const NodeKind('invert', 'Invert', KindGroup.shape, <Port>[_a], <String>['1 - a']),
  const NodeKind(
    'clamp',
    'Clamp',
    KindGroup.shape,
    <Port>[_a, Port('low', 'Lowest', 0), Port('high', 'Highest', 1)],
    <String>['min(max(a, low), high)', 'max(min(a, high), low)', 'min(high, max(low, a))'],
    plain: 2,
  ),
  const NodeKind(
    'threshold',
    'Threshold',
    KindGroup.shape,
    <Port>[_a, Port('t', 'Level', .5), Port('b', 'Above', 1), Port('c', 'Below', 0)],
    <String>['if(a > t, b, c)'],
  ),
  // The cosine needs the value once. The usual cubic needs it three times, and
  // a formula has no way to name a part of itself.
  const NodeKind(
    'smooth',
    'Smooth step',
    KindGroup.shape,
    <Port>[_a, Port('low', 'From', .3), Port('high', 'To', .7)],
    <String>['0.5 - 0.5 * cos(pi * min(max((a - low) / (high - low), 0), 1))'],
  ),
  const NodeKind(
    'fit',
    'Fit',
    KindGroup.shape,
    <Port>[_a, Port('low', 'Lowest', 0, low: -2, high: 2), Port('high', 'Highest', 1, low: -2, high: 2)],
    <String>['(a - low) / (high - low)'],
  ),
  const NodeKind(
    'stretch',
    'Stretch',
    KindGroup.shape,
    <Port>[
      _a,
      Port('low', 'From low', 0, low: -1, high: 2),
      Port('high', 'From high', 1, low: -1, high: 2),
      Port('floor', 'To low', .2),
      Port('top', 'To high', .8),
    ],
    <String>['floor + (a - low) / (high - low) * (top - floor)'],
  ),
  const NodeKind('ridge', 'Ridge', KindGroup.shape, <Port>[_a], <String>['1 - abs(a * 2 - 1)']),
  const NodeKind('absolute', 'Absolute', KindGroup.shape, <Port>[_a], <String>['abs(a)']),
  const NodeKind(
    'steps',
    'Steps',
    KindGroup.shape,
    <Port>[_a, Port('n', 'Count', 5, low: 1, high: 24, whole: true)],
    <String>['floor(a * n) / n'],
  ),
  const NodeKind(
    'wave',
    'Sine wave',
    KindGroup.shape,
    <Port>[_a, Port('n', 'Waves', 3, high: 12)],
    <String>['0.5 + 0.5 * sin(a * n * 2 * pi)'],
  ),
  const NodeKind('negative', 'Negative', KindGroup.shape, <Port>[_a], <String>['-a']),
  const NodeKind(
    'warp',
    'Warp',
    KindGroup.place,
    <Port>[PatternPort(), Port('a', 'Shift X', .5), Port('b', 'Shift Z', .5), Port('s', 'Strength', 60, high: 400)],
    <String>['f(x + (a - 0.5) * s, y + (b - 0.5) * s)'],
  ),
  const NodeKind(
    'at',
    'Sample at',
    KindGroup.place,
    <Port>[PatternPort(), Port('a', 'X', 0, low: -512, high: 512), Port('b', 'Z', 0, low: -512, high: 512)],
    <String>['f(a, b)'],
  ),
  const NodeKind(
    'at3',
    'Sample at (3 axes)',
    KindGroup.place,
    <Port>[
      PatternPort(coordinates: 3),
      Port('a', 'First', 0, low: -512, high: 512),
      Port('b', 'Second', 0, low: -512, high: 512),
      Port('c', 'Third', 0, low: -512, high: 512),
    ],
    <String>['f(a, b, c)'],
  ),
  _compare('greater', 'Greater than', '>'),
  _compare('less', 'Less than', '<'),
  _compare('atLeast', 'At least', '>='),
  _compare('atMost', 'At most', '<='),
  _compare('equal', 'Equal', '='),
  _compare('unequal', 'Not equal', '!='),
  _compare('and', 'And', '&&'),
  _compare('or', 'Or', '||'),
  const NodeKind(
    'choose',
    'If',
    KindGroup.compare,
    <Port>[Port('a', 'Condition', 1), Port('b', 'Then', 1), Port('c', 'Else', 0)],
    <String>['if(a, b, c)'],
  ),
  const NodeKind(
    'remainder',
    'Remainder',
    KindGroup.math,
    <Port>[_a, Port('b', 'Divisor', 1, low: .1, high: 10)],
    <String>['a % b'],
  ),
  for (final String name in <String>[
    'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh', //
    'sqrt', 'exp', 'ln', 'log', 'sign', 'floor', 'ceil', 'round', 'rad', 'deg',
  ])
    _call(name),
  _call('atan2', const <Port>[_a, Port('b', 'Other', 1)]),
  _call('sigmoid', const <Port>[_a, Port('b', 'Slope', 1, high: 10)]),
]);

final Map<String, NodeKind> kinds = <String, NodeKind>{
  for (final NodeKind kind in <NodeKind>[...Sources.named, ...Sources.fixed, ...operations]) kind.id: kind,
};

/// The functions of Iris. A noise with such a name would hide one of them.
final Set<String> builtIns = <String>{
  for (final NodeKind kind in operations)
    for (final Term form in kind.forms) ..._calls(form),
};

Iterable<String> _calls(Term term) sync* {
  switch (term) {
    case Num() || Name():
      return;
    case Negative(:final Term of):
      yield* _calls(of);
    case Binary(:final Term left, :final Term right):
      yield* _calls(left);
      yield* _calls(right);
    case Call(:final String name, :final List<Term> arguments):
      if (name != 'f') yield name;
      for (final Term argument in arguments) {
        yield* _calls(argument);
      }
  }
}

/// Names that a noise or number cannot have.
bool reserved(String name) => Formula.names.contains(name) || builtIns.contains(name);

typedef FormMatch = ({NodeKind kind, int form, List<Term> inputs});

/// The most specific way to write each operation comes first.
final List<({NodeKind kind, int form, Term term})> _bySize = <({NodeKind kind, int form, Term term})>[
  for (final NodeKind kind in operations)
    for (final (int form, Term term) in kind.forms.indexed) (kind: kind, form: form, term: term),
]..sort((({NodeKind kind, int form, Term term}) a, ({NodeKind kind, int form, Term term}) b) => b.term.size - a.term.size);

/// Finds the operation that [term] is, and what stands in its ports. The
/// pattern of a noise that is called is the [Name] of that noise.
FormMatch? matchForm(Term term, bool Function(String name, int coordinates) isNoise) {
  for (final (:NodeKind kind, :int form, term: Term shape) in _bySize) {
    final Map<String, Term> found = <String, Term>{};
    if (!_matches(shape, term, kind, found, isNoise)) continue;
    final List<Term> inputs = <Term>[for (final Port port in kind.ports) found[port.key]!];
    if (kind._takes(form, (int port) => inputs[port] is Num)) return (kind: kind, form: form, inputs: inputs);
  }
  return null;
}

bool _matches(Term shape, Term term, NodeKind kind, Map<String, Term> found, bool Function(String, int) isNoise) {
  bool take(String key, Term value) => (found[key] ??= value) == value;
  switch (shape) {
    case Name(:final String name):
      return kind.portOf(name) >= 0 ? take(name, term) : shape == term;
    case Num():
      return shape == term;
    case Negative(:final Term of):
      return term is Negative && _matches(of, term.of, kind, found, isNoise);
    case Binary(:final String operator, :final Term left, :final Term right):
      return term is Binary &&
          term.operator == operator &&
          _matches(left, term.left, kind, found, isNoise) &&
          _matches(right, term.right, kind, found, isNoise);
    case Call(:final String name, :final List<Term> arguments):
      if (term is! Call || term.arguments.length != arguments.length) return false;
      if (name == 'f') {
        if (!isNoise(term.name, arguments.length) || !take(name, Name(term.name))) return false;
      } else if (term.name != name) {
        return false;
      }
      for (final (int i, Term argument) in arguments.indexed) {
        if (!_matches(argument, term.arguments[i], kind, found, isNoise)) return false;
      }
      return true;
  }
}

/// The formula of an operation with [inputs] in its ports.
Term fillForm(NodeKind kind, int form, List<Term> inputs) {
  Term fill(Term shape) => switch (shape) {
    Name(:final String name) => switch (kind.portOf(name)) {
      -1 => shape,
      final int port => inputs[port],
    },
    Num() => shape,
    Negative(:final Term of) => Negative(fill(of)),
    Binary(:final String operator, :final Term left, :final Term right) => Binary(operator, fill(left), fill(right)),
    Call(:final String name, :final List<Term> arguments) => Call(
      name == 'f' ? (inputs[0] as Name).name : name,
      arguments.map(fill).toList(),
    ),
  };
  return fill(kind.forms[form]);
}
