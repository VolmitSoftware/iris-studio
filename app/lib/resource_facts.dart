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
  final List<String> observations = <String>[];
  final Set<String> blocks = <String>{};
  final Set<String> unrecognized = <String>{};
  final List<_PlacedBlock> _placed = <_PlacedBlock>[];
  Registries? _checked;
  List<_Finding> _unlisted = const <_Finding>[];

  /// Checks of the pack layout, apart from the schema.
  final List<String> setup = <String>[], design = <String>[];
  Json? waterPolicy;
  Set<String>? fillingFluids;
  // These are set for a dimension only.
  Json? _height, _water;
  MapBindings? _bindings;
  final Set<(String, int)> _disabled = <(String, int)>{};

  /// Whether a list of findings has to look at this file.
  bool get _flagged =>
      _height != null ||
      issues.isNotEmpty ||
      observations.isNotEmpty ||
      _placed.isNotEmpty ||
      unrecognized.isNotEmpty ||
      setup.isNotEmpty ||
      design.isNotEmpty;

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
      text: '$path  /  ${trail.join(" › ")}   $text',
      at: (file: path, trail: <dynamic>[...trail, ...steps]),
    );
    final Map<String, List<String>>? states = registries.states(block.split('[').first);
    if (states == null) {
      yield warn('$block is outside the block catalog', <dynamic>['block']);
      return;
    }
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
  'caves', 'structures', 'jigsaw-pools', 'jigsaw-pieces', 'objects', 'loot',
  'procedural', //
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
      case 'regions':
        if (empty('landBiomes')) facts.setup.add('$path needs land biomes');
      case 'biomes':
        if (!doc.containsKey('objects') &&
            !doc.containsKey('proceduralObjects') &&
            !doc.containsKey('decorators')) {
          facts.design.add('$path has no vegetation');
        }
    }
  }

  void _validate(String path, String type, dynamic doc, ResourceFacts facts) {
    final Json schema = schemas.root(type);
    final List<dynamic> trace = <dynamic>[];
    String location() => '$path  /  ${trace.join(" › ")}';
    void scan(dynamic value, Json raw) {
      if (raw.isEmpty) {
        if (value is Map) {
          for (final MapEntry<dynamic, dynamic> entry in value.entries) {
            trace.add(entry.key);
            scan(entry.value, const <String, dynamic>{});
            trace.removeLast();
          }
        } else if (value is List) {
          for (final (int i, item) in value.indexed) {
            trace.add(i);
            scan(item, const <String, dynamic>{});
            trace.removeLast();
          }
        }
        return;
      }
      final Setting node = schemas.resolve(raw, value);
      // Iris rejects a number between the listed ones, even inside the range.
      if (node['enum'] case final List<dynamic> numbers when !numbers.contains(value)) {
        final String issue = '${location()} must be one of ${numbers.join(", ")}';
        facts.issues.add(issue);
        facts.locations[issue] = (file: path, trail: List.of(trace));
        return;
      }
      if (value is Json) {
        if (value['block'] case final String block when block.contains(':')) {
          final Object? data = value['data'];
          facts._placed.add((block: block, data: data is Json ? data : null, trail: List.of(trace)));
        }
        for (final MapEntry<String, dynamic> entry in value.entries) {
          trace.add(entry.key);
          final Json child = schemas.property(node, entry.key);
          if (child.isEmpty &&
              node['properties'] != null &&
              entry.key != r'$schema') {
            facts.unrecognized.add(
              '${node.definition?.split("-").last}/${entry.key}',
            );
          }
          scan(entry.value, child);
          trace.removeLast();
        }
      } else if (value is List) {
        final Json item = schemas.property(node, 0);
        for (final (int i, entry) in value.indexed) {
          trace.add(i);
          scan(entry, item);
          trace.removeLast();
        }
      } else if (value is String) {
        final List<OptionSource> sources = node.options?.sources ?? const <OptionSource>[];
        void link(String type, {bool optional = false}) {
          final String? file = targetPath(type, value);
          if (file != null && trace.isNotEmpty) {
            facts.links.add(Link(path, file, type, value, List.of(trace), optional: optional));
          }
        }

        final Iterable<ResourceSource> folders = sources.whereType<ResourceSource>().where(
          (ResourceSource source) => source.type != 'blocks',
        );
        // A dimension decides what the values of an image map refer to.
        if (folders.length < 2) {
          if (sources.any((OptionSource source) => source is BlockSource)) {
            facts.blocks.add(value);
            link('blocks', optional: true);
          }
          for (final ResourceSource source in folders) {
            link(source.type, optional: sources.length > 1);
          }
        }
        final List<String>? values = switch (node.options) {
          SettingOptions(open: false, sources: [ValueSource(:final List<String> values)]) => values,
          SettingOptions(picker: OptionPicker.noise) => schemas.values.noiseNames,
          _ => null,
        };
        if (values != null && !values.contains(value)) {
          final String issue = '${location()} has an unlisted value “$value”';
          facts.observations.add(issue);
          facts.locations[issue] = (file: path, trail: List.of(trace));
        }
      } else if (value is num &&
          (value < (node['minimum'] ?? -double.infinity) ||
              value > (node['maximum'] ?? double.infinity))) {
        final String issue = '${location()} is outside the suggested range';
        facts.observations.add(issue);
        facts.locations[issue] = (file: path, trail: List.of(trace));
      }
    }

    try {
      if (doc is! Json && schema.isNotEmpty) {
        facts.issues.add('$path must contain a JSON object');
      }
      if (doc is Json && (type == 'loot' || type == 'spawners')) {
        facts.issues.addAll(
          populationErrors(type, doc).map((String s) => '$path   /   $s'),
        );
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
            final String detail = '$path  /  ${issue.trail.join(" › ")}   ${issue.message}';
            facts.issues.add(detail);
            facts.locations[detail] = (file: path, trail: _written(doc, issue.trail));
          }
        }
      }
      scan(doc, schema);
    } on FormatException catch (error) {
      facts.issues.add('$path  •  ${error.message}');
    }
  }
}
