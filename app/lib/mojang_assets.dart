import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// HTTP access to Mojang. [start] and [end] are an inclusive byte range;
/// without them the whole resource is returned.
abstract interface class RangeReader {
  Future<Uint8List> get(Uri url, {int? start, int? end});
}

/// Persistent cache for the spans of one Minecraft version.
abstract interface class AssetStore {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List value);
}

/// A byte range of the client jar and the SHA-256 of its contents.
class MediaSpan {
  final int start, end;
  final String digest;
  const MediaSpan(this.start, this.end, this.digest);
  int get length => end - start;
}

typedef _File = ({int span, int start, int end, bool stored});

/// Where the media of one Minecraft version lies in Mojang's client jar.
/// Written by app/tool/mojang_index.dart.
class MediaIndex {
  static const String root = 'assets/minecraft/';
  final String version;
  final Uri url;
  final List<MediaSpan> spans;
  final Map<String, _File> _textures, _models;

  MediaIndex._(this.version, this.url, this.spans, this._textures, this._models);

  factory MediaIndex.read(Map<String, Uint8List> bundle) {
    final Map<String, dynamic> data = jsonDecode(utf8.decode(bundle['index.json']!)) as Map<String, dynamic>;
    final Uri url = Uri.parse(data['url'] as String);
    if (url.scheme != 'https' || !url.host.endsWith('.mojang.com')) {
      throw FormatException('Refusing non-Mojang URL $url');
    }
    final List<MediaSpan> spans = <MediaSpan>[];
    final Map<String, _File> textures = <String, _File>{}, models = <String, _File>{};
    for (final Map<String, dynamic> span in (data['spans'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      int at = 0;
      for (final Object? row in span['files'] as List<dynamic>) {
        // A stored file has a fourth column.
        if (row case [final String name, final int gap, final int packed, ...final List<Object?> stored]) {
          final int start = at + gap;
          at = start + packed;
          (name.endsWith('.png') ? textures : models)[root + name] =
              (span: spans.length, start: start, end: at, stored: stored.isNotEmpty);
        } else {
          throw FormatException('Bad media file $row');
        }
      }
      spans.add(MediaSpan(span['start'] as int, span['end'] as int, span['sha256'] as String));
    }
    for (final MapEntry<String, dynamic> alias in (data['aliases'] as Map<String, dynamic>).entries) {
      textures[root + alias.key] = textures[root + (alias.value as String)]!;
    }
    return MediaIndex._(data['version'] as String, url, spans, textures, models);
  }
}

class _Files<V> extends UnmodifiableMapBase<String, V> {
  final Map<String, _File> _index;
  final List<Uint8List> _spans;
  final V Function(Uint8List bytes) _read;
  _Files(this._index, this._spans, this._read);

  @override
  Iterable<String> get keys => _index.keys;
  @override
  int get length => _index.length;
  @override
  bool containsKey(Object? key) => _index.containsKey(key);

  @override
  V? operator [](Object? key) {
    final _File? file = _index[key];
    if (file == null) return null;
    final Uint8List raw = Uint8List.sublistView(_spans[file.span], file.start, file.end);
    return _read(file.stored ? raw : Uint8List.fromList(Inflate(raw).getBytes()));
  }
}

/// Files are unpacked when they are read.
class MojangMedia {
  final Map<String, Uint8List> textures;
  final Map<String, String> models;
  MojangMedia(MediaIndex index, List<Uint8List> spans)
    : textures = _Files<Uint8List>(index._textures, spans, (Uint8List bytes) => bytes),
      models = _Files<String>(index._models, spans, utf8.decode);
}

typedef Sha256 = Future<String> Function(Uint8List bytes);

class MojangAssets {
  static Future<String> _sha256(Uint8List bytes) async => sha256.convert(bytes).toString();

  static Future<MojangMedia> load(
    MediaIndex index,
    RangeReader http,
    AssetStore store, {
    Sha256 digest = _sha256,
  }) async {
    Future<Uint8List> fetch(MediaSpan span) async {
      Future<bool> intact(Uint8List bytes) async =>
          bytes.length == span.length && await digest(bytes) == span.digest;
      try {
        final Uint8List? cached = await store.read(span.digest);
        if (cached != null && await intact(cached)) return cached;
      } catch (_) {
        // A blocked cache only costs the download.
      }
      final Uint8List bytes = await http.get(index.url, start: span.start, end: span.end - 1);
      if (!await intact(bytes)) throw FormatException('Changed Minecraft media at ${span.start}');
      try {
        await store.write(span.digest, bytes);
      } catch (_) {
        // The next session downloads it again.
      }
      return bytes;
    }

    return MojangMedia(index, await Future.wait(<Future<Uint8List>>[for (final MediaSpan span in index.spans) fetch(span)]));
  }
}
