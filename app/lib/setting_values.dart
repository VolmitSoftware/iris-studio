import 'atlas.dart';
import 'choices.dart';
import 'image_map.dart';
import 'iris_data.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';
import 'setting_options.dart';
import 'water_config.dart';

/// The ids and names that settings can take. The ids of a connected server
/// stand in for the ones in the app data.
class SettingValues {
  final Schemas _schemas;
  final Registries Function() _load;
  late final Registries _own = _load();
  final List<NoiseStyle> noiseStyles;
  LiveCatalog? _server;
  Map<String, Choices> _ids = <String, Choices>{};
  Expando<Choices> _blocks = Expando<Choices>(), _palettes = Expando<Choices>();
  final Expando<Choices> _lists = Expando<Choices>();
  final Expando<Map<String, Choices>> _resources = Expando<Map<String, Choices>>();
  final Expando<Map<String, (Object?, Choices)>> _shared = Expando<Map<String, (Object?, Choices)>>();
  final Expando<Map<String, List<String>>> _names = Expando<Map<String, List<String>>>();
  final Expando<Json> _waters = Expando<Json>();
  SettingValues(this._schemas, this._load, this.noiseStyles);

  Registries? _served;
  Registries get registries => _served ?? _own;

  /// Lists that do not name an id of a registry stay as they are.
  set server(LiveCatalog? catalog) {
    if (catalog?.digest == _server?.digest) return;
    _server = catalog;
    _served = switch (catalog?.registries) {
      final Registries partial when partial.incomplete.isNotEmpty => partial.completed(_own),
      final Registries? whole => whole,
    };
    _ids = <String, Choices>{};
    _blocks = Expando<Choices>();
    _palettes = Expando<Choices>();
  }

  /// Iris writes the ids of items and enchantments without the default
  /// namespace in its own packs, and all others in full.
  static String _written(String key, String id) =>
      key == 'item' || key == 'enchantment' ? id.replaceFirst(RegExp('^minecraft:'), '') : id;

  /// The ids of a registry, and its tags, which start with #.
  Choices registry(
    String key, {
    bool prefixes = false,
    bool namespaces = false,
    bool shortNames = true,
    bool tags = false,
  }) {
    final Registries lists = registries;
    return _ids['$key $prefixes $namespaces $shortNames $tags'] ??= Choices(
      () => <Choice>[
        for (final String id in lists.ids(key))
          // A server names each biome that a pack generates.
          if (!id.startsWith('iris:biomes/')) Choice(_written(key, id)),
        if (tags)
          for (final String id in lists.ids('tags/$key')) Choice('#$id'),
      ],
      open: true,
      ids: true,
      source: key,
      known: (String value) {
        final String text = value.trim().toLowerCase();
        final bool tag = text.startsWith('#');
        final String id = tag ? text.substring(1) : text;
        if (tag && !tags || !shortNames && !id.contains(':')) return false;
        return _has(lists, tag ? 'tags/$key' : key, id) ||
            !tag && (prefixes || namespaces && id.endsWith(':')) && lists.begins(key, id);
      },
    );
  }

  /// Without a list nothing is unknown.
  static bool _has(Registries lists, String key, String id) => lists.ids(key).isEmpty || lists.has(key, id);

  Choices blocks(ResourceIndex index) => _blocks[index] ??= Choices(
    () => <Choice>[for (final String id in registries.ids('block')) Choice(id)],
    open: true,
    ids: true,
    source: 'block',
    known: (String value) => knowsBlock(value, index),
  );

  /// Every block that can be placed, with those of the pack first.
  Choices palette(ResourceIndex index) => _palettes[index] ??= Choices(
    () => <Choice>[...resource('blocks', index).items, ...blocks(index).items],
    open: true,
    source: 'block',
    known: (String value) => knowsBlock(value, index),
  );

  late final Choices vanillaBlocks = Choices.values(
    _own.ids('block').where((String id) => id.startsWith('minecraft:')),
    ids: true,
    source: 'block',
  );

  Choices resource(String type, ResourceIndex index) =>
      (_resources[index] ??= <String, Choices>{})[type] ??= Choices(
        () => <Choice>[
          for (final String file in index.targets(type)) Choice(referenceKey(type, file), '', file),
        ],
        source: type,
        known: (String value) => index.pack.files.containsKey(targetPath(type, value)),
      );

  /// The caves that water caves can lead on into.
  Choices _passages(ResourceIndex index) =>
      (_resources[index] ??= <String, Choices>{})['passages'] ??= Choices(
        () => <Choice>[
          for (final String file in index.passages) Choice(referenceKey('caves', file), '', file),
        ],
        source: 'caves',
        known: (String value) => index.passages.contains(targetPath('caves', value)),
      );

  late final List<String> noiseNames = <String>[for (final NoiseStyle style in noiseStyles) style.id];

  late final Choices noise = Choices(
    () => <Choice>[
      for (final NoiseStyle style in noiseStyles) Choice(style.id, '${style.family}   ·   ${style.description}'),
    ],
    source: 'noise',
  );

  Choices masks(MapBindings maps) => Choices.of(<Choice>[
    for (final Json map in maps.items)
      if (map['application'] == 'MASK' && map['key'] is String)
        Choice(map['key'] as String, 'image-maps/${map['map']}.json'),
  ]);

  /// The values the setting at a location can take. Null for free text and
  /// for a colour, which has no list.
  Choices? choicesFor(Setting node, SettingLocation at, Object? document, ResourceIndex index) {
    if (node['enum'] case final List<dynamic> numbers) {
      return _lists[numbers] ??= Choices.values(<String>[for (final Object? number in numbers) '$number']);
    }
    return _choices(node.options, node.details, at, document, index);
  }

  /// The same for the keys of a map.
  Choices? keysFor(Setting map, SettingLocation at, Object? document, ResourceIndex index) =>
      _choices(map.keyOptions, const <String, String>{}, at, document, index);

  Choices? _choices(
    SettingOptions? options,
    Map<String, String> details,
    SettingLocation at,
    Object? document,
    ResourceIndex index,
  ) {
    if (options == null || options.picker == OptionPicker.color) return null;
    Choices list(OptionSource source) => switch (source) {
      ValueSource(:final List<String> values) => _lists[source] ??= Choices.of(<Choice>[
        for (final String value in values) Choice(value, details[value] ?? ''),
      ], open: options.open),
      RegistrySource(
        :final String key,
        :final bool prefixes,
        :final bool namespaces,
        :final bool shortNames,
        :final bool tags,
      ) =>
        registry(key, prefixes: prefixes, namespaces: namespaces, shortNames: shortNames, tags: tags),
      ResourceSource(type: 'caves') when at.trail.last == 'passages' => _passages(index),
      ResourceSource(:final String type) => resource(type, index),
      LocalSource(:final String path) => _local(path, options.open, at, document, index),
      ProviderSource(:final String key) => Choices.values(_provided(key, at, document), open: true),
      BlockSource() => blocks(index),
      NoiseSource() => noise,
      ColorSource() => Choices.of(const <Choice>[]),
    };
    if (options.sources case [final OptionSource only]) return list(only);
    final List<Choices> lists = <Choices>[for (final OptionSource source in options.sources) list(source)];
    return Choices(
      () => <String, Choice>{
        for (final Choices part in lists)
          for (final Choice choice in part.items) choice.key: choice,
      }.values,
      open: options.open,
      ids: lists.every((Choices part) => part.ids),
      source: lists.map((Choices part) => part.source).toSet().join(' ').trim(),
      known: (String value) => lists.any((Choices part) => part.has(value)),
    );
  }

  /// A block of the registry or of the pack, with or without its state.
  bool knowsBlock(String value, ResourceIndex index) {
    final String block = value.split('[').first, id = block.toLowerCase();
    // The short name of a plugin's block does not say which plugin it is of.
    return _has(registries, 'block', id) ||
        index.pack.files.containsKey('blocks/$block.json') ||
        registries.incomplete.isNotEmpty && !registries.judges(id);
  }

  /// The values of each property of [block].
  Map<String, Set<String>> states(String block, Atlas atlas) {
    final String id = block.split('[').first;
    final Map<String, List<String>>? listed = registries.states(id);
    if (listed != null) {
      return <String, Set<String>>{
        for (final MapEntry<String, List<String>> entry in listed.entries) entry.key: entry.value.toSet(),
      };
    }
    final String name = id.replaceFirst(RegExp('^minecraft:'), '');
    return atlas.blocks.contains(name) ? atlas.properties(name) : <String, Set<String>>{};
  }

  Iterable<String> _provided(String key, SettingLocation at, Object? document) {
    final LiveCatalog? server = _server;
    if (server == null) return const <String>[];
    return switch (key) {
      'special-entity' => server.specialEntities,
      'terrain-transform' => server.terrainTransforms.keys,
      'terrain-transform/version' => switch (_owners(at, document).last.value) {
        {'id': final String id} => server.terrainTransforms[id] ?? const <String>[],
        _ => const <String>[],
      },
      _ => const <String>[],
    };
  }

  /// The objects around the setting at [at], from the document inwards.
  List<({Json node, Object? value})> _owners(SettingLocation at, Object? document) {
    Json node = _schemas.root(Schemas.forPath(at.file));
    Object? value = document;
    final List<({Json node, Object? value})> owners = <({Json node, Object? value})>[(node: node, value: value)];
    for (final Object? step in at.trail.take(at.trail.length - 1)) {
      node = _schemas.property(_schemas.resolve(node, value), step);
      value = Schemas.entry(value, step);
      owners.add((node: node, value: value));
    }
    return owners;
  }

  /// Names from the pack. A path starts at the closest object with its first
  /// property. With a folder it covers every file in there.
  Choices _local(String path, bool open, SettingLocation at, Object? document, ResourceIndex index) {
    if (path.endsWith('hydrology.fluids[].name')) return _fluids(at, document, index);
    if (path == 'imageMaps[].key') return masks(MapBindings(objectOrEmpty(document)));
    final int slash = path.indexOf('/');
    final List<String> steps = path.substring(slash + 1).split('.');
    Choices names(Iterable<String> Function() build) =>
        Choices(() => build().toSet().map(Choice.new), open: open);
    if (slash < 0) return names(() => _around(steps, at, document, index));
    final String folder = path.substring(0, slash);
    final Map<String, (Object?, Choices)> shared = _shared[index] ??= <String, (Object?, Choices)>{};
    if (shared[path] case (final Object? open, final Choices known) when identical(open, document)) return known;
    final Choices found = names(() => <String>[
      for (final String file in index.targets(folder))
        ...file == at.file ? _named(_schemas.root(folder), document, steps) : _inFile(index.pack, file, path, steps),
    ]);
    shared[path] = (document, found);
    return found;
  }

  Iterable<String> _around(List<String> steps, SettingLocation at, Object? document, ResourceIndex index) {
    final String first = steps.first.replaceFirst('[]', '');
    final List<({Json node, Object? value})> owners = _owners(at, document);
    for (final ({Json node, Object? value}) owner in owners.reversed) {
      if (owner.value case final Json object when object.containsKey(first)) return _named(owner.node, object, steps);
    }
    final Json root = owners.first.node;
    if (_schemas.property(_schemas.resolve(root, document), first).isNotEmpty) return _named(root, document, steps);
    // A snippet on its own is part of the dimension of the pack.
    return _inFile(index.pack, index.pack.dimension, steps.join('.'), steps);
  }

  Iterable<String> _inFile(Pack pack, String file, String path, List<String> steps) {
    final Object? bytes = pack.files[file];
    if (bytes == null) return const <String>[];
    return (_names[bytes] ??= <String, List<String>>{})[path] ??= () {
      try {
        return _named(_schemas.root(Schemas.forPath(file)), pack.read(file), steps).toList();
      } on FormatException {
        return const <String>[];
      }
    }();
  }

  /// What a document leaves out has the default of the setting.
  Iterable<String> _named(Json node, Object? value, List<String> steps) sync* {
    if (steps.isEmpty) {
      if (value is String && value.isNotEmpty) yield value;
      return;
    }
    final String key = steps.first.replaceFirst('[]', '');
    final List<String> rest = steps.sublist(1);
    final Json child = _schemas.property(_schemas.resolve(node, value), key);
    if (child.isEmpty) return;
    final Object? next = value is Json && value.containsKey(key) ? value[key] : _schemas.resolve(child)['default'];
    if (key == steps.first) {
      yield* _named(child, next, rest);
    } else if (next is List) {
      final Json item = _schemas.property(_schemas.resolve(child, next), 0);
      for (final Object? entry in next) {
        yield* _named(item, entry, rest);
      }
    }
  }

  /// The water of the pack's dimension. Null when the file cannot be read.
  Json? hydrology(ResourceIndex index) {
    try {
      return _waters[index] ??= objectOrEmpty(index.pack.read(index.pack.dimension)['hydrology']);
    } on FormatException {
      return null;
    }
  }

  /// A seam only lines the edge of another fluid, so no water is made of it,
  /// and it has no seam of its own.
  Choices _fluids(SettingLocation at, Object? document, ResourceIndex index) {
    final bool seam = at.trail.last == 'seam';
    final Set<String>? shared = seam ? null : index.sharedFluids(at.file);
    if (shared != null) return Choices.values(shared);
    final Json? hydro = Schemas.forPath(at.file) == 'dimensions'
        ? objectOrEmpty(objectOrEmpty(document)['hydrology'])
        : hydrology(index);
    if (hydro == null) return Choices.of(const <Choice>[]);
    final Object? owner = _owners(at, document).last.value;
    final Set<String> active = activeFluids(hydro);
    return Choices.of(<Choice>[
      for (final Json row in waterRows(hydro, 'fluids'))
        if (row['name'] ?? IrisFluidProfile.name case final String name)
          if (seam ? row['seam'] == null && (owner is! Json || name != (owner['name'] ?? IrisFluidProfile.name)) : active.contains(name))
            Choice(name, row['seam'] == null ? '' : 'Seam · ${row["seam"]}'),
    ]);
  }
}
