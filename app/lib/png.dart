import 'dart:typed_data';

import 'inflate.dart';
import 'zip.dart' show crc32;

const FormatException _damaged = FormatException('Cannot decode this PNG.');

/// The samples of a PNG file as it stores them. Two bytes each at a depth of
/// sixteen, and rows of whole bytes below eight.
class Png {
  final int width, height, depth, channels;
  final Uint8List samples;
  final Uint8List? _palette, _clear;
  Png._(this.width, this.height, this.depth, this.channels, this.samples, this._palette, this._clear);

  /// Null for the rare files that are interlaced, animated or hide one colour
  /// of sixteen bit samples.
  static Png? read(Uint8List bytes) {
    final ByteData data = ByteData.sublistView(bytes);
    if (bytes.length < 45 || data.getUint32(0) != 0x89504e47 || data.getUint32(4) != 0x0d0a1a0a) throw _damaged;
    int width = 0, height = 0, depth = 0, kind = 0;
    Uint8List? palette, clear;
    final List<Uint8List> parts = <Uint8List>[];
    for (int at = 8; at + 12 <= bytes.length;) {
      final int size = data.getUint32(at), type = data.getUint32(at + 4);
      if (size > bytes.length - at - 12) throw _damaged;
      final Uint8List body = Uint8List.sublistView(bytes, at + 8, at + 8 + size);
      if (type == 0x49454e44) break; // IEND
      if (type == 0x6163544c) return null; // acTL
      if (type == 0x49484452 || type == 0x504c5445 || type == 0x74524e53 || type == 0x49444154) {
        if (crc32(Uint8List.sublistView(bytes, at + 4, at + 8 + size)) != data.getUint32(at + 8 + size)) {
          throw _damaged;
        }
      }
      switch (type) {
        case 0x49484452: // IHDR
          if (size != 13) throw _damaged;
          width = data.getUint32(at + 8);
          height = data.getUint32(at + 12);
          depth = body[8];
          kind = body[9];
          if (body[10] != 0 || body[11] != 0) throw _damaged;
          if (body[12] != 0) return null;
        case 0x504c5445: // PLTE
          palette = body;
        case 0x74524e53: // tRNS
          clear = body;
        case 0x49444154: // IDAT
          parts.add(body);
      }
      at += 12 + size;
    }
    final int channels = switch (kind) {
      0 || 3 => 1,
      2 => 3,
      4 => 2,
      6 => 4,
      _ => 0,
    };
    final bool usual = switch (depth) {
      8 => true,
      16 => kind != 3,
      1 || 2 || 4 => channels == 1,
      _ => false,
    };
    if (width == 0 || height == 0 || channels == 0 || !usual || parts.isEmpty || kind == 3 && palette == null) {
      throw _damaged;
    }
    if (depth == 16 && clear != null) return null;
    final BytesBuilder joined = BytesBuilder(copy: false);
    parts.forEach(joined.add);
    final Uint8List packed = joined.takeBytes();
    if (packed.length < 2 || packed[0] & 15 != 8 || (packed[0] << 8 | packed[1]) % 31 != 0 || packed[1] & 32 != 0) {
      throw _damaged;
    }
    final int row = (width * depth * channels + 7) ~/ 8;
    final Uint8List samples = inflate(Uint8List.sublistView(packed, 2), (row + 1) * height);
    _restore(samples, row, height, (depth * channels + 7) >> 3);
    return Png._(width, height, depth, channels, Uint8List.sublistView(samples, 0, row * height),
        kind == 3 ? palette : null, clear);
  }

  /// Undoes the filter of each row and closes the gaps between the rows.
  @pragma('dart2js:index-bounds:trust')
  static void _restore(Uint8List data, int row, int height, int step) {
    for (int y = 0, to = 0; y < height; y++, to += row) {
      final int from = to + y + 1, end = to + row, filter = data[from - 1];
      if (filter > 4) throw _damaged;
      data.setRange(to, end, data, from);
      if (filter == 0) continue;
      for (int i = to; i < end; i++) {
        final int a = i - to < step ? 0 : data[i - step], b = y == 0 ? 0 : data[i - row];
        if (filter < 4) {
          data[i] += filter == 1 ? a : filter == 2 ? b : a + b >> 1;
          continue;
        }
        final int c = i - to < step || y == 0 ? 0 : data[i - row - step];
        final int pa = (b - c).abs(), pb = (a - c).abs(), pc = (a + b - c - c).abs();
        data[i] += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
    }
  }

  /// One byte for each pixel of a file with one channel.
  Uint8List _spread() {
    if (depth == 8) return samples;
    final Uint8List result = Uint8List(width * height);
    final int row = (width * depth + 7) ~/ 8, mask = (1 << depth) - 1;
    for (int y = 0, to = 0; y < height; y++) {
      for (int x = 0, bit = 0; x < width; x++, bit += depth) {
        result[to++] = samples[y * row + (bit >> 3)] >> 8 - depth - (bit & 7) & mask;
      }
    }
    return result;
  }

  /// The upper bytes of sixteen bit samples.
  Uint8List _upper() {
    final Uint8List result = Uint8List(samples.length >> 1);
    for (int i = 0; i < result.length; i++) {
      result[i] = samples[i * 2];
    }
    return result;
  }

  /// Straight alpha with red in the low byte.
  @pragma('dart2js:index-bounds:trust')
  Uint32List rgba() {
    if (depth == 16) return Png._(width, height, 8, channels, _upper(), null, null).rgba();
    final int count = width * height;
    final Uint8List from = samples;
    if (channels == 4) {
      return Uint32List.sublistView(from.offsetInBytes & 3 == 0 ? from : Uint8List.fromList(from));
    }
    final Uint32List to = Uint32List(count);
    switch (channels) {
      case 1:
        final Uint32List colors = _colors();
        final Uint8List pixels = _spread();
        for (int i = 0; i < count; i++) {
          final int at = pixels[i];
          if (at >= colors.length) throw _damaged;
          to[i] = colors[at];
        }
      case 2:
        for (int i = 0; i < count; i++) {
          to[i] = from[i * 2] * 0x10101 | from[i * 2 + 1] << 24;
        }
      case 3:
        if (_clear != null && _clear.length < 6) throw _damaged;
        final int hidden = _clear == null ? -1 : _clear[1] | _clear[3] << 8 | _clear[5] << 16;
        for (int i = 0, k = 0; i < count; i++, k += 3) {
          final int rgb = from[k] | from[k + 1] << 8 | from[k + 2] << 16;
          to[i] = rgb == hidden ? rgb : rgb | 0xff000000;
        }
    }
    return to;
  }

  Uint32List _colors() {
    final Uint32List colors;
    if (_palette case final Uint8List palette?) {
      colors = Uint32List(palette.length ~/ 3);
      for (int i = 0; i < colors.length; i++) {
        final int opacity = _clear == null || i >= _clear.length ? 255 : _clear[i];
        colors[i] = palette[i * 3] | palette[i * 3 + 1] << 8 | palette[i * 3 + 2] << 16 | opacity << 24;
      }
      return colors;
    }
    colors = Uint32List(1 << depth);
    for (int i = 0; i < colors.length; i++) {
      colors[i] = i * (255 ~/ (colors.length - 1)) * 0x10101 | 0xff000000;
    }
    if (_clear case final Uint8List clear? when clear.length > 1 && clear[0] == 0 && clear[1] < colors.length) {
      colors[clear[1]] &= 0xffffff;
    }
    return colors;
  }
}
