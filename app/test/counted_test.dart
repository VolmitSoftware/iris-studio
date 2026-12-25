import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/counted.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/layout_objects.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:test/test.dart';

void main() {
  test('one thing is named in the singular', () {
    expect(<String>[for (final int n in <int>[0, 1, 2]) counted(n, 'block')], <String>['0 blocks', '1 block', '2 blocks']);
    expect(<String>[for (final int n in <int>[0, 1, 2]) counted(n, 'match', 'matches')], <String>['0 matches', '1 match', '2 matches']);
  });

  test('a file size has a unit that fits', () {
    expect(<String>[
      for (final int bytes in <int>[0, 1, 999, 1500, 183746, 999499, 999500, 1660000, 25400000]) fileSize(bytes),
    ], <String>['0 bytes', '1 byte', '999 bytes', '1.5 KB', '184 KB', '999 KB', '1.0 MB', '1.7 MB', '25 MB']);
  });

  test('a layout of one object says so', () {
    final Pack pack = Pack('hut', <String, Uint8List>{
      'objects/hut.iob': encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]),
    });
    final Json layout = <String, dynamic>{
      'center': <Json>[
        <String, dynamic>{'place': <String>['hut']},
      ],
    };
    expect(LayoutObjects(pack).sketch(layout, 1).outcome, 'Sketch · 1 object');
  });

  test('the problems of an image agree with the number of pixels', () {
    List<String> problems(int clear, String type, Json doc) {
      final im.Image image = im.Image(width: 4, height: 1, numChannels: 4);
      for (final im.Pixel p in image) {
        p.setRgba(10, 10, 10, p.x < clear ? 100 : 255);
      }
      return ImageField(PngSource(im.encodePng(image)), <String, dynamic>{'type': type, ...doc}).diagnostics;
    }

    expect(problems(1, 'RGB_HEIGHT', <String, dynamic>{'alpha': 'ERROR'}), <String>['1 pixel has transparency.']);
    expect(problems(2, 'RGB_HEIGHT', <String, dynamic>{'alpha': 'ERROR'}), <String>['2 pixels have transparency.']);
  });
}
