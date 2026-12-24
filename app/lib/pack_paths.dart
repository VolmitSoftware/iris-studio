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

/// The sorted paths of a pack. Revisions with the same paths share them.
class PackPaths {
  final List<String> files;

  /// What Studio shows. Exports keep the other files too.
  final List<String> visible;
  final Map<String, List<String>> byType;
  PackPaths._(this.files, this.visible, this.byType);

  factory PackPaths(Iterable<String> paths) {
    final List<String> files = paths.toList()..sort();
    final Map<String, List<String>> byType = <String, List<String>>{};
    for (final String path in files) {
      if (isResource(path)) (byType[Schemas.forPath(path)] ??= <String>[]).add(path);
    }
    return PackPaths._(files, files.where(_isVisible).toList(), byType);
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

  /// These paths without the [removed] ones and with the [added] ones.
  PackPaths change(Iterable<String> added, Iterable<String> removed) {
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
    return PackPaths._(files, visible, <String, List<String>>{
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
