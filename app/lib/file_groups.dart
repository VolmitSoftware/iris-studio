/// What the files of a pack are, such as castles and trees, and names for them. A pack says
/// it with its folders. This knows nothing about the lists that show it.
library;

import 'schema.dart';

final RegExp _count = RegExp(r'([a-z])(\d+D)(?![a-z])'),
    _capitals = RegExp(r'([a-z]|\d(?!D(?![a-z])))([A-Z]+)(?![a-z])'),
    _hump = RegExp(r'([a-zA-Z0-9])([A-Z])(?=[a-z])'),
    _joint = RegExp('[_-]');

/// "Terrain 3D" for terrain3D and "World Y range" for worldYRange.
String words(String key) {
  final String spaced = key
      .replaceAllMapped(_count, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_capitals, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_hump, (Match m) => '${m[1]} ${m[2]!.toLowerCase()}')
      .replaceAll(_joint, ' ');
  return spaced.isEmpty
      ? spaced
      : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

/// Files that are the same thing, such as all castles. The [name] is empty for files that
/// are in no folder and so only have a type.
class FileGroup {
  final String folder, name;
  final List<String> files;
  const FileGroup(this.folder, this.name, this.files);

  /// The name to read, such as "Ruined walled town".
  String get title => name.split('/').map(words).join(' / ');

  /// What the group does not say about [file].
  String short(String file) => file.substring(folder.length + 1, file.lastIndexOf('.'));
}

/// The folder that says what [file] is. A recipe starts with it, any other file is one
/// variation of the folder it is in.
String groupFolder(String file) {
  final String type = Schemas.forPath(file);
  final int first = file.indexOf('/', type.length + 1);
  return first < 0 ? type : file.substring(0, type == 'procedural' ? first : file.lastIndexOf('/'));
}

/// The [files] by the folder that says what they are, sorted by name.
List<FileGroup> fileGroups(Iterable<String> files) {
  final Map<String, List<String>> folders = <String, List<String>>{};
  for (final String file in files) {
    (folders[groupFolder(file)] ??= <String>[]).add(file);
  }
  String end(String folder, int parts) {
    final List<String> path = folder.split('/').skip(1).toList();
    return path.skip(path.length > parts ? path.length - parts : 0).join('/');
  }

  String name(String folder) {
    int parts = 1;
    while (folders.keys.any((String other) => other != folder && end(other, parts) == end(folder, parts)) &&
        parts < folder.split('/').length) {
      parts++;
    }
    return end(folder, parts);
  }

  return <FileGroup>[
    for (final String folder in folders.keys) FileGroup(folder, name(folder), folders[folder]!),
  ]..sort((FileGroup a, FileGroup b) => a.name == b.name ? a.folder.compareTo(b.folder) : a.name.compareTo(b.name));
}

final RegExp _gaps = RegExp(r'[\s_-]+'), _plural = RegExp(r's$');

/// Whether [path] contains [query], with any of the signs between two words. Files are
/// named after one thing, so "castles" finds "castle".
bool matchesPath(String path, String query) => path
    .toLowerCase()
    .replaceAll(_gaps, ' ')
    .contains(query.trim().toLowerCase().replaceAll(_gaps, ' ').replaceFirst(_plural, ''));
