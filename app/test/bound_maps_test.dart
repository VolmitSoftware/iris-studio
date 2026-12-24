import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:test/test.dart';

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
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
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
  Future<WorldMap> draw(Pack pack, String layer) =>
      estimateTerrainMap(pack, 7, MapRequest(layer, size: 128, scale: 2, water: false, borders: false), () => true, noise: noise);
  String home(Pack pack) => pack.files.keys.firstWhere((String path) => path.startsWith('biomes/'));

  test('a height map sets the ground of the map and of the 3D world', () async {
    final Pack pack = bound(plain, 'TERRAIN_HEIGHT', <String, dynamic>{'type': 'RGB_HEIGHT', 'sampling': 'NEAREST', 'minimumHeight': 0, 'maximumHeight': 255},
        _halves(0x000000, 0xffffff));
    final Int32List heights = Int32List.fromList((await draw(pack, 'HEIGHT')).heights!);
    expect(heights[64 * 128 + 10], isNot(heights[64 * 128 + 110]));
    final RegionVolume volume = await estimateRegion((pack: pack, seed: 7, x: 0, z: 0), () => true, noise: noise);
    int top = volume.floor + volume.height - 1;
    while (volume.block(20, 20, top) == 'minecraft:air') {
      top--;
    }
    expect(top, heights[74 * 128 + 74]);
  });

  test('a mask limits where a map holds', () async {
    final Pack flat = bound(plain, 'TERRAIN_HEIGHT', <String, dynamic>{'type': 'RGB_HEIGHT', 'sampling': 'NEAREST', 'minimumHeight': 200, 'maximumHeight': 200},
        _halves(0, 0), masks: <Json>[
      <String, dynamic>{'map': 'mask'},
    ]);
    final Pack pack = bound(flat, 'MASK', <String, dynamic>{'type': 'BINARY_MASK', 'sampling': 'NEAREST'}, im.encodePng(im.decodePng(_halves(0, 0xffffff))!.convert(numChannels: 1)));
    final List<int> heights = (await draw(pack, 'HEIGHT')).heights!, natural = (await draw(plain, 'HEIGHT')).heights!;
    expect(heights[64 * 128 + 10], natural[64 * 128 + 10]);
    expect(heights[64 * 128 + 110], 200);
  });

  test('a biome map places biomes that no region lists on that side', () async {
    final Pack other = plain.write('biomes/mesa.json', <String, dynamic>{'name': 'Mesa', 'layers': <Json>[]});
    final Pack pack = bound(other, 'BIOME', colors(<String, String>{'#FF0000': 'iris:mesa'}), _halves(0xff0000, 0x00ff00));
    final WorldMap map = await draw(pack, 'BIOME');
    expect(map.at(10, 64)!.path, 'biomes/mesa.json');
    expect(map.at(110, 64)!.path, home(plain));
  });

  test('a region map places regions', () async {
    final Pack other = plain
        .write('biomes/mesa.json', <String, dynamic>{'name': 'Mesa', 'layers': <Json>[]})
        .write('regions/west.json', <String, dynamic>{'name': 'West', 'landBiomes': <String>['mesa'], 'seaBiomes': <String>['mesa'], 'shoreBiomes': <String>['mesa']});
    final Pack pack = bound(other, 'REGION', colors(<String, String>{'#FF0000': 'west'}), _halves(0xff0000, 0x00ff00));
    final WorldMap map = await draw(pack, 'BIOME');
    expect(map.at(10, 64)!.path, 'biomes/mesa.json');
    expect(map.at(110, 64)!.path, home(plain));
  });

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

  test('a map that cannot be read leaves the land as it is', () async {
    final Json dimension = plain.read(plain.dimension);
    final Pack pack = plain.write(plain.dimension, <String, dynamic>{
      ...dimension,
      'imageMaps': <Json>[
        <String, dynamic>{'key': 'height', 'map': 'missing', 'application': 'TERRAIN_HEIGHT'},
      ],
    });
    expect((await draw(pack, 'HEIGHT')).heights, (await draw(plain, 'HEIGHT')).heights);
  });
}
