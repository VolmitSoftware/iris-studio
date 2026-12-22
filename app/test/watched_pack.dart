import 'dart:collection';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';

/// A pack that notes each name that Studio asks an object for and that the class of the object does not have.
class WatchedPack extends Pack {
  final Schemas schemas;
  final Set<String> strangers;
  WatchedPack(Pack pack, this.schemas, [Set<String>? strangers])
    : strangers = strangers ?? <String>{},
      super(pack.key, pack.files);

  @override
  Json read(String path) => _Watched(this, schemas.root(Schemas.forPath(path)), super.read(path), Schemas.forPath(path));

  @override
  Pack edit(Map<String, Uint8List?> changes, {String? key}) =>
      WatchedPack(super.edit(changes, key: key), schemas, strangers);

  Object? _watch(Json node, Object? value) => switch (value) {
    final Json object => _Watched(this, node, object),
    final List<dynamic> list => _WatchedList(this, node, list),
    _ => value,
  };
}

class _Watched extends MapBase<String, dynamic> {
  final WatchedPack pack;
  final Json inner;
  final Setting form;
  final String owner;
  _Watched(WatchedPack pack, Json node, Json inner, [String? type]) : this._(pack, pack.schemas.resolve(node, inner), inner, type);
  _Watched._(this.pack, this.form, this.inner, String? type) : owner = type ?? form.definition?.split('-').last ?? '';

  bool _asked(Object? key) {
    final Json? settings = form['properties'] as Json?;
    final bool known = settings == null || form.containsKey('additionalProperties') || settings.containsKey(key);
    if (!known && key is String) pack.strangers.add('$owner $key');
    return known;
  }

  @override
  dynamic operator [](Object? key) =>
      _asked(key) ? pack._watch(pack.schemas.property(form, key), inner[key]) : inner[key];

  @override
  bool containsKey(Object? key) {
    _asked(key);
    return inner.containsKey(key);
  }

  @override
  void operator []=(String key, dynamic value) {
    _asked(key);
    inner[key] = value;
  }

  @override
  Iterable<String> get keys => inner.keys;
  @override
  void clear() => inner.clear();
  @override
  dynamic remove(Object? key) => inner.remove(key);
}

class _WatchedList extends ListBase<dynamic> {
  final WatchedPack pack;
  final Setting form;
  final List<dynamic> inner;
  _WatchedList(this.pack, Json node, this.inner) : form = pack.schemas.resolve(node, inner);

  @override
  int get length => inner.length;
  @override
  set length(int value) => inner.length = value;
  @override
  dynamic operator [](int index) => pack._watch(pack.schemas.property(form, index), inner[index]);
  @override
  void operator []=(int index, dynamic value) => inner[index] = value;
}
