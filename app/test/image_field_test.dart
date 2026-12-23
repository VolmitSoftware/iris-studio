import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

void main() {
  test('every pixel follows the formula of its type', () {
    final Random random = Random(17);
    for (final (im.Format format, int channels) in const <(im.Format, int)>[
      (im.Format.uint8, 1), (im.Format.uint16, 1), (im.Format.uint8, 3), (im.Format.uint8, 4),
    ]) {
      final im.Image image = im.Image(width: 12, height: 9, format: format, numChannels: channels);
      final int most = image.maxChannelValue.toInt();
      for (final im.Pixel p in image) {
        p.setRgba(random.nextInt(most + 1), random.nextInt(256), random.nextInt(256),
            const <int>[0, 90, 255][random.nextInt(3)]);
      }
      final PngSource source = PngSource(im.encodePng(image));
      for (final String type in source.types.where((String type) => type != 'COLOR_MAP')) {
        for (final String alpha in <String>['IGNORE', 'MASK', 'TRANSPARENT_IS_FALLBACK']) {
          for (final (bool inverted, double exponent, double falloff) in const <(bool, double, double)>[
            (false, 1, 0), (true, 1, .25), (false, 2.5, .25), (true, .4, 0),
          ]) {
            final ImageField field = ImageField(source, <String, dynamic>{
              'type': type, 'alpha': alpha, 'inverted': inverted, 'curveExponent': exponent,
              'threshold': .4, 'falloff': falloff, 'fallbackValue': .3,
            });
            for (final im.Pixel p in image) {
              final double opacity = channels == 4 ? p.a / 255 : 1;
              double value = switch (type) {
                'RGB_HEIGHT' => (p.r.toInt() << 16 | p.g.toInt() << 8 | p.b.toInt()) / 0xffffff,
                'ALPHA_MASK' => opacity,
                _ => p.r / most,
              };
              if (inverted) value = 1 - value;
              value = pow(value, exponent).toDouble();
              if (type == 'BINARY_MASK') {
                value = falloff == 0 ? (value >= .4 ? 1 : 0) : ((value - .4) / falloff).clamp(0, 1);
              }
              if (alpha == 'MASK') value *= opacity;
              if (alpha == 'TRANSPARENT_IS_FALLBACK' && opacity == 0) value = .3;
              expect(field.sample(p.x.toDouble(), p.y.toDouble()), closeTo(value, 1e-6),
                  reason: '$type $alpha $inverted $exponent $falloff at ${p.x}, ${p.y}');
            }
          }
        }
      }
    }
  });

  group('loaded maps', () {
    final Uint8List grey = im.encodePng(im.Image(width: 512, height: 512, numChannels: 1));
    // One more than the pixels of the largest map hold.
    const int count = IrisImageMapCompiler.MAXIMUM_PIXELS ~/ (512 * 512) + 1;
    final Pack pack = Pack('maps', <String, Uint8List>{
      'images/grey.png': grey,
      for (int i = 0; i < count; i++)
        'image-maps/m$i.json': encodeDocument(<String, dynamic>{'source': 'grey', 'type': 'GRAYSCALE_MASK'}),
    });

    test('are kept until they are larger than the largest map', () {
      final List<ImageField> first = <ImageField>[
        for (int i = 0; i < count - 1; i++) ImageField.load(pack, 'm$i'),
      ];
      expect(ImageField.load(pack, 'm0'), same(first[0]));
      ImageField.load(pack, 'm${count - 1}');
      expect(ImageField.load(pack, 'm0'), same(first[0]));
      expect(ImageField.load(pack, 'm1'), isNot(same(first[1])));
    });

    test('follow an edit of the map or its picture', () {
      expect(ImageField.load(pack, 'm0').sample(3, 3), 0);
      final Pack inverted = pack.write('image-maps/m0.json',
          <String, dynamic>{'source': 'grey', 'type': 'GRAYSCALE_MASK', 'inverted': true});
      final ImageField edited = ImageField.load(inverted, 'm0');
      expect(edited.sample(3, 3), 1);
      expect(ImageField.load(pack, 'm0').source, same(edited.source));
      expect(ImageField.decoded(grey), same(edited.source));
      expect(ImageField.load(pack, 'm0').sample(3, 3), 0);
      final im.Image white = im.Image(width: 8, height: 8, numChannels: 1)..clear(im.ColorRgb8(255, 255, 255));
      expect(ImageField.load(pack.write('images/grey.png', im.encodePng(white)), 'm0').sample(3, 3), 1);
      expect(ImageField.load(pack, 'm0').sample(3, 3), 0);
    });
  });
}
