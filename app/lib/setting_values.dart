import 'atlas.dart';
import 'choices.dart';
import 'image_map.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_release.dart' show minecraftVersion;
import 'iris_values.dart';
import 'mod_content.dart';
import 'pack.dart';
import 'pack_kinds.dart' show keyTitle;
import 'recipes.dart' show Recipe;
import 'resources.dart';
import 'schema.dart';
import 'setting_options.dart';
import 'site_ground.dart' show keptGround;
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
  final Expando<Choices> _tunnels = Expando<Choices>();
  final Expando<Map<(String, bool), Choices>> _resources = Expando<Map<(String, bool), Choices>>();
  final Expando<Map<String, (Object?, Choices)>> _shared = Expando<Map<String, (Object?, Choices)>>();
  final Expando<Map<String, List<String>>> _names = Expando<Map<String, List<String>>>();
  final Expando<List<String>> _themeable = Expando<List<String>>();
  final Expando<Json> _waters = Expando<Json>();
  SettingValues(this._schemas, this._load, this.noiseStyles);

  Registries? _served;
  Registries get registries => _served ?? _own;

  /// The version whose ids are listed.
  String get minecraft => _server?.minecraft ?? minecraftVersion;

  /// Lists that do not name an id of a registry stay as they are.
  set server(LiveCatalog? catalog) {
    if (catalog?.digest == _server?.digest) return;
    _server = catalog;
    _gather();
  }

  List<ModContent> _mods = const <ModContent>[];

  /// The mods of the project, whose ids are offered with a server and without one.
  set mods(List<ModContent> mods) {
    if (identical(mods, _mods)) return;
    _mods = mods;
    _gather();
  }

  void _gather() {
    final Registries? base = switch (_server?.registries) {
      final Registries partial when partial.incomplete.isNotEmpty => partial.completed(_own),
      final Registries? whole => whole,
    };
    _served = _mods.isEmpty
        ? base
        : (base ?? _own).joined(<({Map<String, Map<String, List<String>>> blocks, Map<String, Iterable<String>> ids})>[
            for (final ModContent mod in _mods)
              (
                blocks: mod.blocks,
                ids: <String, Iterable<String>>{
                  'item': mod.items,
                  'entity_type': mod.entities,
                  'worldgen/biome': mod.land.biomes.keys,
                  'worldgen/placed_feature': mod.land.features.keys,
                  'worldgen/structure': mod.land.structures.keys,
                },
              ),
          ]);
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

  /// The files of [type], without the snippets that hold several entries when [lists] is off.
  Choices resource(String type, ResourceIndex index, {bool lists = true}) {
    bool fits(String file) => lists || !holdsEntries(index.pack.files[file]!);
    return (_resources[index] ??= <(String, bool), Choices>{})[(type, lists)] ??= Choices(
      () => index.choicesOf(index.targets(type).where(fits), type: type),
      source: type,
      known: (String value) => switch (targetPath(type, value)) {
        final String file => index.pack.files.containsKey(file) && fits(file),
        null => false,
      },
    );
  }

  /// What [source] offers every file of the pack. Names that a file defines for itself are not in it.
  Iterable<String> offered(OptionSource source, ResourceIndex index) => switch (source) {
    ValueSource(:final List<String> values) => values,
    RegistrySource(:final String key, :final bool tags) => _keys(registry(key, tags: tags)),
    ResourceSource(:final String type) => _keys(resource(type, index)),
    BlockSource() => _keys(blocks(index)),
    NoiseSource() => noiseNames,
    ProviderSource(key: 'special-entity') => _server?.specialEntities ?? const <String>[],
    ProviderSource(key: 'terrain-transform') => _server?.terrainTransforms.keys ?? const <String>[],
    LocalSource(:final String path) when path.contains('/') => <String>{
      for (final String file in index.targets(path.split('/').first))
        ..._inFile(index.pack, file, path, path.split('/').last.split('.')),
    },
    ProviderSource() || LocalSource() || ColorSource() => const <String>[],
  };

  static Iterable<String> _keys(Choices choices) => choices.items.map((Choice choice) => choice.key);

  /// Whether the setting is in a list that takes files with several entries.
  bool _inEntries(SettingLocation at, Object? document) {
    if (at.trail.lastOrNull is! int) return false;
    final Json list = _schemas.at(Schemas.forPath(at.file), document, at.trail.sublist(0, at.trail.length - 1));
    return _schemas.forms(list).any((Setting form) => form.takesLists);
  }

  /// The caves that water caves can lead on into.
  Choices _passages(ResourceIndex index) => _tunnels[index] ??= Choices(
    () => index.choicesOf(index.passages),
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
        Choice(map['key'] as String, keyTitle('image-maps/${map['map']}.json')),
  ]);

  /// The values the setting at a location can take. Null for free text and
  /// for a colour, which has no list.
  Choices? choicesFor(Setting node, SettingLocation at, Object? document, ResourceIndex index) {
    if (node['enum'] case final List<dynamic> numbers) {
      return _lists[numbers] ??= Choices.values(<String>[for (final Object? number in numbers) '$number']);
    }
    if (at.trail case ['layout', 'themes', int(), 'materials', int(), 'role'] when at.file.startsWith('structures/')) {
      return _paintedRoles(at.file, objectOrEmpty(document), index);
    }
    if (at.trail case ['layout', 'dungeon', 'overgrowth', int(), 'on', int()]) return _drawnRoles;
    if (at.trail case ['layout', 'compound', 'ground']) return _shapedGrounds ??= _choices(node.options, node.details, at, document, index)?.without(keptGround);
    return _choices(node.options, node.details, at, document, index);
  }

  /// The grounds of a compound, which cannot leave the land as it is.
  Choices? _shapedGrounds;

  /// What Iris draws in a dungeon.
  late final Choices _drawnRoles = Choices.values(<String>[
    for (final LayoutRoles drawn in layoutRoles)
      if (drawn.setting == 'dungeon') ...drawn.roles,
  ]);

  /// Whether the setting at [at] takes nothing outside its lists, and [value] is not in them.
  bool refuses(String value, SettingLocation at, Object? document, ResourceIndex index) {
    final Setting setting = _schemas.resolve(_schemas.at(Schemas.forPath(at.file), document, at.trail), value);
    return !(setting.options?.open ?? true) && !(choicesFor(setting, at, document, index)?.has(value) ?? true);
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
      ResourceSource(:final String type) =>
        resource(type, index, lists: !type.startsWith('snippet/') || _inEntries(at, document)),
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
  Map<String, Set<String>> states(String block) => <String, Set<String>>{
    for (final MapEntry<String, List<String>> entry
        in (registries.states(block.split('[').first) ?? const <String, List<String>>{}).entries)
      entry.key: entry.value.toSet(),
  };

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
    Json node = _schemas.root(Schemas.forPath(at.file), document);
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
        Choices(() => build().toSet().where((String name) => name.isNotEmpty).map(Choice.new), open: open);
    if (path == 'materials[].role') return _roles(names(() => _around(steps, at, document, index)), document);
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

  /// Built parts paint with roles of their own, with materials for them or not.
  Choices _roles(Choices own, Object? document) {
    late final Recipe recipe = Recipe(objectOrEmpty(document));
    return Choices(
      () => <String>{for (final Choice role in own.items) role.key, ...recipe.builtRoles}.map(Choice.new),
      known: (String role) => own.has(role) || recipe.isBuildRole(role),
    );
  }

  /// The roles that something in the layout of a structure paints with: the
  /// layout itself, then the recipes it places. Null when nothing does.
  Choices? _paintedRoles(String file, Json structure, ResourceIndex index) {
    final Set<String> roles = <String>{
      for (final LayoutRoles painted in layoutRoles)
        if (_layoutSetting(painted.setting, structure) case final Object setting when setting is! List || setting.isNotEmpty)
          for (final String role in painted.roles) setting is String ? '$setting$role' : role,
      for (final Link link in index.uses[file] ?? const <Link>[])
        if (link.to.startsWith('procedural/')) ..._recipeRoles(index.pack, link.to),
    };
    return roles.isEmpty ? null : Choices(() => roles.map(Choice.new), open: true, known: (_) => true);
  }

  /// A setting of the layout, or its default when what it belongs to is there.
  Object? _layoutSetting(String path, Json structure) {
    Json node = _schemas.at('structures', structure, const <String>['layout']);
    Object? value = structure['layout'];
    for (final String step in path.split('.')) {
      final Json setting = _schemas.property(_schemas.resolve(node, value), step);
      value = Schemas.entry(value, step) ?? _schemas.resolve(setting)['default'];
      if (value == null) return null;
      node = setting;
    }
    return value;
  }

  /// The roles a theme can replace in a recipe.
  List<String> _recipeRoles(Pack pack, String file) {
    final Object? bytes = pack.files[file];
    if (bytes == null) return const <String>[];
    return _themeable[bytes] ??= () {
      try {
        final Recipe recipe = Recipe(pack.read(file));
        return <String>{
          for (final Json material in recipe.materials.whereType<Json>())
            switch (material['takes']) {
              final String other when other.trim().isNotEmpty => other,
              _ => '${material['role'] ?? ProceduralMaterial.role}',
            },
          for (final Object? decoration in recipe.decorations)
            if (decoration case {'takes': final String role} when role.trim().isNotEmpty) role,
          ...recipe.builtRoles,
        }.toList();
      } on FormatException {
        return const <String>[];
      }
    }();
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
