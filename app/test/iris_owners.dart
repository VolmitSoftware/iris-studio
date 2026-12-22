import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:iris_studio/atlas.dart' show Json;

import 'iris_literals.dart';

/// A setting that a source names on an object whose class is known.
typedef OwnedRead = ({String file, int line, String object, String setting, Set<String> owners});

/// The settings of each class, with the classes that a setting holds. A class has its name in lower case, as in the schemas.
class IrisTypes {
  final Map<String, Map<String, Set<String>>> settings = <String, Map<String, Set<String>>>{};

  /// The classes that a setting of this name holds anywhere.
  final Map<String, Set<String>> _held = <String, Set<String>>{};

  IrisTypes.read(Json schemas) {
    for (final Object? root in (schemas['types'] as Json).values) {
      final Json node = root! as Json;
      _add((node[r'$id'] as String).split('/').last.replaceFirst('.json', ''), node);
    }
    for (final MapEntry<String, dynamic> entry in (schemas['definitions'] as Json).entries) {
      if (_owner(entry.key) case final String owner) _add(owner, entry.value as Json);
    }
  }

  static String? _owner(String definition) => definition == 'procedural-value'
      ? 'curvevalue'
      : definition.startsWith('obj-')
      ? definition.split('-').last
      : null;

  void _add(String owner, Json node) {
    for (final MapEntry<String, dynamic> setting in (node['properties'] as Json? ?? const <String, dynamic>{}).entries) {
      final Set<String> held = <String>{};
      _hold(setting.value as Json, held);
      ((settings[owner] ??= <String, Set<String>>{})[setting.key] ??= <String>{}).addAll(held);
      (_held[setting.key] ??= <String>{}).addAll(held);
    }
    for (final Object? form in node['anyOf'] as List<dynamic>? ?? const <dynamic>[]) {
      _add(owner, form! as Json);
    }
  }

  static void _hold(Json node, Set<String> into) {
    if (node[r'$ref'] case final String reference) {
      if (_owner(reference.split('/').last) case final String owner) into.add(owner);
    }
    for (final Object? form in <Object?>[...?node['anyOf'] as List<dynamic>?, node['items'], node['additionalProperties']]) {
      if (form is Json) _hold(form, into);
    }
  }

  Set<String> held(Set<String> owners, String setting) => owners.isEmpty
      ? _held[setting] ?? const <String>{}
      : <String>{for (final String owner in owners) ...?settings[owner]?[setting]};

  /// What stands at a key that is only known when Studio runs: an entry of a list or any setting.
  Set<String> any(Set<String> owners) => <String>{
    ...owners,
    for (final String owner in owners)
      for (final Set<String> held in settings[owner]?.values ?? const <Set<String>>[]) ...held,
  };
}

/// Finds the class of an object by the constants beside its reads and by the setting that holds it.
/// `spawn['chance'] ?? IrisEntitySpawn.chance` says what `spawn` is, so `spawn['rarity']` has to be there too.
class OwnerScan extends RecursiveAstVisitor<void> {
  final IrisTypes types;
  final String file;
  final LineInfo lines;
  final Map<AstNode, Map<String, Expression?>> _declared = <AstNode, Map<String, Expression?>>{};
  final List<(Expression, Expression, String)> _reads = <(Expression, Expression, String)>[];
  final Map<(AstNode, String), Set<String>> _named = <(AstNode, String), Set<String>>{};
  OwnerScan._(this.types, this.file, this.lines);

  static List<OwnedRead> source(String text, String file, IrisTypes types) {
    final result = parseString(content: text, path: file);
    final OwnerScan scan = OwnerScan._(types, file, result.lineInfo);
    result.unit.accept(_Declarations(scan._declared));
    result.unit.accept(scan);
    return <OwnedRead>[
      for (final (Expression node, Expression target, String setting) in scan._reads)
        if (scan._owners(target) case final Set<String> owners when owners.isNotEmpty)
          (
            file: file,
            line: scan.lines.getLocation(node.offset).lineNumber,
            object: _text(target),
            setting: setting,
            owners: owners,
          ),
    ];
  }

  static Expression? _inner(Expression node) => switch (node) {
    MethodInvocation(
      target: null,
      methodName: SimpleIdentifier(name: 'objectOrEmpty'),
      argumentList: ArgumentList(arguments: [final Expression value]),
    ) =>
      value,
    MethodInvocation(:final Expression? target) => target,
    PropertyAccess(:final Expression? target) => target,
    PrefixedIdentifier(:final SimpleIdentifier prefix) => prefix,
    IndexExpression(:final Expression? target) => target,
    PostfixExpression(:final Expression operand) => operand,
    ParenthesizedExpression(:final Expression expression) => expression,
    AsExpression(:final Expression expression) => expression,
    _ => null,
  };

  static String _text(Expression target) => target.toSource().replaceAll(RegExp('[!?]'), '');

  /// The place that declares the variable at the start of [object].
  AstNode _scope(Expression object) {
    Expression root = object;
    for (Expression? inner = object; inner != null; inner = _inner(inner)) {
      root = inner;
    }
    AstNode node = object;
    while (node.parent != null && !(root is SimpleIdentifier && (_declared[node]?.containsKey(root.name) ?? false))) {
      node = node.parent!;
    }
    return node;
  }

  static (Expression, String)? _read(AstNode node) => switch (node) {
    IndexExpression(:final Expression target, index: SimpleStringLiteral(:final String value)) => (target, value),
    MethodInvocation(
      :final Expression target,
      argumentList: ArgumentList(arguments: [SimpleStringLiteral(:final String value), ...]),
    ) =>
      (target, value),
    MethodInvocation(
      target: null,
      methodName: SimpleIdentifier(:final String name),
      argumentList: ArgumentList(arguments: [final Expression object, SimpleStringLiteral(:final String value), ...]),
    )
        when LiteralScan.functions.contains(name) =>
      (object, value),
    _ => null,
  };

  /// The classes of [node], or none where the source does not say it.
  Set<String> _owners(Expression node, [int depth = 0]) {
    if (depth > 12) return const <String>{};
    final AstNode scope = _scope(node);
    if (_named[(scope, _text(node))] case final Set<String> named) return named;
    if (_read(node) case (final Expression target, final String setting)) {
      return types.held(_owners(target, depth + 1), setting);
    }
    if (node case IndexExpression(:final Expression target) || MethodInvocation(:final Expression target, methodName: SimpleIdentifier(name: 'child'))) {
      return types.any(_owners(target, depth + 1));
    }
    if (node case SimpleIdentifier(:final String name)) {
      final Expression? value = _declared[scope]?[name];
      return value == null ? const <String>{} : _owners(value, depth + 1);
    }
    if (node case BinaryExpression(:final Expression leftOperand) when node.operator.lexeme == '??') {
      return _owners(leftOperand, depth + 1);
    }
    return switch (_inner(node)) {
      final Expression inner => _owners(inner, depth + 1),
      null => const <String>{},
    };
  }

  void _note(Expression node) {
    if (_read(node) case (final Expression target, final String setting)) _reads.add((node, target, setting));
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    _note(node);
    super.visitIndexExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null || LiteralScan.readers.contains(node.methodName.name)) _note(node);
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final String owner = node.prefix.name.toLowerCase();
    final String setting = node.identifier.name.replaceFirst(RegExp(r'(Range|Values)$'), '');
    if (types.settings[owner]?.containsKey(setting) ?? false) {
      for (AstNode? at = node.parent; at != null && at is! Statement && at is! FunctionBody && at is! ListLiteral; at = at.parent) {
        final _Reads near = _Reads(setting);
        at.accept(near);
        for (final Expression target in near.found) {
          (_named[(_scope(target), _text(target))] ??= <String>{}).add(owner);
        }
        if (near.found.isNotEmpty) break;
      }
    }
    super.visitPrefixedIdentifier(node);
  }
}

/// The objects that something reads one setting from.
class _Reads extends RecursiveAstVisitor<void> {
  final String setting;
  final List<Expression> found = <Expression>[];
  _Reads(this.setting);

  void _look(Expression node) {
    if (OwnerScan._read(node) case (final Expression target, final String name) when name == setting) found.add(target);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    _look(node);
    super.visitIndexExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _look(node);
    super.visitMethodInvocation(node);
  }
}

/// The variables of each scope, with the value they start with.
class _Declarations extends RecursiveAstVisitor<void> {
  final Map<AstNode, Map<String, Expression?>> into;
  _Declarations(this.into);

  void _add(AstNode node, String name, Expression? value) {
    final AstNode scope = node.thisOrAncestorMatching<AstNode>(
      (AstNode n) =>
          n is Block ||
          n is FunctionBody ||
          n is ForStatement ||
          n is ForElement ||
          n is IfStatement ||
          n is IfElement ||
          n is SwitchPatternCase ||
          n is SwitchExpressionCase ||
          n is CompilationUnitMember,
    )!;
    (into[scope] ??= <String, Expression?>{})[name] = value;
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    _add(node, node.name.lexeme, node.initializer);
    super.visitVariableDeclaration(node);
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    _add(node, node.loopVariable.name.lexeme, node.iterable);
    super.visitForEachPartsWithDeclaration(node);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    _add(node, node.name.lexeme, null);
    super.visitDeclaredVariablePattern(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    for (final FormalParameter parameter in node.parameters) {
      if (parameter.name?.lexeme case final String name) {
        (into[node.parent!] ??= <String, Expression?>{})[name] = null;
      }
    }
    super.visitFormalParameterList(node);
  }
}
