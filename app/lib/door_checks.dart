part of 'resources.dart';

/// The link of an object to the file with its doors. The key makes it, not a setting.
Iterable<Link> _doorLink(Pack pack, String path) sync* {
  if (!path.startsWith('objects/') || !pack.files.containsKey(path)) return;
  if (partnerOf(path) case final String doors when pack.files.containsKey(doors)) {
    yield Link(path, doors, doorType, loadKey(doors), const <dynamic>[doorType]);
  }
}

/// The doors that Iris refuses. It checks all of them, also those of objects that nothing
/// places.
Map<String, SettingLocation> _doorErrors(Pack pack, PackPaths paths, Map<String, ResourceFacts> facts) {
  final Map<String, SettingLocation> problems = <String, SettingLocation>{};
  void report(String path, List<dynamic> trail, String text) =>
      problems['$path  /  ${trail.isEmpty ? '' : '${trailLabel(trail)}   '}$text'] = (file: path, trail: trail);

  for (final String path in paths.byType[doorType] ?? const <String>[]) {
    final List<dynamic>? written = facts[path]?.doors;
    if (written == null) continue;
    final String object = partnerOf(path)!;
    if (!pack.files.containsKey(object)) {
      report(path, const <dynamic>[], 'needs $object');
      continue;
    }
    final List<ListedDoor> doors = listedDoors(pack, written);
    if (written.isEmpty) report(path, const <dynamic>[doorType], 'needs a door');
    if (sizeOf(pack, object) case final ObjectSize size) {
      doorProblems(<ObjectDoor>[for (final ListedDoor door in doors) door.door], size).forEach((int door, String text) {
        report(path, <dynamic>[doorType, doors[door].entry], text);
      });
    }
  }
  return problems;
}

extension Partners on ResourceIndex {
  /// The entries of the file with doors at [path].
  List<dynamic>? doorsIn(String path) => _facts[path]?.doors;

  /// The object or the doors that share the key of [path], when the pack has them.
  String? partnerIn(String path) => switch (partnerOf(path)) {
    final String partner when pack.files.containsKey(partner) => partner,
    _ => null,
  };
}
