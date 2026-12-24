import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/counted.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:test/test.dart';

void main() {
  test('one thing is named in the singular', () {
    expect(<String>[for (final int n in <int>[0, 1, 2]) counted(n, 'block')], <String>['0 blocks', '1 block', '2 blocks']);
    expect(<String>[for (final int n in <int>[0, 1, 2]) counted(n, 'match', 'matches')], <String>['0 matches', '1 match', '2 matches']);
  });

  test('a structure of one piece says so', () {
    final Pack pack = (Creation(Foundation.blank)
          ..name = 'Hut'
          ..key = 'hut')
        .build()
        .edit(<String, Uint8List?>{
      'objects/hut.iob': encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]),
      'jigsaw-pieces/hut.json': encodeDocument(<String, dynamic>{'object': 'hut'}),
      'jigsaw-pools/hut.json': encodeDocument(<String, dynamic>{
        'pieces': <Json>[
          <String, dynamic>{'piece': 'hut'},
        ],
      }),
    });
    expect(JigGraph(pack).sketch(<String, dynamic>{'startPool': 'hut'}, 1).outcome, 'Sketch · 1 piece');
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
