part of 'resources.dart';

typedef SettingLocation = ({String file, List<dynamic> trail});

/// A block that a file places, with the states next to it.
typedef _PlacedBlock = ({String block, Json? data, List<dynamic> trail});

typedef _Finding = ({String text, SettingLocation at});

/// Everything one file says on its own. It never depends on other files, so
/// it stays valid for as long as the bytes do.
class ResourceFacts {
  final Map<String, SettingLocation> locations = <String, SettingLocation>{};
  final List<Link> links = <Link>[];
  final List<String> issues = <String>[];

  /// What Iris reads and does something else with than the pack says.
  final List<String> observations = <String>[];

  /// Those of [observations] that Iris refuses where a layout uses this file.
  final List<String> unplanned = <String>[];
  final Set<String> blocks = <String>{};

  /// The keys that Iris passes over.
  final Set<String> unrecognized = <String>{};
  final List<_PlacedBlock> _placed = <_PlacedBlock>[];
  Registries? _checked;
  List<_Finding> _unlisted = const <_Finding>[];

  /// Checks of the pack layout, apart from the schema.
  final List<String> setup = <String>[], design = <String>[];
  Json? waterPolicy;
  Set<String>? fillingFluids;

  /// Whether this is a cave with a tunnel or a cavern.
  bool passages = false;

  /// What Iris plans when this is a structure, such as a town.
  String? plan;

  /// What a file with the doors of an object lists.
  DoorFile? doors;

  /// The name for people. Few types have one.
  String? name;

  /// Whether this is a recipe that Iris treats as a tree.
  bool tree = false;

  /// How many objects this makes when it is a recipe.
  int variants = 0;

  /// The objects and recipes that this places as trees.
  final Set<String> grown = <String>{};
  /// Whether this is a region with land from another dimension.
  bool land = false;
  // These are set for a dimension only.
  final List<String> _withoutLand = <String>[];
  Json? _height, _water;
  MapBindings? _bindings;
  final Set<(String, int)> _disabled = <(String, int)>{};

  /// Whether a list of findings has to look at this file, apart from
  /// [_unlistedIn].
  bool get _flagged =>
      _height != null ||
      issues.isNotEmpty ||
      observations.isNotEmpty ||
      unrecognized.isNotEmpty ||
      setup.isNotEmpty ||
      design.isNotEmpty ||
      links.any(_named);

  /// Whether the setting of [link] takes a file or a name of the pack.
  static bool _named(Link link) => link.optional && link.type != 'blocks';

  /// The placed blocks and states that [registries] does not list.
  List<_Finding> _unlistedIn(Registries registries, String path) {
    if (identical(_checked, registries)) return _unlisted;
    _checked = registries;
    return _unlisted = <_Finding>[
      for (final _PlacedBlock placed in _placed)
        if (registries.judges(placed.block)) ..._problems(registries, path, placed),
    ];
  }

  static Iterable<_Finding> _problems(Registries registries, String path, _PlacedBlock placed) sync* {
    final (:String block, :Json? data, :List<dynamic> trail) = placed;
    _Finding warn(String text, List<dynamic> steps) => (
      text: '$path  /  ${trailLabel(trail)}   $text',
      at: (file: path, trail: <dynamic>[...trail, ...steps]),
    );
    final Map<String, List<String>>? states = registries.states(block.split('[').first);
    if (states == null) {
      yield warn('$block is outside the block catalog', <dynamic>['block']);
      return;
    }
    if (!registries.tellsStates(block)) return;
    final String name = block.split('[').first.replaceFirst(RegExp('^minecraft:'), '');
    for (final MapEntry<String, String> entry in blockStates(block, data).entries) {
      if (states[entry.key]?.contains(entry.value) ?? false) continue;
      yield warn(
        '$name has no listed state ${entry.key}=${entry.value}',
        data?.containsKey(entry.key) ?? false ? <dynamic>['data', entry.key] : <dynamic>['block'],
      );
    }
  }
}

/// Default settings can refer to a tier or group that the draft has never
/// written. Stop at the first editable parent.
List<dynamic> _written(Json document, List<dynamic> trail) {
  final List<dynamic> found = <dynamic>[];
  Object? cursor = document;
  for (final Object? key in trail) {
    if (cursor is! Json && !(cursor is List<dynamic> && key is int && key < cursor.length)) break;
    found.add(key);
    cursor = Schemas.entry(cursor, key);
  }
  return found;
}

// A file in one of these folders has to be readable.
const Set<String> _required = <String>{
  'dimensions', 'regions', 'biomes', 'generators', 'spawners', 'entities',
  'caves', 'structures', 'objects', 'doors', 'loot', 'procedural', //
};

extension on PackInspector {
  ResourceFacts _read(String path, Uint8List bytes, String type) {
    final ResourceFacts facts = ResourceFacts();
    final String folder = path.split('/').first;
    dynamic doc;
    try {
      doc = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (error) {
      if (_required.contains(folder)) facts.setup.add('Cannot read $path');
      if (_hasSchema(path, type)) {
        facts.issues.add('$path  •  ${error.message}');
      }
      return facts;
    }
    search.add(bytes, doc);
    if (doc is Json) {
      _layout(path, folder, doc, facts);
    } else if (_required.contains(folder)) {
      facts.setup.add('Cannot read $path');
    }
    if (_hasSchema(path, type)) _validate(path, type, doc, facts);
    return facts;
  }

  void _layout(String path, String folder, Json doc, ResourceFacts facts) {
    bool empty(String key) => switch (doc[key]) {
      final List list => list.isEmpty,
      _ => true,
    };
    switch (folder) {
      case 'dimensions':
        if (empty('regions')) facts.setup.add('$path needs a region');
        facts._withoutLand.addAll(withoutLand(doc));
        facts._height = <String, dynamic>{
          for (final String key in const <String>[
            'dimensionHeight', 'logicalHeight', 'fluidHeight', //
          ])
            if (doc.containsKey(key)) key: doc[key],
        };
        if (doc['imageMaps'] is List) {
          facts._bindings = MapBindings(<String, dynamic>{
            'imageMaps': doc['imageMaps'],
            'worldBoundary': doc['worldBoundary'],
          });
        }
        for (final (String key, bool enabled) in const <(String, bool)>[
          ('carving', IrisDimensionCarvingEntry.enabled),
          ('subterrainFeatures', IrisSubterrainFeature.enabled),
        ]) {
          if (doc[key] case final List list) {
            for (final (int i, item) in list.indexed) {
              if (item is Json && !flagOr(item['enabled'], enabled)) {
                facts._disabled.add((key, i));
              }
            }
          }
        }
      case 'structures':
        if (doc['layout'] is! Json) facts.setup.add('$path has no layout');
      case 'doors':
        facts.doors = DoorFile(doc);
      case 'regions':
        facts.land = doc.containsKey('land');
        if (empty('landBiomes') && !facts.land) facts.setup.add('$path needs land biomes');
        for (final (List<Object> trail, String text) in landProblems(doc)) {
          final String issue = '$path  /  ${trailLabel(trail)}   $text';
          facts.issues.add(issue);
          facts.locations[issue] = (file: path, trail: trail);
        }
      case 'biomes':
        if (!doc.containsKey('objects') &&
            !doc.containsKey('proceduralObjects') &&
            !doc.containsKey('decorators')) {
          facts.design.add('$path has no vegetation');
        }
    }
  }

  void _validate(String path, String type, dynamic doc, ResourceFacts facts) {
    final Json schema = schemas.root(type, doc);
    final List<dynamic> trace = <dynamic>[];
    late final Set<String> refused = <String>{
      for (final SettingLocation at in facts.locations.values) trailLabel(at.trail),
    };
    String? report(List<String> list, String text) {
      // The checks of the water say more about their settings.
      if (refused.contains(trailLabel(trace))) return null;
      final String issue = '$path  /  ${trailLabel(trace)}   $text';
      list.add(issue);
      facts.locations[issue] = (file: path, trail: List.of(trace));
      return issue;
    }

    /// Whether Iris takes the setting at the end of [trace], in [object], for a noise style.
    bool styled(Map<dynamic, dynamic> object) {
      final String holder = trace.reversed.skip(1).whereType<String>().firstOrNull ?? '';
      if (holder == 'styleReplacers') return trace.last == 'find';
      return trace.last == 'style' && holder != 'corridors' && object.keys.every(schemas.styleKeys.contains);
    }

    /// Iris wants its noise styles also where it reads nothing else.
    void unread(Object? value, {bool style = false}) {
      if (value is String && style && !value.startsWith('snippet/') && !schemas.values.noiseNames.contains(value)) {
        report(facts.issues, 'Unknown noise style “$value”');
      } else if (value is Map<dynamic, dynamic>) {
        value.forEach((dynamic key, dynamic item) {
          trace.add(key);
          unread(item, style: styled(value));
          trace.removeLast();
        });
      } else if (value is List<dynamic>) {
        for (final (int i, Object? item) in value.indexed) {
          trace.add(i);
          unread(item);
          trace.removeLast();
        }
      }
    }

    /// [around] is what Iris refuses in the object of [value], [within] in every object from there on.
    void scan(Object? value, Json raw, {_Strict around = _Strict.no, _Strict within = _Strict.no, _Strict? own}) {
      final Setting node = schemas.resolve(raw, value);
      final _Form form = _forms[node] ??= _Form(schemas, node);
      if (form.numbers case final List<dynamic> numbers when !numbers.contains(value)) {
        report(around.some.contains(trace.last) ? facts.issues : facts.observations, 'must be one of ${numbers.join(", ")}');
        return;
      }
      if (value is String) {
        if (form.blocks) facts.blocks.add(value);
        for (final (:String type, :bool optional) in form.links) {
          final String? file = targetPath(type, value);
          if (file != null && trace.isNotEmpty) {
            facts.links.add(Link(path, file, type, value, List.of(trace), optional: optional));
          }
        }
        if (form.values case final Set<String> values when !values.contains(value)) {
          final String? issue = report(
            form.refused || around.values ? facts.issues : facts.observations,
            form.noise ? 'Unknown noise style “$value”' : 'Unknown value “$value”',
          );
          if (around.part && issue != null) facts.unplanned.add(issue);
        }
      } else if (value is Map<dynamic, dynamic>) {
        if (value case {'trees': [_, ...], 'place': final List<dynamic> keys}) {
          for (final String key in keys.whereType<String>()) {
            if (targetPath('objects', key) case final String file) facts.grown.add(file);
          }
        }
        if (value['block'] case final String block when block.contains(':')) {
          final Object? data = value['data'];
          facts._placed.add((block: block, data: data is Json ? data : null, trail: List.of(trace)));
        }
        final _Strict here = (own ?? form.strict) + within;
        value.forEach((dynamic key, dynamic item) {
          final Json? child = form.child(key as String);
          trace.add(key);
          if (child != null) {
            scan(item, child, around: here, within: here.inside ? here : within);
          } else {
            unread(item, style: styled(value));
            if (form.owner == null || key == r'$schema') {
              // Any key goes here.
            } else if (here.keys) {
              report(facts.issues, 'Unknown key “$key”, which Iris refuses');
            } else if (form.likely(key) case final String meant) {
              report(facts.observations, 'Unknown key “$key”, perhaps “$meant”');
            } else {
              facts.unrecognized.add('${form.owner}/$key');
            }
          }
          trace.removeLast();
        });
      } else if (value is List<dynamic>) {
        final Json? child = form.item;
        if (child == null) return unread(value);
        for (int i = 0; i < value.length; i++) {
          trace.add(i);
          scan(value[i], child, around: around, within: within, own: own);
          trace.removeLast();
        }
      } else if (value is num && (value < form.minimum || value > form.maximum)) {
        report(
          around.numbers || around.some.contains(trace.lastOrNull) ? facts.issues : facts.observations,
          value < form.minimum ? '$value is below the minimum of ${plain(form.minimum)}' : '$value is above the maximum of ${plain(form.maximum)}',
        );
      }
    }

    try {
      if (doc is! Json && schema.isNotEmpty && schema['type'] != 'array') {
        facts.issues.add('$path must contain a JSON object');
      }
      if (doc is Json && (type == 'loot' || type == 'spawners')) {
        for (final (:List<Object> trail, :String text) in populationErrors(type, doc)) {
          trace.addAll(trail);
          report(type == 'loot' ? facts.issues : facts.observations, text);
          trace.clear();
        }
      }
      if (doc is Json && type == 'caves') {
        facts.passages = doc['tunnel'] != null || doc['cavern'] != null;
      }
      if (doc case {'layout': final Json layout} when type == 'structures') {
        facts.plan = layout.keys.where(PackKind.plans.containsKey).firstOrNull ?? '';
      }
      if (doc is Json && type == 'procedural') {
        facts
          ..tree = doc['rootRole'] is String
          ..variants = Recipe.variantsOf(doc);
      }
      if (doc is Json) {
        if (doc[nameSettings[type]] case final String name when name.trim().isNotEmpty) facts.name = name.trim();
      }
      if (doc is Json && const <String>{'dimensions', 'regions', 'biomes'}.contains(type)) {
        if (doc['hydrologyPolicy'] case final Json policy) {
          facts.waterPolicy = policy;
        }
      }
      if (doc is Json && type == 'dimensions') {
        final Json hydro = objectOrEmpty(doc['hydrology']);
        if (doc.containsKey('hydrology') && doc['hydrology'] is! Json) {
          final String issue = '$path  /  hydrology must be an object.';
          facts.issues.add(issue);
          facts.locations[issue] = (file: path, trail: <dynamic>['hydrology']);
        }
        if (flagOr(hydro['enabled'], IrisHydrology.enabled)) {
          facts._water = hydro;
          facts.fillingFluids = activeFluids(hydro);
          for (final WaterProblem issue in waterProblems(hydro, objectOrEmpty(doc['hydrologyPolicy']))) {
            final String detail = '$path  /  ${trailLabel(issue.trail)}   ${issue.message}';
            facts.issues.add(detail);
            facts.locations[detail] = (file: path, trail: _written(doc, issue.trail));
          }
        }
      }
      scan(doc, schema, own: _Strict.of(schemas.definitionOf(type), snippet: type.startsWith('snippet/')));
    } on FormatException catch (error) {
      facts.issues.add('$path  •  ${error.message}');
    }
  }
}

/// What makes Iris refuse an object of a pack: a number outside its range, an unknown key or value, and the same [inside] it.
class _Strict {
  final bool numbers, keys, values, inside;

  /// The only settings whose numbers Iris refuses, and not in a snippet. It corrects the others.
  final Set<String> some;

  /// Whether Iris refuses unknown values only in the parts of a layout.
  final bool part;
  const _Strict({
    this.numbers = false, this.keys = false, this.values = false, this.inside = false, this.part = false, this.some = const <String>{}, //
  });
  static const _Strict no = _Strict();

  // CaveBounds, PackTerrain3DValidator and WeightedReferenceAdapter of Iris read every key. Its RecipeLimits and
  // PackLayoutValidator go by the package of a class, which its definition names.
  static final RegExp _keys = RegExp(r'(^caves|-cave-cave\w+|-iristerrain3d|-iris(biome|region)entry)$'),
      _numbers = RegExp(
        r'(^(loot|procedural|structures)|-procedural-(built|part)-\w+|-structure-(layout|placement)-\w+|-iris(enchantment|headroom|lootreference|nativestructure|wallband))$',
      ),
      // Iris reads any other unknown value as if it was not there.
      _values = RegExp(
        r'(^(caves|image-maps)|-structure-(layout|placement)-\w+|-cavepillarform|'
        r'-iris(biomecustomspawn|hydrologybed|hydrologymeander|imagemapbinding|imagemapmask|jigsawconfiguration|landmark|lootreference|seainlets))$',
      ),
      _parts = RegExp(r'-procedural-(built-\w+|part-proceduraldecoration)$');
  static const Map<String, Set<String>> _some = <String, Set<String>>{
    'dimensions': <String>{
      'allObjectScaleFactor', 'objectSurfaceSupportBuffer', //
      'terrainSamplingStep', 'biomeBoundsSamplingStep', 'caveDensitySamplingStep',
    },
    'irishydrologydelta': <String>{'channels'},
    'irisloot': <String>{'rarity', 'minAmount', 'maxAmount'},
    'irisobjectplacement': <String>{'separation', 'surfaceSupportDepth'},
  };

  /// [name] is a definition of the schema, or a folder of files.
  factory _Strict.of(String name, {bool snippet = false}) {
    final bool keys = _keys.hasMatch(name);
    return _Strict(
      numbers: keys || _numbers.hasMatch(name),
      keys: keys,
      values: _values.hasMatch(name),
      inside: name.endsWith('-iristerrain3d'),
      part: _parts.hasMatch(name),
      some: snippet ? const <String>{} : _some[name.split('-').last] ?? const <String>{},
    );
  }

  _Strict operator +(_Strict other) => identical(other, no)
      ? this
      : _Strict(
          numbers: numbers || other.numbers,
          keys: keys || other.keys,
          values: values,
          inside: inside || other.inside,
          part: part,
          some: some,
        );
}

/// What the checks ask of one form of a setting. A pack repeats the same few
/// thousand forms in a hundred thousand values.
class _Form {
  final Schemas _schemas;
  final Setting _node;
  final List<dynamic>? numbers;
  final num minimum, maximum;

  /// The object whose known keys are all listed.
  final String? owner;

  /// Whether the text can be a block.
  final bool blocks;

  /// The folders the text can name a file of.
  final List<({String type, bool optional})> links;

  /// Null when any text will do.
  final Set<String>? values;

  /// Whether [values] are noise styles.
  final bool noise;

  /// Whether Iris refuses a value that is not one of [values] wherever it stands.
  final bool refused;
  static final RegExp _refused = RegExp(r'-(cavehost-mode|irischanneledge)$');
  final _Strict strict;
  final Map<String, Json?> _children = <String, Json?>{};
  late final Json? item = _child(0);

  factory _Form(Schemas schemas, Setting node) {
    final SettingOptions? options = node.options;
    final List<OptionSource> sources = options?.sources ?? const <OptionSource>[];
    final List<String> folders = <String>[
      for (final OptionSource source in sources)
        if (source case ResourceSource(:final String type) when type != 'blocks') type,
    ];
    // A dimension decides what the values of an image map refer to.
    final bool single = folders.length < 2;
    final bool blocks = single && (options?.blocks ?? false);
    return _Form._(
      schemas,
      node,
      noise: options?.picker == OptionPicker.noise,
      refused: options?.picker == OptionPicker.noise || _refused.hasMatch(node.definition ?? ''),
      strict: switch (node.definition) {
        final String name => _Strict.of(name),
        null => _Strict.no,
      },
      numbers: node['enum'] as List<dynamic>?,
      minimum: node['minimum'] as num? ?? -double.infinity,
      maximum: node['maximum'] as num? ?? double.infinity,
      owner: node['properties'] == null ? null : '${node.definition?.split("-").last}',
      blocks: blocks,
      links: <({String type, bool optional})>[
        if (blocks) (type: 'blocks', optional: true),
        if (single)
          for (final String type in folders) (type: type, optional: sources.length > 1),
      ],
      values: switch (options) {
        SettingOptions(open: false, sources: [ValueSource(:final List<String> values)]) => values.toSet(),
        SettingOptions(picker: OptionPicker.noise) => schemas.values.noiseNames.toSet(),
        _ => null,
      },
    );
  }

  _Form._(
    this._schemas,
    this._node, {
    required this.numbers,
    required this.minimum,
    required this.maximum,
    required this.owner,
    required this.blocks,
    required this.links,
    required this.values,
    required this.noise,
    required this.refused,
    required this.strict,
  });

  /// The setting that [key] seems to mean.
  String? likely(String key) => closestName(key, objectOrEmpty(_node['properties']).keys);

  /// The setting of [key], or null for an unknown one.
  Json? child(String key) => _children.putIfAbsent(key, () => _child(key));

  Json? _child(Object key) {
    final Json child = _schemas.property(_node, key);
    return child.isEmpty ? null : child;
  }
}
