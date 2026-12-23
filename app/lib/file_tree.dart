import 'iris_data.dart';
import 'iris_options.dart';
import 'schema.dart';

final Map<String, String> _extensions = <String, String>{
  for (final ResourceType type in resourceTypes) type.folder: type.extension,
};

/// Iris load keys omit the folder and extension. A procedural object or a
/// snippet keeps its prefix. The optional permutation suffix is not a file.
String extensionFor(String type) => _extensions[type] ?? 'json';

/// Whether Iris loads [path] as a resource of its type.
bool isResource(String path) =>
    path.contains('/') &&
    !path.startsWith('.') &&
    path.endsWith('.${extensionFor(Schemas.forPath(path))}');

/// The sorted paths of a pack. Revisions with the same paths share one tree.
class FileTree {
  final List<String> files;

  /// Navigation is a view of the pack. Exports keep the hidden files.
  final List<String> visible;
  final Map<String, List<String>> byType;
  FileTree._(this.files, this.visible, this.byType);

  factory FileTree(Iterable<String> paths) {
    final List<String> files = paths.toList()..sort();
    final Map<String, List<String>> byType = <String, List<String>>{};
    for (final String path in files) {
      if (isResource(path)) (byType[Schemas.forPath(path)] ??= <String>[]).add(path);
    }
    return FileTree._(files, files.where(_isVisible).toList(), byType);
  }

  static bool _isVisible(String path) {
    if (path.startsWith('.') || path.contains('/.')) return false;
    if ((path.endsWith('.json') || path.endsWith('.iob')) &&
        path.contains('/') &&
        !path.contains('__')) {
      return true;
    }
    final List<String> parts = path.toLowerCase().split('/');
    if (parts.contains('__macosx')) return false;
    final String name = parts.last;
    if (name.endsWith('.code-workspace') || name.endsWith('.iml')) return false;
    if (parts.length > 1) return true;
    return !name.endsWith('.md') &&
        !const <String>{
          'schema.json', 'license', 'license.txt', 'readme', 'readme.txt',
          'thumbs.db', 'desktop.ini', //
        }.contains(name);
  }

  /// The entries of each folder, with subfolders first.
  late final Map<String, List<String>> children = _folders();

  Map<String, List<String>> _folders() {
    final Map<String, (List<String>, List<String>)> tree = <String, (List<String>, List<String>)>{};
    (List<String>, List<String>) entries(String folder) =>
        tree[folder] ??= (<String>[], <String>[]);
    // Sorted paths keep the files of a folder together, so a folder is new
    // when the path before was not in it.
    final List<String> open = <String>[];
    for (final String path in visible) {
      String parent = '';
      int level = 0;
      for (int end = path.indexOf('/'); end >= 0; end = path.indexOf('/', end + 1)) {
        if (level == open.length || open[level].length != end || !path.startsWith(open[level])) {
          open.length = level;
          open.add(path.substring(0, end));
          entries(parent).$1.add(open[level]);
        }
        parent = open[level++];
      }
      entries(parent).$2.add(path);
    }
    return <String, List<String>>{
      for (final MapEntry<String, (List<String>, List<String>)> entry in tree.entries)
        entry.key: <String>[...entry.value.$1..sort(), ...entry.value.$2],
    };
  }

  late final List<String> _folded = <String>[
    for (final String path in visible) path.toLowerCase(),
  ];
  String _query = '';
  late List<int> _matches = List<int>.generate(visible.length, (int i) => i);

  /// The visible paths that contain [query], whatever their case.
  List<String> matching(String query) {
    final String folded = query.toLowerCase();
    if (folded != _query) {
      // A longer query can only match less.
      final Iterable<int> from = folded.contains(_query)
          ? _matches
          : Iterable<int>.generate(visible.length);
      _matches = from
          .where((int i) => _folded[i].contains(folded))
          .toList(growable: false);
      _query = folded;
    }
    return <String>[for (final int i in _matches) visible[i]];
  }

  /// This tree without the [removed] paths and with the [added] ones.
  FileTree change(Iterable<String> added, Iterable<String> removed) {
    final List<String> files = mergePaths(this.files, added, removed);
    final List<String> visible = mergePaths(
      this.visible,
      added.where(_isVisible),
      removed,
    );
    final Map<String, List<String>> byType = <String, List<String>>{
      ...this.byType,
    };
    for (final String type in <String>{
      ...added.where(isResource).map(Schemas.forPath),
      ...removed.where(isResource).map(Schemas.forPath),
    }) {
      final List<String> list = mergePaths(
        byType[type] ?? const <String>[],
        added.where((String path) => isResource(path) && Schemas.forPath(path) == type),
        removed,
      );
      list.isEmpty ? byType.remove(type) : byType[type] = list;
    }
    final List<String> types = byType.keys.toList()
      ..sort((String a, String b) => byType[a]!.first.compareTo(byType[b]!.first));
    return FileTree._(files, visible, <String, List<String>>{
      for (final String type in types) type: byType[type]!,
    });
  }
}

/// A sorted list without the [removed] paths and with the [added] ones.
List<String> mergePaths(
  List<String> sorted,
  Iterable<String> added,
  Iterable<String> removed,
) {
  final Set<String> gone = removed.toSet();
  final List<String> extra = added.toList()..sort();
  final List<String> result = <String>[];
  int next = 0;
  for (final String path in sorted) {
    while (next < extra.length && extra[next].compareTo(path) < 0) {
      result.add(extra[next++]);
    }
    if (!gone.contains(path)) result.add(path);
  }
  return result..addAll(extra.skip(next));
}
