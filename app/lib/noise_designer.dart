import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'expression.dart';
import 'iris_values.dart' show IrisExpressionFunction, IrisExpressionLoad, IrisGeneratorStyle;
import 'noise_designer_formula.dart';
import 'noise_designer_kinds.dart';
import 'schema.dart' show Schemas;

export 'noise_designer_kinds.dart';

part 'noise_designer_edit.dart';

/// What a port holds: a number, or the node it is connected to.
sealed class Feed {
  const Feed();
}

class Level extends Feed {
  final double value;
  const Level(this.value);
  @override
  bool operator ==(Object other) => other is Level && other.value == value;
  @override
  int get hashCode => value.hashCode;
}

class Wire extends Feed {
  final int from;
  const Wire(this.from);
  @override
  bool operator ==(Object other) => other is Wire && other.from == from;
  @override
  int get hashCode => Object.hash('wire', from);
}

/// One box on the canvas. It never changes, an edit makes another one.
class DesignNode {
  final int id;
  final NodeKind kind;

  /// Which of [NodeKind.formulas] the file uses.
  final int form;
  final List<Feed> feeds;

  /// The name in the formula. Only the nodes of [Sources.named] have one.
  final String name;

  /// Its entry in the file, or the key of the snippet that holds the entry.
  final Object? entry;

  /// The entry itself, also when [entry] is a key.
  final Json data;

  /// Whether the file calls it with coordinates.
  final bool called;
  const DesignNode(
    this.id,
    this.kind, {
    this.form = 0,
    this.feeds = const <Feed>[],
    this.name = '',
    this.entry,
    this.data = const <String, dynamic>{},
    this.called = false,
  });

  DesignNode copy({int? id, List<Feed>? feeds, String? name, Json? data, bool? called}) => DesignNode(
    id ?? this.id,
    kind,
    form: form,
    feeds: feeds ?? this.feeds,
    name: name ?? this.name,
    entry: data ?? (name == null ? entry : <String, dynamic>{...this.data, 'name': name}),
    data: data ?? (name == null ? this.data : <String, dynamic>{...this.data, 'name': name}),
    called: called ?? this.called,
  );

  /// How many coordinates it can be called with. Null when it cannot be called.
  int? get coordinates {
    if (data['engineValue'] != null) return null;
    if (data['engineStreamValue'] != null) return IrisExpressionFunction.args;
    if (data['styleValue'] == null) return null;
    final Object? count = data['args'];
    return count is int && count > IrisExpressionFunction.args ? count : IrisExpressionFunction.args;
  }

  Object? get style => data['styleValue'];
  double get number => (data['staticValue'] as num?)?.toDouble() ?? IrisExpressionLoad.staticValue;
}

/// Finds the entry that a snippet key stands for.
typedef Snippets = Json? Function(String folder, String key);

/// An expression of Iris as a graph. The graph holds what the file holds and
/// the nodes that are not connected to anything yet.
class Design {
  /// The port of the finished noise is that of a node which does not exist.
  static const int output = 0;
  final Map<int, DesignNode> nodes;
  final Feed result;
  final int next;

  /// What the file holds besides the graph.
  final Json rest;
  Design._(this.nodes, this.result, this.next, this.rest);

  static final Design empty = Design._(const <int, DesignNode>{}, const Level(0), 1, const <String, dynamic>{});

  static const List<String> _own = <String>['expression', 'variables', 'functions'];

  /// Throws a [FormatException] when a graph cannot show [doc]. [loose] are
  /// formulas of nodes without a connection.
  factory Design.read(Json doc, {Snippets? snippets, Iterable<String> loose = const <String>[]}) {
    final _DesignReader reader = _DesignReader();
    final Json rest = <String, dynamic>{
      for (final MapEntry<String, dynamic> entry in doc.entries)
        if (!_own.contains(entry.key)) entry.key: entry.value,
    };
    for (final String list in const <String>['variables', 'functions']) {
      final Object? entries = doc[list];
      if (entries == null) continue;
      if (entries is! List) throw FormatException('The $list are not a list.');
      final List<Object?> ignored = <Object?>[];
      for (final Object? entry in entries) {
        if (!reader.declare(entry, list == 'functions', snippets)) ignored.add(entry);
      }
      if (ignored.isNotEmpty) rest[list] = ignored;
    }
    final Object? source = doc['expression'];
    if (source is! String) throw const FormatException('The formula is missing.');
    if (source.contains('/*') || source.contains('//')) {
      throw const FormatException('A graph would lose the comments of this formula.');
    }
    final Feed result = reader.feed(Term.parse(source));
    reader.loose = true;
    for (final String formula in loose) {
      try {
        reader.feed(Term.parse(formula));
      } on FormatException {
        // It names a noise that is gone.
      }
    }
    return Design._(reader.nodes, result, reader.nodes.length + 1, rest);
  }

  DesignNode operator [](int id) => nodes[id]!;

  List<Feed> feedsOf(int id) => id == output ? <Feed>[result] : nodes[id]!.feeds;

  /// The nodes that the result is made of.
  late final Set<int> used = behind(output);

  /// The nodes that decide what [id] gives, with itself.
  Set<int> behind(int id) {
    final Set<int> found = <int>{};
    void visit(int node) {
      if (node != output && !found.add(node)) return;
      for (final Feed feed in feedsOf(node)) {
        if (feed is Wire) visit(feed.from);
      }
    }

    visit(id);
    return found;
  }

  late final Map<int, List<(int, int)>> _uses = () {
    final Map<int, List<(int, int)>> uses = <int, List<(int, int)>>{};
    for (final int node in <int>[...nodes.keys, output]) {
      for (final (int port, Feed feed) in feedsOf(node).indexed) {
        if (feed is Wire) (uses[feed.from] ??= <(int, int)>[]).add((node, port));
      }
    }
    return uses;
  }();

  /// Every port that [id] is connected to.
  List<(int node, int port)> usesOf(int id) => _uses[id] ?? const <(int, int)>[];

  /// Whether some node samples [id] at another place.
  bool isPattern(int id) => usesOf(id).any(((int, int) use) => use.$1 != output && use.$2 == 0 && this[use.$1].kind.pattern != null);

  /// Iris samples every variable for every block, but a function only where the
  /// formula calls it. So a noise that is not connected yet costs nothing.
  bool _calls(DesignNode node) =>
      node.coordinates != null && (node.called || !used.contains(node.id) || isPattern(node.id));

  /// The formula of one node.
  Term termOf(int id) => _DesignWriter(this).term(Wire(id));
  String get formula => '${_DesignWriter(this).term(result)}';

  /// Whether the formulas can be read again. A node that is used twice stands
  /// in the text twice, so a small graph can have an endless formula.
  late final bool fits = () {
    final _DesignWriter writer = _DesignWriter(this);
    for (final Term term in <Term>[
      writer.term(result),
      for (final int id in nodes.keys)
        if (usesOf(id).isEmpty) writer.term(Wire(id)),
    ]) {
      if (term.size > Formula.longest) return false;
      final String text = '$term';
      if (text.length > Formula.longest) return false;
      try {
        Term.parse(text);
      } on FormatException {
        return false;
      }
    }
    return true;
  }();

  /// The file of this graph. [of] writes only what that node gives.
  Json write({int? of}) {
    final _DesignWriter writer = _DesignWriter(this);
    final Set<int>? wanted = of == null ? null : behind(of);
    List<Object?> entries(bool called) => <Object?>[
      for (final DesignNode node in nodes.values)
        if (wanted?.contains(node.id) != false && Sources.named.contains(node.kind) && _calls(node) == called) node.entry,
      ...?rest[called ? 'functions' : 'variables'] as List<Object?>?,
    ];
    final List<Object?> variables = entries(false), functions = entries(true);
    return <String, dynamic>{
      'expression': '${writer.term(of == null ? result : Wire(of))}',
      if (variables.isNotEmpty) 'variables': variables,
      if (functions.isNotEmpty) 'functions': functions,
      for (final MapEntry<String, dynamic> entry in rest.entries)
        if (!_own.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// The formulas of operations that nothing uses. A file has no place for them.
  List<String> get loose {
    final _DesignWriter writer = _DesignWriter(this);
    return <String>[
      for (final DesignNode node in nodes.values)
        if (!Sources.named.contains(node.kind) && usesOf(node.id).isEmpty) '${writer.term(Wire(node.id))}',
    ];
  }
}

class _DesignWriter {
  final Design design;
  final Map<int, Term> _terms = <int, Term>{};
  _DesignWriter(this.design);

  Term term(Feed feed) => switch (feed) {
    Level(:final double value) => Num(value),
    Wire(:final int from) => _terms[from] ??= _node(design[from]),
  };

  Term _node(DesignNode node) {
    if (Sources.named.contains(node.kind)) {
      return design._calls(node)
          ? Call(node.name, <Term>[
              const Name('x'),
              const Name('y'),
              for (int i = 2; i < node.coordinates!; i++) const Name('z'),
            ])
          : Name(node.name);
    }
    if (node.kind.isSource) return node.kind.forms.first;
    final PatternPort? pattern = node.kind.pattern;
    // Without a noise there is nothing to sample.
    if (pattern != null && node.feeds.first is Level) return const Num(0);
    final int form = node.kind.formFor(node.form, (int port) => node.feeds[port] is Level);
    return fillForm(node.kind, form, <Term>[
      for (final (int i, Feed feed) in node.feeds.indexed)
        pattern != null && i == 0 ? Name(design[(feed as Wire).from].name) : term(feed),
    ]);
  }
}

class _DesignReader {
  final Map<int, DesignNode> nodes = <int, DesignNode>{};
  final Map<String, int> _variables = <String, int>{}, _functions = <String, int>{};
  final Map<Object, int> _same = <Object, int>{};

  /// Set while formulas are read that are not in the file.
  bool loose = false;

  int _add(DesignNode Function(int id) make) {
    final int id = nodes.length + 1;
    nodes[id] = make(id);
    return id;
  }

  /// False for a function that Iris ignores.
  bool declare(Object? entry, bool called, Snippets? snippets) {
    final Object? data = entry is String
        ? snippets?.call(called ? 'snippet/expression-function' : 'snippet/expression-load', entry)
        : entry;
    if (data is! Json) throw FormatException('Missing $entry.');
    final Object? name = data['name'];
    if (called && data['styleValue'] == null && data['engineStreamValue'] == null) return false;
    if (name is! String) throw const FormatException('A noise has no name.');
    if (!isNodeName(name)) throw FormatException('Rename $name.');
    final Map<String, int> names = called ? _functions : _variables;
    if (names.containsKey(name)) throw FormatException('Two ${called ? 'functions' : 'variables'} are called $name.');
    // Both lists end up as nodes, and a node can move from one to the other.
    String unique = name;
    for (int i = 2; nodes.values.any((DesignNode node) => node.name == unique); i++) {
      unique = '$name$i';
    }
    final NodeKind kind = data['engineValue'] != null
        ? Sources.engine
        : data['engineStreamValue'] != null
        ? Sources.stream
        : data['styleValue'] != null
        ? Sources.noise
        : Sources.number;
    names[name] = _add((int id) {
      final DesignNode node = DesignNode(id, kind, name: name, entry: entry, data: data);
      return unique == name ? node : node.copy(name: unique);
    });
    return true;
  }

  bool _isNoise(String name, int coordinates) => nodes[_functions[name]]?.coordinates == coordinates;

  Feed feed(Term term) {
    if (term case Num(:final double value)) return Level(value);
    if (term case Name(:final String name)) {
      if (_variables[name] case final int id) return Wire(id);
      for (final NodeKind kind in Sources.fixed) {
        if (kind.forms.first == term) return Wire(_same[kind] ??= _add((int id) => DesignNode(id, kind)));
      }
      throw FormatException('Unknown variable $name.');
    }
    if (_plainCall(term) case final int id) {
      if (!loose && !nodes[id]!.called) nodes[id] = nodes[id]!.copy(called: true);
      return Wire(id);
    }
    final FormMatch? found = matchForm(term, _isNoise);
    if (found == null) {
      throw FormatException(term is Call ? 'Iris cannot calculate ${term.name} with ${term.arguments.length} values.' : 'Unknown operation.');
    }
    final PatternPort? pattern = found.kind.pattern;
    final List<Feed> feeds = <Feed>[
      for (final (int i, Term input) in found.inputs.indexed)
        if (pattern != null && i == 0) Wire(_functions[(input as Name).name]!) else feed(input),
    ];
    final Object key = (found.kind, found.form, feeds.map((Feed f) => f is Wire ? 'n${f.from}' : '${(f as Level).value}').join(' '));
    return Wire(_same[key] ??= _add((int id) => DesignNode(id, found.kind, form: found.form, feeds: feeds)));
  }

  /// The noise that [term] samples where the formula itself is.
  int? _plainCall(Term term) {
    if (term is! Call || !_isNoise(term.name, term.arguments.length)) return null;
    for (final (int i, Term argument) in term.arguments.indexed) {
      if (argument != Name(const <String>['x', 'y', 'z'][i.clamp(0, 2)])) return null;
    }
    return _functions[term.name];
  }
}

final RegExp _nodeName = RegExp(r'^\p{L}[\p{L}0-9_]*$', unicode: true);

/// Whether a formula can use [name] for a noise or a number.
bool isNodeName(String name) => _nodeName.hasMatch(name) && !reserved(name);
