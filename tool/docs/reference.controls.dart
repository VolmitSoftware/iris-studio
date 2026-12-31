/// The controls of Studio, read from its source.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/pack_kinds.dart' show PackKind, settingWords, typeNoun, words;
import 'package:iris_studio/studio.dart' show importName;
import 'package:iris_studio/view_list.dart' as shown;

import 'reference.dart';

/// Something on screen with a name, where the source writes it.
typedef Control = ({String kind, String name, String file, int line});

/// The files that draw Studio, by name: the library studio.dart with its parts, and the names of the packs.
Map<String, String> studioSource(String repository) {
  final Directory app = Directory('$repository/app/lib');
  final String studio = File('${app.path}/studio.dart').readAsStringSync();
  final List<String> names = <String>[
    'studio.dart', 'landscapes.dart',
    for (final RegExpMatch part in RegExp(r"^part '([^']+)';", multiLine: true).allMatches(studio)) part[1]!,
  ]..sort();
  return <String, String>{for (final String name in names) name: File('${app.path}/$name').readAsStringSync()};
}

/// The kind of control that each widget helper makes, and the arguments that
/// can hold its name on screen, in the order in which the helper prefers them.
const Map<String, (String, List<Object>)> _helpers = <String, (String, List<Object>)>{
  'action': ('button', <Object>[0]),
  'tool': ('button', <Object>[0]),
  '_Press': ('button', <Object>[0]),
  '_switch': ('switch', <Object>['label']),
  'toggle': ('switch', <Object>[2, 0]),
  'rowItem': ('row', <Object>['text', 0]),
  'searchBox': ('field', <Object>[0]),
  'TextInput': ('field', <Object>['label', 'placeholder', 'name']),
  'TextArea': ('field', <Object>['label']),
  'Checkbox': ('switch', <Object>['label']),
  'Slider': ('setting', <Object>['label']),
  'MenuItemAction': ('button', <Object>['label']),
  'MenuItemRadio': ('button', <Object>['label']),
  '_MenuTool': ('button', <Object>[0]),
  'ArcaneDropdownMenu': ('button', <Object>['triggerLabel']),
  'enumRow': ('setting', <Object>['title', 0]),
  'inspectorField': ('setting', <Object>['title', 0]),
  'choiceRow': ('setting', <Object>['title', 0]),
  'number': ('setting', <Object>['title', 0]),
  'text': ('setting', <Object>['title', 0]),
  'pair': ('setting', <Object>['title', 0]),
  'ends': ('setting', <Object>[0]),
  'options': ('setting', <Object>['title', 0]),
  'reference': ('setting', <Object>['title', 0]),
  'references': ('setting', <Object>['title', 0]),
  'blocks': ('setting', <Object>['title', 0]),
  'style': ('setting', <Object>['title', 0]),
  'panel': ('window', <Object>[0]),
  'pickChoice': ('list', <Object>[0]),
  'heading': ('heading', <Object>[0]),
  'title': ('heading', <Object>[0]),
  'group': ('heading', <Object>[0]),
};

/// Stands for a part of a name that only the running app knows.
const String _gap = '\u2026';

class _File extends RecursiveAstVisitor<void> {
  final String name;
  final CompilationUnit unit;
  final LineInfo lines;
  final Map<String, List<(_File, AstNode, ArgumentList)>> calls;
  final Map<String, Expression> constants;
  final List<(_File, RecordLiteral, Expression)> offers;
  _File(this.name, this.unit, this.lines, this.calls, this.constants, this.offers);

  void _call(String method, AstNode node, ArgumentList arguments) =>
      (calls[method] ??= <(_File, AstNode, ArgumentList)>[]).add((this, node, arguments));

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _call(node.methodName.name, node, node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _call(node.constructorName.type.name.lexeme, node, node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  /// The button below a list to choose from is a record with a label.
  @override
  void visitRecordLiteral(RecordLiteral node) {
    final Map<String, Expression> parts = <String, Expression>{
      for (final RecordLiteralNamedField field in node.fields.whereType<RecordLiteralNamedField>()) field.name.lexeme: field.fieldExpression,
    };
    if (parts case {'label': final Expression label, 'open': _}) offers.add((this, node, label));
    super.visitRecordLiteral(node);
  }

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    for (final VariableDeclaration variable in node.variables.variables) {
      if (variable.initializer case final Expression value) constants[variable.name.lexeme] = value;
    }
    super.visitTopLevelVariableDeclaration(node);
  }
}

class _Scan {
  final Map<String, List<(_File, AstNode, ArgumentList)>> calls = <String, List<(_File, AstNode, ArgumentList)>>{};
  final Map<String, Expression> constants = <String, Expression>{};
  final List<(_File, RecordLiteral, Expression)> offers = <(_File, RecordLiteral, Expression)>[];
  final List<Control> found = <Control>[];
  final Set<String> _known = <String>{};

  _Scan(Map<String, String> source) {
    for (final MapEntry<String, String> file in source.entries) {
      final unit = parseString(content: file.value, throwIfDiagnostics: false);
      unit.unit.accept(_File(file.key, unit.unit, unit.lineInfo, calls, constants, offers));
    }
  }

  static Expression? _argument(ArgumentList list, List<Object> places) {
    final List<Expression> plain = <Expression>[
      for (final Argument argument in list.arguments)
        if (argument is Expression) argument,
    ];
    for (final Object place in places) {
      if (place is int && place < plain.length) return plain[place];
      for (final NamedArgument argument in list.arguments.whereType<NamedArgument>()) {
        if (argument.name.lexeme == place) return argument.argumentExpression;
      }
    }
    return null;
  }

  void run() {
    for (final MapEntry<String, (String, List<Object>)> helper in _helpers.entries) {
      for (final (_File file, AstNode node, ArgumentList arguments) in calls[helper.key] ?? const <(_File, AstNode, ArgumentList)>[]) {
        if (_hidden(helper.key, node)) continue;
        if (_argument(arguments, helper.value.$2) case final Expression label) _add(helper.value.$1, label, file, node);
      }
    }
    for (final (_File file, RecordLiteral node, Expression label) in offers) {
      _add('button', label, file, node);
    }
    found.sort((Control a, Control b) => a.file != b.file ? a.file.compareTo(b.file) : a.line != b.line ? a.line - b.line : '${a.name} ${a.kind}'.compareTo('${b.name} ${b.kind}'));
  }

  void _add(String kind, Expression label, _File file, AstNode node) {
    for (final (String name, _File where, AstNode at) in _names(label, file, node, 0)) {
      final String shown = kind == 'setting' || kind == 'switch' ? _shown(name) : name;
      if (!shown.contains(RegExp('[A-Za-z]'))) continue;
      if (!_known.add('${where.name} $kind $shown')) continue;
      found.add((kind: kind, name: shown, file: where.name, line: where.lines.getLocation(at.offset).lineNumber));
    }
  }

  /// A setting without a title of its own is named after its key.
  static String _shown(String name) => name.contains(_gap) || !name.startsWith(RegExp('[a-z]')) ? name : words(name);

  /// The names that [expression] can have, each with the call that decides it.
  Iterable<(String, _File, AstNode)> _names(Expression expression, _File file, AstNode at, int depth) sync* {
    if (depth > 7) return;
    Iterable<(String, _File, AstNode)> of(Expression part) => _names(part, file, at, depth + 1);
    switch (expression) {
      case SimpleStringLiteral(:final String value):
        yield (value, file, at);
      case AdjacentStrings(:final String? stringValue) when stringValue != null:
        yield (stringValue, file, at);
      case StringInterpolation(:final NodeList<InterpolationElement> elements):
        List<(String, _File, AstNode)> built = <(String, _File, AstNode)>[('', file, at)];
        for (final InterpolationElement element in elements) {
          final List<(String, _File, AstNode)> next = switch (element) {
            InterpolationString(:final String value) => <(String, _File, AstNode)>[(value, file, at)],
            // A caller that adds nothing readable is not a control of its own.
            InterpolationExpression(:final Expression expression) => <(String, _File, AstNode)>[
              for (final (String name, _File a, AstNode b) in of(expression)) name == _gap ? (_gap, file, at) : (name, a, b),
            ],
          };
          built = <(String, _File, AstNode)>[
            for (final (String start, _File a, AstNode b) in built)
              for (final (String end, _File c, AstNode d) in next.isEmpty ? <(String, _File, AstNode)>[(_gap, file, at)] : next)
                ('$start$end', b == at ? c : a, b == at ? d : b),
          ];
        }
        yield* built;
      case ConditionalExpression(:final Expression thenExpression, :final Expression elseExpression):
        yield* of(thenExpression);
        yield* of(elseExpression);
      case BinaryExpression(:final Expression leftOperand, :final Expression rightOperand) when expression.operator.lexeme == '??':
        yield* of(leftOperand);
        yield* of(rightOperand);
      case ParenthesizedExpression(:final Expression expression):
        yield* of(expression);
      case SwitchExpression(:final NodeList<SwitchExpressionCase> cases):
        for (final SwitchExpressionCase one in cases) {
          yield* of(one.expression);
        }
      case MethodInvocation(:final SimpleIdentifier methodName, :final ArgumentList argumentList)
          when const <String>['words', 'settingWords', 'typeNoun', 'importName'].contains(methodName.name):
        for (final (String key, _File a, AstNode b) in _names(argumentList.arguments.first as Expression, file, at, depth + 1)) {
          if (methodName.name == 'importName') {
            // Studio makes every other kind of file itself.
            for (final String folder in const <String>['images', 'objects']) {
              if (key == folder) yield (importName(folder), a, b);
              if (key == _gap) yield (importName(folder), file, at);
            }
          } else {
            yield (switch (methodName.name) {
              _ when key == _gap => _gap,
              'words' => words(key),
              'settingWords' => settingWords(key),
              _ => typeNoun(key),
            }, a, b);
          }
        }
      case SimpleIdentifier(:final String name):
        yield* _named(name, expression, file, at, depth);
      default:
        yield (_gap, file, at);
    }
  }

  Iterable<(String, _File, AstNode)> _named(String name, SimpleIdentifier use, _File file, AstNode at, int depth) sync* {
    for (AstNode? node = use.parent; node != null; node = node.parent) {
      if (node is ForElement || node is ForStatement) {
        final ForLoopParts parts = node is ForElement ? node.forLoopParts : (node as ForStatement).forLoopParts;
        if (parts is ForEachPartsWithDeclaration && parts.loopVariable.name.lexeme == name) {
          yield* _items(parts.iterable, null, file, at, depth);
          return;
        }
        if (parts is ForEachPartsWithPattern) {
          final int place = _place(parts.pattern, name);
          if (place >= 0) {
            yield* _items(parts.iterable, place, file, at, depth);
            return;
          }
        }
      }
      if (node is Block) {
        if (_declared(node, name, use) case final Expression value) {
          yield* _names(value, file, at, depth + 1);
          return;
        }
      }
      if (_parameter(node, name) case final Object place) {
        yield* _given(node, place, file, at, depth);
        return;
      }
    }
    if (constants[name] case final Expression value) {
      yield* _names(value, file, at, depth + 1);
      return;
    }
    yield (_gap, file, at);
  }

  /// What the variable [name] of [block] holds at first, where [use] comes after it.
  static Expression? _declared(Block block, String name, AstNode use) {
    for (final VariableDeclarationStatement statement in block.statements.whereType<VariableDeclarationStatement>()) {
      for (final VariableDeclaration variable in statement.variables.variables) {
        if (variable.name.lexeme == name && variable.offset < use.offset) return variable.initializer;
      }
    }
    return null;
  }

  /// Where the function [node] takes [name]: its place among the plain ones, or the name itself.
  static Object? _parameter(AstNode node, String name) {
    final FormalParameterList? parameters = switch (node) {
      FunctionExpression(:final FormalParameterList? parameters) => parameters,
      MethodDeclaration(:final FormalParameterList? parameters) => parameters,
      ConstructorDeclaration(:final FormalParameterList parameters) => parameters,
      _ => null,
    };
    int place = 0;
    for (final FormalParameter parameter in parameters?.parameters ?? const <FormalParameter>[]) {
      if (parameter.name?.lexeme == name) return parameter.isNamed ? name : place;
      if (!parameter.isNamed) place++;
    }
    return null;
  }

  static int _place(DartPattern pattern, String name) {
    if (pattern is! RecordPattern) return -1;
    return pattern.fields.indexWhere((PatternField field) => switch (field.pattern) {
      DeclaredVariablePattern(name: final token) => token.lexeme == name,
      _ => false,
    });
  }

  /// The entry itself, or those behind an `if`.
  static Iterable<Expression> _written(CollectionElement element) => switch (element) {
    final Expression entry => <Expression>[entry],
    IfElement(:final CollectionElement thenElement, :final CollectionElement? elseElement) => <Expression>[
      ..._written(thenElement),
      if (elseElement != null) ..._written(elseElement),
    ],
    SpreadElement(expression: ListLiteral(:final NodeList<CollectionElement> elements)) => elements.expand(_written),
    _ => const <Expression>[],
  };

  /// The entries of a list in the source, or one part of each.
  Iterable<(String, _File, AstNode)> _items(Expression list, int? place, _File file, AstNode at, int depth) sync* {
    Expression source = list;
    int? part = place;
    if (source case PropertyAccess(target: final Expression target, :final SimpleIdentifier propertyName) when propertyName.name == 'indexed') {
      if (part == 0) return;
      source = target;
      part = null;
    }
    if (source case PrefixedIdentifier(:final SimpleIdentifier prefix, :final SimpleIdentifier identifier) when identifier.name == 'indexed') {
      if (part == 0) return;
      source = prefix;
      part = null;
    }
    if (source case SimpleIdentifier(:final String name)) {
      Expression? value = constants[name];
      for (AstNode? node = source.parent; node != null && value == null; node = node.parent) {
        if (node is Block) value = _declared(node, name, source);
        if (_parameter(node, name) case final Object handed) {
          for (final (Expression given, _File where, AstNode call) in _handed(node, handed, file)) {
            yield* _items(given, part, where, call, depth + 1);
          }
          return;
        }
      }
      source = value ?? source;
    }
    if (source is! ListLiteral) {
      yield (_gap, file, at);
      return;
    }
    for (final Expression element in source.elements.expand(_written)) {
      final Expression? item = part == null
          ? element
          : element is RecordLiteral && part < element.fields.length
          ? element.fields[part] as Expression?
          : null;
      yield* item == null ? <(String, _File, AstNode)>[(_gap, file, at)] : _names(item, file, at, depth + 1);
    }
  }

  /// The names that the calls of a function hand to its parameter.
  Iterable<(String, _File, AstNode)> _given(AstNode function, Object place, _File file, AstNode at, int depth) sync* {
    // The calls of a helper are controls themselves.
    if (_helpers.containsKey(_called(function)) && function.parent?.parent is! FunctionDeclarationStatement) return;
    bool any = false;
    for (final (Expression given, _File where, AstNode call) in _handed(function, place, file)) {
      any = true;
      yield* _names(given, where, call, depth + 1);
    }
    if (!any) yield (_gap, file, at);
  }

  static String? _called(AstNode function) => switch (function) {
    MethodDeclaration(name: final token) => token.lexeme,
    _ => switch (function.parent) {
      FunctionDeclaration(name: final token) => token.lexeme,
      VariableDeclaration(name: final token) => token.lexeme,
      _ => null,
    },
  };

  /// What the calls of a function give for its parameter, each with its call.
  Iterable<(Expression, _File, AstNode)> _handed(AstNode function, Object place, _File file) sync* {
    final String? name = _called(function);
    if (name == null) return;
    final AstNode? owner = function.parent;
    final AstNode? scope = function is FunctionExpression && owner?.parent is! CompilationUnit ? owner?.thisOrAncestorOfType<Block>() : null;
    for (final (_File where, AstNode call, ArgumentList arguments) in calls[name] ?? const <(_File, AstNode, ArgumentList)>[]) {
      if (scope != null && (where != file || call.offset < scope.offset || call.end > scope.end || _onTarget(call))) continue;
      if (scope == null && _hidden(name, call)) continue;
      if (_argument(arguments, <Object>[place]) case final Expression given) yield (given, where, call);
    }
  }
}

/// Whether [call] is one to a method of something else, which no function around it can be.
bool _onTarget(AstNode call) => call is MethodInvocation && call.realTarget != null;

/// Whether a function inside another one has the [name], so that [call] means that one.
bool _hidden(String name, AstNode call) {
  if (_onTarget(call)) return false;
  for (AstNode? node = call.parent; node != null; node = node.parent) {
    if (node is! Block) continue;
    for (final FunctionDeclarationStatement inner in node.statements.whereType<FunctionDeclarationStatement>()) {
      if (inner.functionDeclaration.name.lexeme == name) return true;
    }
  }
  return false;
}

/// Every control with a name that the source tells.
List<Control> scanControls(Map<String, String> source) => (_Scan(source)..run()).found;

Expression? _constant(Map<String, String> source, String name) => _Scan(source).constants[name];

/// The lists of the tree that show files of [type]. What a structure plans and what an object
/// is decide on which of several lists the file is.
List<String> treeLists(String type) {
  const Set<PackKind> objects = <PackKind>{PackKind.trees, PackKind.plants, PackKind.objects, PackKind.parts};
  final PackKind kind = PackKind.ofType(type);
  bool shows(PackKind? other) => switch (kind) {
    PackKind.dimension => other == kind || other == PackKind.water,
    PackKind.objects => objects.contains(other),
    PackKind.structures => other == kind || PackKind.plans.containsValue(other),
    _ => other == kind,
  };
  return <String>[
    for (final shown.TreePlace place in shown.treePlaces)
      if (shows(place.kind)) place.name,
  ];
}

/// The names of the design steps, in their order.
List<String> designSteps(Map<String, String> source) => <String>[
  for (final SimpleStringLiteral step in (_constant(source, '_steps')! as ListLiteral).elements.whereType<SimpleStringLiteral>()) step.value,
];

/// The places of the tree and the layers of the map, each with its name on screen.
Map<String, String> studioPlaces() => <String, String>{
  for (final shown.TreePlace place in shown.treePlaces) place.name: place.name,
  for (final shown.MapLayer layer in shown.studioLayers) shown.layerTitle(layer): layer.name,
};

/// Finds the setting of the pack that a label on screen belongs to, as a link into the reference.
typedef SettingLink = String? Function(String label, List<String> pages);

String? _noLink(String label, List<String> pages) => null;

/// What reference.controls.json says. A name in it can hold `…` for any text.
class ControlMeanings {
  /// The parts of Studio in their order, each with the page that explains it and the
  /// pages of the reference that hold its settings.
  final Json places;

  /// Names that mean the same wherever they stand.
  final Json common;

  /// By file and by place. Null stands for a name that the source can make but that never shows.
  final Json files;
  ControlMeanings(Json written)
    : places = written['places'] as Json,
      common = written['common'] as Json,
      files = written['files'] as Json;

  static bool _fits(String written, String name) =>
      written == name || written.contains(_gap) && RegExp('^${written.split(_gap).map(RegExp.escape).join('.+')}\$', dotAll: true).hasMatch(name);

  /// The names in [texts] for [name]: the same name, or else the closest pattern.
  static String? _find(Iterable<String> texts, String name) {
    if (texts.contains(name)) return name;
    final List<String> fitting = texts.where((String text) => _fits(text, name)).toList()..sort((String a, String b) => b.length - a.length);
    return fitting.firstOrNull;
  }

  static List<String> _settings(Json place) => List<String>.from(place['settings'] as List<dynamic>? ?? const <dynamic>[]);
}

/// Every control without a meaning, and every meaning without a control.
List<String> controlProblems(List<Control> controls, Json written, [SettingLink link = _noLink]) {
  final ControlMeanings meanings = ControlMeanings(written);
  final List<String> problems = <String>[];
  final Set<String> used = <String>{};
  for (final Control control in controls) {
    if (control.kind == 'heading') continue;
    final Json file = meanings.files[control.file] as Json? ?? const <String, dynamic>{};
    bool found = false;
    for (final MapEntry<String, dynamic> place in file.entries) {
      final String? name = ControlMeanings._find((place.value as Json).keys, control.name);
      if (name == null) continue;
      found = true;
      used.add('${control.file} ${place.key} $name');
    }
    if (!found && _isSetting(control)) {
      found = file.keys.any((String place) => link(control.name, ControlMeanings._settings(meanings.places[place] as Json? ?? const <String, dynamic>{})) != null);
    }
    if (!found) {
      if (ControlMeanings._find(meanings.common.keys, control.name) case final String name) {
        found = true;
        used.add(' $name');
      }
    }
    if (!found) problems.add('${control.file}:${control.line} has the ${control.kind} "${control.name}", which has no line in reference.controls.json');
  }
  for (final MapEntry<String, dynamic> file in meanings.files.entries) {
    for (final MapEntry<String, dynamic> place in (file.value as Json).entries) {
      if (!meanings.places.containsKey(place.key)) problems.add('reference.controls.json puts ${file.key} into "${place.key}", which is not in its places');
      for (final String name in (place.value as Json).keys) {
        if (!used.contains('${file.key} ${place.key} $name')) problems.add('reference.controls.json explains "$name" for ${file.key}, where nothing has that name');
      }
    }
  }
  for (final String name in meanings.common.keys) {
    if (!used.contains(' $name')) problems.add('reference.controls.json explains "$name" for every place, but nothing has that name');
  }
  return problems;
}

bool _isSetting(Control control) => control.kind == 'setting' || control.kind == 'switch';

/// The index of everything that can be clicked or filled in, by its place in Studio.
Page controlsPage(List<Control> controls, Json written, [SettingLink link = _noLink]) {
  final ControlMeanings meanings = ControlMeanings(written);
  final Map<String, Map<String, String>> tables = <String, Map<String, String>>{};
  final Map<String, Set<String>> settings = <String, Set<String>>{};
  for (final MapEntry<String, dynamic> file in meanings.files.entries) {
    for (final MapEntry<String, dynamic> place in (file.value as Json).entries) {
      final Map<String, String> table = tables[place.key] ??= <String, String>{};
      for (final MapEntry<String, dynamic> line in (place.value as Json).entries) {
        final String? text = line.value as String?;
        if (text == null) continue;
        final String? other = table[line.key];
        table[line.key] = other == null || other == text ? text : '$other $text';
      }
    }
  }
  for (final Control control in controls.where(_isSetting)) {
    final Json file = meanings.files[control.file] as Json? ?? const <String, dynamic>{};
    if (file.values.any((Object? place) => ControlMeanings._find((place as Json).keys, control.name) != null)) continue;
    for (final String place in file.keys) {
      final String? found = link(control.name, ControlMeanings._settings(meanings.places[place] as Json));
      if (found == null) continue;
      (settings[place] ??= <String>{}).add(found);
      break;
    }
  }
  String title(String place) => (meanings.places[place] as Json)['title'] as String? ?? place;
  String slug(String place) => place.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');
  String table(Map<String, String> lines) {
    final List<String> names = lines.keys.toList()..sort((String a, String b) => _sorted(a).compareTo(_sorted(b)));
    return <String>[
      '| On screen | What it does |',
      '|---|---|',
      for (final String name in names) '| **${name.replaceAll('|', r'\|').replaceAll(RegExp(' +'), ' ')}** | ${lines[name]} |',
    ].join('\n');
  }

  final Iterable<String> places = meanings.places.keys.where((String place) => tables.containsKey(place));
  final StringBuffer out = StringBuffer(
    'Everything in Iris Studio that you can click or fill in, sorted by the part of the window where you find it. '
    'Search this page with your browser (`Ctrl` + `F`, or `Command` + `F` on a Mac) for the words you see on screen.\n\n'
    'A `$_gap` stands for a part that changes, such as the name of a biome. Buttons with only a picture show their name when you hold the pointer over them.\n\n'
    '## Everywhere {#everywhere}\n\nThese work the same wherever you meet them.\n\n${table(meanings.common.cast<String, String>())}\n',
  );
  for (final String place in places) {
    final Json about = meanings.places[place] as Json;
    out.write('\n## ${title(place)} {#${slug(place)}}\n\nExplained on [${about['name']}](/iris/studio/${about['page']}).\n');
    if (tables[place]!.isNotEmpty) out.write('\n${table(tables[place]!)}\n');
    if (settings[place] case final Set<String> links) {
      out.write('\nSettings of the pack that you can change here: ${(links.toList()..sort()).join(', ')}.\n');
    }
  }
  return (
    path: '90-controls',
    title: 'Iris Studio: Every button and field',
    description: 'What each button, field and list in Iris Studio does, by the part of the window it is in',
    tags: 'iris, iris-studio, reference, controls',
    body: out.toString(),
  );
}

/// Names are sorted without the signs around them.
String _sorted(String name) => name.replaceAll(RegExp('[^A-Za-z0-9 ]'), '').trim().toLowerCase();
