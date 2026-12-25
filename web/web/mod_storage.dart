import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/mod_store.dart';
import 'package:web/web.dart' as web;

import 'storage.dart';

/// Mods in IndexedDB under `draft/key`: what the server said and the archive. What was built from a mod is under
/// `draft/key/built`.
class BrowserMods implements ModStore {
  static const String _built = '/built';
  final BrowserStorage _storage;
  const BrowserMods(this._storage);

  Future<T> _run<T>(String mode, T Function() Function(web.IDBObjectStore store) body) =>
      _storage.transaction(const <String>[BrowserStorage.mods], mode, (web.IDBTransaction tx) {
        final Completer<T> result = Completer<T>();
        final web.IDBObjectStore store = tx.objectStore(BrowserStorage.mods);
        final T Function() read = body(store);
        tx.oncomplete = ((web.Event _) => result.complete(read())).toJS;
        tx.onabort = ((web.Event _) => result.completeError(
          tx.error?.name == 'QuotaExceededError' ? const _Full() : StateError(tx.error?.message ?? 'The mod storage was interrupted'),
        )).toJS;
        return result.future;
      });

  static web.IDBKeyRange _all(String draft) => web.IDBKeyRange.bound('$draft/'.toJS, '${draft}0'.toJS, false, true);

  @override
  Future<bool> holds(String draft) => _run('readonly', (web.IDBObjectStore store) {
    final web.IDBRequest count = store.count(_all(draft));
    return () => (count.result as JSNumber).toDartInt > 0;
  });

  @override
  Future<List<StoredMod>> load(String draft) => _run('readonly', (web.IDBObjectStore store) {
    final web.IDBKeyRange range = _all(draft);
    final web.IDBRequest names = store.getAllKeys(range), values = store.getAll(range);
    return () {
      final List<JSAny> all = (values.result as JSArray<JSAny>).toDart;
      final Map<String, JSAny> found = <String, JSAny>{
        for (final (int i, JSString key) in (names.result as JSArray<JSString>).toDart.indexed) key.toDart.substring(draft.length + 1): all[i],
      };
      return <StoredMod>[
        for (final MapEntry<String, JSAny>(:String key, :JSAny value) in found.entries)
          if (!key.endsWith(_built))
            if ((value as JSArray<JSAny>).toDart case final List<JSAny> mod)
              StoredMod(
                key,
                (mod[1] as JSUint8Array).toDart,
                (mod[0] as JSString).toDart,
                (found['$key$_built'] as JSString?)?.toDart ?? '',
              ),
      ];
    };
  });

  @override
  Future<bool> keep(String draft, StoredMod mod) async {
    if (mod.archive.length > BrowserStorage.largest) return false;
    final Uint8List archive = BrowserStorage.own(mod.archive);
    return _put('$draft/${mod.key}', <JSAny>[mod.server.toJS, archive.toJS].toJS);
  }

  @override
  Future<bool> keepBuilt(String draft, String key, String built) => _put('$draft/$key$_built', built.toJS);

  Future<bool> _put(String key, JSAny value) async {
    try {
      await _run<void>('readwrite', (web.IDBObjectStore store) {
        store.put(value, key.toJS);
        return () {};
      });
      return true;
    } on _Full {
      return false;
    }
  }

  @override
  Future<void> drop(String draft, String key) => _run<void>('readwrite', (web.IDBObjectStore store) {
    store
      ..delete('$draft/$key'.toJS)
      ..delete('$draft/$key$_built'.toJS);
    return () {};
  });

  @override
  Future<void> forget(String draft) => _run<void>('readwrite', (web.IDBObjectStore store) {
    store.delete(_all(draft));
    return () {};
  });
}

class _Full implements Exception {
  const _Full();
}
