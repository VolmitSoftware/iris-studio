import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'iris_data.dart';
import 'setting_options.dart';
import 'setting_values.dart';
import 'water_config.dart' show objectOrEmpty;

/// A whole number without its fraction, the way a pack writes it.
num plain(num value) => value == value.truncateToDouble() ? value.toInt() : value;

/// The settings of every resource type, as Iris exports them. Definitions are
/// shared, so a node stays the same object wherever it is used.
class Schemas {
  final Map<String, Uint8List> files;
  late final Json _schemas = _file('schemas.json');
  late final Json _roots = objectOrEmpty(_schemas['types']);
  late final Json definitions = objectOrEmpty(_schemas['definitions']);
  final Expando<List<Setting>> _forms = Expando<List<Setting>>();
  late final List<String> types = _roots.keys.toList()..sort();

  /// The objects that a pack can keep in a file of their own, by folder.
  late final Map<String, Json> snippets = <String, Json>{
    for (final MapEntry<String, Json> entry in _entries.entries) entry.key: (entry.value['anyOf'] as List<dynamic>).first as Json,
  };

  /// The settings of a noise style, by which Iris knows one in any object.
  late final Set<String> styleKeys = <String>{r'$schema', ...objectOrEmpty(snippets['snippet/style']?['properties']).keys};

  /// The definition that the files of [type] hold. A type that is no snippet has its own name.
  String definitionOf(String type) => _entryNames[type] ?? type;
  late final Map<String, String> _entryNames = <String, String>{
    for (final MapEntry<String, Json> entry in _entries.entries)
      entry.key: definitions.keys.firstWhere((String name) => identical(definitions[name], entry.value)),
  };

  /// An entry of a list by the folder of its snippets: the object, or the name of a file.
  late final Map<String, Json> _entries = <String, Json>{
    for (final Object? definition in definitions.values)
      if (definition case {'anyOf': [final Json _, final Json reference]})
        if (Setting(reference).resource case final String folder) folder: definition as Json,
  };
  late final Map<String, Json> _lists = <String, Json>{
    for (final MapEntry<String, Json> entry in _entries.entries)
      entry.key: <String, dynamic>{'type': 'array', 'items': entry.value, 'x-snippet-lists': true},
  };

  /// The editor bundle that tool/data.py writes, or nothing until it is here.
  /// Each file is read when something needs it, so none delays the first view.
  Schemas(this.files);

  late final SettingValues values = SettingValues(
    this,
    () => Registries(_file('registries.json')),
    <NoiseStyle>[
      for (final Object? style in _file('options.json')['noiseStyles'] as List<dynamic>? ?? const <dynamic>[])
        if (style case {
          'id': final String id,
          'description': final String description,
          'family': final String family,
        })
          NoiseStyle(id, description, family),
    ],
  );

  /// The items that do not stack to 64, by id.
  late final Map<String, int> stacks = _file('stacks.json').cast<String, int>();

  Json _file(String name) => switch (files[name]) {
    final Uint8List file => jsonDecode(utf8.decode(file)) as Json,
    null => <String, dynamic>{},
  };

  static final Json _nothing = <String, dynamic>{};

  /// What a file of [type] holds. One with snippets can hold a list of them.
  Json root(String type, [Object? document]) =>
      ((document is List<dynamic> ? _lists[type] : null) ?? _roots[type] ?? snippets[type] ?? _nothing) as Json;

  static String forPath(String path) {
    final int end = path.indexOf('/', path.startsWith('snippet/') ? 8 : 0);
    return end < 0 ? path : path.substring(0, end);
  }

  static String kind(Object? value) => switch (value) {
    Map<dynamic, dynamic>() => 'object',
    List<dynamic>() => 'array',
    bool() => 'boolean',
    int() => 'integer',
    num() => 'number',
    null => 'null',
    _ => 'string',
  };

  static const List<String> freeTypes = <String>['string', 'number', 'boolean', 'object', 'array', 'null'];

  /// The ways to write a setting. Children stay unread, so recipes and
  /// generators can nest without a limit.
  List<Setting> forms(Json node) => _forms[node] ??= _read(node);

  List<Setting> _read(Json node) {
    final List<Setting> rows = <Setting>[];
    void add(Json raw) {
      final Json form = <String, dynamic>{...raw};
      if (form.remove(r'$ref') case final String reference) {
        final String name = reference.substring('#/definitions/'.length);
        add(<String, dynamic>{...definitions[name] as Json, ...form, 'x-definition': name});
        return;
      }
      if (form.remove('anyOf') ?? form.remove('oneOf') case final List<dynamic> options when options.isNotEmpty) {
        if ((options.first as Json).containsKey('const')) {
          form['x-details'] = <String, String>{
            for (final Object? option in options)
              if (option case {'const': final String id, 'description': final String text}) id: text,
          };
        } else {
          for (final Object? option in options) {
            add(<String, dynamic>{
              ...form,
              ...option! as Json,
              if (form['x-doc'] case final String doc) 'x-doc': doc,
            });
          }
          return;
        }
      }
      switch (form['type']) {
        case null:
          for (final String type in freeTypes) {
            rows.add(_finish(<String, dynamic>{...form, 'type': type, 'x-free': true}));
          }
        case _:
          rows.add(_finish(form));
      }
    }

    add(node);
    // A setting and the class it holds can both offer the same files.
    final Set<String> folders = <String>{};
    return rows.where((Setting form) => !form.snippet || folders.add(form.resource!)).toList();
  }

  static Setting _finish(Json form) {
    final Setting setting = Setting(form);
    form['x-label'] ??= setting.snippet
        ? 'Shared setting'
        : setting.resource != null
        ? 'Reference'
        : (form['properties'] as Json?)?.containsKey('weight') ?? false
        ? 'Weighted entry'
        : const <String, String>{
            'object': 'Object',
            'string': 'Text',
            'integer': 'Integer',
            'number': 'Number',
            'array': 'List',
            'boolean': 'Boolean',
            'null': 'Null',
          }[form['type']];
    // The forms of a setting share its default, which is written in one of them.
    if (form.containsKey('default') && !_takes(setting, form['default'])) form.remove('default');
    return setting;
  }

  static bool _takes(Setting form, Object? value) {
    final String which = kind(value);
    if (form['type'] != which && !(which == 'integer' && form['type'] == 'number')) return false;
    if (form.definition != 'procedural-value') return true;
    return switch (value) {
      final List<dynamic> list => ((form['items'] as Json)['type'] == 'array') == (list.firstOrNull is List),
      final Json map => (form['required'] as List<dynamic>).any(map.containsKey),
      _ => true,
    };
  }

  /// The form that [value] has, or that the default has when nothing is set.
  Setting resolve(Json node, [Object? value]) {
    final List<Setting> all = forms(node);
    if (all.length > 1) {
      for (final Setting form in all) {
        if (value == null && !form.free ? form.containsKey('default') : _takes(form, value)) return form;
      }
    }
    return all.first;
  }

  Json property(Json parent, Object? key) {
    final Object? node = key is int
        ? parent['items']
        : (parent['properties'] as Json?)?[key] ?? parent['additionalProperties'];
    return node is Json ? node : _nothing;
  }

  Json at(String type, Object? document, List<dynamic> keys) {
    Json node = root(type, document);
    Object? value = document;
    for (final Object? key in keys) {
      node = property(resolve(node, value), key);
      value = entry(value, key);
    }
    return node;
  }

  /// What [value] holds at [key], or nothing.
  static Object? entry(Object? value, Object? key) => switch (value) {
    final Json object => object[key],
    final List<dynamic> list when key is int && key >= 0 && key < list.length => list[key],
    _ => null,
  };

  static dynamic copy(dynamic value) => jsonDecode(jsonEncode(value));

  /// What a new setting starts with. [reference] gives a file of a folder.
  Object? initial(Json node, {String? Function(String folder)? reference, Set<String> ancestors = const <String>{}}) {
    final Setting form = node.containsKey('x-label') ? Setting(node) : resolve(node);
    if (form['x-example'] case final Object example) return copy(form['default'] ?? example);
    final String? name = form.definition;
    final bool cycle = ancestors.contains(name);
    Object? child(Json node) =>
        initial(node, reference: reference, ancestors: name == null ? ancestors : <String>{...ancestors, name});
    final Object? value = form['default'];
    switch (form['type']) {
      case 'array':
        return value is List && value.isNotEmpty
            ? _difference(form, value)
            : <dynamic>[
                if (!cycle)
                  for (int i = 0; i < (form['minItems'] as int? ?? 0); i++) child(property(form, i)),
              ];
      case 'object':
        final Json own = value is Json ? _difference(form, value)! as Json : <String, dynamic>{};
        return <String, dynamic>{
          if (!cycle)
            for (final Object? key in form['required'] as List<dynamic>? ?? const <dynamic>[])
              key! as String: own[key] ?? child(property(form, key)),
          ...own,
        };
      case 'integer' || 'number':
        return value ??
            0.clamp(form['minimum'] as num? ?? -double.infinity, form['maximum'] as num? ?? double.infinity);
      case 'boolean':
        return value ?? false;
      case 'null':
        return null;
      default:
        final SettingOptions? options = form.options;
        if (options?.resource case final String folder) {
          if (reference?.call(folder) case final String key) return key;
        }
        if (value is String && value.isNotEmpty) return value;
        return switch (options) {
          SettingOptions(sources: [BlockSource(), ...]) => 'minecraft:stone',
          SettingOptions(open: false, sources: [ValueSource(:final List<String> values)]) => values.first,
          _ => '',
        };
    }
  }

  /// [value] without what Iris fills in for it anyway.
  Object? _difference(Json node, Object? value) {
    final Setting form = node.containsKey('x-label') ? Setting(node) : resolve(node, value);
    return switch (value) {
      final Json object => <String, dynamic>{
        for (final MapEntry<String, dynamic> entry in object.entries)
          if (property(form, entry.key) case final Json child
              when jsonEncode(resolve(child)['default']) != jsonEncode(entry.value))
            entry.key: _difference(child, entry.value),
      },
      final List<dynamic> list => <dynamic>[
        for (final Object? item in list) _difference(property(form, 0), item),
      ],
      _ => value,
    };
  }

  static Object parse(String text, String type, Json schema) {
    if (type == 'integer' || type == 'number') {
      final num? n = type == 'integer' ? int.tryParse(text) : num.tryParse(text);
      if (n == null || !n.isFinite) {
        throw FormatException('Enter a valid $type');
      }
      if (n < (schema['minimum'] as num? ?? -double.infinity)) {
        throw FormatException('Minimum ${schema['minimum']}');
      }
      if (n > (schema['maximum'] as num? ?? double.infinity)) {
        throw FormatException('Maximum ${schema['maximum']}');
      }
      return n;
    }
    if (text.length < (schema['minLength'] as num? ?? 0)) {
      throw FormatException('Use at least ${schema['minLength']} characters');
    }
    if (text.length > (schema['maxLength'] as num? ?? double.infinity)) {
      throw FormatException('Use at most ${schema['maxLength']} characters');
    }
    return text;
  }
}
