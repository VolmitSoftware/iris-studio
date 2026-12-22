import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:web/web.dart' as web;

/// Drafts and settings in IndexedDB. localStorage is too small for a pack.
///
/// `drafts` holds the settings, the draft list and one "token:key" text per
/// draft. `files` holds a record per file, `history` the revision index of
/// each draft and a record per older version.
class BrowserStorage implements DraftStore {
  static const int _version = 3;
  static const String _list = 'recent';
  static const List<String> _stores = <String>['drafts', 'files', 'history'];
  // One task should not have to copy a whole pack.
  static const int _batch = 256;
  // Chromium refuses a value of 127 MiB, and the whole transaction with it.
  static const int _largest = 120 << 20;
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
      fail('Draft storage unavailable');
      return ready.future;
    }
    request.onupgradeneeded = ((web.Event _) {
      final web.IDBDatabase database = request.result as web.IDBDatabase;
      for (final String store in _stores) {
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
          'Close the other Iris Studio windows to update the draft storage',
        ),
      );
    }).toJS;
    request.onerror =
        ((web.Event _) => fail('Draft storage unavailable')).toJS;
    return ready.future;
  }

  /// A transaction ends as soon as nobody uses it, so [body] has to start its
  /// requests before it waits for anything.
  Future<T> _transaction<T>(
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

  static web.IDBKeyRange _range(String id, [String? after]) =>
      web.IDBKeyRange.bound(
        (after ?? '$id/').toJS,
        '${id}0'.toJS,
        after != null,
        true,
      );

  Future<String?> read(String key) => _transaction(
    const <String>['drafts'],
    'readonly',
    (web.IDBTransaction tx) async {
      final web.IDBRequest request = tx.objectStore('drafts').get(key.toJS);
      await _finished(tx);
      return (request.result as JSString?)?.toDart;
    },
  );

  Future<void> write(String key, String value) => _transaction(
    const <String>['drafts'],
    'readwrite',
    (web.IDBTransaction tx) {
      tx.objectStore('drafts').put(value.toJS, key.toJS);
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
    if (records.any((Uint8List? bytes) => (bytes?.length ?? 0) > _largest)) {
      return DraftResult.full;
    }
    return _transaction(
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
    if (commit.base == null) files.delete(_range(id));
    if (commit.base == null || commit.history == null) {
      history
        ..delete(id.toJS)
        ..delete(_range(id));
    }
    if (commit.history case final HistoryChange change) {
      history.put(change.index.toJS, id.toJS);
      change.records.forEach((int version, Uint8List? bytes) {
        _put(history, '$id/$version', bytes);
      });
    }
    drafts.put('${commit.token}:${commit.pack.key}'.toJS, id.toJS);
    final web.IDBRequest listed = drafts.get(_list.toJS);
    listed.onsuccess = ((web.Event _) {
      final Map<String, String> labels = _labels(listed.result)..remove(id);
      labels[id] = commit.label;
      drafts.put(jsonEncode(labels).toJS, _list.toJS);
    }).toJS;
    final Iterator<MapEntry<String, Uint8List?>> rest =
        commit.files.entries.iterator;
    void next() {
      web.IDBRequest? last;
      for (int i = 0; i < _batch && rest.moveNext(); i++) {
        last = _put(files, '$id/${rest.current.key}', rest.current.value);
      }
      last?.onsuccess = ((web.Event _) => next()).toJS;
    }

    next();
  }

  static web.IDBRequest _put(
    web.IDBObjectStore store,
    String key,
    Uint8List? data,
  ) {
    if (data == null) return store.delete(key.toJS);
    // Storing a view stores the whole buffer behind it.
    final Uint8List own = data.buffer.lengthInBytes == data.length
        ? data
        : Uint8List.fromList(data);
    return store.put(own.toJS, key.toJS);
  }

  @override
  Future<StoredDraft?> load(String id) => _transaction(
    _stores,
    'readonly',
    (web.IDBTransaction tx) => _load(tx, id),
  );

  static Future<StoredDraft?> _load(web.IDBTransaction tx, String id) async {
    final Future<void> done = _finished(tx);
    final web.IDBRequest manifest = tx.objectStore('drafts').get(id.toJS);
    final web.IDBObjectStore history = tx.objectStore('history');
    final web.IDBRequest index = history.get(id.toJS);
    final Map<String, Uint8List> files = _readAll(tx.objectStore('files'), id);
    final Map<String, Uint8List> records = _readAll(history, id);
    await done;
    final String? stored = (manifest.result as JSString?)?.toDart;
    if (stored == null) return null;
    final int split = stored.indexOf(':');
    if (split < 0) throw StateError('This draft cannot be read');
    final Pack pack = Pack(stored.substring(split + 1), files);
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
              for (final MapEntry<String, Uint8List> record in records.entries)
                int.parse(record.key): record.value,
            }),
    );
  }

  /// Fills the returned map until the transaction ends.
  static Map<String, Uint8List> _readAll(web.IDBObjectStore store, String id) {
    final Map<String, Uint8List> result = <String, Uint8List>{};
    void next(web.IDBKeyRange range) {
      final web.IDBRequest names = store.getAllKeys(range, _batch);
      final web.IDBRequest values = store.getAll(range, _batch);
      values.onsuccess = ((web.Event _) {
        final List<JSString> keys = (names.result as JSArray<JSString>).toDart;
        final List<JSUint8Array> data =
            (values.result as JSArray<JSUint8Array>).toDart;
        for (int i = 0; i < keys.length; i++) {
          result[keys[i].toDart.substring(id.length + 1)] = data[i].toDart;
        }
        if (keys.length == _batch) next(_range(id, keys.last.toDart));
      }).toJS;
    }

    next(_range(id));
    return result;
  }
}
