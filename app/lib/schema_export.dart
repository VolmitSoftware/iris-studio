import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'folder_sync.dart' show contentHash;
import 'iris_data.dart' show Registries, ResourceType;
import 'iris_options.dart' show resourceTypes;
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';
import 'setting_options.dart';
import 'setting_values.dart';
import 'turn.dart';

const String _folder = '.iris/schema';
const String _definitions = '$_folder/definitions.json';
const String _draft = 'http://json-schema.org/draft-07/schema#';

/// The keys and ids that settings take. A folder has it when it has the project files.
const String editorLists = '$_folder/lists.json';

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
  final Uint8List lists = await shared.listed(schemas.values, index);
  await nextTurn();
  final String mark = contentHash(utf8.encode('${shared.mark} ${contentHash(lists)}')).substring(0, 16);
  final List<Json> rules = shared.rules(folder ?? key);
  return <String, Uint8List>{
    ...shared.files,
    editorLists: lists,
    workspace: ?_settings(now[workspace], (Json settings) => _forCode(settings, rules)),
    zedFile: ?_settings(now[zedFile], (Json settings) => _forZed(settings, rules, mark)),
  };
}

final Expando<_Shared> _shared = Expando<_Shared>();

Uint8List _write(Object document) => utf8.encode('${jsonEncode(document)}\n');

/// What a setting offers. With [checked] another value is a mistake, unless it is an id of a plugin or mod.
class _ValueList {
  final List<OptionSource> sources;
  final bool checked;
  const _ValueList(this.sources, {required this.checked});

  /// Whether the pack and Minecraft know every value that [source] can have.
  static bool closed(OptionSource source) => switch (source) {
    ResourceSource() || BlockSource() || NoiseSource() => true,
    LocalSource(:final String path) => path.contains('/'),
    RegistrySource(:final bool prefixes, :final bool namespaces) => !prefixes && !namespaces,
    ValueSource() || ProviderSource() || ColorSource() => false,
  };

  /// Whether every pack has the same values.
  bool get common => sources.every(
    (OptionSource source) => source is ValueSource || source is RegistrySource || source is BlockSource,
  );

  Json schema(SettingValues values, ResourceIndex index) {
    final Set<String> offered = <String>{};
    bool complete = checked;
    for (final OptionSource source in sources) {
      final Iterable<String> some = values.offered(source, index);
      offered.addAll(some);
      if (some.isEmpty && source is RegistrySource) complete = false;
    }
    if (offered.isEmpty && !complete) return const <String, dynamic>{'type': 'string'};
    final List<String> registries = <String>[
      for (final OptionSource source in sources)
        if (source case RegistrySource(:final String key)) key else if (source is BlockSource) 'block',
    ];
    // The files of a pack come by their names, which can change without their keys.
    final Json list = <String, dynamic>{'enum': common ? offered.toList() : (offered.toList()..sort())};
    if (!complete) {
      return <String, dynamic>{
        'anyOf': <Json>[list, <String, dynamic>{'type': 'string'}],
      };
    }
    final bool snippet = sources.any((OptionSource source) => source is ResourceSource && source.type.startsWith('snippet/'));
    final List<String> spellings = <String>[
      if (!snippet) r'^\s*$',
      for (final OptionSource source in sources) ?_spellings(source, values, index),
      if (registries.isNotEmpty) '^#?(?!(?:${_judged(registries, values).join('|')}):)[^:]+:',
    ];
    // The first one speaks for all. An enum there would name every value it takes.
    return <String, dynamic>{
      'anyOf': <Json>[
        <String, dynamic>{
          'pattern': spellings.firstOrNull ?? '(?!)',
          'patternErrorMessage': _refusal(values, ids: registries.isNotEmpty),
        },
        for (final String pattern in spellings.skip(1)) <String, dynamic>{'pattern': pattern},
        list,
      ],
    };
  }

  /// The namespaces whose ids are all known.
  static Set<String> _judged(List<String> registries, SettingValues values) => <String>{
    'minecraft',
    if (registries.contains('block'))
      for (final String id in values.registries.ids('block'))
        if (values.registries.judges(id)) id.split(':').first,
  };

  /// The other ways to write a value of [source]: an id in capitals, with or without its namespace, a block with its
  /// state, a variant of a recipe, a snippet without its type.
  static String? _spellings(OptionSource source, SettingValues values, ResourceIndex index) {
    final (Iterable<String> names, String start, String end) = switch (source) {
      BlockSource() => (_vanilla(values, 'block'), '(?i)^(?:minecraft:)?', r'(?:\[.*\])?'),
      RegistrySource(:final String key, :final bool shortNames) => (
        _vanilla(values, key),
        '(?i)^(?:minecraft:)${shortNames ? '?' : ''}',
        '',
      ),
      ResourceSource(type: 'objects') => (_names(index, 'procedural'), '^procedural/', r'#\d+'),
      ResourceSource(:final String type) when type.startsWith('snippet/') => (_names(index, type), '^snippet/', ''),
      _ => (const <String>[], '', ''),
    };
    if (names.isEmpty) return null;
    return '$start(?:${names.map(RegExp.escape).join('|')})$end\$';
  }

  /// The files of [folder] without the folder and the ending.
  static Iterable<String> _names(ResourceIndex index, String folder) => (index.byType[folder] ?? const <String>[])
      .map((String file) => file.substring(folder.length + 1, file.length - '.json'.length));

  static Iterable<String> _vanilla(SettingValues values, String registry) => values.registries
      .ids(registry)
      .where((String id) => id.startsWith('minecraft:'))
      .map((String id) => id.substring('minecraft:'.length));

  String _refusal(SettingValues values, {required bool ids}) {
    final Set<String> folders = <String>{
      for (final OptionSource source in sources)
        if (source case ResourceSource(:final String type)) ...<String>['$type/', if (type == 'objects') 'procedural/'],
    };
    if (ids) {
      return folders.isEmpty
          ? 'Minecraft ${values.minecraft} does not have this id.'
          : 'The pack and Minecraft ${values.minecraft} do not have this key.';
    }
    if (sources.any((OptionSource source) => source is NoiseSource)) return 'Iris has no noise style with this name.';
    return folders.isEmpty
        ? 'Nothing in the pack has this name.'
        : 'The pack has no file with this key in ${folders.join(' or ')}.';
  }
}

/// What is the same for every pack.
class _Shared {
  final Schemas _schemas;

  /// What each list of lists.json offers.
  final SplayTreeMap<String, _ValueList> lists = SplayTreeMap<String, _ValueList>();

  /// The settings for a block and for its states, by the name of their rule.
  final SplayTreeMap<String, (String, String)> _blocks = SplayTreeMap<String, (String, String)>();
  late final Map<String, Uint8List> files;
  late final String mark = contentHash(utf8.encode(files.values.map(contentHash).join()));

  /// The definitions that are the same for every pack, and the ids that they are for.
  Registries? _known;
  Map<String, String> _common = <String, String>{};
  _Shared(this._schemas) {
    files = _build();
  }

  /// How long the lists may hold up the interface at a time.
  static const int _step = 6;

  Future<Uint8List> listed(SettingValues values, ResourceIndex index) async {
    final Registries registries = values.registries;
    if (_known != registries) {
      _known = registries;
      _common = <String, String>{};
    }
    final Map<String, String> common = _common;
    final BytesBuilder made = BytesBuilder(copy: false)..add(utf8.encode('{"\$schema":"$_draft","definitions":{'));
    final Stopwatch watch = Stopwatch()..start();
    bool first = true;
    Future<void> add(String name, String Function() write, {bool same = false}) async {
      if (watch.elapsedMilliseconds >= _step) {
        await nextTurn();
        watch.reset();
      }
      final String text = same ? common[name] ??= write() : write();
      made.add(utf8.encode('${first ? '' : ','}${jsonEncode(name)}:$text'));
      first = false;
    }

    for (final MapEntry<String, _ValueList> list in lists.entries) {
      await add(list.key, () => jsonEncode(list.value.schema(values, index)), same: list.value.common);
    }
    for (final MapEntry<String, (String, String)> rule in _blocks.entries) {
      await add(rule.key, () => jsonEncode(_states(registries, rule.value)), same: true);
    }
    made.add(utf8.encode('}}\n'));
    return made.takeBytes();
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
          final List<dynamic> options = value! as List<dynamic>;
          made[key] = <Json>[for (final Object? option in options) inner(option)];
          if (options case [_, final Json second] when Setting(second).snippet) {
            (made[key] as List<Json>)[0] = _orSnippet((made[key] as List<Json>)[0], Setting(second).resource!);
          }
        // An empty text would be the first thing that an editor offers.
        case 'default' when value == '':
          break;
        case _ when _kept.contains(key):
          made[key] = value;
      }
    }
    final Setting setting = Setting(node);
    // Neither editor shows a default on its own.
    final String description = <String>[
      setting.doc,
      if (made['default'] case final Object value when value is! Json && value is! List) 'Default: $value',
    ].where((String line) => line.isNotEmpty).join('\n');
    if (description.isNotEmpty) made['description'] = description;
    if (setting.options case final SettingOptions options) _options(made, options, lists);
    if (setting.keyOptions case final SettingOptions options) {
      final Json names = <String, dynamic>{};
      _options(names, options, lists, keys: true);
      if (names.isNotEmpty) made['propertyNames'] = names;
    }
    if (_stateRule(node) case final String rule) {
      made['allOf'] = <Json>[<String, dynamic>{r'$ref': '$lists#/definitions/$rule'}];
    }
    return made;
  }

  /// The [keys] of a map can stand for ids that this version of Minecraft no longer has.
  static const Set<String> _beside = <String>{'type', 'default', 'description'};

  /// [entry] with a text for a value that is neither an entry nor a snippet. The message of a schema also stands in
  /// for the ones about its properties, so those are in a schema of their own.
  static Json _orSnippet(Json entry, String type) => <String, dynamic>{
    for (final MapEntry<String, dynamic> fact in entry.entries)
      if (_beside.contains(fact.key)) fact.key: fact.value,
    'errorMessage': 'Takes an object or the key of a file in $type/.',
    'allOf': <Json>[
      <String, dynamic>{
        for (final MapEntry<String, dynamic> fact in entry.entries)
          if (!_beside.contains(fact.key)) fact.key: fact.value,
      },
    ],
  };

  void _options(Json made, SettingOptions options, String lists, {bool keys = false}) {
    // The values of a fixed list have a definition with a text for each.
    if (made.containsKey(r'$ref')) return;
    switch (options.sources) {
      case [ValueSource(:final List<String> values)] when !options.open:
        made['enum'] = values;
      case [ColorSource()]:
        break;
      case final List<OptionSource> sources:
        final bool checked = !keys && sources.every(_ValueList.closed);
        final String name = '${checked ? '' : 'any-'}${sources.map(_name).join('-or-')}';
        this.lists[name] = _ValueList(sources, checked: checked);
        made[r'$ref'] = '$lists#/definitions/$name';
        if (!checked && (options.resource?.startsWith('snippet/') ?? false)) made['pattern'] = '^snippet/';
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

  /// The states of every known block, for the settings [names] of a block and its states. Blocks with the same ones
  /// share a rule.
  static Json _states(Registries registries, (String, String) names) {
    final (String setting, String data) = names;
    final Map<String, (Json, List<String>)> groups = <String, (Json, List<String>)>{};
    for (final String block in registries.ids('block')) {
      final Map<String, List<String>>? states = registries.states(block);
      if (states == null || !registries.tellsStates(block)) continue;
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
      'allOf': <Json>[
        for (final (Json rule, List<String> blocks) in groups.values)
          <String, dynamic>{
            // A list here would be offered as values.
            'if': <String, dynamic>{
              'properties': <String, dynamic>{
                setting: <String, dynamic>{'pattern': '^(${blocks.join('|')})\$'},
              },
              'required': <String>[setting],
            },
            'then': <String, dynamic>{
              'properties': <String, dynamic>{data: rule},
            },
          },
      ],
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

/// Zed only reads the schemas again when its settings change, so [mark] is another one for other schemas.
void _forZed(Json file, List<Json> rules, String mark) {
  _missing(_within(_within(file, 'languages'), 'JSON'), <String, dynamic>{'tab_size': 2});
  Json owner = file;
  for (final String name in const <String>['lsp', 'json-language-server', 'settings']) {
    owner = _within(owner, name);
  }
  owner['irisSchemas'] = mark;
  _schemaRules(_within(owner, 'json'), 'schemas', rules);
}
