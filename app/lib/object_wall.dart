/// The objects of a pack as a wall of pictures: what is on it, in which folders, and which of
/// them are selected. This knows nothing about how it looks.
library;

import 'dart:collection';

import 'atlas.dart' show Json;
import 'choices.dart';
import 'components.dart' show newPlacement;
import 'pack.dart';
import 'pack_kinds.dart';
import 'resources.dart';

/// An object file, or one variant of a procedural object.
class WallObject extends Choice {
  final PackKind kind;
  final String path;
  final int? variant;
  WallObject(this.kind, this.path, this.variant, String title)
    : super(variant == null ? path : '$path#$variant', '', path, variant == null ? title : '$title #$variant');

  String get folder => path.substring(0, path.lastIndexOf('/'));
}

/// One folder of objects. [count] includes the folders in it.
class WallFolder {
  final String path, title;
  final int depth;
  int count = 0;
  WallFolder(this.path, this.title, this.depth);
}

/// Every object of a pack: the files, then the variants of the procedural ones, by folder and name.
class ObjectWall {
  static const List<String> types = <String>['objects', 'procedural'];
  final List<WallObject> objects = <WallObject>[];

  /// The folders with objects of a kind by path, each one before the folders in it.
  final Map<PackKind, Map<String, WallFolder>> _folders = <PackKind, Map<String, WallFolder>>{};
  final Map<PackKind, int> _counts = <PackKind, int>{};
  Map<String, WallFolder> foldersOf(PackKind kind) => _folders[kind] ?? const <String, WallFolder>{};
  /// Every folder that an imported object can go to.
  Set<String> get importFolders => <String>{
    for (final Map<String, WallFolder> each in _folders.values)
      for (final String folder in each.keys)
        if (folder.startsWith('objects/')) folder,
  };
  int countOf(PackKind kind) => _counts[kind] ?? 0;

  /// How many files the objects come from.
  int files = 0;

  ObjectWall(ResourceIndex index) {
    for (final String type in types) {
      final Map<String, List<String>> found = SplayTreeMap<String, List<String>>();
      final List<String> paths = <String>[
        for (final String path in index.byType[type] ?? const <String>[])
          if (type != 'objects' || path.endsWith('.iob')) path,
      ];
      files += paths.length;
      for (final String path in index.names.byName(paths)) {
        (found[path.substring(0, path.lastIndexOf('/'))] ??= <String>[]).add(path);
      }
      for (final MapEntry<String, List<String>> folder in found.entries) {
        for (final String path in folder.value) {
          final String title = index.names.titleOf(path);
          final PackKind kind = index.names.kindOf(path);
          final int from = objects.length;
          if (type == 'objects') {
            objects.add(WallObject(kind, path, null, title));
          } else {
            for (int i = 0; i < index.variantsOf(path); i++) {
              objects.add(WallObject(kind, path, i, title));
            }
          }
          _count(kind, folder.key, objects.length - from);
        }
      }
    }
  }

  void _count(PackKind kind, String folder, int more) {
    _counts[kind] = countOf(kind) + more;
    final Map<String, WallFolder> folders = _folders[kind] ??= SplayTreeMap<String, WallFolder>();
    final List<String> parts = folder.split('/');
    for (int depth = 0; depth < parts.length; depth++) {
      final String path = parts.take(depth + 1).join('/');
      (folders[path] ??= WallFolder(path, depth == 0 ? typeTitle(path) : words(parts[depth]), depth)).count += more;
    }
  }

  late final Choices _all = Choices.of(objects);

  WallObject? operator [](String key) => _all.find(key) as WallObject?;

  /// The objects of [kind] in [folder], or in all of them, that match [term], the best match first.
  List<WallObject> find(String term, {PackKind? kind, String? folder}) => <WallObject>[
    for (final Choice choice in _all.match(term))
      if (choice case final WallObject found when (kind == null || found.kind == kind) && (folder == null || found.path.startsWith('$folder/')))
        found,
  ];

  /// The files that [keys] come from, in the order of the wall.
  List<String> filesOf(Set<String> keys) => <String>{
    for (final WallObject object in objects)
      if (keys.contains(object.key)) object.path,
  }.toList();

  /// How a placement refers to [keys]. A procedural object with all of its variants is one reference.
  List<String> placementKeys(Set<String> keys) {
    final Map<String, List<int>> variants = <String, List<int>>{};
    final Map<String, int> all = <String, int>{};
    final List<String> found = <String>[];
    for (final WallObject object in objects) {
      final int? variant = object.variant;
      if (variant != null) all[object.path] = (all[object.path] ?? 0) + 1;
      if (!keys.contains(object.key)) continue;
      if (variant == null) {
        found.add(referenceKey('objects', object.path));
      } else {
        (variants[object.path] ??= <int>[]).add(variant);
      }
    }
    variants.forEach((String path, List<int> some) {
      final String key = referenceKey('objects', path);
      some.length == all[path] ? found.add(key) : found.addAll(some.map((int variant) => '$key#$variant'));
    });
    return found;
  }
}

/// Everything that refers to one of [files] and is not one of them.
List<Link> outsideLinks(ResourceIndex index, Iterable<String> files) {
  final Set<String> gone = files.toSet();
  return <Link>[
    for (final String file in gone)
      for (final Link link in index.usedBy[file] ?? const <Link>[])
        if (!gone.contains(link.from)) link,
  ];
}

/// [pack] with one more placement of the objects [keys] in the biome or region [owner].
Pack placeObjects(Pack pack, String owner, List<String> keys) {
  final Json document = pack.read(owner);
  final Object? placements = document.putIfAbsent('objects', () => <dynamic>[]);
  if (placements is! List<dynamic>) throw const FormatException('Expected a list for objects');
  placements.add(newPlacement(keys));
  return pack.write(owner, document);
}
