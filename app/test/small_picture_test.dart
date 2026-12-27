import 'dart:convert';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/cave_look.dart' show designOf;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/small_picture.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const Map<String, dynamic> _wall = <String, dynamic>{
  'materials': <dynamic>[<String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'}],
  'parts': <dynamic>[
    <String, dynamic>{'role': 'wall', 'box': <String, dynamic>{'width': 3, 'depth': 3, 'height': 3}},
  ],
};

Future<void> main() async {
  final Atlas atlas = await repositoryAtlas('..');
  final LocalSketches sketches = smoothSketches();
  final Pack pack = (Creation(Foundation.overworld)
        ..name = 'Hills'
        ..key = 'hills'
        ..caves = true
        ..spawns = true)
      .build()
      .write('objects/cube.iob', encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]))
      .write('procedural/wall.json', _wall)
      .write('loot/stone.json', <String, dynamic>{
        'loot': <dynamic>[<String, dynamic>{'type': 'oraxen:ruby'}, 'snippet/loot/stone', <String, dynamic>{'type': 'bone'}],
      })
      .write('snippet/loot/stone.json', <String, dynamic>{'type': 'STONE'})
      .write('loot/foreign.json', <String, dynamic>{
        'loot': <dynamic>[<String, dynamic>{'type': 'oraxen:ruby'}],
      })
      .write('structures/site.json', <String, dynamic>{
        'layout': <String, dynamic>{
          'site': <String, dynamic>{
            'center': <dynamic>[
              <String, dynamic>{'place': <dynamic>['gone', 'procedural/wall']},
            ],
          },
        },
      })
      .write('structures/village.json', <String, dynamic>{
        'layout': <String, dynamic>{
          'site': <String, dynamic>{
            'center': <dynamic>[
              <String, dynamic>{'place': <dynamic>['cube', 'procedural/wall']},
            ],
          },
        },
      })
      .write('structures/plan.json', <String, dynamic>{
        'layout': <String, dynamic>{'dungeon': <String, dynamic>{}},
      })
      .write('images/map.png', im.encodePng(im.Image(width: 4, height: 4)))
      .write('images/huge.png', im.encodePng(im.Image(width: 1100, height: 1000)))
      .write('procedural/broken.json', utf8.encode('{"parts":'))
      .write('snippet/cave-profile/round.json', <String, dynamic>{'enabled': true})
      .write('snippet/cave-field-module/round.json', <String, dynamic>{'threshold': .3})
      .write('caves/off.json', <String, dynamic>{'noise': <String, dynamic>{'enabled': false}});
  Future<Raster?> drawn(String file) => drawSmall(pack, atlas, sketches, 1337, file).result;

  for (final String file in <String>[
    'biomes/starter.json', 'generators/terrain.json', 'caves/halls.json', 'loot/stone.json', 'objects/cube.iob',
    'procedural/wall.json', 'structures/site.json', 'snippet/cave-profile/round.json', 'snippet/cave-field-module/round.json', //
  ]) {
    test('$file has a small picture', () async {
      final Raster picture = (await drawn(file))!;
      expect(picture.width, lessThanOrEqualTo(smallPicture));
      expect(picture.height, lessThanOrEqualTo(smallPicture));
      expect(im.decodePng(picture.png())!.any((im.Pixel pixel) => pixel.a != 0), isTrue);
    });
  }

  test('a structure of several objects does not look like one of them', () async {
    Future<Pixels> pixels(String file) async => (await drawn(file))!.pixels();
    final Pixels village = await pixels('structures/village.json'), wall = await pixels('procedural/wall.json');
    expect((await pixels('structures/site.json')).rgba, wall.rgba);
    expect(village.width / village.height, greaterThan(wall.width / wall.height));
  });

  test('structures of the same objects differ by their theme, wear and wall', () async {
    Json layout(Json rest) => <String, dynamic>{
      'layout': <String, dynamic>{...pack.read('structures/village.json')['layout'] as Json, ...rest},
    };
    final Pack towns = pack
        .write('structures/desert.json', layout(<String, dynamic>{
          'themes': <Json>[
            <String, dynamic>{
              'materials': <Json>[<String, dynamic>{'role': 'wall', 'block': 'minecraft:sandstone'}],
            },
          ],
        }))
        .write('structures/ruins.json', layout(const <String, dynamic>{'decay': .6}))
        .write('structures/walled.json', layout(const <String, dynamic>{'town': <String, dynamic>{'wall': <String, dynamic>{}}}));
    final Set<String> looks = <String>{
      for (final String key in <String>['village', 'desert', 'ruins', 'walled'])
        base64Encode((await drawSmall(towns, atlas, sketches, 1337, 'structures/$key.json').result)!.pixels().png()),
    };
    expect(looks, hasLength(4));
  });

  test('a tower is still there when it is very small', () {
    final Model tower = Model();
    for (int y = 0; y < 220; y++) {
      tower.voxels.add((x: 0, y: y, z: 0, block: 'minecraft:stone'));
    }
    expect(tower.render(atlas, pixels: smallPicture).blank, isFalse);
  });

  test('an image is shown as it is, unless it is huge', () async {
    expect(await drawn('images/map.png'), isNotNull);
    expect(await drawn('images/huge.png'), isNull);
  });

  test('a loot table shows its first item that has a picture', () async {
    expect((await drawn('loot/stone.json'))!.pixels().rgba, atlas.item(itemFace('stone'))!.rgba);
  });

  test('what has nothing to show is left to its icon', () async {
    for (final String file in <String>['spawners/night.json', 'loot/foreign.json', 'structures/plan.json', 'procedural/broken.json', 'caves/off.json']) {
      expect(await drawn(file), isNull, reason: file);
    }
  });

  test('a cave field is carved alone, at the usual threshold', () {
    expect(designOf(pack, 'snippet/cave-profile/round.json'), <String, dynamic>{'noise': <String, dynamic>{'enabled': true}});
    final Json noise = designOf(pack, 'snippet/cave-field-module/round.json')['noise'] as Json;
    expect(noise['modules'], <Json>[pack.read('snippet/cave-field-module/round.json')]);
    expect(<Object?>[noise['baseWeight'], noise['detailWeight']], <Object?>[0, 0]);
  });
}
