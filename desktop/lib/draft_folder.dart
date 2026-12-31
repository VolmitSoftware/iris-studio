import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/file_record.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/zip.dart' show crc32;

import 'disk_room.dart';
import 'packed_files.dart';

/// Drafts on disk, one folder per draft. A commit writes its files under new
/// names and then replaces `head`, the only file that says which others count.
class DraftFolder implements DraftStore {
  final Directory root;
  DraftFolder(this.root);

  static const int _maxEdits = 32;
  static const int _inline = 1 << 20;
  static final RegExp _id = RegExp(r'^pack-[0-9]+$');
  // File locks do not hold back the process that owns them.
  static final Map<String, Future<void>> _turns = <String, Future<void>>{};

  Directory _folder(String id) {
    if (!_id.hasMatch(id)) throw ArgumentError.value(id, 'id');
    return Directory('${root.path}/$id');
  }

  static Future<T> _alone<T>(Directory folder, Future<T> Function() body) async {
    final Future<void>? before = _turns[folder.path];
    final Completer<void> done = Completer<void>();
    _turns[folder.path] = done.future;
    try {
      await before;
      final RandomAccessFile lock = await File(
        '${folder.path}/lock',
      ).open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        return await body();
      } finally {
        await lock.close();
      }
    } finally {
      if (identical(_turns[folder.path], done.future)) {
        _turns.remove(folder.path)?.ignore();
      }
      done.complete();
    }
  }

  @override
  Future<Map<String, String>> list() async {
    final List<(int, String, String)> found = <(int, String, String)>[];
    if (!await root.exists()) return <String, String>{};
    // Keep the number of open heads bounded, and keep directory order for tied dates.
    final batch = <(Directory, String)>[];
    Future<void> readBatch() async {
      final entries = await Future.wait([
        for (final (folder, id) in batch) _listing(folder, id),
      ]);
      found.addAll(entries.nonNulls);
      batch.clear();
    }

    await for (final FileSystemEntity folder in root.list(followLinks: false)) {
      final String id = folder.path.split(Platform.pathSeparator).last;
      if (folder is! Directory || !_id.hasMatch(id)) continue;
      batch.add((folder, id));
      if (batch.length == 8) await readBatch();
    }
    if (batch.isNotEmpty) await readBatch();
    found.sort(((int, String, String) a, (int, String, String) b) => a.$1.compareTo(b.$1));
    return <String, String>{
      for (final (int _, String id, String label) in found) id: label,
    };
  }

  static Future<(int, String, String)?> _listing(Directory folder, String id) async {
    try {
      final _Head? head = await _Head.read(folder);
      if (head != null) return (head.saved, id, head.label);
      if (DateTime.now().difference((await folder.stat()).modified) >
          const Duration(days: 1)) {
        // The first save of this draft never finished.
        await folder.delete(recursive: true);
      }
      return null;
    } on FormatException {
      return (0, id, 'Damaged draft');
    }
  }

  @override
  Future<StoredDraft?> load(String id) async {
    final Directory folder = _folder(id);
    if (!await File('${folder.path}/head').exists()) return null;
    return _alone(folder, () => _read(folder.path));
  }

  static Future<StoredDraft> _read(String path) => Isolate.run(() {
    final _Head head = _Head.decode(File('$path/head').readAsStringSync());
    final Map<String, Uint8List?> files = <String, Uint8List?>{};
    for (final _Part part in head.files) {
      files.addAll(FileRecord.decode(part.readSync(path)).files);
    }
    files.removeWhere((String _, Uint8List? data) => data == null);
    final Pack pack = Pack(head.key, files.cast<String, Uint8List>());
    if (!pack.files.containsKey(pack.dimension)) {
      throw const FormatException('Draft dimension is missing');
    }
    final String? history = head.history;
    return StoredDraft(
      pack,
      head.token,
      history == null
          ? null
          : StoredHistory(history, <int, Uint8List>{
              for (final MapEntry<int, _Part> record in head.records.entries)
                record.key: record.value.readSync(path),
            }),
    );
  });

  @override
  Future<DraftResult> commit(DraftCommit commit) async {
    final Directory folder = _folder(commit.id);
    try {
      if (commit.base == null) {
        await folder.create(recursive: true);
      } else if (!await File('${folder.path}/head').exists()) {
        return DraftResult.missing;
      }
      return await _alone(folder, () => _commit(folder, commit));
    } on FileSystemException catch (error) {
      if (noRoom(error)) return DraftResult.full;
      rethrow;
    }
  }

  @override
  Future<void> delete(String id) async {
    final Directory folder = _folder(id);
    if (!await folder.exists()) return;
    // Without a head the rest is no draft any more, whatever stops this.
    await _alone(folder, () async {
      final File head = File('${folder.path}/head');
      if (await head.exists()) await head.delete();
    });
    await folder.delete(recursive: true);
  }

  static Future<DraftResult> _commit(
    Directory folder,
    DraftCommit commit,
  ) async {
    final _Head? old = await _Head.read(folder);
    if (commit.base != null && old?.token != commit.base) {
      return old == null ? DraftResult.missing : DraftResult.changed;
    }
    final _Head head;
    try {
      head = await _write(folder, commit, commit.base == null ? null : old);
    } catch (_) {
      await _sweep(folder, old);
      rethrow;
    }
    await _sweep(folder, head);
    return DraftResult.saved;
  }

  static Future<_Head> _write(
    Directory folder,
    DraftCommit commit,
    _Head? old,
  ) async {
    Future<_Part> put(String name, (Uint8List, int) content) async {
      await File(
        '${folder.path}/$name',
      ).writeAsBytes(content.$1, flush: true);
      return _Part(name, content.$1.length, content.$2);
    }

    final List<_Part> parts = old?.files ?? const <_Part>[];
    int edits = _size(commit.files);
    for (final _Part part in parts.skip(1)) {
      edits += part.length;
    }
    final String name = '${commit.token}.files';
    final List<_Part> files;
    if (parts.isEmpty || edits > parts.first.length ~/ 2) {
      files = <_Part>[await put(name, await _encode(commit.pack.files))];
    } else if (commit.files.isEmpty) {
      files = parts;
    } else if (parts.length > _maxEdits) {
      files = <_Part>[
        parts.first,
        await put(
          name,
          await _merge(folder.path, parts.sublist(1), commit.files),
        ),
      ];
    } else {
      files = <_Part>[...parts, await put(name, await _encode(commit.files))];
    }

    final Map<int, _Part> records = <int, _Part>{
      if (commit.history != null) ...?old?.records,
    };
    if (commit.history case final HistoryChange change) {
      for (final MapEntry<int, Uint8List?> record in change.records.entries) {
        if (record.value case final Uint8List bytes) {
          records[record.key] = await put(
            '${commit.token}.${record.key}',
            (bytes, crc32(bytes)),
          );
        } else {
          records.remove(record.key);
        }
      }
    }
    final _Head head = _Head(
      token: commit.token,
      key: commit.pack.key,
      label: commit.label,
      saved: DateTime.now().microsecondsSinceEpoch,
      files: files,
      history: commit.history?.index,
      records: records,
    );
    final File next = File('${folder.path}/head.new');
    await next.writeAsBytes(utf8.encode(head.encode()), flush: true);
    await next.rename('${folder.path}/head');
    return head;
  }

  /// Removes what [head] does not name. What stays because of an error goes
  /// with the next save.
  static Future<void> _sweep(Directory folder, _Head? head) async {
    final Set<String> used = <String>{
      'head',
      'lock',
      if (head != null)
        for (final _Part part in head.files.followedBy(head.records.values))
          part.name,
    };
    try {
      await for (final FileSystemEntity file in folder.list()) {
        final String name = file.path.split(Platform.pathSeparator).last;
        if (!used.contains(name)) await File('${folder.path}/$name').delete();
      }
    } on FileSystemException {
      return;
    }
  }

  static int _size(Map<String, Uint8List?> files) {
    int size = 0;
    for (final Uint8List? data in files.values) {
      size += data?.length ?? 0;
    }
    return size;
  }

  static (Uint8List, int) _sealed(Map<String, Uint8List?> files) {
    final Uint8List bytes = FileRecord(const <String, dynamic>{}, files).encode();
    return (bytes, crc32(bytes));
  }

  static Future<(Uint8List, int)> _encode(
    Map<String, Uint8List?> files,
  ) async => _size(files) < _inline ? _sealed(files) : await _encodeAway(PackedFiles(files));

  static Future<(Uint8List, int)> _encodeAway(PackedFiles files) => Isolate.run(() => _sealed(files.open()));

  static Future<(Uint8List, int)> _merge(
    String folder,
    List<_Part> parts,
    Map<String, Uint8List?> files,
  ) => Isolate.run(
    () => _sealed(<String, Uint8List?>{
      for (final _Part part in parts)
        ...FileRecord.decode(part.readSync(folder)).files,
      ...files,
    }),
  );
}

class _Part {
  final String name;
  final int length, crc;
  const _Part(this.name, this.length, this.crc);

  static _Part decode(Object? value) => switch (value) {
    [final String name, final int length, final int crc] => _Part(
      name,
      length,
      crc,
    ),
    _ => throw _Head.damaged,
  };

  Uint8List readSync(String folder) {
    final Uint8List bytes = File('$folder/$name').readAsBytesSync();
    if (bytes.length != length || crc32(bytes) != crc) throw _Head.damaged;
    return bytes;
  }
}

class _Head {
  static const FormatException damaged = FormatException(
    'This draft is damaged',
  );
  final String token, key, label;
  final int saved;

  /// The whole pack and then the edits since, oldest first.
  final List<_Part> files;
  final String? history;
  final Map<int, _Part> records;
  const _Head({
    required this.token,
    required this.key,
    required this.label,
    required this.saved,
    required this.files,
    required this.history,
    required this.records,
  });

  static Future<_Head?> read(Directory folder) async {
    final File file = File('${folder.path}/head');
    return await file.exists() ? decode(await file.readAsString()) : null;
  }

  static _Head decode(String text) {
    final Object? head = jsonDecode(text);
    if (head case {
      'token': final String token,
      'key': final String key,
      'label': final String label,
      'saved': final int saved,
      'files': final List<dynamic> files,
      'history': final String? history,
      'records': final Json records,
    } when files.isNotEmpty) {
      return _Head(
        token: token,
        key: key,
        label: label,
        saved: saved,
        files: files.map(_Part.decode).toList(),
        history: history,
        records: <int, _Part>{
          for (final MapEntry<String, dynamic> record in records.entries)
            int.parse(record.key): _Part.decode(record.value),
        },
      );
    }
    throw damaged;
  }

  static List<Object> _json(_Part part) => <Object>[
    part.name,
    part.length,
    part.crc,
  ];

  String encode() => jsonEncode(<String, Object?>{
    'token': token,
    'key': key,
    'label': label,
    'saved': saved,
    'files': files.map(_json).toList(),
    'history': history,
    'records': <String, Object>{
      for (final MapEntry<int, _Part> record in records.entries)
        '${record.key}': _json(record.value),
    },
  });
}
