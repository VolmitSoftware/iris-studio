import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:iris_studio/folder_sync.dart';

import 'folder_look.dart';

/// What [storeFiles] did. A null mark stands for a deleted file.
class FolderStore {
  final Map<String, FileMark?> marks = <String, FileMark?>{};
  final Map<String, String> failed = <String, String>{};

  /// The files that did not have the expected content. They were left alone.
  final Set<String> stale = <String>{};
}

class _Refused implements Exception {
  final String reason;
  const _Refused(this.reason);
}

/// Writes [files] into the folder [root], each through a new file that takes the place of the old
/// one in a single step. A null deletes a file. [expected] has the content hash that each file must
/// still have, and null for a file that must not exist. [force] writes over whatever is there.
FolderStore storeFiles(String root, Map<String, Uint8List?> files, Map<String, String?> expected, {bool force = false}) =>
    (_Store(root, files, expected, force: force)..run()).result;

class _Store {
  final String root;
  final Map<String, Uint8List?> files;
  final Map<String, String?> expected;
  final bool force;
  final FolderStore result = FolderStore();
  _Store(this.root, this.files, this.expected, {required this.force});

  void run() {
    // Files whose name only changes case. The old one is renamed first, because some systems
    // treat both names as the same file.
    final Map<String, String> old = <String, String>{
      for (final MapEntry<String, Uint8List?> file in files.entries)
        if (file.value == null) file.key.toLowerCase(): file.key,
    };
    final Set<String> renamed = <String>{};
    files.forEach((String path, Uint8List? bytes) {
      if (bytes == null) return;
      final String? from = expected[path] == null ? old[path.toLowerCase()] : null;
      if (from != null) renamed.add(from);
      _attempt(<String>[path, ?from], () => _write(path, bytes, from));
    });
    files.forEach((String path, Uint8List? bytes) {
      if (bytes == null && !renamed.contains(path)) _attempt(<String>[path], () => _delete(path));
    });
  }

  void _attempt(List<String> paths, void Function() work) {
    String? reason;
    try {
      work();
    } on _Refused catch (refused) {
      reason = refused.reason;
    } on FileSystemException catch (error) {
      reason = reasonOf(error);
    }
    if (reason == null) return;
    for (final String path in paths) {
      result.failed[path] = reason;
    }
  }

  void _write(String path, Uint8List bytes, String? from) {
    final String target = '$root/$path';
    if (from != null) {
      if (_hashAt(from) != expected[from]) {
        result.stale.addAll(<String>[path, from]);
        return;
      }
      _changeCase(from, path);
    } else {
      _openFolder(parentOf(path));
    }
    final String next = contentHash(bytes);
    final String? now = _hashAt(path);
    if (now != next) {
      if (!force && now != (from == null ? expected[path] : expected[from])) {
        result.stale.add(path);
        return;
      }
      if (now != null) _checkWritable(target);
      _replace(target, bytes);
    }
    result.marks[path] = FileMark.of(File(target).statSync(), next);
    if (from != null) result.marks[from] = null;
  }

  void _delete(String path) {
    final String? now = _hashAt(path);
    if (now != null) {
      if (now != expected[path]) {
        result.stale.add(path);
        return;
      }
      _checkWritable('$root/$path');
      File('$root/$path').deleteSync();
      _removeEmpty(parentOf(path));
    }
    result.marks[path] = null;
  }

  /// The hash of the file at [path], or null when there is none. A link is never followed.
  String? _hashAt(String path) {
    String at = root;
    final List<String> parts = path.split('/');
    for (final (int i, String part) in parts.indexed) {
      at = '$at/$part';
      switch (FileSystemEntity.typeSync(at, followLinks: false)) {
        case FileSystemEntityType.notFound:
          return null;
        case FileSystemEntityType.link:
          throw const _Refused(linkedFile);
        case FileSystemEntityType.directory when i < parts.length - 1:
          continue;
        case FileSystemEntityType.file when i == parts.length - 1:
          return contentHash(File(at).readAsBytesSync());
        default:
          throw const _Refused('A file and a folder have the same name');
      }
    }
    return null;
  }

  /// Creates the folders down to [folder] and refuses links, which could lead out of the pack.
  void _openFolder(String folder) {
    String at = '';
    for (final String part in folder.isEmpty ? const <String>[] : folder.split('/')) {
      final String next = at.isEmpty ? part : '$at/$part';
      switch (FileSystemEntity.typeSync('$root/$next', followLinks: false)) {
        case FileSystemEntityType.notFound:
          Directory('$root/$next').createSync();
        case FileSystemEntityType.directory:
          if (!_names(at).contains(part)) throw const _Refused('The folder has the same name in other case');
        case FileSystemEntityType.link:
          throw const _Refused(linkedFile);
        default:
          throw const _Refused('A file and a folder have the same name');
      }
      at = next;
    }
  }

  Set<String> _names(String folder) => <String>{
    for (final FileSystemEntity item in Directory(folder.isEmpty ? root : '$root/$folder').listSync(followLinks: false))
      item.path.substring(item.path.lastIndexOf(Platform.pathSeparator) + 1),
  };

  void _changeCase(String from, String to) {
    final List<String> old = from.split('/'), next = to.split('/');
    for (int i = 0; i < next.length - 1; i++) {
      final String parent = next.take(i).join('/');
      if (_names(parent).contains(next[i])) continue;
      final String folder = <String>[...next.take(i), old[i]].join('/');
      if (_others(folder)) throw const _Refused('The folder has the same name in other case');
      Directory('$root/$folder').renameSync('$root/${next.take(i + 1).join('/')}');
    }
    final String source = <String>[...next.take(next.length - 1), old.last].join('/');
    final bool moved = FileSystemEntity.typeSync('$root/$source', followLinks: false) == FileSystemEntityType.notFound;
    final File file = File('$root/${moved ? from : source}');
    if (old.last == next.last && !moved) return;
    _checkWritable(file.path);
    file.renameSync('$root/$to');
    if (moved) _removeEmpty(parentOf(from));
  }

  /// Whether [folder] holds a file that keeps its name.
  bool _others(String folder) => Directory('$root/$folder').listSync(recursive: true, followLinks: false).any((
    FileSystemEntity item,
  ) {
    final String path = item.path.substring(root.length + 1).replaceAll(Platform.pathSeparator, '/');
    return item is! Directory && inFolder(path) && (!files.containsKey(path) || files[path] != null);
  });

  static void _checkWritable(String path) => File(path).openSync(mode: FileMode.append).closeSync();

  static void _replace(String target, Uint8List bytes) {
    final String name = _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
    final File next = File('${target.substring(0, target.lastIndexOf('/'))}/.studio-$name.tmp')..createSync(exclusive: true);
    try {
      next.writeAsBytesSync(bytes, flush: true);
      final int mode = File(target).statSync().mode & 0xfff;
      if (!Platform.isWindows && mode != 0 && mode != next.statSync().mode & 0xfff) _setMode(next.path, mode);
      next.renameSync(target);
    } catch (_) {
      if (next.existsSync()) next.deleteSync();
      rethrow;
    }
  }

  static final math.Random _random = math.Random.secure();

  static void _setMode(String path, int mode) {
    final Pointer<Utf8> name = path.toNativeUtf8();
    _chmod(name, mode);
    malloc.free(name);
  }

  static final int Function(Pointer<Utf8>, int) _chmod = DynamicLibrary.process()
      .lookupFunction<Int32 Function(Pointer<Utf8>, Uint32), int Function(Pointer<Utf8>, int)>('chmod');

  void _removeEmpty(String folder) {
    try {
      for (String at = folder; at.isNotEmpty; at = parentOf(at)) {
        Directory('$root/$at').deleteSync();
      }
    } on FileSystemException {
      // The folder still holds something.
      return;
    }
  }
}
