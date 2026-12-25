import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/pack_files.dart';

const String linkedFile = 'Linked files are not supported';

/// The name of a file that [storeFiles] is still writing.
final RegExp unfinished = RegExp(r'^\.studio-[0-9a-f]{8}\.tmp$');

/// The state of a file on disk when its content was read.
class FileMark {
  final int size, modified, changed;
  final String hash;

  /// Whether a later write must show in the times. They are too coarse for a file that is new.
  final bool settled;
  const FileMark(this.size, this.modified, this.changed, this.hash, {required this.settled});

  /// Only the content is known.
  const FileMark.hash(String hash) : this(-1, 0, 0, hash, settled: false);

  factory FileMark.of(FileStat stat, String hash) {
    final int modified = stat.modified.millisecondsSinceEpoch, changed = stat.changed.millisecondsSinceEpoch;
    final int age = DateTime.now().millisecondsSinceEpoch - (modified > changed ? modified : changed);
    return FileMark(stat.size, modified, changed, hash, settled: age > 2000);
  }

  bool fits(FileStat stat) =>
      settled &&
      size == stat.size &&
      modified == stat.modified.millisecondsSinceEpoch &&
      changed == stat.changed.millisecondsSinceEpoch;
}

/// What [lookAt] found. Files that did not change are not in it.
class FolderLook {
  final Map<String, FileMark?> marks;
  final Map<String, Uint8List?> files;
  final Map<String, String> unread;

  /// The folders that were read, for systems that watch each on its own.
  final Set<String> folders;
  final bool missing;
  const FolderLook(this.marks, this.files, this.unread, this.folders, {this.missing = false});
}

/// The parent of [path] inside the pack folder, which is the empty text itself.
String parentOf(String path) {
  final int at = path.lastIndexOf('/');
  return at < 0 ? '' : path.substring(0, at);
}

/// Compares a folder with the [known] files. [touched] names the files and folders to look at,
/// or is null for all of them. The [first] look takes JSON as it is, later ones hold back what
/// another program may still be writing.
FolderLook lookAt(
  String root,
  Map<String, FileMark> known, {
  Set<String>? touched,
  Map<String, String> unread = const <String, String>{},
  bool first = false,
}) {
  if (FileSystemEntity.typeSync(root) != FileSystemEntityType.directory) {
    return FolderLook(const <String, FileMark?>{}, const <String, Uint8List?>{}, unread, const <String>{}, missing: true);
  }
  final _Look look = _Look(root, known, touched, unread, first: first);
  if (touched == null) {
    look.folder('', deep: true);
  } else {
    for (final String folder in <String>{for (final String path in touched) look.reachable(parentOf(path))}) {
      look.folder(folder, deep: false);
    }
  }
  return look.finish();
}

class _Look {
  final String root;
  final Map<String, FileMark> known;
  final Set<String>? touched;
  final Map<String, String> before;
  final bool first;
  final Map<String, FileMark?> marks = <String, FileMark?>{};
  final Map<String, Uint8List?> files = <String, Uint8List?>{};
  final Map<String, String> unread = <String, String>{};
  // The names in each folder that was read.
  final Map<String, Set<String>> listed = <String, Set<String>>{};
  _Look(this.root, this.known, this.touched, this.before, {required this.first});

  /// The deepest real folder on the way to [folder].
  String reachable(String folder) {
    String at = '';
    for (final String part in folder.isEmpty ? const <String>[] : folder.split('/')) {
      final String next = at.isEmpty ? part : '$at/$part';
      if (FileSystemEntity.typeSync('$root/$next', followLinks: false) != FileSystemEntityType.directory) break;
      at = next;
    }
    return at;
  }

  void folder(String folder, {required bool deep}) {
    if (listed.containsKey(folder) && !deep) return;
    final List<FileSystemEntity> items;
    try {
      items = Directory(folder.isEmpty ? root : '$root/$folder').listSync(followLinks: false);
    } on PathNotFoundException {
      return;
    } on FileSystemException catch (error) {
      hold(folder, reasonOf(error));
      return;
    }
    final Set<String> names = listed[folder] = <String>{};
    for (final FileSystemEntity item in items) {
      final String name = item.path.substring(item.path.lastIndexOf(Platform.pathSeparator) + 1);
      names.add(name);
      if (touched == null && unfinished.hasMatch(name)) _discard(item);
      final String path = folder.isEmpty ? name : '$folder/$name';
      if (!inFolder(path)) continue;
      if (item is Link) {
        hold(path, linkedFile);
      } else if (item is Directory) {
        if (deep || touched!.contains(path)) this.folder(path, deep: true);
      } else if (item is File) {
        file(path, item);
      }
    }
  }

  static void _discard(FileSystemEntity file) {
    try {
      if (DateTime.now().difference(file.statSync().modified) > const Duration(minutes: 1)) file.deleteSync();
    } on FileSystemException {
      return;
    }
  }

  /// Nothing at [path] or inside it counts as changed until it can be read.
  void hold(String path, String reason) {
    unread[path] = reason;
    for (final String file in known.keys) {
      if (file.startsWith('$path/')) unread[file] = reason;
    }
  }

  void file(String path, File file) {
    if (marks.containsKey(path) || unread.containsKey(path)) return;
    try {
      checkPath(path);
    } on FormatException {
      unread[path] = 'This name cannot be used in a pack';
      return;
    }
    try {
      final FileStat stat = file.statSync();
      final FileMark? old = known[path];
      if (old != null && old.fits(stat) && !before.containsKey(path) && !(touched?.contains(path) ?? false)) return;
      final Uint8List bytes = file.readAsBytesSync();
      final FileStat after = file.statSync();
      if (after.size != bytes.length || after.modified != stat.modified) {
        unread[path] = 'Another program is writing this file';
        return;
      }
      final String hash = contentHash(bytes);
      if (old?.hash != hash) {
        if (!first && path.endsWith('.json')) {
          if (_fault(bytes) case final String fault) {
            unread[path] = fault;
            return;
          }
        }
        files[path] = bytes;
      }
      marks[path] = FileMark.of(after, hash);
    } on PathNotFoundException {
      listed[parentOf(path)]!.remove(path.substring(path.lastIndexOf('/') + 1));
    } on FileSystemException catch (error) {
      unread[path] = reasonOf(error, reading: true);
    }
  }

  static String? _fault(Uint8List bytes) {
    if (bytes.isEmpty) return 'Empty file';
    try {
      jsonDecode(utf8.decode(bytes));
      return null;
    } on FormatException catch (error) {
      final Object? source = error.source;
      final int? at = error.offset;
      if (source is! String || at == null) return 'Not valid JSON';
      return 'Not valid JSON, line ${'\n'.allMatches(source.substring(0, at.clamp(0, source.length))).length + 1}';
    }
  }

  /// Whether a folder on the way to [path] was read and has nothing there. Null when none was read.
  bool? _gone(String path) {
    bool? gone;
    for (int at = path.length; at >= 0;) {
      final int slash = path.lastIndexOf('/', at - 1);
      final Set<String>? names = listed[slash < 0 ? '' : path.substring(0, slash)];
      if (names != null) {
        final int end = path.indexOf('/', slash + 1);
        if (!names.contains(path.substring(slash + 1, end < 0 ? path.length : end))) return true;
        gone = false;
      }
      if (slash <= 0) break;
      at = slash;
    }
    return gone;
  }

  FolderLook finish() {
    for (final String path in known.keys) {
      if (marks.containsKey(path) || unread.containsKey(path) || _gone(path) != true) continue;
      marks[path] = files[path] = null;
    }
    before.forEach((String path, String reason) {
      if (unread.containsKey(path) || _gone(path) == true) return;
      if (!listed.containsKey(parentOf(path)) && !_heldWith(path)) unread[path] = reason;
    });
    final Map<String, String> names = <String, String>{
      for (final String path in known.keys)
        if (marks[path] != null || !marks.containsKey(path)) path.toLowerCase(): path,
    };
    for (final String path in files.keys.toList()) {
      if (files[path] == null) continue;
      if (names.putIfAbsent(path.toLowerCase(), () => path) == path) continue;
      files.remove(path);
      marks.remove(path);
      unread[path] = 'Another file has the same name in other case';
    }
    return FolderLook(marks, files, unread, listed.keys.toSet());
  }

  // A file held because of a folder is free once that folder was read.
  bool _heldWith(String path) {
    for (String at = parentOf(path); at.isNotEmpty; at = parentOf(at)) {
      if (before.containsKey(at)) return listed.containsKey(parentOf(at));
    }
    return false;
  }
}

String reasonOf(FileSystemException error, {bool reading = false}) {
  final int? code = error.osError?.errorCode;
  return switch ((Platform.isWindows, code)) {
    (false, 1 || 13) || (true, 5) => reading ? 'No read permission' : 'No write permission',
    (false, 28 || 69 || 122) || (true, 39 || 112) => 'The disk is full',
    (false, 30) || (true, 19) => 'The disk is read only',
    (true, 32 || 33) => 'Another program has this file open',
    _ => error.osError?.message ?? error.message,
  };
}
