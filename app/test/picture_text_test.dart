import 'package:image/image.dart' as im;
import 'package:iris_studio/picture_text.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  for (final (String name, String text, PictureFont font, im.BitmapFont original) in <(String, String, PictureFont, im.BitmapFont)>[
    ('letters', 'Sea level  -64, (High_Low) @ 50%! · {x}', PictureFont.large, im.arial24),
    ('digits', '0123456789', PictureFont.small, im.arial14),
  ]) {
    test('$name look like those of the image package', () {
      final im.Image own = opaqueCanvas(486, 40, 0x323a46), other = opaqueCanvas(486, 40, 0x323a46);
      font.write(own, text, 6, 4, 0xf1f6ff);
      im.drawString(other, text, font: original, x: 6, y: 4, color: im.ColorRgb8(0xf1, 0xf6, 0xff));
      final List<int> a = own.toUint8List(), b = other.toUint8List();
      expect(a.where((int value) => value == 0xf1).length, greaterThan(50));
      for (int i = 0; i < a.length; i++) {
        expect(a[i], closeTo(b[i], 9), reason: '$i');
      }
    });
  }

  test('the width of a text ends where the next one would start', () {
    expect(PictureFont.large.width('Low'), PictureFont.large.width('Lo') + PictureFont.large.width('w'));
    expect(PictureFont.large.width('Low'), im.arial24.characters[76]!.xAdvance + im.arial24.characters[111]!.xAdvance + im.arial24.characters[119]!.xAdvance);
  });

  test('text at the edge of a picture is cut off', () {
    final im.Image canvas = opaqueCanvas(20, 10);
    PictureFont.large.write(canvas, 'Wide text', 4, -3, 0xffffff);
    expect(canvas.toUint8List().any((int value) => value == 255), isTrue);
  });
}
