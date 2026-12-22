import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'noise.dart';
import 'pack.dart';
import 'pack_files.dart';

/// What one preview read from its pack: whole files, single fields of a
/// document, and the files it looked for in vain.
class PreviewInputs {
  final String _project;
  final NoiseAtlas? noise;
  // A style whose tile is still missing is drawn flat until it arrives.
  final int _tiles;
  // No set means every byte. An empty one means the file only had to exist.
  final Map<String, Set<String>?> _reads;
  final Map<String, Uint8List?> _files;
  final bool _all;

  PreviewInputs._(Pack pack, this.noise, this._tiles, this._reads, this._all)
    : _project = pack.key,
      _files = <String, Uint8List?>{for (final String path in _reads.keys) path: pack.files[path]};

  /// Rebuilds what another thread sent, with the page's own files. [tiles] is
  /// the noise revision that the thread had.
  factory PreviewInputs.read(Json sent, Pack pack, NoiseAtlas noise, int tiles) => PreviewInputs._(
    pack,
    noise,
    tiles,
    <String, Set<String>?>{
      for (final MapEntry<String, dynamic> e in (sent['reads'] as Json).entries)
        e.key: e.value == null ? null : <String>{...(e.value as List<dynamic>).cast<String>()},
    },
    sent['all'],
  );

  Json toJson() => <String, dynamic>{
    'all': _all,
    'reads': <String, List<String>?>{
      for (final MapEntry<String, Set<String>?> e in _reads.entries) e.key: e.value?.toList(),
    },
  };

  Iterable<String> get paths => _reads.keys;

  /// True when a preview of [next] would read the same values. The changed
  /// files are kept, so asking again for that revision is only a lookup.
  bool matches(Pack next) {
    if (_all || next.key != _project || _tiles != (noise?.revision ?? 0)) return false;
    final Map<String, Uint8List> changed = <String, Uint8List>{};
    for (final MapEntry<String, Set<String>?> e in _reads.entries) {
      final Uint8List? old = _files[e.key], now = next.files[e.key];
      if (identical(old, now)) continue;
      if (old == null || now == null || !_same(old, now, e.value)) return false;
      changed[e.key] = now;
    }
    _files.addAll(changed);
    return true;
  }

  static bool _same(Uint8List old, Uint8List now, Set<String>? fields) {
    if (fields != null && fields.isEmpty || _equal(old, now)) return true;
    if (fields == null) return false;
    try {
      final Object? a = jsonDecode(utf8.decode(old)), b = jsonDecode(utf8.decode(now));
      return a is Json &&
          b is Json &&
          fields.every((String key) =>
              a.containsKey(key) == b.containsKey(key) && jsonEncode(a[key]) == jsonEncode(b[key]));
    } on FormatException {
      return false;
    }
  }

  static bool _equal(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A pack that notes everything read from it.
class PackTrace implements Pack {
  final Pack source;
  final NoiseAtlas? noise;
  final int _tiles;
  final Map<String, Set<String>?> _reads = <String, Set<String>?>{};
  bool _all = false;
  @override
  late final PackFiles files = _TracedFiles(this);

  PackTrace(this.source, this.noise) : _tiles = noise?.revision ?? 0;
  factory PackTrace.of(Pack pack, NoiseAtlas? noise) => pack is PackTrace ? pack : PackTrace(pack, noise);

  PreviewInputs get inputs => PreviewInputs._(
    source,
    noise,
    _tiles,
    <String, Set<String>?>{
      for (final MapEntry<String, Set<String>?> e in _reads.entries)
        e.key: e.value == null ? null : <String>{...e.value!},
    },
    _all,
  );

  Set<String>? _fields(String path) => _reads.putIfAbsent(path, () => <String>{});

  /// Every byte of these files, for readers that go around the pack.
  void use(Iterable<String> paths) {
    for (final String path in paths) {
      _reads[path] = null;
    }
  }

  /// Takes over what a kept part of the preview was made from.
  void absorb(PreviewInputs part) {
    _all |= part._all;
    part._reads.forEach((String path, Set<String>? fields) {
      fields == null ? _reads[path] = null : _fields(path)?.addAll(fields);
    });
  }

  Pack _whole() {
    _all = true;
    return source;
  }

  @override
  String get key => source.key;
  @override
  String get dimension => source.dimension;
  @override
  Json read(String path) {
    // No document has this field, so it only says that the file must parse.
    _fields(path)?.add('');
    try {
      return _TracedDocument(source.read(path), this, path);
    } catch (_) {
      _reads[path] = null;
      rethrow;
    }
  }

  @override
  Pack write(String path, Object data) => _whole().write(path, data);
  @override
  Pack remove(String path) => _whole().remove(path);
  @override
  Pack edit(Map<String, Uint8List?> changes, {String? key}) => _whole().edit(changes, key: key);
  @override
  Map<String, Uint8List> get archive => _whole().archive;
  @override
  Uint8List zip() => _whole().zip();
  @override
  Map<String, int> get counts => _whole().counts;
}

class _TracedFiles extends UnmodifiableMapBase<String, Uint8List> implements PackFiles {
  final PackTrace _trace;
  _TracedFiles(this._trace);

  @override
  Iterable<String> get keys => _trace._whole().files.keys;
  @override
  Uint8List? operator [](Object? path) {
    if (path is String) _trace._reads[path] = null;
    return _trace.source.files[path];
  }

  @override
  bool containsKey(Object? path) {
    if (path is String) _trace._fields(path);
    return _trace.source.files.containsKey(path);
  }

  @override
  Set<String> difference(PackFiles other) => _trace._whole().files.difference(other);
  @override
  PackFiles change(Map<String, Uint8List?> changes) => _trace._whole().files.change(changes);
}

class _TracedDocument extends MapBase<String, dynamic> {
  final Json _doc;
  final PackTrace _trace;
  final String _path;
  late final Set<String>? _fields = _trace._fields(_path);
  _TracedDocument(this._doc, this._trace, this._path);

  void _note(Object? key) {
    if (key is String) _fields?.add(key);
  }

  @override
  Iterable<String> get keys {
    _trace._reads[_path] = null;
    return _doc.keys;
  }

  @override
  dynamic operator [](Object? key) {
    _note(key);
    return _doc[key];
  }

  @override
  bool containsKey(Object? key) {
    _note(key);
    return _doc.containsKey(key);
  }

  @override
  void operator []=(String key, dynamic value) => _doc[key] = value;
  @override
  dynamic remove(Object? key) {
    _note(key);
    return _doc.remove(key);
  }

  @override
  void clear() => _doc.clear();
}
