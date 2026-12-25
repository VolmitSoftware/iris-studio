import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const int _size = 512;

/// A picture with its left half in [west] and its right half in [east], one pixel for each block.
Uint8List _halves(int west, int east) {
  final im.Image picture = im.Image(width: _size, height: _size);
  for (final im.Pixel pixel in picture) {
    final int color = pixel.x < _size ~/ 2 ? west : east;
    pixel.setRgb(color >> 16, color >> 8 & 255, color & 255);
  }
  return im.encodePng(picture);
}

void main() {
  final PackNoise noise = smoothNoise();
  final Pack plain = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills'
        ..caves = false
        ..rivers = false
        ..landShare = 1)
      .build();
  Pack bound(Pack pack, String application, Json map, Uint8List picture, {List<Json> masks = const <Json>[]}) {
    final Json dimension = pack.read(pack.dimension);
    final String key = application.toLowerCase();
    return pack
        .write('images/$key.png', picture)
        .write('image-maps/$key.json', <String, dynamic>{'source': key, 'origin': <String, num>{'x': -256, 'z': -256}, 'outOfBounds': 'CLAMP', ...map})
        .write(pack.dimension, <String, dynamic>{
      ...dimension,
      'imageMaps': <Json>[
        ...?(dimension['imageMaps'] as List<dynamic>?)?.cast<Json>(),
        <String, dynamic>{'key': key, 'map': key, 'application': application, if (masks.isNotEmpty) 'masks': masks},
      ],
    });
  }

  Json colors(Map<String, String> legend) => <String, dynamic>{'type': 'COLOR_MAP', 'sampling': 'NEAREST', 'colors': legend};

  test('a surface block map paints the top of the ground only', () async {
    final Pack pack = bound(plain, 'SURFACE_BLOCK', colors(<String, String>{'#FF0000': 'minecraft:gold_block'}), _halves(0x00ff00, 0xff0000));
    final RegionVolume volume = await estimateRegion((pack: pack, seed: 7, x: 0, z: 0), () => true, noise: noise);
    int gold = 0;
    for (int x = 4; x < 200; x += 9) {
      int y = volume.floor + volume.height - 1;
      while (y > volume.floor && volume.block(x, 100, y) != 'minecraft:gold_block') {
        y--;
      }
      if (y == volume.floor) continue;
      gold++;
      expect(volume.block(x, 100, y - 1), isNot('minecraft:gold_block'));
      expect(volume.block(x, 100, y - 1), isNot('minecraft:air'));
    }
    expect(gold, greaterThan(18));
  });
}
