import 'dart:math' as math;

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:iris_studio/atlas.dart' show Json;

typedef Finding = ({
  String file,
  int line,
  String property,
  String literal,
  String use,
});

/// What Iris exports, by the names that Dart source mentions.
class IrisFacts {
  /// The defaults of each property, by class.
  final Map<String, Map<String, Object>> defaults;

  /// The values of each list that Iris exports, by its name.
  final Map<String, List<String>> lists;

  /// The properties that have a lowest and a highest value.
  final Map<String, Set<String>> bounds;

  /// Every name that a pack can use: the settings, the folders and the values in capitals.
  final Set<String> names;
  const IrisFacts(this.defaults, this.lists, this.bounds, this.names);

  static final RegExp value = RegExp(r'^[A-Z][A-Z0-9_]{2,}$');

  /// [values] is the source of iris_values.dart, which has the limits by property.
  factory IrisFacts.read(Json defaults, Json options, Json schemas, String values) {
    final Map<String, Set<String>> bounds = <String, Set<String>>{};
    for (final RegExpMatch range in RegExp(
      r' (\w+)Range = \(min: (\S+), max: (\S+)\);',
    ).allMatches(values)) {
      final Set<String> sides = bounds[range[1]!] ??= <String>{};
      if (!range[2]!.endsWith('double.infinity')) sides.add('min');
      if (range[3] != 'double.infinity') sides.add('max');
    }
    final Map<String, Map<String, Object>> properties =
        <String, Map<String, Object>>{};
    for (final MapEntry<String, dynamic> owner in defaults.entries) {
      for (final MapEntry<String, dynamic> property
          in (owner.value as Json).entries) {
        (properties[property.key] ??= <String, Object>{})[owner.key] =
            property.value as Object;
      }
    }
    final Set<String> names = <String>{};
    void collect(Object? node) {
      if (node is Json) {
        if (node['properties'] case final Json settings) names.addAll(settings.keys);
        node.values.forEach(collect);
      } else if (node is List<Object?>) {
        node.forEach(collect);
      } else if (node is String && value.hasMatch(node)) {
        names.add(node);
      }
    }

    collect(schemas);
    collect(options);
    List<String> ids(Object? rows, String key) => <String>[
      for (final Object? row in rows as List<Object?>)
        row is Json ? row[key] as String : row as String,
    ];
    return IrisFacts(properties, <String, List<String>>{
      for (final MapEntry<String, dynamic> values
          in (options['enums'] as Json).entries)
        values.key: ids(values.value, 'id'),
      for (final String name in <String>[
        'noiseStyles',
        'interpolators',
        'curveShapes',
        'mapTileTypes',
        'hydrologyFeatures', //
        'directions', 'exportTargets', 'exportModes',
      ])
        name: ids(options[name], 'id'),
      'componentFlags': ids(options['componentFlags'], 'id'),
      'resourceTypes': ids(options['resourceTypes'], 'folder'),
      'expressionFunctions': ids(options['expressionFunctions'], 'name'),
    }, bounds, names..addAll(ids(options['resourceTypes'], 'folder')));
  }
}

/// The positions of the parameters named fallback in the functions of the sources.
class Fallbacks {
  final Map<String, Set<int>> positions = <String, Set<int>>{};

  void read(CompilationUnit unit) => unit.accept(_FallbackReader(this));
}

class _FallbackReader extends RecursiveAstVisitor<void> {
  final Fallbacks into;
  _FallbackReader(this.into);

  void _add(String name, FormalParameterList? parameters) {
    int position = 0;
    for (final FormalParameter parameter
        in parameters?.parameters ?? const <FormalParameter>[]) {
      if (!parameter.isPositional) continue;
      if (parameter.name?.lexeme == 'fallback') {
        (into.positions[name] ??= <int>{}).add(position);
      }
      position++;
    }
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _add(node.name.lexeme, node.functionExpression.parameters);
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _add(node.name.lexeme, node.parameters);
    super.visitMethodDeclaration(node);
  }
}

/// The source of a number, text or flag, also inside a cast, a list, a map or a choice.
String? _literal(Expression node) => switch (node) {
  IntegerLiteral() ||
  DoubleLiteral() ||
  BooleanLiteral() ||
  SimpleStringLiteral() => node.toSource(),
  PrefixExpression(:final Expression operand)
      when node.operator.lexeme == '-' =>
    _literal(operand) == null ? null : node.toSource(),
  ParenthesizedExpression(:final Expression expression) => _literal(expression),
  AsExpression(:final Expression expression) => _literal(expression),
  ConditionalExpression(
    :final Expression thenExpression,
    :final Expression elseExpression,
  ) =>
    _literal(thenExpression) ?? _literal(elseExpression),
  SetOrMapLiteral(:final NodeList<CollectionElement> elements)
      when elements.isNotEmpty &&
          elements.every(
            (CollectionElement e) =>
                e is MapLiteralEntry && _literal(e.value) != null,
          ) =>
    node.toSource(),
  ListLiteral(:final NodeList<CollectionElement> elements)
      when elements.isNotEmpty &&
          elements.every(
            (CollectionElement e) => e is Expression && _literal(e) != null,
          ) =>
    node.toSource(),
  _ => null,
};

/// Finds what a source writes by hand though Iris exports it.
class LiteralScan extends RecursiveAstVisitor<void> {
  final IrisFacts facts;
  final Fallbacks fallbacks;
  final String file;
  final LineInfo lines;
  final List<Finding> found = <Finding>[];

  /// The keys of objects and the values in capitals that Iris does not have.
  final List<Finding> strangers = <Finding>[];

  /// Local names that hold the value or the name of a property.
  final Map<AstNode, Map<String, List<String>>> _values =
      <AstNode, Map<String, List<String>>>{};
  final Map<AstNode, Map<String, List<String>>> _bareValues =
      <AstNode, Map<String, List<String>>>{};
  final Map<AstNode, Map<String, List<String>>> _keys =
      <AstNode, Map<String, List<String>>>{};
  LiteralScan(this.facts, this.fallbacks, this.file, this.lines);

  static LiteralScan source(
    String text,
    String file,
    IrisFacts facts,
    Fallbacks fallbacks,
  ) {
    final result = parseString(content: text, path: file);
    final LiteralScan scan = LiteralScan(
      facts,
      fallbacks,
      file,
      result.lineInfo,
    );
    result.unit.accept(scan);
    return scan;
  }

  static AstNode? _scope(AstNode? node) =>
      node?.thisOrAncestorMatching<AstNode>(
        (AstNode n) =>
            n is FunctionBody ||
            n is ForStatement ||
            n is ForElement ||
            n is CompilationUnit,
      );

  static List<String> _find(
    Map<AstNode, Map<String, List<String>>> names,
    AstNode at,
    String name,
  ) {
    for (
      AstNode? scope = _scope(at);
      scope != null;
      scope = _scope(scope.parent)
    ) {
      if (names[scope]?[name] case final List<String> found) return found;
    }
    return const <String>[];
  }

  List<String> _key(Expression node) => switch (node) {
    SimpleStringLiteral(:final String value) => <String>[value],
    SimpleIdentifier(:final String name) => _find(_keys, node, name),
    _ => const <String>[],
  };

  /// The properties that an expression reads. A [bare] read has no fallback yet.
  List<String> _read(AstNode? node, {bool bare = false}) => switch (node) {
    ParenthesizedExpression(:final Expression expression) => _read(
      expression,
      bare: bare,
    ),
    AsExpression(:final Expression expression) => _read(expression, bare: bare),
    PostfixExpression(:final Expression operand) => _read(operand, bare: bare),
    PropertyAccess(:final Expression? target) => _read(target, bare: bare),
    PrefixedIdentifier(:final SimpleIdentifier prefix) => _read(
      prefix,
      bare: bare,
    ),
    IndexExpression(:final Expression index) => _key(index),
    SimpleIdentifier(:final String name) => _find(
      bare ? _bareValues : _values,
      node,
      name,
    ),
    ConditionalExpression(
      :final Expression thenExpression,
      :final Expression elseExpression,
    ) =>
      bare
          ? const <String>[]
          : <String>[..._read(thenExpression), ..._read(elseExpression)],
    BinaryExpression(
      :final Expression leftOperand,
      :final Expression rightOperand,
    )
        when node.operator.lexeme == '??' =>
      bare
          ? const <String>[]
          : <String>[..._read(leftOperand), ..._read(rightOperand)],
    MethodInvocation(
      :final Expression? target,
      :final SimpleIdentifier methodName,
      :final ArgumentList argumentList,
    ) =>
      methodName.name == 'get'
          ? (bare && argumentList.arguments.length > 1
                ? const <String>[]
                : _key(argumentList.arguments.first as Expression))
          : methodName.name == 'call'
          ? const <String>[]
          : target != null
          ? _read(target, bare: bare)
          : bare
          ? const <String>[]
          : <String>[
              for (final Argument argument in argumentList.arguments)
                ..._read(argument),
            ],
    _ => const <String>[],
  };

  /// An empty object says nothing about the property.
  bool _given(String property) =>
      facts.defaults[property]?.values.any(
        (Object v) => v is! Json || v.isNotEmpty,
      ) ??
      false;

  void _report(AstNode at, Iterable<String> properties, String literal) {
    for (final String property in properties.where(_given).toSet()) {
      found.add((
        file: file,
        line: lines.getLocation(at.offset).lineNumber,
        property: property,
        literal: literal,
        use: facts.defaults[property]!.keys
            .map((String owner) => '$owner.$property')
            .join(', '),
      ));
    }
  }

  void _remember(
    Map<AstNode, Map<String, List<String>>> into,
    AstNode at,
    String name,
    List<String> properties,
  ) {
    if (properties.isNotEmpty) {
      (into[_scope(at)!] ??= <String, List<String>>{})[name] = properties;
    }
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.initializer case final Expression value) {
      _remember(_values, node, node.name.lexeme, _read(value));
      _remember(_bareValues, node, node.name.lexeme, _read(value, bare: true));
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    if (node.iterable case ListLiteral(
      :final NodeList<CollectionElement> elements,
    )) {
      _remember(_keys, node, node.loopVariable.name.lexeme, <String>[
        for (final CollectionElement element in elements)
          if (element case SimpleStringLiteral(:final String value)) value,
      ]);
    }
    super.visitForEachPartsWithDeclaration(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final String operator = node.operator.lexeme;
    if (operator == '??') {
      if (_literal(node.rightOperand) case final String literal) {
        _report(node.rightOperand, _read(node.leftOperand), literal);
      }
    } else if (operator == '==' || operator == '!=') {
      _compare(node);
    }
    super.visitBinaryExpression(node);
  }

  /// A missing value equals nothing, so a comparison without a fallback has to mean the default of Iris.
  void _compare(BinaryExpression node) {
    final Iterable<String> read = _read(node.leftOperand, bare: true);
    final Expression other = node.rightOperand;
    bool wrong(Object value) => switch (other) {
      BooleanLiteral(value: final bool asked) =>
        value is bool && value == asked,
      SimpleStringLiteral(value: final String asked) => value == asked,
      _ => false,
    };
    _report(
      node,
      read.where(
        (String property) =>
            facts.defaults[property]?.values.any(wrong) ?? false,
      ),
      'missing is not ${other.toSource()}',
    );
  }

  @override
  void visitConditionalExpression(ConditionalExpression node) {
    final List<String> asked = switch (node.condition) {
      IsExpression(:final Expression expression) => _read(expression),
      BinaryExpression(
        :final Expression leftOperand,
        :final Expression rightOperand,
      ) =>
        rightOperand is NullLiteral
            ? _read(leftOperand)
            : leftOperand is IsExpression
            ? _read(leftOperand.expression)
            : const <String>[],
      _ => const <String>[],
    };
    for (final (Expression branch, Expression other)
        in <(Expression, Expression)>[
          (node.thenExpression, node.elseExpression),
          (node.elseExpression, node.thenExpression),
        ]) {
      if (_literal(branch) case final String literal) {
        final List<String> given = _read(other, bare: true);
        _report(branch, asked.where(given.contains), literal);
      }
    }
    super.visitConditionalExpression(node);
  }

  static final RegExp _setting = RegExp(r'^[a-z][a-zA-Z0-9]*$');

  /// The functions that take the name of a setting first.
  static const Set<String> readers = <String>{
    'get', 'set', 'number', 'toggle', 'child', 'whole', 'options', 'pair', 'style', 'reference', 'references', //
    'append', 'containsKey', 'remove', 'putIfAbsent', 'block', 'removeAt', 'addReference', 'caveNumber',
  };

  /// The functions that take an object first and then the name of its setting.
  static const Set<String> functions = <String>{
    'number', 'caveValue', 'section', 'waterRows', 'waterRow', 'jigProperty', //
  };

  void _name(Argument? key) {
    if (key case SimpleStringLiteral(:final String value)
        when _setting.hasMatch(value)) {
      _known(key, value);
    }
  }

  void _known(SimpleStringLiteral node, String name) {
    if (facts.names.contains(name) || name.endsWith('_') && facts.names.any((String full) => full.startsWith(name))) {
      return;
    }
    strangers.add((
      file: file,
      line: lines.getLocation(node.offset).lineNumber,
      property: name,
      literal: '',
      use: '',
    ));
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    if (IrisFacts.value.hasMatch(node.value)) _known(node, node.value);
    super.visitSimpleStringLiteral(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    _name(node.index);
    super.visitIndexExpression(node);
  }

  @override
  void visitMapLiteralEntry(MapLiteralEntry node) {
    _name(node.key);
    super.visitMapLiteralEntry(node);
  }

  @override
  void visitMapPatternEntry(MapPatternEntry node) {
    _name(node.key);
    super.visitMapPatternEntry(node);
  }

  void _call(String name, ArgumentList list) {
    final List<Argument> positional = <Argument>[
      for (final Argument argument in list.arguments)
        if (argument is! NamedArgument) argument,
    ];
    List<String> properties(Iterable<Argument> before) => <String>[
      for (final Argument argument in before)
        if (argument is Expression) ...<String>[
          ..._read(argument),
          ..._key(argument),
        ],
    ];
    // Two functions of one name can have their fallback in another place.
    final int position = (fallbacks.positions[name] ?? const <int>{})
        .where((int at) => at < positional.length)
        .fold(-1, math.max);
    if (position >= 0) {
      final Expression value = positional[position] as Expression;
      if (_literal(value) case final String literal) {
        _report(value, properties(positional.take(position)), literal);
      }
    }
    for (final Argument argument in list.arguments) {
      if (argument case NamedArgument(
        name: Token(lexeme: final String side && ('min' || 'max')),
        :final Expression argumentExpression,
      )) {
        if (_literal(argumentExpression) case final String literal) {
          _report(
            argument,
            properties(positional).where(
              (String property) =>
                  facts.bounds[property]?.contains(side) ?? false,
            ),
            '$side: $literal',
          );
        }
      }
    }
    for (final Argument argument in list.arguments) {
      if (argument is NamedArgument && argument.name.lexeme == 'fallback') {
        if (_literal(argument.argumentExpression) case final String literal) {
          _report(argument, properties(positional), literal);
        }
      }
    }
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null && functions.contains(node.methodName.name)) {
      _name(node.argumentList.arguments.elementAtOrNull(1));
    } else if (readers.contains(node.methodName.name)) {
      _name(node.argumentList.arguments.firstOrNull);
    }
    _call(node.methodName.name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  void _list(AstNode node, List<CollectionElement> elements) {
    final List<String> written = <String>[
      for (final CollectionElement element in elements)
        if (element case SimpleStringLiteral(:final String value)) value,
    ];
    if (written.length < 2) return;
    final Iterable<String> owners = <String>[
      for (final MapEntry<String, List<String>> list in facts.lists.entries)
        if (written.every(list.value.contains) &&
            (list.key != 'resourceTypes' ||
                written.length * 2 > list.value.length))
          list.key,
    ];
    if (owners.isEmpty) return;
    found.add((
      file: file,
      line: lines.getLocation(node.offset).lineNumber,
      property: owners.join(', '),
      literal: written.length == facts.lists[owners.first]!.length
          ? 'written by hand'
          : 'without ${facts.lists[owners.first]!.where((String v) => !written.contains(v)).join(' ')}',
      use: owners.join(', '),
    ));
  }

  /// A row that names a property and writes its default next to it.
  @override
  void visitRecordLiteral(RecordLiteral node) {
    if (node.fields case [
      final SimpleStringLiteral key,
      ...final List<RecordLiteralField> rest,
    ]) {
      for (final RecordLiteralField field in rest) {
        if (field case final Expression value
            when value is! SimpleStringLiteral) {
          if (_literal(value) case final String literal) {
            _report(value, <String>[key.value], literal);
          }
        }
      }
    }
    super.visitRecordLiteral(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final FormalParameter parameter in node.parameters) {
      if (parameter.name?.lexeme != 'fallback') continue;
      if (parameter.defaultClause?.value case final Expression value) {
        if (_literal(value) case final String literal) {
          found.add((
            file: file,
            line: lines.getLocation(parameter.offset).lineNumber,
            property: 'fallback',
            literal: literal,
            use: 'a required parameter',
          ));
        }
      }
    }
    super.visitFormalParameterList(node);
  }

  /// A list whose values each need their own behaviour: the enums of Iris and the curves.
  static bool _drawn(String list) =>
      list == 'curveShapes' || RegExp('^[A-Z]').hasMatch(list);

  void _cases(AstNode node, Set<String> written) {
    if (written.length < 2) return;
    final Iterable<String> owners = <String>[
      for (final MapEntry<String, List<String>> list in facts.lists.entries)
        if (_drawn(list.key) && written.every(list.value.contains)) list.key,
    ];
    if (owners.isEmpty ||
        owners.any(
          (String owner) => facts.lists[owner]!.length == written.length,
        )) {
      return;
    }
    found.add((
      file: file,
      line: lines.getLocation(node.offset).lineNumber,
      property: owners.join(', '),
      literal:
          'no case for ${facts.lists[owners.first]!.where((String v) => !written.contains(v)).join(' ')}',
      use: owners.join(', '),
    ));
  }

  static Iterable<String> _texts(DartPattern pattern) => switch (pattern) {
    ConstantPattern(expression: SimpleStringLiteral(:final String value)) =>
      <String>[value],
    LogicalOrPattern(
      :final DartPattern leftOperand,
      :final DartPattern rightOperand,
    ) =>
      <String>[..._texts(leftOperand), ..._texts(rightOperand)],
    _ => const <String>[],
  };

  @override
  void visitSwitchExpression(SwitchExpression node) {
    final Set<String> written = <String>{
      for (final SwitchExpressionCase branch in node.cases)
        ..._texts(branch.guardedPattern.pattern),
    };
    _cases(node, written);
    super.visitSwitchExpression(node);
  }

  @override
  void visitSwitchStatement(SwitchStatement node) {
    final Set<String> written = <String>{
      for (final SwitchMember member in node.members)
        if (member case SwitchPatternCase(:final GuardedPattern guardedPattern))
          ..._texts(guardedPattern.pattern),
    };
    _cases(node, written);
    super.visitSwitchStatement(node);
  }

  @override
  void visitListLiteral(ListLiteral node) {
    _list(node, node.elements);
    super.visitListLiteral(node);
  }

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) {
    _list(node, node.elements);
    _cases(node, <String>{
      for (final CollectionElement element in node.elements)
        if (element case MapLiteralEntry(
          key: SimpleStringLiteral(:final String value),
        ))
          value,
    });
    super.visitSetOrMapLiteral(node);
  }
}
