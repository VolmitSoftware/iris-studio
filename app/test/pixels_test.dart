import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

import 'drawn.dart';

/// The image package is the reference: every shortcut has to draw the same.
void main() {
  Pixels noise(math.Random random, int width, int height) {
    final Pixels image = Pixels(width, height);
    for (int i = 0; i < image.rgba.length; i++) {
      final int alpha = const <int>[0, 30, 180, 255][random.nextInt(4)];
      image.rgba[i] = alpha << 24 | random.nextInt(1 << 24);
    }
    return image;
  }

  test('laying a tile over a picture blends like the image package', () {
    final math.Random random = math.Random(5);
    for (int n = 0; n < 40; n++) {
      final Pixels under = noise(random, 24, 19), tile = noise(random, 9, 7);
      final int x = random.nextInt(34) - 8, y = random.nextInt(28) - 7;
      final im.Image want = under.image.clone();
      im.compositeImage(want, tile.image, dstX: x, dstY: y);
      under.draw(tile, x, y);
      expect(under.rgba, Pixels.of(want).rgba, reason: '$x $y');
    }
  });

  test('scaling picks the texels the image package picks', () {
    final Pixels source = noise(math.Random(6), 68, 68);
    for (final int edge in <int>[1, 5, 30, 62, 68, 101]) {
      expect(source.scaled(edge, edge).rgba,
          Pixels.of(im.copyResize(source.image, width: edge, height: edge)).rgba,
          reason: '$edge');
    }
  });

  test('images of every channel count and palettes convert like the image package', () {
    final math.Random random = math.Random(7);
    for (final bool palette in <bool>[false, true]) {
      for (int count = 1; count <= 4; count++) {
        final im.Image image = im.Image(width: 7, height: 5, numChannels: count, withPalette: palette);
        for (final im.Pixel p in image) {
          if (palette) {
            image.palette!.setRgba(p.y * 7 + p.x, random.nextInt(256), random.nextInt(256),
                random.nextInt(256), random.nextInt(256));
            p.index = p.y * 7 + p.x;
          } else {
            p.setRgba(random.nextInt(256), random.nextInt(256), random.nextInt(256), random.nextInt(256));
          }
        }
        expect(Pixels.of(image).bytes,
            image.convert(format: im.Format.uint8, numChannels: 4).toUint8List(),
            reason: '$count channels, palette $palette');
      }
    }
  });

  test('filled areas match the image package at and beyond the edges', () {
    for (final (int, int, int, int) area in <(int, int, int, int)>[
      (3, 2, 9, 6), (0, 0, 0, 11), (-4, 5, 40, 5), (18, 9, 60, 60),
    ]) {
      final im.Image want = im.Image(width: 20, height: 12, numChannels: 4);
      final im.Image drawn = want.clone();
      final (int x1, int y1, int x2, int y2) = area;
      im.fillRect(want, x1: x1, y1: y1, x2: x2, y2: y2, color: im.ColorRgb8(0x32, 0x3a, 0x46));
      fillOpaque(drawn, x1, y1, x2, y2, 0x323a46);
      expect(drawn.toUint8List(), want.toUint8List(), reason: '$area');
    }
  });

  test('every color is multiplied by every alpha and rounded', () {
    for (int alpha = 0; alpha < 256; alpha++) {
      int channel(int value) => (value * alpha + 127) ~/ 255;
      for (int value = 0; value < 256; value++) {
        final int green = 255 - value, blue = value * 7 & 255;
        expect(Pixels.multiply(Pixels.channels(value, green, blue, alpha)),
            Pixels.channels(channel(value), channel(green), channel(blue), alpha));
      }
    }
  });
}
