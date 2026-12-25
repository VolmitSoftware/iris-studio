import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/mojang_assets.dart';
import 'package:web/web.dart' as web;

@JS('irisPreviewSpans')
external JSObject? get _localSpans;

/// Spans of Mojang's client jar in the database [name], so they never mix
/// with drafts. Only the spans of [index] are kept there.
class SpanStore implements AssetStore {
  static const String _spans = 'spans';
  final String name;
  final Set<String> _wanted;
  SpanStore(MediaIndex index, [this.name = 'iris-studio-minecraft'])
    : _wanted = <String>{for (final MediaSpan span in index.spans) span.digest};

  late final Future<web.IDBDatabase> _database = _open();

  Future<web.IDBDatabase> _open() {
    final Completer<web.IDBDatabase> ready = Completer<web.IDBDatabase>();
    final web.IDBOpenDBRequest request = web.window.indexedDB.open(name, 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result! as web.IDBDatabase).createObjectStore(_spans);
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final web.IDBDatabase database = request.result! as web.IDBDatabase;
      database.onversionchange = ((web.Event _) => database.close()).toJS;
      ready.complete(database);
    }).toJS;
    request.onerror = ((web.Event _) => ready.completeError(StateError('Texture cache unavailable'))).toJS;
    return ready.future;
  }

  Future<JSAny?> _run(web.IDBRequest Function(web.IDBObjectStore store) work, String mode) async {
    final web.IDBTransaction transaction = (await _database).transaction(_spans.toJS, mode);
    final Completer<JSAny?> done = Completer<JSAny?>();
    final web.IDBRequest request = work(transaction.objectStore(_spans));
    transaction.oncomplete = ((web.Event _) => done.complete(request.result)).toJS;
    transaction.onabort = ((web.Event _) => done.completeError(StateError('Texture cache failed'))).toJS;
    return done.future;
  }

  @override
  Future<Uint8List?> read(String key) async {
    final Object? local = (_localSpans?.dartify() as Map<Object?, Object?>?)?[key];
    if (local is String) return base64Decode(local);
    return (await _run((web.IDBObjectStore store) => store.get(key.toJS), 'readonly') as JSUint8Array?)?.toDart;
  }

  @override
  Future<void> write(String key, Uint8List value) => _run((web.IDBObjectStore store) {
    final web.IDBRequest keys = store.getAllKeys();
    keys.onsuccess = ((web.Event _) {
      for (final JSString old in (keys.result! as JSArray<JSString>).toDart) {
        if (!_wanted.contains(old.toDart)) store.delete(old);
      }
    }).toJS;
    return store.put(value.toJS, key.toJS);
  }, 'readwrite');
}
