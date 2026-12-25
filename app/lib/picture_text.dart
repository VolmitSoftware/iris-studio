import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'picture_font.dart';
import 'pixels.dart';

typedef _Letter = ({int width, int height, int x, int y, int advance, String opacity});

/// Text inside a picture, such as a label on a map that somebody saves.
class PictureFont {
  /// The digits 14 pixels high.
  static final PictureFont small = PictureFont._(smallBase, smallLetters);

  /// The printable letters of ASCII 24 pixels high.
  static final PictureFont large = PictureFont._(largeBase, largeLetters);

  final int _gap;
  final Map<int, _Letter> _letters;
  PictureFont._(int base, String letters) : _gap = base ~/ 2, _letters = <int, _Letter>{
    for (final String line in const LineSplitter().convert(letters))
      if (line.split(' ') case [final String code, final String width, final String height, final String x, final String y, final String advance, final String opacity])
        int.parse(code): (width: int.parse(width), height: int.parse(height), x: int.parse(x), y: int.parse(y), advance: int.parse(advance), opacity: opacity),
  };

  int width(String text) => text.codeUnits.fold(0, (int sum, int code) => sum + (_letters[code]?.advance ?? _gap));

  /// Writes on a canvas with eight bits and four channels.
  void write(im.Image canvas, String text, int x, int y, int rgb) {
    final Pixels to = Pixels.of(canvas);
    final int color = Pixels.opaque(rgb) & 0xffffff;
    int at = x;
    for (final int code in text.codeUnits) {
      final _Letter? letter = _letters[code];
      if (letter != null) {
        to.draw(
          Pixels.view(letter.width, letter.height, Uint32List.fromList(<int>[
            for (final int level in letter.opacity.codeUnits) (level < 58 ? level - 48 : level - 87) * 17 << 24 | color,
          ])),
          at + letter.x, y + letter.y,
        );
      }
      at += letter?.advance ?? _gap;
    }
  }
}
