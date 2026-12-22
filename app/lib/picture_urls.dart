import 'dart:collection';

import 'pixels.dart';

class _Entry {
  final String url;
  final int bytes;
  int uses = 0;
  _Entry(this.url, this.bytes);
}

/// Addresses of pictures on screen. A few that just left stay ready, because a
/// list builds the same rows again while it scrolls.
class PictureUrls {
  final int limit;
  final String Function(Raster image) open;
  final void Function(String url) close;
  final Map<Object, _Entry> _entries = Map<Object, _Entry>.identity();
  final LinkedHashSet<Object> _rested = LinkedHashSet<Object>.identity();
  int _resting = 0;
  PictureUrls({required this.limit, required this.open, required this.close});

  static Object _owner(Raster image) => image is PngImage ? image.bytes : image;

  String take(Raster image) {
    final Object owner = _owner(image);
    final _Entry entry = _entries[owner] ??= _Entry(open(image), switch (image) {
      PngImage() => image.bytes.length,
      Pixels() => image.rgba.lengthInBytes,
    });
    if (_rested.remove(owner)) _resting -= entry.bytes;
    entry.uses++;
    return entry.url;
  }

  void release(Raster image) {
    final Object owner = _owner(image);
    final _Entry entry = _entries[owner]!;
    if (--entry.uses > 0) return;
    _rested.add(owner);
    _resting += entry.bytes;
    while (_resting > limit) {
      final Object oldest = _rested.first;
      _rested.remove(oldest);
      final _Entry gone = _entries.remove(oldest)!;
      _resting -= gone.bytes;
      close(gone.url);
    }
  }
}
