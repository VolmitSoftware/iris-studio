/// Browser storage behind the server profiles: a value this page could not
/// store lasts for the page only, and never outlives a removal or a reset
/// made in another tab.
library;

import 'dart:async';

import 'package:iris_studio/server/storage_area.dart';
import 'package:test/test.dart';

/// One storage area shared by this tab and another one.
final class _Area implements StorageArea {
  final Map<String, String> values = <String, String>{};

  /// Every setItem throws, as a full quota does.
  bool full = false;

  /// Every call throws, as storage the browser disabled does.
  bool disabled = false;

  @override
  String? getItem(String key) {
    if (disabled) throw StateError('SecurityError');
    return values[key];
  }

  @override
  void setItem(String key, String value) {
    if (disabled || full) throw StateError('QuotaExceededError');
    values[key] = value;
  }

  @override
  void removeItem(String key) {
    if (disabled) throw StateError('SecurityError');
    values.remove(key);
  }
}

void main() {
  late _Area area;
  late StreamController<String?> otherTabs;
  late StorageAreaKeyValueStore store;

  setUp(() {
    area = _Area();
    otherTabs = StreamController<String?>.broadcast(sync: true);
    store = StorageAreaKeyValueStore(area, otherTabs: otherTabs.stream);
  });

  tearDown(() => otherTabs.close());

  /// Another tab removes [key] (null: clears everything) and says so.
  void otherTabRemoves(String? key) {
    if (key == null) {
      area.values.clear();
    } else {
      area.values.remove(key);
    }
    otherTabs.add(key);
  }

  test('should not bring back a key another tab removed', () {
    store.write('iris.token.a', 'token');
    otherTabRemoves('iris.token.a');
    expect(store.read('iris.token.a'), isNull);
    store.write('iris.servers', '[]');
    expect(store.read('iris.token.a'), isNull);
  });

  test('should not bring back anything after another tab cleared storage', () {
    store.write('iris.servers', '[{"id":"a"}]');
    store.write('iris.token.a', 'token');
    otherTabRemoves(null);
    expect(store.read('iris.servers'), isNull);
    expect(store.read('iris.token.a'), isNull);
  });

  test('should keep a value the browser refused for this page', () {
    area.full = true;
    store.write('iris.servers', '[{"id":"a"}]');
    expect(store.read('iris.servers'), '[{"id":"a"}]');
  });

  test('should read the stored value again once the browser takes the key', () {
    area.full = true;
    store.write('iris.servers', 'refused');
    area.full = false;
    store.write('iris.servers', 'stored');
    otherTabRemoves('iris.servers');
    expect(store.read('iris.servers'), isNull);
  });

  test('should drop a refused value another tab replaced', () {
    area.full = true;
    store.write('iris.servers', 'mine');
    area.values['iris.servers'] = 'theirs';
    otherTabs.add('iris.servers');
    expect(store.read('iris.servers'), 'theirs');
  });

  test('should drop a refused value on a clear in another tab', () {
    area.full = true;
    store.write('iris.token.a', 'token');
    otherTabRemoves(null);
    expect(store.read('iris.token.a'), isNull);
  });

  test('should forget a refused value on remove', () {
    area.full = true;
    store.write('iris.token.a', 'token');
    store.remove('iris.token.a');
    expect(store.read('iris.token.a'), isNull);
  });

  test('should keep values for this page when storage is disabled', () {
    area.disabled = true;
    store.write('iris.servers', '[]');
    expect(store.read('iris.servers'), '[]');
    store.remove('iris.servers');
    expect(store.read('iris.servers'), isNull);
    final StorageAreaKeyValueStore none = StorageAreaKeyValueStore(null);
    none.write('iris.servers', '[]');
    expect(none.read('iris.servers'), '[]');
  });

  test(
    'should tell listeners after the store forgot what another tab changed',
    () {
      area.full = true;
      store.write('iris.token.a', 'token');
      final List<String?> heard = <String?>[];
      store.changes.listen(
        (String? key) => heard.add(store.read('iris.token.a')),
      );
      otherTabRemoves('iris.token.a');
      expect(heard, <String?>[null]);
    },
  );
}
