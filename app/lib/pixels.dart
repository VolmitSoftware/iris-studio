import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'png.dart';

/// A picture a preview can show. Studio draws [Pixels]. Pack files and engine
/// maps keep the PNG they arrived with, and the host decodes them natively.
sealed class Raster {
  const Raster();
  int get width;
  int get height;
  Uint8List png();
  Pixels pixels();
}

class PngImage extends Raster {
  final Uint8List bytes;
  const PngImage(this.bytes);
  @override
  int get width => ByteData.sublistView(bytes).getUint32(16);
  @override
  int get height => ByteData.sublistView(bytes).getUint32(20);
  @override
  Uint8List png() => bytes;
  @override
  bool operator ==(Object other) => other is PngImage && identical(other.bytes, bytes);
  @override
  int get hashCode => identityHashCode(bytes);
  @override
  Pixels pixels() => Pixels.decode(bytes);
}

/// Straight alpha. One little-endian word per pixel, red in the low byte.
class Pixels extends Raster {
  @override
  final int width, height;
  final Uint32List rgba;

  /// The same picture with colors multiplied by their alpha, from a painter that
  /// draws for a screen. It is [rgba] itself when no pixel is partly clear.
  Uint32List? multiplied;
  Pixels(this.width, this.height) : rgba = Uint32List(width * height);
  Pixels.view(this.width, this.height, this.rgba) {
    if (rgba.length != width * height) {
      throw ArgumentError.value(rgba.length, 'rgba', 'Expected $width x $height');
    }
  }

  factory Pixels.decode(Uint8List png) {
    final Png? file = Png.read(png);
    if (file != null) return Pixels.view(file.width, file.height, file.rgba());
    final im.Image? image = im.decodePng(png);
    if (image == null) throw const FormatException('Unreadable PNG');
    return Pixels.of(image);
  }

  /// Shares memory with an eight bit, four channel canvas. Converts any other.
  factory Pixels.of(im.Image image) {
    if ((image.palette?.format ?? image.format) != im.Format.uint8) {
      image = image.convert(format: im.Format.uint8, numChannels: 4);
    }
    final int count = image.palette?.numChannels ?? image.numChannels;
    int color(Uint8List from, int at) => switch (count) {
      1 => channels(from[at], from[at], from[at]),
      2 => channels(from[at], from[at], from[at], from[at + 1]),
      3 => channels(from[at], from[at + 1], from[at + 2]),
      _ => channels(from[at], from[at + 1], from[at + 2], from[at + 3]),
    };
    if (image.palette case final im.Palette palette?) {
      final Uint8List entries = palette.toUint8List();
      final Uint32List colors = Uint32List.fromList(<int>[
        for (int i = 0; i < palette.numColors; i++) color(entries, i * count),
      ]);
      final Pixels result = Pixels(image.width, image.height);
      int at = 0;
      for (final im.Pixel p in image) {
        result.rgba[at++] = colors[p.index.toInt()];
      }
      return result;
    }
    final Uint8List bytes = image.toUint8List();
    if (count == 4) return Pixels.view(image.width, image.height, Uint32List.sublistView(bytes));
    final Pixels result = Pixels(image.width, image.height);
    for (int i = 0; i < result.rgba.length; i++) {
      result.rgba[i] = color(bytes, i * count);
    }
    return result;
  }

  @override
  Pixels pixels() => this;

  Uint8List get bytes => Uint8List.sublistView(rgba);

  /// A color multiplied by its alpha, each channel rounded. Two channels share
  /// a word, and the sum divides by 255.
  @pragma('vm:prefer-inline')
  static int multiply(int px) {
    final int alpha = px >>> 24;
    final int even = (px & 0xff00ff) * alpha + 0x7f007f, odd = (px >>> 8 & 0xff) * alpha + 0x7f;
    return (even + 0x10001 + (even >>> 8 & 0xff00ff)) >>> 8 & 0xff00ff | (odd + 1 + (odd >>> 8)) & 0xff00 | alpha << 24;
  }

  bool get blank => !rgba.any((int p) => p >>> 24 != 0);

  /// Nearest texels.
  Pixels scaled(int width, int height) {
    if (width == this.width && height == this.height) return this;
    final Pixels result = Pixels(width, height);
    for (int y = 0, at = 0; y < height; y++) {
      final int row = y * this.height ~/ height * this.width;
      for (int x = 0; x < width; x++) {
        result.rgba[at++] = rgba[row + x * this.width ~/ width];
      }
    }
    return result;
  }

  /// Lays [tile] over this picture.
  @pragma('dart2js:index-bounds:trust')
  void draw(Pixels tile, int left, int top) {
    final Uint32List to = rgba, from = tile.rgba;
    final int x0 = math.max(0, -left), x1 = math.min(tile.width, width - left);
    final int y1 = math.min(tile.height, height - top);
    for (int y = math.max(0, -top); y < y1; y++) {
      final int row = y * tile.width, shift = (y + top) * width + left - row;
      for (int i = row + x0; i < row + x1; i++) {
        final int over = from[i], opacity = over >>> 24;
        if (opacity == 0) continue;
        if (opacity == 255) {
          to[i + shift] = over;
          continue;
        }
        final int under = to[i + shift];
        final double a = opacity / 255, base = (under >>> 24) / 255, rest = 1 - a;
        final double sum = a + base * rest, share = 1 / sum;
        int mix(int at) => (((over >> at & 255) / 255 * a + (under >> at & 255) / 255 * base * rest) *
                share * 255).clamp(0, 255).toInt();
        to[i + shift] = (sum * 255).clamp(0, 255).toInt() << 24 | mix(16) << 16 | mix(8) << 8 | mix(0);
      }
    }
  }

  @override
  Uint8List png() => im.encodePng(
    im.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    ),
  );

  static int opaque(int rgb) =>
      0xff000000 | (rgb >> 16) & 255 | rgb & 0xff00 | (rgb & 255) << 16;

  static int channels(int r, int g, int b, [int a = 255]) =>
      a << 24 | b << 16 | g << 8 | r;
}

/// The package leaves alpha alone when it writes three channels, so a canvas
/// for its shape and text calls starts out opaque.
im.Image opaqueCanvas(int width, int height, [int rgb = 0]) {
  final im.Image image = im.Image(width: width, height: height, numChannels: 4);
  Uint32List.sublistView(image.toUint8List()).fillRange(
      0, width * height, Pixels.opaque(rgb));
  return image;
}

/// Fills an opaque area, corners included, on a canvas for shape and text calls.
void fillOpaque(im.Image canvas, int x1, int y1, int x2, int y2, int rgb) {
  final Uint32List pixels = Uint32List.sublistView(canvas.toUint8List());
  final int left = x1.clamp(0, canvas.width - 1), right = x2.clamp(0, canvas.width - 1);
  final int bottom = y2.clamp(0, canvas.height - 1);
  for (int y = y1.clamp(0, canvas.height - 1); y <= bottom; y++) {
    pixels.fillRange(y * canvas.width + left, y * canvas.width + right + 1, Pixels.opaque(rgb));
  }
}
