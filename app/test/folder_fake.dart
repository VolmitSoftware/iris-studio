import 'dart:typed_data';

import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/pack_files.dart';

/// A folder that only exists in memory.
class FakeFolder implements LinkedFolder {
  final Map<String, Uint8List> disk;

  /// The files that cannot be written, with the reason.
  final Map<String, String> refuse = <String, String>{};
  final List<Map<String, Uint8List?>> writes = <Map<String, Uint8List?>>[];
  bool closed = false;

  /// The editor settings and schemas in the folder.
  final Map<String, Uint8List> project = <String, Uint8List>{};
  final List<Set<String>> projectWrites = <Set<String>>[];
  Map<String, Uint8List> agreed = <String, Uint8List>{};

  /// What [remember] kept for each draft.
  final Map<String, Map<String, Uint8List>> notes;
  FakeFolder(Map<String, Uint8List> files, {Map<String, Map<String, Uint8List>>? notes})
    : disk = Map<String, Uint8List>.of(files),
      notes = notes ?? <String, Map<String, Uint8List>>{};

  @override
  String path = '/packs/frost';
  @override
  String get name => path.split('/').last;
  @override
  void Function(FolderNews news)? onNews;

  /// Another program changes files.
  void change(Map<String, Uint8List?> files, {Map<String, String> unread = const <String, String>{}, bool missing = false}) {
    _put(files);
    onNews?.call(FolderNews(files, unread: unread, missing: missing));
  }

  void _put(Map<String, Uint8List?> files) => files.forEach((String file, Uint8List? bytes) {
    bytes == null ? disk.remove(file) : disk[file] = bytes;
  });

  @override
  Future<FolderWrite> write(Map<String, Uint8List?> files) async {
    writes.add(files);
    final Map<String, String> failed = <String, String>{
      for (final String file in files.keys)
        if (refuse[file] case final String reason) file: reason,
    };
    _put(<String, Uint8List?>{
      for (final MapEntry<String, Uint8List?> file in files.entries)
        if (!failed.containsKey(file.key)) file.key: file.value,
    });
    agree(files.keys);
    return FolderWrite(failed: failed);
  }

  @override
  Future<Map<String, Uint8List>> readProject(Iterable<String> paths) async =>
      <String, Uint8List>{for (final String file in paths) file: ?project[file]};
  @override
  Future<void> writeProject(Map<String, Uint8List> files, Map<String, Uint8List> present) async {
    projectWrites.add(files.keys.toSet());
    project.addAll(files);
  }

  @override
  void agree(Iterable<String> paths) {
    for (final String file in paths) {
      if (disk[file] case final Uint8List bytes) {
        agreed[file] = bytes;
      } else {
        agreed.remove(file);
      }
    }
  }

  @override
  Future<void> remember(String draft) async => notes[draft] = Map<String, Uint8List>.of(agreed);
  @override
  void look() => change(const <String, Uint8List?>{});
  @override
  void close() => closed = true;
}

/// One folder and the drafts that are linked to it.
class FakeFolders implements FolderLinks {
  final Map<String, Uint8List> disk;
  final Map<String, Map<String, Uint8List>> notes = <String, Map<String, Uint8List>>{};
  final List<FakeFolder> opened = <FakeFolder>[];
  FakeFolders(Map<String, Uint8List> files) : disk = Map<String, Uint8List>.of(files);
  FakeFolder get folder => opened.last;

  FakeFolder _add() {
    final Map<String, Uint8List> files = opened.lastOrNull?.disk ?? disk;
    opened.add(FakeFolder(files, notes: notes));
    return folder;
  }

  @override
  Future<void> Function()? beforeExit;
  @override
  Future<String?> pick() async => '/packs/frost';
  @override
  Future<String?> draftOf(String path) async => notes.keys.lastOrNull;
  @override
  Future<Map<String, String>> places() async => <String, String>{for (final String draft in notes.keys) draft: '/packs/frost'};
  @override
  Future<(LinkedFolder, PackFiles)> open(String path) async => (_add(), PackFiles(folder.disk));

  @override
  Future<ReopenedFolder?> reopen(String draft, PackFiles local, {String? path}) async {
    final Map<String, Uint8List>? last = notes[draft];
    if (last == null) return null;
    final FakeFolder now = _add()..agreed = Map<String, Uint8List>.of(last);
    final PackFiles base = PackFiles(last);
    return ReopenedFolder(now, base, FolderNews(<String, Uint8List?>{
      for (final String file in base.difference(PackFiles(now.disk))) file: now.disk[file],
    }));
  }

  @override
  Future<void> forget(String draft) async => notes.remove(draft);
}
