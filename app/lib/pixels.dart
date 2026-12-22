import 'dart:typed_data';

import 'package:image/image.dart' as im;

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
  Pixels pixels() {
    final im.Image? image = im.decodePng(bytes);
    if (image == null) throw const FormatException('Unreadable PNG');
    return Pixels.of(image);
  }
}

/// Straight alpha. One little-endian word per pixel, red in the low byte.
class Pixels extends Raster {
  @override
  final int width, height;
  final Uint32List rgba;
  Pixels(this.width, this.height) : rgba = Uint32List(width * height);
  Pixels.view(this.width, this.height, this.rgba) {
    if (rgba.length != width * height) {
      throw ArgumentError.value(rgba.length, 'rgba', 'Expected $width x $height');
    }
  }

  /// Shares memory with an eight bit, four channel canvas. Convert any other.
  factory Pixels.of(im.Image image) {
    final im.Image canvas = image.format == im.Format.uint8 &&
            image.numChannels == 4 && !image.hasPalette
        ? image
        : image.convert(format: im.Format.uint8, numChannels: 4);
    final Uint8List bytes = canvas.toUint8List();
    return Pixels.view(canvas.width, canvas.height, Uint32List.sublistView(bytes));
  }

  @override
  Pixels pixels() => this;

  Uint8List get bytes => Uint8List.sublistView(rgba);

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
