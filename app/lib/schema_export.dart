import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_data.dart' show ResourceType;
import 'iris_options.dart' show resourceTypes;
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';
import 'setting_options.dart';
import 'setting_values.dart';
import 'turn.dart';

const String _folder = '.iris/schema';
const String _definitions = '$_folder/definitions.json', _lists = '$_folder/lists.json';
const String _draft = 'http://json-schema.org/draft-07/schema#';

String workspaceFile(String key) => '$key.code-workspace';
const String zedFile = '.zed/settings.json';

/// The project files of VSCode and Zed by path: JSON schemas that know the
/// files of the pack and the ids of a connected server, and the settings that
/// give each folder its schema. The pack is in a folder called [folder], or
/// like the pack.
///
/// Settings in [present], or in the pack, stay. A settings file that is there
/// and cannot be read as JSON is not in the answer.
Future<Map<String, Uint8List>> editorProject(
  ResourceIndex index,
  Schemas schemas, {
  String? folder,
  Map<String, Uint8List>? present,
}) async {
  final String key = index.pack.key, workspace = workspaceFile(key);
  final Map<String, Uint8List> now = present ?? index.pack.files;
  final _Shared shared = _shared[schemas] ??= _Shared(schemas);
  await nextTurn();
  final Map<String, Object> lists = <String, Object>{};
  for (final MapEntry<String, List<OptionSource>> list in shared.lists.entries) {
    lists[list.key] = _open(<String>{
      for (final OptionSource source in list.value) ...schemas.values.offered(source, index),
    });
  }
  await nextTurn();
  final List<Json> rules = shared.rules(folder ?? key);
  return <String, Uint8List>{
    ...shared.files,
    _lists: _write(<String, dynamic>{
      r'$schema': _draft,
      'definitions': <String, dynamic>{...lists, ...shared.states(schemas.values)},
    }),
    workspace: ?_settings(now[workspace], (Json settings) => _forCode(settings, rules)),
    zedFile: ?_settings(now[zedFile], (Json settings) => _forZed(settings, rules)),
  };
}

final Expando<_Shared> _shared = Expando<_Shared>();

Uint8List _write(Object document) => utf8.encode('${jsonEncode(document)}\n');

/// Offers [values] and takes any other text.
Json _open(Iterable<String> values) => <String, dynamic>{
  if (values.isEmpty) 'type': 'string' else 'anyOf': <Json>[
    <String, dynamic>{'enum': values.toList()},
    <String, dynamic>{'type': 'string'},
  ],
};

/// What is the same for every pack.
class _Shared {
  final Schemas _schemas;

  /// What each list of lists.json offers.
  final SplayTreeMap<String, List<OptionSource>> lists = SplayTreeMap<String, List<OptionSource>>();

  /// The settings for a block and for its states, by the name of their rule.
  final SplayTreeMap<String, (String, String)> _blocks = SplayTreeMap<String, (String, String)>();
  late final Map<String, Uint8List> files;
  _Shared(this._schemas) {
    files = _build();
  }

  static String _file(String type) => '$_folder/$type-schema.json';

  Map<String, Uint8List> _build() {
    final Map<String, Uint8List> files = <String, Uint8List>{
      _definitions: _write(<String, dynamic>{
        r'$schema': _draft,
        'definitions': <String, dynamic>{
          for (final MapEntry<String, dynamic> entry in _schemas.definitions.entries)
            entry.key: _node(entry.value as Json, '', 'lists.json'),
        },
      }),
    };
    for (final String type in _schemas.types) {
      files[_file(type)] = _write(<String, dynamic>{
        r'$schema': _draft,
        ..._node(_schemas.root(type), 'definitions.json', 'lists.json'),
      });
    }
    for (final MapEntry<String, Json> snippet in _schemas.snippets.entries) {
      final Json one = _node(snippet.value, '../definitions.json', '../lists.json');
      files[_file(snippet.key)] = _write(<String, dynamic>{
        r'$schema': _draft,
        'anyOf': <Json>[
          one,
          <String, dynamic>{
            'type': 'array',
            'items': _node(_schemas.root(snippet.key, const <Object>[])['items'] as Json, '../definitions.json', '../lists.json'),
          },
        ],
      });
    }
    return files;
  }

  static const Set<String> _kept = <String>{
    'type', 'enum', 'const', 'default', 'minimum', 'maximum', 'minLength', 'maxItems', //
  };

  /// [node] in plain JSON schema. References lead to [shared] and [lists].
  Json _node(Json node, String shared, String lists) {
    Json inner(Object? child) => _node(child! as Json, shared, lists);
    final Json made = <String, dynamic>{};
    for (final MapEntry<String, dynamic>(:String key, value: Object? value) in node.entries) {
      switch (key) {
        case r'$ref':
          made[key] = '$shared$value';
        case 'properties':
          made[key] = <String, dynamic>{
            for (final MapEntry<String, dynamic> property in (value! as Json).entries) property.key: inner(property.value),
          };
          made['additionalProperties'] ??= false;
        case 'additionalProperties':
          made[key] = value is Json ? inner(value) : value;
        case 'items':
          made[key] = inner(value);
        // Iris reads an empty list like a missing one, and has a value for what is missing and has a default.
        case 'minItems' when value != 1:
          made[key] = value;
        case 'required':
          final Json properties = node['properties'] as Json;
          final List<Object?> needed = <Object?>[
            for (final Object? name in value! as List<dynamic>)
              if (!_schemas.forms(properties[name]! as Json).any((Setting form) => form.containsKey('default'))) name,
          ];
          if (needed.isNotEmpty) made[key] = needed;
        case 'anyOf' || 'oneOf':
          made[key] = <Json>[for (final Object? option in value! as List<dynamic>) inner(option)];
        case _ when _kept.contains(key):
          made[key] = value;
      }
    }
    final Setting setting = Setting(node);
    if (setting.doc case final String text when text.isNotEmpty) made['description'] = text;
    if (setting.options case final SettingOptions options) _options(made, options, lists);
    if (setting.keyOptions case final SettingOptions options) {
      final Json names = <String, dynamic>{};
      _options(names, options, lists);
      if (names.isNotEmpty) made['propertyNames'] = names;
    }
    if (_stateRule(node) case final String rule) {
      made['allOf'] = <Json>[<String, dynamic>{r'$ref': '$lists#/definitions/$rule'}];
    }
    return made;
  }

  void _options(Json made, SettingOptions options, String lists) {
    // The values of a fixed list have a definition with a text for each.
    if (made.containsKey(r'$ref')) return;
    switch (options.sources) {
      case [ValueSource(:final List<String> values)] when !options.open:
        made['enum'] = values;
      case [ColorSource()]:
        break;
      case final List<OptionSource> sources:
        final String name = sources.map(_name).join('-or-');
        this.lists[name] = sources;
        made[r'$ref'] = '$lists#/definitions/$name';
        if (options.resource?.startsWith('snippet/') ?? false) made['pattern'] = '^snippet/';
    }
  }

  static String _name(OptionSource source) => switch (source) {
    ValueSource(:final List<String> values) => 'values-${values.join('-')}',
    RegistrySource(:final String key, :final bool tags) => '$key-ids${tags ? '-and-tags' : ''}',
    ResourceSource(:final String type) => type,
    LocalSource(:final String path) => path.replaceAll('[]', ''),
    ProviderSource(:final String key) => 'server-$key',
    BlockSource() => 'block-ids',
    ColorSource() => 'colors',
    NoiseSource() => 'noise',
  }.replaceAll('/', '-');

  /// The rule for an object that names a block and the states of it.
  String? _stateRule(Json node) {
    String? block, states;
    for (final MapEntry<String, dynamic> property in (node['properties'] as Json? ?? const <String, dynamic>{}).entries) {
      final Setting setting = Setting(property.value as Json);
      if (setting.states) states = property.key;
      if (setting.options?.blocks ?? false) block ??= property.key;
    }
    if (block == null || states == null) return null;
    final String name = 'states-of-$block-in-$states';
    _blocks[name] = (block, states);
    return name;
  }

  /// The states of every known block. Blocks with the same ones share a rule.
  Json states(SettingValues values) {
    if (_blocks.isEmpty) return const <String, dynamic>{};
    final Map<String, (Json, List<String>)> groups = <String, (Json, List<String>)>{};
    for (final String block in values.registries.ids('block')) {
      final Map<String, List<String>>? states = values.registries.states(block);
      if (states == null) continue;
      (groups[jsonEncode(states)] ??= (
        <String, dynamic>{
          'properties': <String, dynamic>{
            for (final MapEntry<String, List<String>> state in states.entries)
              state.key: <String, dynamic>{'enum': state.value.expand(_written).toList()},
          },
          'additionalProperties': false,
        },
        <String>[],
      )).$2.add(block.startsWith('minecraft:') ? '(minecraft:)?${block.substring('minecraft:'.length)}' : block);
    }
    return <String, dynamic>{
      for (final MapEntry<String, (String, String)>(:String key, value: (String block, String states)) in _blocks.entries)
        key: <String, dynamic>{
          'allOf': <Json>[
            for (final (Json rule, List<String> blocks) in groups.values)
              <String, dynamic>{
                // A list here would be offered as values.
                'if': <String, dynamic>{
                  'properties': <String, dynamic>{
                    block: <String, dynamic>{'pattern': '^(${blocks.join('|')})\$'},
                  },
                  'required': <String>[block],
                },
                'then': <String, dynamic>{
                  'properties': <String, dynamic>{states: rule},
                },
              },
          ],
        },
    };
  }

  /// The ways a file can write the value of a state.
  static Iterable<Object> _written(String value) => <Object>[
    if (bool.tryParse(value) case final bool plain) plain,
    if (int.tryParse(value) case final int plain) plain,
    value,
  ];

  /// Which files each schema is for. The last pattern that fits a file counts,
  /// and both editors compare them with the end of its path.
  List<Json> rules(String folder) {
    final Set<String> folders = <String>{
      for (final ResourceType type in resourceTypes) type.folder,
      'snippet',
    };
    return <Json>[
      for (final String type in <String>[..._schemas.types, ..._schemas.snippets.keys])
        <String, dynamic>{
          'fileMatch': <String>[
            '/$type/**/*.json',
            if (!type.startsWith('snippet/')) ...<String>[
              '!/{${folders.where((String other) => other != type).join(',')}}/**/$type/**/*.json',
              '/$folder/$type/**/*.json',
            ],
          ],
          'url': './${_file(type)}',
        },
    ];
  }
}

/// A settings file with what [change] adds, or null when [bytes] are not plain JSON.
Uint8List? _settings(Uint8List? bytes, void Function(Json settings) change) {
  Object? settings = <String, dynamic>{};
  if (bytes != null) {
    try {
      settings = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }
  if (settings is! Json) return null;
  change(settings);
  return encodeDocument(settings);
}

/// The object at [name] of [owner], which is new when nothing else is there.
Json _within(Json owner, String name) => switch (owner[name]) {
  final Json found => found,
  _ => owner[name] = <String, dynamic>{},
};

void _missing(Json settings, Json values) {
  for (final MapEntry<String, dynamic> value in values.entries) {
    settings.putIfAbsent(value.key, () => value.value);
  }
}

/// Our [rules] after the ones of the user.
void _schemaRules(Json owner, String name, List<Json> rules) {
  owner[name] = <Object?>[
    for (final Object? rule in owner[name] is List<dynamic> ? owner[name] as List<dynamic> : const <Object>[])
      if (rule is! Json || !'${rule['url']}'.startsWith('./$_folder/')) rule,
    ...rules,
  ];
}

void _forCode(Json file, List<Json> rules) {
  _missing(file, <String, dynamic>{
    'folders': <Json>[<String, dynamic>{'path': '.'}],
  });
  final Json settings = _within(file, 'settings');
  _missing(settings, <String, dynamic>{
    'files.autoSave': 'onFocusChange',
    'search.exclude': <String, dynamic>{'.iris/**': true},
    'json.maxItemsComputed': 30000,
  });
  _missing(_within(settings, '[json]'), <String, dynamic>{
    'editor.tabSize': 2,
    'editor.insertSpaces': true,
    'editor.autoIndent': 'brackets',
    'editor.acceptSuggestionOnEnter': 'smart',
    'editor.dragAndDrop': false,
    'editor.quickSuggestions': <String, dynamic>{'strings': true},
    'editor.suggest.insertMode': 'replace',
    'editor.suggest.showKeywords': false,
    'editor.suggest.showSnippets': false,
    'editor.suggest.showWords': false,
    'files.trimTrailingWhitespace': true,
    'files.trimFinalNewlines': true,
    'diffEditor.ignoreTrimWhitespace': true,
  });
  _schemaRules(settings, 'json.schemas', rules);
}

void _forZed(Json file, List<Json> rules) {
  _missing(_within(_within(file, 'languages'), 'JSON'), <String, dynamic>{'tab_size': 2});
  Json owner = file;
  for (final String name in const <String>['lsp', 'json-language-server', 'settings', 'json']) {
    owner = _within(owner, name);
  }
  _schemaRules(owner, 'schemas', rules);
}
