import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/mod_store.dart';

import 'disk_room.dart';

/// Mods on disk, one folder per draft and one file per mod: the length of what the server said, that text and the archive.
/// What was built from a mod is in a file beside it.
class ModFolder implements ModStore {
  final Directory root;
  const ModFolder(this.root);

  static const String _ending = '.mod', _built = '.built';
  static final RegExp _draft = RegExp(r'^pack-[0-9]+$');

  Directory _folder(String draft) {
    if (!_draft.hasMatch(draft)) throw ArgumentError.value(draft, 'draft');
    return Directory('${root.path}/$draft');
  }

  @override
  Future<bool> holds(String draft) async {
    final Directory folder = _folder(draft);
    return await folder.exists() && await folder.list(followLinks: false).any((FileSystemEntity file) => file.path.endsWith(_ending));
  }

  @override
  Future<List<StoredMod>> load(String draft) {
    final String path = _folder(draft).path;
    return Isolate.run(() => _read(path));
  }

  static List<StoredMod> _read(String path) {
    final Directory folder = Directory(path);
    if (!folder.existsSync()) return <StoredMod>[];
    final List<StoredMod> found = <StoredMod>[];
    for (final FileSystemEntity file in folder.listSync(followLinks: false)) {
      final String name = file.path.split(Platform.pathSeparator).last;
      if (file is! File || !name.endsWith(_ending)) continue;
      final String key = name.substring(0, name.length - _ending.length);
      if (!StoredMod.pattern.hasMatch(key)) continue;
      final Uint8List bytes = file.readAsBytesSync();
      final int text = bytes.length < 4 ? -1 : ByteData.sublistView(bytes).getUint32(0, Endian.little);
      if (text < 0 || 4 + text > bytes.length) {
        found.add(StoredMod(key, Uint8List(0)));
        continue;
      }
      final File built = File('$path/$key$_built');
      found.add(StoredMod(
        key,
        Uint8List.sublistView(bytes, 4 + text),
        utf8.decode(Uint8List.sublistView(bytes, 4, 4 + text), allowMalformed: true),
        built.existsSync() ? utf8.decode(built.readAsBytesSync(), allowMalformed: true) : '',
      ));
    }
    return found..sort((StoredMod a, StoredMod b) => a.key.compareTo(b.key));
  }

  @override
  Future<bool> keep(String draft, StoredMod mod) {
    final Uint8List text = utf8.encode(mod.server);
    final BytesBuilder bytes = BytesBuilder(copy: false)
      ..add(Uint8List.sublistView(ByteData(4)..setUint32(0, text.length, Endian.little)))
      ..add(text)
      ..add(mod.archive);
    return _write(draft, '${mod.key}$_ending', bytes.takeBytes());
  }

  @override
  Future<bool> keepBuilt(String draft, String key, String built) => _write(draft, '${_checked(key)}$_built', utf8.encode(built));

  static String _checked(String key) => StoredMod.pattern.hasMatch(key) ? key : throw ArgumentError.value(key, 'key');

  Future<bool> _write(String draft, String name, Uint8List bytes) async {
    final Directory folder = _folder(draft);
    final File next = File('${folder.path}/$name.new');
    try {
      await folder.create(recursive: true);
      await next.writeAsBytes(bytes, flush: true);
      await next.rename('${folder.path}/$name');
      return true;
    } on FileSystemException catch (error) {
      try {
        await next.delete();
      } on FileSystemException {
        // The next save of this mod writes over it.
      }
      if (noRoom(error)) return false;
      rethrow;
    }
  }

  @override
  Future<void> drop(String draft, String key) async {
    final String path = '${_folder(draft).path}/${_checked(key)}';
    for (final String ending in const <String>[_ending, _built]) {
      final File file = File('$path$ending');
      if (await file.exists()) await file.delete();
    }
  }

  @override
  Future<void> forget(String draft) async {
    final Directory folder = _folder(draft);
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}
