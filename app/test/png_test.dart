import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' show Deflate, DeflateLevel;
import 'package:image/image.dart' as im;
import 'package:iris_studio/inflate.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/png.dart';
import 'package:iris_studio/zip.dart' show crc32;
import 'package:test/test.dart';

/// [file] with another chunk in front of its image data.
Uint8List _with(Uint8List file, String type, List<int> data) {
  final Uint8List body = Uint8List.fromList(<int>[...type.codeUnits, ...data]);
  int at = 8;
  while (String.fromCharCodes(file, at + 4, at + 8) != 'IDAT') {
    at += 12 + ByteData.sublistView(file).getUint32(at);
  }
  final ByteData length = ByteData(4)..setUint32(0, data.length);
  final ByteData check = ByteData(4)..setUint32(0, crc32(body));
  return Uint8List.fromList(<int>[
    ...file.take(at), ...Uint8List.sublistView(length), ...body, ...Uint8List.sublistView(check), ...file.skip(at),
  ]);
}

void main() {
  final Random random = Random(11);
  im.Image picture(int width, int height, im.Format format, int channels, {bool palette = false}) {
    final im.Image image = im.Image(
        width: width, height: height, format: format, numChannels: channels, withPalette: palette);
    final int most = image.maxChannelValue.toInt();
    if (palette) {
      for (int i = 0; i < image.palette!.numColors; i++) {
        image.palette!.setRgba(i, random.nextInt(256), random.nextInt(256), random.nextInt(256), random.nextInt(256));
      }
    }
    int last = 0;
    for (final im.Pixel p in image) {
      // Runs and noise, so that every filter and long matches occur.
      if (random.nextInt(4) == 0) last = random.nextInt(most + 1);
      if (palette) {
        p.index = last % image.palette!.numColors;
      } else {
        p.setRgba(last, last ~/ 2, most - last, random.nextInt(3) == 0 ? 0 : last);
      }
    }
    return image;
  }

  void same(Uint8List file, String reason) {
    final Png? read = Png.read(file);
    expect(read, isNotNull, reason: reason);
    im.Image image = im.decodePng(file)!;
    // The package turns the brightest of four greys into 225.
    if (image.format == im.Format.uint2 && !image.hasPalette) {
      final im.Image bright = im.Image(width: image.width, height: image.height, numChannels: 1);
      for (final im.Pixel p in image) {
        bright.setPixelR(p.x, p.y, p.r * 85);
      }
      image = bright;
    }
    expect(Pixels.decode(file).rgba, Pixels.of(image).rgba, reason: reason);
  }

  test('files of every layout and filter equal the image package', () {
    for (final (im.Format format, int channels, bool palette) in <(im.Format, int, bool)>[
      (im.Format.uint8, 1, false), (im.Format.uint8, 2, false), (im.Format.uint8, 3, false),
      (im.Format.uint8, 4, false), (im.Format.uint1, 1, false), (im.Format.uint2, 1, false),
      (im.Format.uint16, 1, false), (im.Format.uint16, 2, false), (im.Format.uint16, 3, false),
      (im.Format.uint16, 4, false), (im.Format.uint4, 1, false), (im.Format.uint8, 3, true), (im.Format.uint8, 4, true),
      (im.Format.uint4, 4, true), (im.Format.uint2, 3, true), (im.Format.uint1, 4, true),
    ]) {
      for (final im.PngFilter filter in im.PngFilter.values) {
        for (final (int width, int height) in const <(int, int)>[(1, 1), (16, 16), (37, 23)]) {
          final Uint8List file = im.encodePng(picture(width, height, format, channels, palette: palette),
              filter: filter, level: random.nextInt(9) + 1);
          same(file, '$format, $channels channels, palette $palette, $filter, $width x $height');
        }
      }
    }
  });

  test('a transparent colour equals the image package', () {
    final im.Image grey = picture(20, 9, im.Format.uint8, 1), colour = picture(20, 9, im.Format.uint8, 3);
    final im.Pixel a = grey.getPixel(4, 4), b = colour.getPixel(4, 4);
    same(_with(im.encodePng(grey), 'tRNS', <int>[0, a.r.toInt()]), 'grey');
    same(_with(im.encodePng(colour), 'tRNS', <int>[0, b.r.toInt(), 0, b.g.toInt(), 0, b.b.toInt()]), 'rgb');
  });

  test('a transparent colour of sixteen bits is left to the image package', () {
    final im.Image image = picture(9, 9, im.Format.uint16, 1);
    final int hidden = image.getPixel(4, 4).r.toInt();
    final Uint8List file = _with(im.encodePng(image), 'tRNS', <int>[hidden >> 8, hidden & 255]);
    expect(Png.read(file), isNull);
    expect(Pixels.decode(file).rgba, Pixels.of(im.decodePng(file)!).rgba);
  });

  test('sixteen bit samples keep both bytes', () {
    final im.Image image = picture(31, 12, im.Format.uint16, 1);
    final Png file = Png.read(im.encodePng(image))!;
    expect((file.depth, file.channels), (16, 1));
    expect(Uint8List.sublistView(file.samples), <int>[
      for (final im.Pixel p in image) ...<int>[p.r.toInt() >> 8, p.r.toInt() & 255],
    ]);
  });

  test('damaged files are refused', () {
    final Uint8List file = im.encodePng(picture(24, 24, im.Format.uint8, 4));
    expect(() => Pixels.decode(Uint8List.sublistView(file, 0, file.length ~/ 2)), throwsFormatException);
    expect(() => Pixels.decode(Uint8List(60)), throwsFormatException);
    final Uint8List huge = Uint8List.fromList(file);
    final ByteData header = ByteData.sublistView(huge)
      ..setUint32(16, 1 << 24)
      ..setUint32(20, 1 << 24);
    header.setUint32(29, crc32(Uint8List.sublistView(huge, 12, 29)));
    expect(() => Pixels.decode(huge), throwsFormatException);
    int refused = 0;
    for (int i = 41; i < file.length - 16; i += 7) {
      final Uint8List broken = Uint8List.fromList(file)..[i] ^= 0x10;
      try {
        Pixels.decode(broken);
      } on FormatException {
        refused++;
      }
    }
    expect(refused, (file.length - 16 - 41 + 6) ~/ 7);
  });

  test('inflating returns what was packed', () {
    for (final int size in const <int>[0, 1, 300, 70000]) {
      final Uint8List data = Uint8List(size);
      for (int i = 0; i < size; i++) {
        data[i] = random.nextInt(9) == 0 ? random.nextInt(256) : i > 40 ? data[i - 37] : 7;
      }
      for (final int level in const <int>[DeflateLevel.none, DeflateLevel.bestSpeed, DeflateLevel.bestCompression]) {
        final Uint8List packed = Uint8List.fromList(Deflate(data, level: level).getBytes());
        expect(inflate(packed), data, reason: '$size bytes, level $level');
        expect(inflate(packed, size), data, reason: '$size bytes, level $level');
        if (size > 1) {
          expect(() => inflate(Uint8List.sublistView(packed, 0, packed.length ~/ 2)), throwsFormatException);
        }
      }
    }
    expect(() => inflate(Uint8List.fromList(<int>[0xff, 0xff, 0xff])), throwsFormatException);
  });
}
