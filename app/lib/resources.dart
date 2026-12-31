import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'choices.dart';
import 'image_map.dart';
import 'iob.dart' show objectBlocks;
import 'iris_data.dart' show Registries;
import 'iris_options.dart' show laidOnLand, refusedBesideLand;
import 'iris_values.dart';
import 'issue_text.dart';
import 'land_choice.dart' show landProblems, withoutLand;
import 'materials.dart' show blockStates;
import 'natural_blocks.dart';
import 'navigation.dart' show trailLabel;
import 'object_doors.dart';
import 'object_file.dart' show isObjectFile;
import 'object_markers.dart';
import 'pack.dart';
import 'pack_files.dart';
import 'pack_keys.dart';
import 'pack_kinds.dart';
import 'pack_paths.dart';
import 'population.dart';
import 'project_search.dart';
import 'recipes.dart' show Recipe, recipeValue;
import 'schema.dart';
import 'setting_options.dart';
import 'setting_values.dart';
import 'site_ground.dart';
import 'sketch_codec.dart' show Parcel;
import 'sketches.dart' show SketchCancelled, SketchJob;
import 'structure_placement.dart';
import 'turn.dart';
import 'water_config.dart';
import 'word_stream.dart';

part 'door_checks.dart';
part 'engine_findings.dart';
part 'pack_names.dart';
part 'resource_checks.dart';
part 'resource_facts.dart';
part 'survey.dart';

String loadKey(String file) {
  final type = Schemas.forPath(file);
  final end = file.lastIndexOf('.');
  final prefix = type.startsWith('snippet/') || !file.contains('/')
      ? 0
      : type.length + 1;
  return file.substring(prefix, end <= prefix ? file.length : end);
}

String? targetPath(String type, String value) {
  if (value.trim().isEmpty || value.startsWith('#')) return null;
  final key = value.split('#').first;
  if (type.startsWith('snippet/')) {
    return snippetFile(type, key);
  }
  if (type == 'objects' && key.startsWith('procedural/')) return '$key.json';
  if (type == 'blocks') {
    final block = key.split('[').first;
    if (block.contains(':')) return null;
    return 'blocks/$block.json';
  }
  if (value.contains(':')) return null;
  return '$type/$key.${extensionFor(type)}';
}

String referenceKey(String type, String file) {
  final name = loadKey(file);
  return type == 'objects' && file.startsWith('procedural/')
      ? 'procedural/$name'
      : name;
}

class Link {
  final String from, to, type, key;
  final List<dynamic> trail;

  /// The value can also name something that is not a file.
  final bool optional;
  const Link(this.from, this.to, this.type, this.key, this.trail, {this.optional = false});

  void retarget(dynamic root, String newFile) {
    dynamic parent = root;
    for (final step in trail.take(trail.length - 1)) {
      parent = parent[step];
    }
    // A snippet always uses its load key, including when fixing a reference
    // that already has an erroneous .json suffix.
    if (type.startsWith('snippet/')) {
      parent[trail.last] = referenceKey(type, newFile);
      return;
    }
    final extra = key.contains('#')
        ? key.substring(key.indexOf('#'))
        : key.endsWith('.json')
        ? '.json'
        : key.contains('[')
        ? key.substring(key.indexOf('['))
        : '';
    parent[trail.last] = '${referenceKey(type, newFile)}$extra';
  }
}

/// Keeps the index of the pack on screen. An edit assigns new bytes to the
/// changed document alone, so the next index reads that document only.
class PackInspector {
  final Schemas schemas;
  final ProjectSearch search = ProjectSearch();
  final Expando<Map<String, ResourceFacts>> _facts =
      Expando<Map<String, ResourceFacts>>();
  final Expando<_Form> _forms = Expando<_Form>();
  // Undo returns to these files. Older ones are read again when needed.
  final Queue<(String, Uint8List)> _replaced = Queue<(String, Uint8List)>();
  static const int _maxReplaced = 64;
  ResourceIndex? _index;
  PackInspector(this.schemas);

  ResourceIndex index(Pack pack) {
    final ResourceIndex? last = _index;
    if (last == null) return _index = ResourceIndex(pack, this);
    return identical(last.pack, pack) ? last : _index = last._update(pack, this);
  }

  /// Makes the next [index] of a new pack in turns short enough for the UI.
  /// Reads the documents until another thread has the [survey] of them.
  Future<void> prepare(Pack pack, [SketchJob<Parcel?>? survey]) async {
    Parcel? found;
    survey?.result.then<void>((Parcel? value) => found = value).ignore();
    await nextTurn();
    final PackPaths paths = PackPaths(pack.files.keys);
    await nextTurn();
    final Map<String, ResourceFacts> facts = <String, ResourceFacts>{};
    final Stopwatch turn = Stopwatch()..start();
    for (final String path in paths.files) {
      if (found case final Parcel answer) {
        found = null;
        await _adopt(pack, answer);
      }
      if (_factsOf(pack, path) case final ResourceFacts read) facts[path] = read;
      if (turn.elapsedMilliseconds < 8) continue;
      await nextTurn();
      turn.reset();
    }
    survey?.cancel();
    final Map<String, String> titles = await PackNames._prepare(pack, paths, turn);
    await nextTurn();
    final ResourceIndex index = _index = ResourceIndex._read(pack, schemas.values, paths, facts);
    await nextTurn();
    index._names = PackNames(index, titles);
  }

  ResourceFacts inspect(String path, Uint8List bytes) {
    final Map<String, ResourceFacts> cached =
        _facts[bytes] ??= <String, ResourceFacts>{};
    return cached[path] ??= _read(path, bytes, Schemas.forPath(path)).._unlistedIn(schemas.values.registries, path);
  }

  bool _hasSchema(String path, String type) =>
      isResource(path) && schemas.root(type).isNotEmpty;

  /// Whether [path] names a document that the checks read.
  bool _checks(String path) =>
      path.endsWith('.json') &&
      path.contains('/') &&
      !path.startsWith('.') &&
      (_required.contains(path.split('/').first) || _hasSchema(path, Schemas.forPath(path)));

  ResourceFacts? _factsOf(Pack pack, String path) => switch (pack.files[path]) {
    final Uint8List bytes when _checks(path) => inspect(path, bytes),
    _ => null,
  };

  void _replace(String path, Uint8List bytes, Pack current) {
    _replaced.add((path, bytes));
    while (_replaced.length > _maxReplaced) {
      final (String file, Uint8List old) = _replaced.removeFirst();
      if (identical(current.files[file], old)) continue;
      _facts[old] = null;
      search.forget(old);
    }
  }
}

bool _sameLinks(List<Link> a, List<Link> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    final Link x = a[i], y = b[i];
    if (identical(x, y)) continue;
    if (x.to != y.to ||
        x.type != y.type ||
        x.key != y.key ||
        x.trail.length != y.trail.length) {
      return false;
    }
    for (int n = x.trail.length - 1; n >= 0; n--) {
      if (x.trail[n] != y.trail[n]) return false;
    }
  }
  return true;
}

/// What depends on the ids of the app data or of a connected server.
class _CatalogFindings {
  final Registries registries;
  final ResourceIndex _index;
  // The files with blocks or states that are not listed, in order.
  final List<String> _files;
  _CatalogFindings._(this._index, this.registries, this._files);
  _CatalogFindings(ResourceIndex index, Registries registries)
    : this._(index, registries, index.files.where(_unlisted(index, registries)).toList());

  _CatalogFindings _update(ResourceIndex next, Set<String> changed) => _CatalogFindings._(
    next,
    registries,
    mergePaths(_files, changed.where(_unlisted(next, registries)), changed),
  );

  static bool Function(String) _unlisted(ResourceIndex index, Registries registries) =>
      (String path) => index._facts[path]?._unlistedIn(registries, path).isNotEmpty ?? false;

  late final List<_Finding> _blocks = <_Finding>[
    for (final String path in _files) ..._index._facts[path]!._unlistedIn(registries, path),
  ];
  late final List<String> compatibility = <String>[for (final _Finding finding in _blocks) finding.text];
  late final Map<String, SettingLocation> locations = <String, SettingLocation>{
    ..._index._locations,
    for (final _Finding finding in _blocks) finding.text: finding.at,
  };
  late final Set<String> warnings = <String>{...compatibility, ..._index._observations}..removeAll(_index.exportErrors);
  late final List<IssueGroup> warningGroups = groupIssues(warnings, _index.placeOf, error: false);
}

/// The links, checks and search results of one pack revision.
class ResourceIndex {
  final Pack pack;
  final SettingValues _values;
  final PackPaths paths;
  final Layered<List<Link>> uses, usedBy;
  final Layered<ResourceFacts> _facts;
  // Files whose facts contain findings, in order.
  final List<String> _flagged;
  final Set<String> _missing;
  final _ImageLinks _images;
  final _Reach _reach;
  final _WaterUse _water;
  ResourceIndex._(
    this.pack,
    this._values,
    this.paths,
    this.uses,
    this.usedBy,
    this._facts,
    this._flagged,
    this._missing,
    this._images,
    this._reach,
    this._water,
  );

  factory ResourceIndex(Pack pack, PackInspector inspector) {
    final PackPaths paths = PackPaths(pack.files.keys);
    return ResourceIndex._read(pack, inspector.schemas.values, paths, <String, ResourceFacts>{
      for (final String path in paths.files) path: ?inspector._factsOf(pack, path),
    });
  }

  factory ResourceIndex._read(
    Pack pack,
    SettingValues values,
    PackPaths paths,
    Map<String, ResourceFacts> facts,
  ) {
    final _ImageLinks images = _ImageLinks(pack, paths, facts);
    final Map<String, List<Link>> uses = <String, List<Link>>{};
    final Map<String, List<Link>> usedBy = <String, List<Link>>{};
    for (final String path in paths.files) {
      final List<Link> links = _linksOf(pack, path, facts[path], images);
      if (links.isEmpty) continue;
      uses[path] = links;
      for (final Link link in links) {
        (usedBy[link.to] ??= <Link>[]).add(link);
      }
    }
    final _Reach reach = _Reach(pack, paths, uses);
    return ResourceIndex._(
      pack,
      values,
      paths,
      Layered<List<Link>>(uses),
      Layered<List<Link>>(usedBy),
      Layered<ResourceFacts>(facts),
      <String>[
        for (final String path in paths.files)
          if (facts[path]?._flagged ?? false) path,
      ],
      <String>{
        for (final String path in usedBy.keys)
          if (!pack.files.containsKey(path)) path,
      },
      images,
      reach,
      _WaterUse(pack, paths, facts, uses, images),
    );
  }

  /// How many objects the recipe [path] makes.
  int variantsOf(String path) => _facts[path]?.variants ?? 0;

  // Only the files of optional links change how other files are read.
  static List<Link> _linksOf(
    Pack pack,
    String path,
    ResourceFacts? facts,
    _ImageLinks images,
  ) => <Link>[
    for (final Link link in facts?.links ?? const <Link>[])
      if (!link.optional || pack.files.containsKey(link.to)) link,
    ...?images.links[path],
    ..._doorLink(pack, path),
  ];

  /// Whether an optional link points at one of [paths], or would. The colours
  /// of an image map can name a block too.
  bool _optional(Set<String> paths) =>
      paths.any((String path) => path.startsWith('blocks/')) ||
      paths.isNotEmpty &&
          files.any((String path) =>
              _facts[path]?.links.any((Link link) => link.optional && paths.contains(link.to)) ?? false);

  ResourceIndex _update(Pack next, PackInspector inspector) {
    final Set<String> changed = next.files.difference(pack.files);
    final List<String> added = <String>[
      for (final String path in changed)
        if (!pack.files.containsKey(path)) path,
    ];
    final List<String> removed = <String>[
      for (final String path in changed)
        if (!next.files.containsKey(path)) path,
    ];
    if (changed.length > 256 || _optional(added.followedBy(removed).toSet())) {
      return ResourceIndex(next, inspector);
    }
    final PackPaths paths = added.isEmpty && removed.isEmpty
        ? this.paths
        : this.paths.change(added, removed);
    final Map<String, ResourceFacts?> read = <String, ResourceFacts?>{
      for (final String path in changed) path: inspector._factsOf(next, path),
    };
    final Layered<ResourceFacts> facts = _facts.change(read);
    final _ImageLinks images =
        changed.any(
          (String path) =>
              path.startsWith('dimensions/') || path.startsWith('image-maps/'),
        )
        ? _ImageLinks(next, paths, facts)
        : _images;

    final Map<String, List<Link>?> links = <String, List<Link>?>{};
    for (final String path in <String>{
      ...changed,
      for (final String path in changed)
        if (path.startsWith('$doorType/')) ?partnerOf(path),
      if (!identical(images, _images)) ...images.links.keys,
      if (!identical(images, _images)) ..._images.links.keys,
    }) {
      final List<Link> now = _linksOf(next, path, facts[path], images);
      if (_sameLinks(now, uses[path] ?? const <Link>[])) continue;
      links[path] = now.isEmpty ? null : now;
    }
    final Layered<List<Link>> uses_ = uses.change(links);
    final Map<String, List<Link>?> targets = _retarget(links);
    final Layered<List<Link>> usedBy_ = usedBy.change(targets);
    final Set<String> missing = <String>{..._missing};
    for (final String path in <String>{
      ...targets.keys,
      ...added,
      ...removed,
    }) {
      usedBy_.containsKey(path) && !next.files.containsKey(path)
          ? missing.add(path)
          : missing.remove(path);
    }

    final bool walk =
        links.keys.any(_reach.files.contains) ||
        removed.any(_reach.files.contains) ||
        added.any(
          (String path) =>
              path.startsWith('dimensions/') || _missing.contains(path),
        );
    final bool water =
        links.isNotEmpty ||
        added.isNotEmpty ||
        removed.isNotEmpty ||
        !identical(images, _images) ||
        changed.any((String path) => !_sameWater(_facts[path], facts[path]));
    for (final String path in changed) {
      if (pack.files[path] case final Uint8List old) {
        inspector._replace(path, old, next);
      }
    }
    final ResourceIndex index = ResourceIndex._(
      next,
      _values,
      paths,
      uses_,
      usedBy_,
      facts,
      mergePaths(
        _flagged,
        changed.where((String path) => facts[path]?._flagged ?? false),
        changed,
      ),
      missing,
      images,
      walk ? _Reach(next, paths, uses_) : _reach,
      water ? _WaterUse(next, paths, facts, uses_, images) : _water,
    );
    index._catalog = _catalog?._update(index, changed);
    if (_names case final PackNames names) {
      index._names = names.holdsFor(index, changed) ? names : PackNames(index, names._titles);
    }
    return index;
  }

  /// The incoming links of every file that a change of [links] touches.
  Map<String, List<Link>?> _retarget(Map<String, List<Link>?> links) {
    final Map<String, List<Link>> result = <String, List<Link>>{};
    List<Link> incoming(String path) =>
        result[path] ??= <Link>[...?usedBy[path]];
    for (final String source in links.keys) {
      for (final String path in <String>{
        for (final Link link in uses[source] ?? const <Link>[]) link.to,
      }) {
        incoming(path).removeWhere((Link link) => link.from == source);
      }
      final Map<String, List<Link>> outgoing = <String, List<Link>>{};
      for (final Link link in links[source] ?? const <Link>[]) {
        (outgoing[link.to] ??= <Link>[]).add(link);
      }
      outgoing.forEach((String path, List<Link> added) {
        final List<Link> list = incoming(path);
        final int at = list.indexWhere(
          (Link link) => link.from.compareTo(source) > 0,
        );
        list.insertAll(at < 0 ? list.length : at, added);
      });
    }
    return <String, List<Link>?>{
      for (final MapEntry<String, List<Link>> entry in result.entries)
        entry.key: entry.value.isEmpty ? null : entry.value,
    };
  }

  List<String> get files => paths.files;
  List<String> get visibleFiles => paths.visible;
  Map<String, List<String>> get byType => paths.byType;
  PackNames? _names;
  PackNames get names => _names ??= PackNames(this);
  final Map<String, Map<String, Link>> _placed = <String, Map<String, Link>>{};

  /// The reference in the setting at [trail] of [file].
  Link? linkAt(String file, List<dynamic> trail) {
    String place(List<dynamic> steps) => steps.join('\u0000');
    return (_placed[file] ??= <String, Link>{
      for (final Link link in uses[file] ?? const <Link>[]) place(link.trail): link,
    })[place(trail)];
  }

  Set<String> get reachable => _reach.files;
  late final Map<String, Link> broken = <String, Link>{..._reach.broken, ..._nameless};

  Iterable<(String, ResourceFacts)> get _findings => _flagged.map(
    (String path) => (path, _facts[path]!),
  );

  late final Map<String, Set<String>> blocks = _blocks();
  Map<String, Set<String>> _blocks() {
    final Map<String, Set<String>> result = <String, Set<String>>{};
    for (final String path in files) {
      for (final String block in _facts[path]?.blocks ?? const <String>{}) {
        (result[block] ??= <String>{}).add(path);
      }
    }
    return result;
  }

  late final List<String> errors = <String>[
    for (final (_, ResourceFacts facts) in _findings) ...facts.issues,
    ..._images.errors,
    ..._water.errors,
    ..._inletFloors.keys,
    ..._looseWater.keys,
    ..._blindPassages.keys,
    ..._reach.errors,
    ..._besideLand.keys,
    ..._layouts.keys,
    ..._doors.keys,
    ..._unloadable.keys,
    ..._nameless.keys,
  ];
  late final Map<String, Link> _unused = <String, Link>{
    for (final String path in _missing.toList()..sort())
      if (usedBy[path]!.every((Link link) => !reachable.contains(link.from)))
        'Unused resources refer to $path': usedBy[path]!.first,
    ...strandedStructures,
  };
  Iterable<String> get _observations => <String>[
    for (final (_, ResourceFacts facts) in _findings) ...facts.observations,
  ];

  /// What makes no difference in a world.
  List<String> get notes => _unused.keys.toList();
  late final Map<String, Set<String>> unrecognized = <String, Set<String>>{
    for (final (String path, ResourceFacts facts) in _findings)
      if (facts.unrecognized.isNotEmpty) path: facts.unrecognized,
  };

  static final RegExp _heightSetting = RegExp(r'^(?:((?:dimensionHeight|logicalHeight)(?:\.\w+)?) )?');

  /// Build limit problems and the dimension each one belongs to.
  late final Map<String, String> heightIssues = <String, String>{
    for (final (String path, ResourceFacts facts) in _findings)
      if (facts._height case final Json height)
        if (WorldHeight.read(height, pack).issue case final String issue)
          '$path  /  ${issue.replaceFirstMapped(_heightSetting, (Match match) => '${(match[1] ?? 'dimensionHeight').replaceFirst('.', ' › ')}   ')}': path,
  };
  late final Map<String, SettingLocation> _inletFloors = <String, SettingLocation>{
    for (final (String path, ResourceFacts facts) in _findings)
      if ((facts._height, facts._water) case (final Json height, final Json water))
        if (inletFloorProblem(water, WorldHeight.read(height, pack)) case final WaterProblem issue)
          '$path  /  ${trailLabel(issue.trail)}   ${issue.message}': (
            file: path,
            trail: _written(<String, dynamic>{'hydrology': water}, issue.trail),
          ),
  };
  /// Cave water in blocks that cannot hold it, where a dimension has water.
  late final Map<String, SettingLocation> _looseWater = <String, SettingLocation>{
    for (final String path in _water.users)
      if (_facts[path]?.waterPolicy case final Json policy)
        for (final WaterProblem issue in looseCaveWater(pack, policy))
          '$path  /  ${trailLabel(issue.trail)}   ${issue.message}': (file: path, trail: issue.trail),
  };
  /// The caves with passages, that is the tunnels and caverns.
  late final Set<String> passages = <String>{
    for (final String path in byType['caves'] ?? const <String>[])
      if (_facts[path]?.passages ?? false) path,
  };
  /// The structures that Iris plans by a layout, such as castles and dungeons.
  late final List<String> layouts = <String>[
    for (final String path in byType['structures'] ?? const <String>[])
      if (_facts[path]?.plan case _?) path,
  ];

  /// The structures that place the object or recipe at [path], also through snippets
  /// and other recipes.
  List<String> structuresWith(String path) {
    final Set<String> found = <String>{}, seen = <String>{path};
    final List<String> open = <String>[path];
    while (open.isNotEmpty) {
      for (final Link link in usedBy[open.removeLast()] ?? const <Link>[]) {
        final String from = link.from;
        if (from.startsWith('structures/')) {
          found.add(from);
        } else if (_partsOfStructures.contains(from.split('/').first) && seen.add(from)) {
          open.add(from);
        }
      }
    }
    return found.toList()..sort();
  }

  /// The objects and recipes that structures place.
  late final Set<String> buildingParts = () {
    final Set<String> seen = <String>{};
    final List<String> open = <String>[...?byType['structures']];
    while (open.isNotEmpty) {
      for (final Link link in uses[open.removeLast()] ?? const <Link>[]) {
        final String to = link.to;
        if ((to.startsWith('objects/') || _partsOfStructures.contains(to.split('/').first)) && seen.add(to)) open.add(to);
      }
    }
    return seen..removeWhere((String path) => !path.startsWith('objects/') && !path.startsWith('procedural/'));
  }();

  static const Set<String> _partsOfStructures = <String>{'snippet', 'procedural'};

  late final Map<String, SettingLocation> _blindPassages = <String, SettingLocation>{
    for (final (String path, ResourceFacts facts) in _findings)
      if (objectOrEmpty(facts._water?['underground'])['passages'] case final String cave when cave.trim().isNotEmpty)
        if (targetPath('caves', cave) case final String? file when file == null || pack.files.containsKey(file) && !passages.contains(file))
          '$path  /  hydrology › underground › passages   ${file ?? cave} is not a tunnel or cavern.': (
            file: path,
            trail: const <String>['hydrology', 'underground', 'passages'],
          ),
  };
  late final Map<String, SettingLocation> _layouts = _layoutProblems(pack, _facts, uses, byType['structures'] ?? const <String>[]);
  late final Map<String, SettingLocation> _besideLand = _landProblemsOf(_facts, uses, byType['dimensions'] ?? const <String>[]);
  late final Map<String, SettingLocation> _doors = _doorErrors(pack, paths, _facts);
  late final Map<String, SettingLocation> _unloadable = <String, SettingLocation>{
    for (final String path in byType['objects'] ?? const <String>[])
      if (reachable.contains(path) && !isObjectFile(pack.files[path]!))
        '$path  /  is not an object that Iris can load': (file: path, trail: const <String>[]),
  };

  /// The settings that take a file or a name of the pack, and hold neither.
  late final Map<String, Link> _nameless = <String, Link>{
    for (final (String path, ResourceFacts facts) in _findings)
      if (reachable.contains(path))
        for (final Link link in facts.links.where(ResourceFacts._named))
          if (!pack.files.containsKey(link.to) &&
              _values.refuses(link.key, (file: path, trail: link.trail), jsonDecode(utf8.decode(pack.files[path]!)), this))
            '$path  /  ${trailLabel(link.trail)} needs ${link.to}': link,
  };
  late final Set<String> layoutErrors = <String>{
    for (final (_, ResourceFacts facts) in _findings) ...facts.setup,
    ...heightIssues.keys,
  };
  late final Set<String> designNotes = <String>{
    for (final (String path, ResourceFacts facts) in _findings)
      if (usedBy[path]?.any((Link link) => link.trail.first == 'landBiomes') ?? false) ...facts.design,
  };
  _CatalogFindings? _catalog;
  _CatalogFindings get _unlisted => switch (_catalog) {
    final _CatalogFindings last when identical(last.registries, _values.registries) => last,
    _ => _catalog = _CatalogFindings(this, _values.registries),
  };
  List<String> get compatibility => _unlisted.compatibility;
  Map<String, SettingLocation> get locations => _unlisted.locations;
  Set<String> get warnings => _unlisted.warnings;

  /// [exportErrors] and [warnings] by what they say.
  late final List<IssueGroup> errorGroups = groupIssues(exportErrors, placeOf, error: true);
  List<IssueGroup> get warningGroups => _unlisted.warningGroups;

  /// The file that [issue] is about and where in it.
  SettingLocation? placeOf(String issue) {
    if (broken[issue] case final Link link) return (file: link.from, trail: link.trail);
    if (locations[issue] ?? _told[issue] case final SettingLocation location) return location;
    final String? file = _fileIn(issue);
    return file == null ? null : (file: file, trail: placeIn(issue, file));
  }

  /// What Iris said of the pack, by the issue.
  final Map<String, SettingLocation> _told = <String, SettingLocation>{};
  late final Map<String, SettingLocation> _locations =
      <String, SettingLocation>{
        for (final (_, ResourceFacts facts) in _findings) ...facts.locations,
        ..._water.locations,
        ..._inletFloors,
        ..._looseWater,
        ..._blindPassages,
        ..._reach.locations,
        ..._besideLand,
        ..._layouts,
        ..._doors,
        ..._unloadable,
        for (final MapEntry<String, Link> entry in _unused.entries)
          entry.key: (file: entry.value.from, trail: entry.value.trail),
      };
  late final Set<String> exportErrors = <String>{...layoutErrors, ...errors};

  /// Resources that no dimension uses.
  late final List<String> detached = <String>[
    for (final String path in files)
      if (path.endsWith('.json') &&
          !path.startsWith('.') &&
          path.contains('/') &&
          !reachable.contains(path))
        path,
  ];

  /// The biomes that lie under ground, with the rooms inside them.
  late final Set<String> caveBiomes = () {
    final Set<String> found = <String>{};
    void add(String biome) {
      if (!found.add(biome)) return;
      for (final Link link in uses[biome] ?? const <Link>[]) {
        if (link.type == 'biomes' && link.trail.first == 'children') add(link.to);
      }
    }

    for (final String type in const <String>['regions', 'dimensions', 'caves']) {
      for (final String file in byType[type] ?? const <String>[]) {
        for (final Link link in uses[file] ?? const <Link>[]) {
          if (link.type != 'biomes') continue;
          final bool below = switch (type) {
            'regions' => link.trail.first == 'caveBiomes',
            'dimensions' => link.trail.first == 'carving' || _waterCave(link),
            _ => true,
          };
          if (below) add(link.to);
        }
      }
    }
    return found;
  }();

  Set<String>? sharedFluids(String path) => _water.fluids(path);

  Iterable<String> targets(String type) sync* {
    yield* byType[type] ?? const [];
    if (type == 'objects') yield* byType['procedural'] ?? const [];
  }

  String? firstKey(String type) {
    final file = targets(type).firstOrNull;
    return file == null ? null : referenceKey(type, file);
  }

  Set<String> dependencies(String path) {
    final paths = <String>{};
    void add(String file) {
      if (!paths.add(file)) return;
      for (final link in uses[file] ?? const <Link>[]) {
        add(link.to);
      }
    }

    add(path);
    return paths;
  }

  // Only repair references reached by an active dimension. Detached templates
  // can intentionally point at keys in a different project.
  List<Link> matchingIssues(Link source) => [
    for (final link in broken.values)
      if (link.to == source.to && link.type == source.type) link,
  ];

  Pack repair(Link source, String dest, {bool all = false}) {
    if (!broken.containsValue(source) || !targets(source.type).contains(dest)) {
      throw StateError('Choose an existing ${source.type} resource.');
    }
    final changes = <String, Json>{};
    for (final link in all ? matchingIssues(source) : [source]) {
      final document = changes.putIfAbsent(
        link.from,
        () => pack.read(link.from),
      );
      link.retarget(document, dest);
    }
    return pack.edit(<String, Uint8List?>{
      for (final e in changes.entries) e.key: encodeDocument(e.value),
    });
  }

  /// Where the file at [path] and those that share its key go when it becomes [dest].
  Map<String, String> movesTo(String path, String dest) => <String, String>{path: dest, ?partnerIn(path): ?partnerOf(dest)};

  Pack rename(String path, String dest, {bool duplicate = false}) {
    if (!pack.files.containsKey(path)) throw StateError('Choose an unused resource key.');
    if (path.contains('/') != dest.contains('/') ||
        path.contains('/') && Schemas.forPath(path) != Schemas.forPath(dest)) {
      throw StateError('Keep the resource type.');
    }
    checkPath(dest);
    final Map<String, String> moves = movesTo(path, dest);
    if (moves.values.any(pack.files.containsKey)) throw StateError('Choose an unused resource key.');
    final changes = <String, Json>{};
    if (!duplicate) {
      for (final MapEntry<String, String> move in moves.entries) {
        for (final link in usedBy[move.key] ?? const <Link>[]) {
          // The key of its object is all that leads to a file with doors.
          if (link.type == doorType) continue;
          final document = changes.putIfAbsent(
            link.from,
            () => pack.read(link.from),
          );
          link.retarget(document, move.value);
        }
      }
    }
    return pack.edit(<String, Uint8List?>{
      for (final MapEntry<String, Json> e in changes.entries) e.key: encodeDocument(e.value),
      if (!duplicate)
        for (final String moved in moves.keys) moved: null,
      for (final MapEntry<String, String> move in moves.entries)
        move.value: changes.containsKey(move.key)
            ? encodeDocument(changes[move.key]!)
            : pack.files[move.key]!,
    }, key: !duplicate && path == pack.dimension ? loadKey(dest) : null);
  }
}
