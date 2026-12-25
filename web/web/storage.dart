import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/sketch_codec.dart' show Parcel;
import 'package:web/web.dart' as web;

/// Drafts and settings in IndexedDB. localStorage is too small for a pack.
///
/// `drafts` holds the settings, the draft list and one "token:key" text per
/// draft. `files` holds the pack of the first save in few large records and
/// then a record per changed file, which is null for a removed one. `history`
/// holds the revision index of each draft and a record per older version.
class BrowserStorage implements DraftStore {
  static const int _version = 4;
  static const String _list = 'recent';
  static const List<String> _stores = <String>['drafts', 'files', 'history'];

  /// The added mods of the drafts, see `mod_storage.dart`.
  static const String mods = 'mods';
  // One task should not have to copy a whole pack.
  static const int _batch = 256;
  static const int _bundle = 8 << 20;
  // Chromium refuses a value of 127 MiB, and the whole transaction with it.
  static const int largest = 120 << 20;
  static final RegExp _id = RegExp(r'^pack-[0-9]+$');
  Future<web.IDBDatabase>? _database;

  Future<web.IDBDatabase> _connect() {
    final Completer<web.IDBDatabase> ready = Completer<web.IDBDatabase>();
    void fail(String message) {
      if (!ready.isCompleted) ready.completeError(StateError(message));
    }

    final web.IDBOpenDBRequest request;
    try {
      request = web.window.indexedDB.open('iris-studio', _version);
    } catch (_) {
      fail('The browser refused to open the draft storage.');
      return ready.future;
    }
    request.onupgradeneeded = ((web.Event _) {
      final web.IDBDatabase database = request.result as web.IDBDatabase;
      for (final String store in <String>[..._stores, mods]) {
        if (!database.objectStoreNames.contains(store)) {
          database.createObjectStore(store);
        }
      }
      // Earlier versions kept the history of a draft as one text.
      request.transaction!
          .objectStore('drafts')
          .delete(web.IDBKeyRange.bound('history-'.toJS, 'history.'.toJS));
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final web.IDBDatabase database = request.result as web.IDBDatabase;
      if (ready.isCompleted) {
        database.close();
        return;
      }
      database.onversionchange = ((web.Event _) {
        database.close();
        _database = null;
      }).toJS;
      database.onclose = ((web.Event _) => _database = null).toJS;
      ready.complete(database);
    }).toJS;
    // Another window lets go after its running save.
    request.onblocked = ((web.Event _) {
      Timer(
        const Duration(seconds: 5),
        () => fail(
          'Close the other Iris Studio windows to update the draft storage.',
        ),
      );
    }).toJS;
    request.onerror =
        ((web.Event _) => fail('The browser refused to open the draft storage.')).toJS;
    return ready.future;
  }

  /// A transaction ends as soon as nobody uses it, so [body] has to start its
  /// requests before it waits for anything.
  Future<T> transaction<T>(
    List<String> stores,
    String mode,
    Future<T> Function(web.IDBTransaction tx) body,
  ) async {
    for (int attempt = 0; ; attempt++) {
      final Future<web.IDBDatabase> opening = _database ??= _connect();
      final web.IDBTransaction tx;
      try {
        tx = (await opening).transaction(
          <JSString>[for (final String store in stores) store.toJS].toJS,
          mode,
        );
      } catch (_) {
        if (identical(_database, opening)) _database = null;
        // The browser may have closed the connection in the meantime.
        if (attempt > 0) rethrow;
        continue;
      }
      return body(tx);
    }
  }

  static Future<void> _finished(web.IDBTransaction tx) {
    final Completer<void> result = Completer<void>();
    tx.oncomplete = ((web.Event _) => result.complete()).toJS;
    tx.onabort = ((web.Event _) => result.completeError(
      StateError(tx.error?.message ?? 'The draft storage was interrupted'),
    )).toJS;
    return result.future;
  }

  /// The records of a draft: those of a path or a version follow a slash and
  /// the large ones a colon.
  static web.IDBKeyRange _range(String id, String sign, [String? after]) =>
      web.IDBKeyRange.bound(
        (after ?? '$id$sign').toJS,
        '$id${String.fromCharCode(sign.codeUnitAt(0) + 1)}'.toJS,
        after != null,
        true,
      );

  Future<String?> read(String key) => transaction(
    const <String>['drafts'],
    'readonly',
    (web.IDBTransaction tx) async {
      final web.IDBRequest request = tx.objectStore('drafts').get(key.toJS);
      await _finished(tx);
      return (request.result as JSString?)?.toDart;
    },
  );

  Future<void> write(String key, String value) => transaction(
    const <String>['drafts'],
    'readwrite',
    (web.IDBTransaction tx) {
      tx.objectStore('drafts').put(value.toJS, key.toJS);
      return _finished(tx);
    },
  );

  Future<void> erase(String key) => transaction(
    const <String>['drafts'],
    'readwrite',
    (web.IDBTransaction tx) {
      tx.objectStore('drafts').delete(key.toJS);
      return _finished(tx);
    },
  );

  @override
  Future<void> delete(String id) => transaction(
    _stores,
    'readwrite',
    (web.IDBTransaction tx) {
      final web.IDBObjectStore drafts = tx.objectStore('drafts')..delete(id.toJS);
      tx.objectStore('files')
        ..delete(_range(id, ':'))
        ..delete(_range(id, '/'));
      tx.objectStore('history')
        ..delete(id.toJS)
        ..delete(_range(id, '/'));
      final web.IDBRequest listed = drafts.get(_list.toJS);
      listed.onsuccess = ((web.Event _) {
        drafts.put(jsonEncode(_labels(listed.result)..remove(id)).toJS, _list.toJS);
      }).toJS;
      return _finished(tx);
    },
  );

  static Map<String, String> _labels(JSAny? text) {
    final Object? stored = text == null
        ? null
        : jsonDecode((text as JSString).toDart);
    return <String, String>{
      if (stored is Map)
        for (final MapEntry<Object?, Object?> entry in stored.entries)
          if (_id.hasMatch('${entry.key}')) '${entry.key}': '${entry.value}',
    };
  }

  @override
  Future<Map<String, String>> list() async =>
      _labels((await read(_list))?.toJS);

  @override
  Future<DraftResult> commit(DraftCommit commit) async {
    final Iterable<Uint8List?> records =
        commit.history?.records.values ?? const <Uint8List?>[];
    if (records.any((Uint8List? bytes) => (bytes?.length ?? 0) > largest)) {
      return DraftResult.full;
    }
    return transaction(
      _stores,
      'readwrite',
      (web.IDBTransaction tx) => _commit(tx, commit),
    );
  }

  static Future<DraftResult> _commit(
    web.IDBTransaction tx,
    DraftCommit commit,
  ) {
    final Completer<DraftResult> result = Completer<DraftResult>();
    DraftResult? refused;
    tx.oncomplete =
        ((web.Event _) => result.complete(DraftResult.saved)).toJS;
    tx.onabort = ((web.Event _) {
      final DraftResult? reason =
          refused ??
          (tx.error?.name == 'QuotaExceededError' ? DraftResult.full : null);
      if (reason != null) {
        result.complete(reason);
      } else {
        result.completeError(
          StateError(tx.error?.message ?? 'Could not commit the draft'),
        );
      }
    }).toJS;
    final web.IDBObjectStore drafts = tx.objectStore('drafts');
    final web.IDBRequest manifest = drafts.get(commit.id.toJS);
    manifest.onsuccess = ((web.Event _) {
      final String? stored = (manifest.result as JSString?)?.toDart;
      if (commit.base != null && stored?.split(':').first != commit.base) {
        refused = stored == null ? DraftResult.missing : DraftResult.changed;
        tx.abort();
        return;
      }
      _write(tx, drafts, commit);
    }).toJS;
    return result.future;
  }

  static void _write(
    web.IDBTransaction tx,
    web.IDBObjectStore drafts,
    DraftCommit commit,
  ) {
    final String id = commit.id;
    final web.IDBObjectStore files = tx.objectStore('files');
    final web.IDBObjectStore history = tx.objectStore('history');
    if (commit.base == null) {
      files
        ..delete(_range(id, ':'))
        ..delete(_range(id, '/'));
    }
    if (commit.base == null || commit.history == null) {
      history
        ..delete(id.toJS)
        ..delete(_range(id, '/'));
    }
    if (commit.history case final HistoryChange change) {
      history.put(change.index.toJS, id.toJS);
      change.records.forEach((int version, Uint8List? bytes) {
        final JSString key = '$id/$version'.toJS;
        bytes == null
            ? history.delete(key)
            : history.put(own(bytes).toJS, key);
      });
    }
    drafts.put('${commit.token}:${commit.pack.key}'.toJS, id.toJS);
    final web.IDBRequest listed = drafts.get(_list.toJS);
    listed.onsuccess = ((web.Event _) {
      final Map<String, String> labels = _labels(listed.result)..remove(id);
      labels[id] = commit.label;
      drafts.put(jsonEncode(labels).toJS, _list.toJS);
    }).toJS;
    final Iterator<(String, JSAny?)> rest =
        (commit.base == null ? _bundled(commit) : _changed(commit)).iterator;
    final int batch = commit.base == null ? 1 : _batch;
    void next() {
      web.IDBRequest? last;
      for (int i = 0; i < batch && rest.moveNext(); i++) {
        last = files.put(rest.current.$2, rest.current.$1.toJS);
      }
      last?.onsuccess = ((web.Event _) => next()).toJS;
    }

    next();
  }

  static Iterable<(String, JSAny?)> _changed(DraftCommit commit) =>
      commit.files.entries.map(
        (MapEntry<String, Uint8List?> file) => (
          '${commit.id}/${file.key}',
          file.value == null ? null : own(file.value!).toJS,
        ),
      );

  static Iterable<(String, JSAny?)> _bundled(DraftCommit commit) sync* {
    Map<String, Uint8List> part = <String, Uint8List>{};
    int size = 0, count = 0;
    (String, JSAny?) record() {
      final Parcel parcel = Parcel.files(part);
      part = <String, Uint8List>{};
      size = 0;
      return (
        '${commit.id}:${'${count++}'.padLeft(4, '0')}',
        <JSAny>[
          jsonEncode(parcel.meta).toJS,
          for (final TypedData array in parcel.arrays) array.jsify()!,
        ].toJS,
      );
    }

    for (final MapEntry<String, Uint8List?> file in commit.files.entries) {
      if (size > 0 && size + file.value!.length > _bundle) yield record();
      part[file.key] = file.value!;
      size += file.value!.length;
    }
    if (part.isNotEmpty) yield record();
  }

  static Map<String, Uint8List> _unbundled(JSAny? record) {
    final [JSAny meta, JSAny ends, JSAny bytes] =
        (record! as JSArray<JSAny>).toDart;
    return Parcel(jsonDecode((meta as JSString).toDart), <TypedData>[
      (ends as JSUint32Array).toDart,
      (bytes as JSUint8Array).toDart,
    ]).toFiles();
  }

  // Storing a view stores the whole buffer behind it.
  static Uint8List own(Uint8List data) =>
      data.buffer.lengthInBytes == data.length ? data : Uint8List.fromList(data);

  @override
  Future<StoredDraft?> load(String id) => transaction(
    _stores,
    'readonly',
    (web.IDBTransaction tx) => _load(tx, id),
  );

  static Future<StoredDraft?> _load(web.IDBTransaction tx, String id) async {
    final Future<void> done = _finished(tx);
    final web.IDBRequest manifest = tx.objectStore('drafts').get(id.toJS);
    final web.IDBObjectStore history = tx.objectStore('history');
    final web.IDBRequest index = history.get(id.toJS);
    final web.IDBObjectStore files = tx.objectStore('files');
    final Map<String, JSAny?> bundles = _readAll(files, id, ':', 1);
    final Map<String, JSAny?> changed = _readAll(files, id, '/', _batch);
    final Map<String, JSAny?> records = _readAll(history, id, '/', _batch);
    await done;
    final String? stored = (manifest.result as JSString?)?.toDart;
    if (stored == null) return null;
    final int split = stored.indexOf(':');
    if (split < 0) throw StateError('This draft cannot be read');
    final Map<String, Uint8List> content = <String, Uint8List>{
      for (final JSAny? bundle in bundles.values) ..._unbundled(bundle),
    };
    changed.forEach((String path, JSAny? bytes) {
      bytes == null
          ? content.remove(path)
          : content[path] = (bytes as JSUint8Array).toDart;
    });
    final Pack pack = Pack(stored.substring(split + 1), content);
    if (!pack.files.containsKey(pack.dimension)) {
      throw StateError('Draft dimension is missing');
    }
    final String? versions = (index.result as JSString?)?.toDart;
    return StoredDraft(
      pack,
      stored.substring(0, split),
      versions == null
          ? null
          : StoredHistory(versions, <int, Uint8List>{
              for (final MapEntry<String, JSAny?> record in records.entries)
                int.parse(record.key): (record.value! as JSUint8Array).toDart,
            }),
    );
  }

  /// Fills the returned map until the transaction ends.
  static Map<String, JSAny?> _readAll(
    web.IDBObjectStore store,
    String id,
    String sign,
    int batch,
  ) {
    final Map<String, JSAny?> result = <String, JSAny?>{};
    void next(web.IDBKeyRange range) {
      final web.IDBRequest names = store.getAllKeys(range, batch);
      final web.IDBRequest values = store.getAll(range, batch);
      values.onsuccess = ((web.Event _) {
        final List<JSString> keys = (names.result as JSArray<JSString>).toDart;
        final List<JSAny?> data = (values.result as JSArray<JSAny?>).toDart;
        for (int i = 0; i < keys.length; i++) {
          result[keys[i].toDart.substring(id.length + 1)] = data[i];
        }
        if (keys.length == batch) next(_range(id, sign, keys.last.toDart));
      }).toJS;
    }

    next(_range(id, sign));
    return result;
  }
}
