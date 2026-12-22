import 'dart:collection';
import 'dart:typed_data';

void checkPath(String path) {
  int start = 0;
  for (int i = 0; i <= path.length; i++) {
    final int unit = i == path.length ? 0x2f : path.codeUnitAt(i);
    if (unit < 0x20 || unit == 0x5c || unit == 0x3a) throw _unsafe(path);
    if (unit != 0x2f) continue;
    final int length = i - start;
    // This also covers the segments "." and "..".
    final int last = length == 0 ? 0x2e : path.codeUnitAt(i - 1);
    if (last == 0x2e ||
        last == 0x20 ||
        length == 4 && path.substring(start, i).toLowerCase() == '.git' ||
        length == 20 &&
            path.substring(start, i).toLowerCase() == 'service-account.json') {
      throw _unsafe(path);
    }
    start = i + 1;
  }
}

FormatException _unsafe(String path) =>
    FormatException('Unsafe pack path: $path');

/// An immutable map that shares its base with the maps made from it. A change
/// costs as much as the change, not as much as the map.
final class Layered<V extends Object> extends UnmodifiableMapBase<String, V> {
  static const int _limit = 256;
  final Map<String, V> _base;
  // A null hides an entry of the base.
  final Map<String, V?> _edits;
  @override
  final int length;

  /// Takes ownership of [source].
  Layered(Map<String, V> source) : this._(source, const {}, source.length);
  const Layered._(this._base, this._edits, this.length);

  @override
  V? operator [](Object? key) {
    if (_edits.isEmpty) return _base[key];
    final V? edit = _edits[key];
    return edit != null || _edits.containsKey(key) ? edit : _base[key];
  }

  @override
  bool containsKey(Object? key) => this[key] != null;

  @override
  Iterable<String> get keys => _edits.isEmpty
      ? _base.keys
      : _base.keys
            .where((String key) => _edits[key] != null || !_edits.containsKey(key))
            .followedBy(
              _edits.keys.where(
                (String key) => _edits[key] != null && !_base.containsKey(key),
              ),
            );

  /// Sets the given entries. A null removes one.
  Layered<V> change(Map<String, V?> changes) {
    if (changes.isEmpty) return this;
    if (_edits.length + changes.length > _limit) {
      final Map<String, V> flat = Map<String, V>.of(this);
      changes.forEach((String key, V? value) {
        value == null ? flat.remove(key) : flat[key] = value;
      });
      return Layered<V>(flat);
    }
    final Map<String, V?> edits = Map<String, V?>.of(_edits);
    int count = length;
    changes.forEach((String key, V? value) {
      count += (value == null ? 0 : 1) - (containsKey(key) ? 1 : 0);
      identical(_base[key], value) ? edits.remove(key) : edits[key] = value;
    });
    return Layered<V>._(_base, edits, count);
  }

  /// The keys whose values are not the same object in both maps.
  Set<String> difference(Layered<V> other) {
    if (identical(this, other)) return <String>{};
    final bool shared = identical(_base, other._base);
    return <String>{
      for (final String key in shared ? _edits.keys : keys)
        if (!identical(this[key], other[key])) key,
      for (final String key in shared ? other._edits.keys : other.keys)
        if (!identical(this[key], other[key])) key,
    };
  }
}

/// The checked files of one pack revision.
class PackFiles extends UnmodifiableMapBase<String, Uint8List> {
  final Layered<Uint8List> _files;
  // Names of the shared base by their lower case form.
  final Map<String, String> _names;

  factory PackFiles(Map<String, Uint8List> source) => source is PackFiles
      ? source
      : PackFiles._checked(
          Layered<Uint8List>(Map<String, Uint8List>.of(source)),
        );
  factory PackFiles._checked(Layered<Uint8List> files) {
    final Map<String, String> names = <String, String>{};
    for (final String name in files.keys) {
      checkPath(name);
      final String folded = name.toLowerCase();
      if (names.containsKey(folded)) throw _duplicate(name);
      names[folded] = name;
    }
    return PackFiles._(files, names);
  }
  const PackFiles._(this._files, this._names);

  static FormatException _duplicate(String name) =>
      FormatException('Duplicate path: $name');

  @override
  int get length => _files.length;
  @override
  Iterable<String> get keys => _files.keys;
  @override
  Uint8List? operator [](Object? key) => _files[key];
  @override
  bool containsKey(Object? key) => _files.containsKey(key);

  Set<String> difference(PackFiles other) => _files.difference(other._files);

  /// Writes the given files. A null removes one.
  PackFiles change(Map<String, Uint8List?> changes) {
    final Layered<Uint8List> next = _files.change(changes);
    if (identical(next, _files)) return this;
    if (!identical(next._base, _files._base)) return PackFiles._checked(next);
    for (final MapEntry<String, Uint8List?> change in changes.entries) {
      final String name = change.key;
      if (change.value == null || containsKey(name)) continue;
      checkPath(name);
      final String folded = name.toLowerCase();
      final String? base = _names[folded];
      if (base != null && base != name && next.containsKey(base) ||
          next._edits.entries.any(
            (MapEntry<String, Uint8List?> other) =>
                other.value != null &&
                other.key != name &&
                other.key.toLowerCase() == folded,
          )) {
        throw _duplicate(name);
      }
    }
    return PackFiles._(next, _names);
  }
}
