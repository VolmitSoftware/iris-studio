part of 'resources.dart';

/// The types whose files carry a name for people. The name in any other file is an id
/// that something looks for.
const Map<String, String> nameSettings = <String, String>{
  'dimensions': 'name',
  'regions': 'name',
  'biomes': 'name',
  'loot': 'name',
  'mods': 'name',
  'jigsaw-pieces': 'displayName',
};

/// The kind and the name of every file of one pack revision.
class PackNames {
  final ResourceIndex _index;
  final Map<String, String> _titles;
  final Map<PackKind, List<String>> _sorted = <PackKind, List<String>>{};
  final Map<String, PackKind> _kinds = <String, PackKind>{};

  /// The files of each kind that has any, by path.
  final Map<PackKind, List<String>> files = <PackKind, List<String>>{};
  final Map<PackKind, Map<String, List<String>>> _groups = <PackKind, Map<String, List<String>>>{};
  final Map<String, PackName> _names = <String, PackName>{};

  /// [titles] holds what [keyTitle] says of some of the files.
  PackNames(this._index, [Map<String, String>? titles]) : _titles = titles ?? <String, String>{} {
    final Set<String> parts = _index.buildingParts, grown = <String>{};
    for (final String path in _index.files) {
      if (_index._facts[path]?.grown case final Set<String> trees?) grown.addAll(trees);
    }
    for (final String path in _index.visibleFiles) {
      final PackKind kind = _kinds[path] = _kindOf(path, parts, grown);
      (files[kind] ??= <String>[]).add(path);
      ((_groups[kind] ??= <String, List<String>>{})[titleOf(path).toLowerCase()] ??= <String>[]).add(path);
    }
  }

  PackKind _kindOf(String path, Set<String> parts, Set<String> grown) {
    final String type = Schemas.forPath(path);
    if (!isResource(path)) return PackKind.other;
    final ResourceFacts? facts = _index._facts[path];
    if (type == 'structures') return PackKind.plans[facts?.plan] ?? PackKind.structures;
    if (type != 'objects' && type != 'procedural') return PackKind.ofType(type);
    // Iris takes objects with this key for trees, whatever they are made of.
    final bool tree = path.startsWith('trees/', type.length + 1) || (facts?.tree ?? false) || grown.contains(path);
    if (tree) return PackKind.trees;
    if (parts.contains(path)) return PackKind.parts;
    if (path.contains('/trees/')) return PackKind.trees;
    if (type == 'procedural') return PackKind.recipes;
    return _naturalObject(_index.pack.files[path]!) ? PackKind.plants : PackKind.objects;
  }

  // What takes long about the names of a big pack, done in turns before the first use.
  static Future<Map<String, String>> _prepare(Pack pack, PackPaths paths, Stopwatch turn) async {
    final Map<String, String> titles = <String, String>{};
    for (final String path in paths.visible) {
      titles[path] = keyTitle(path);
      if (path.endsWith('.iob') && !path.contains('/trees/')) _naturalObject(pack.files[path]!);
      if (turn.elapsedMilliseconds < 8) continue;
      await nextTurn();
      turn.reset();
    }
    return titles;
  }

  static final Expando<bool> _natural = Expando<bool>();

  static bool _naturalObject(Uint8List bytes) => _natural[bytes] ??= isNatural(objectBlocks(bytes));

  /// The files of [kind] by name, where "Oak 9" comes before "Oak 10".
  List<String> sorted(PackKind kind) => _sorted[kind] ??= byName(files[kind] ?? const <String>[]);

  static final RegExp _digits = RegExp(r'\d+'), _ending = RegExp(r'\.(json|iob|png)$');

  List<String> byName(List<String> paths) {
    final Map<String, String> keys = <String, String>{
      for (final String path in paths)
        path: titleOf(path).toLowerCase().replaceAllMapped(_digits, (Match m) => m[0]!.padLeft(9, '0')),
    };
    return <String>[...paths]..sort((String a, String b) {
      final int order = keys[a]!.compareTo(keys[b]!);
      return order == 0 ? a.compareTo(b) : order;
    });
  }

  String titleOf(String path) {
    if (_index._facts[path]?.name case final String own?) return own;
    return _titles[path] ??= keyTitle(path);
  }

  PackKind kindOf(String path) => _kinds[path] ?? PackKind.ofType(Schemas.forPath(path));

  PackName of(String path) => _names[path] ??= switch (_kinds[path]) {
    final PackKind kind => _nameIn(kind, path),
    null when _index.pack.files.containsKey(path) => PackName(path, PackKind.other, titleOf(path)),
    null => absentName(path),
  };

  PackName _nameIn(PackKind kind, String path) {
    final Map<String, PackName> told = tellApart(kind, <String, String>{
      for (final String file in _groups[kind]![titleOf(path).toLowerCase()]!) file: titleOf(file),
    });
    if (told.length == 1 && _ambiguous.contains(_folderOf(path))) told[path] = placed(told[path]!);
    _names.addAll(told);
    return told[path]!;
  }

  static String _folderOf(String path) => path.substring(0, path.lastIndexOf('/') + 1);

  // The folders of structures are named after buildings, and their files after places. When
  // one of them has to say its building, all do.
  late final Set<String> _ambiguous = <String>{
    for (final Map<String, List<String>> groups in _groups.values)
      for (final List<String> group in groups.values)
        if (group.length > 1)
          for (final String path in group)
            if (Schemas.forPath(path) == 'structures') _folderOf(path),
  };

  late final Map<PackKind, List<({String file, String title, String all})>> _folded =
      <PackKind, List<({String file, String title, String all})>>{
        for (final PackKind kind in PackKind.values)
          if (files.containsKey(kind))
            kind: <({String file, String title, String all})>[
              for (final String file in sorted(kind)) _fold(kind, file),
            ],
      };

  ({String file, String title, String all}) _fold(PackKind kind, String file) {
    final String title = ProjectSearch.normalize(titleOf(file)), key = ProjectSearch.normalize(file);
    return (file: file, title: title, all: '${ProjectSearch.normalize(kind.noun)} $key $title');
  }

  /// The files that match [query], of one [kind] or of all: called just so or with that key,
  /// called so at the start, called so anywhere, and those that only have the words in their
  /// key, kind or name.
  /// Each list is in the order of [sorted].
  List<List<String>> search(String query, [PackKind? kind]) {
    final String text = ProjectSearch.normalize(query);
    final List<String> words = <String>[
      for (final String word in query.trim().split(RegExp(r'\s+')))
        if (ProjectSearch.normalize(word) case final String folded when folded.isNotEmpty)
          // A list has a plural, and the things on it are named after one.
          folded.length > 3 && folded.endsWith('s') ? folded.substring(0, folded.length - 1) : folded,
    ];
    final List<List<String>> ranks = List<List<String>>.generate(4, (_) => <String>[]);
    if (text.isEmpty) return ranks;
    final String key = query.trim().replaceFirst(_ending, '');
    final bool pasted = key.contains('/');
    for (final MapEntry<PackKind, List<({String file, String title, String all})>> list in _folded.entries) {
      if (kind != null && list.key != kind) continue;
      for (final ({String file, String title, String all}) entry in list.value) {
        final int rank = pasted && (entry.file.startsWith('$key.') || entry.file.contains('/$key.'))
            ? 0
            : ProjectSearch.compare(entry.title, text);
        if (rank >= 0) {
          ranks[rank].add(entry.file);
        } else if (entry.all.contains(text) || words.every(entry.all.contains)) {
          ranks[3].add(entry.file);
        }
      }
    }
    return ranks;
  }

  /// Whether [next] calls every file what this index calls it.
  bool holdsFor(ResourceIndex next, Set<String> changed) =>
      identical(_index.paths, next.paths) &&
      changed.every((String path) {
        if (path.endsWith('.iob')) return false;
        final ResourceFacts? a = _index._facts[path], b = next._facts[path];
        return a?.name == b?.name &&
            a?.plan == b?.plan &&
            (a?.tree ?? false) == (b?.tree ?? false) &&
            _sameSet(a?.grown, b?.grown);
      }) &&
      _sameSet(_index.buildingParts, next.buildingParts);

  static bool _sameSet(Set<String>? a, Set<String>? b) =>
      identical(a, b) || (a?.length ?? 0) == (b?.length ?? 0) && (a == null || a.every(b!.contains));
}

/// Changes to files by name. The key follows the name and every reference follows the key.
extension Naming on ResourceIndex {
  (Pack, String) renameTo(String path, String name) {
    final String dest = renamedFile(paths, path, name, title: names.titleOf(path));
    return (_named(dest == path ? pack : rename(path, dest), dest, name), dest);
  }

  (Pack, String) copyTo(String path, String name) {
    final String dest = copiedFile(paths, path, name);
    return (_named(rename(path, dest, duplicate: true), dest, name), dest);
  }

  /// [source] with [name] in the document at [path], where it has a place for one and the
  /// key does not say it already.
  Pack _named(Pack source, String path, String name) {
    final String? setting = nameSettings[Schemas.forPath(path)];
    if (setting == null || !isResource(path)) return source;
    final Json document;
    try {
      document = source.read(path);
    } on FormatException {
      return source;
    }
    final String text = name.trim();
    if (document[setting] == text || document[setting] == null && keyTitle(path) == text) return source;
    return source.write(path, <String, dynamic>{if (!document.containsKey(setting)) setting: text, ...document, setting: text});
  }
}

extension FileChoices on ResourceIndex {
  /// The [files] by name, to choose from for a setting that refers to [type]. Files of two
  /// kinds with the same name say what they are.
  List<Choice> choicesOf(Iterable<String> files, {String? type, String Function(String file)? detail}) {
    final List<String> sorted = names.byName(files.toList());
    final Map<String, int> called = <String, int>{};
    for (final String file in sorted) {
      called.update(names.of(file).full, (int count) => count + 1, ifAbsent: () => 1);
    }
    return <Choice>[
      for (final String file in sorted)
        Choice(
          referenceKey(type ?? Schemas.forPath(file), file),
          <String>[
            if (called[names.of(file).full]! > 1) names.of(file).what,
            if (detail?.call(file) case final String text when text.isNotEmpty) text,
          ].join('   ·   '),
          file,
          names.of(file).full,
        ),
    ];
  }
}
