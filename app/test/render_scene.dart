import 'dart:convert';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';

/// Fixed textures and models, so recorded pixels do not follow a new client.
Atlas sceneAtlas() {
  const Map<String, int> textures = <String, int>{
    'stone': 0x7d7d7d,
    'dirt': 0x866043,
    'grass_block_top': 0x939393,
    'grass_block_side': 0x7a6a4a,
    'oak_leaves': 0x909090,
    'poppy': 0xc02010,
    'oak_planks': 0xa28352,
    'water_still': 0xb0b0b0,
    'iron_block': 0xdcdcdc,
  };
  Uint8List texture(int rgb, {required bool holes}) {
    final im.Image tile = im.Image(width: 16, height: 16, numChannels: 4);
    for (int y = 0; y < 16; y++) {
      for (int x = 0; x < 16; x++) {
        final int shade = (x * 7 + y * 3) % 32;
        final bool open = holes && (x * 5 + y * 3) % 7 < 3;
        tile.setPixelRgba(
          x,
          y,
          (rgb >> 16) - shade,
          ((rgb >> 8) & 255) - (shade >> 1),
          (rgb & 255) - (shade >> 2),
          open ? 0 : 255,
        );
      }
    }
    return im.encodePng(tile);
  }

  return Atlas(
    repositoryBundle('..', 'shapes'),
    <String, Uint8List>{
      for (final MapEntry<String, int> entry in textures.entries)
        'assets/minecraft/textures/block/${entry.key}.png': texture(
          entry.value,
          holes: entry.key == 'oak_leaves' || entry.key == 'poppy',
        ),
    },
    sourceLabel: 'fixture',
    modelFiles: <String, String>{
      'assets/minecraft/blockstates/lightning_rod.json': jsonEncode(
        <String, Object>{
          'variants': <String, Object>{
            '': <String, String>{'model': 'block/lightning_rod'},
          },
        },
      ),
      'assets/minecraft/models/block/lightning_rod.json': jsonEncode(
        <String, Object>{
          'elements': <Object>[
            <String, Object>{
              'from': <int>[-6, 3, 4],
              'to': <int>[20, 24, 12],
              'faces': <String, Object>{
                for (final String side in <String>[
                  'north',
                  'east',
                  'south',
                  'west',
                  'up',
                  'down',
                ])
                  side: <String, Object>{
                    'texture': 'block/iron_block',
                    'uv': <int>[0, 0, 16, 16],
                  },
              },
            },
          ],
        },
      ),
    },
  );
}

const String leaves = 'minecraft:oak_leaves[distance=1,persistent=true]';
const String slab = 'minecraft:oak_slab[type=bottom,waterlogged=false]';
const String wetSlab = 'minecraft:oak_slab[type=bottom,waterlogged=true]';

/// A 128 block square with hills, a lake, caves, trees and small models.
RegionVolume sceneVolume({bool overhangs = false}) {
  const List<String> palette = <String>[
    'minecraft:air',
    'minecraft:stone',
    'minecraft:dirt',
    'minecraft:grass_block[snowy=false]',
    'minecraft:water',
    leaves,
    'minecraft:poppy',
    slab,
    wetSlab,
    'minecraft:lightning_rod',
  ];
  const int width = 128, height = 96, sea = 34;
  int mix(int x, int z) {
    final int value = (x * 7919 + z * 104729 + x * z * 31) & 0xffffff;
    return ((value >> 7) ^ value) & 1023;
  }

  int tent(int value, int period) {
    final int at = value % period;
    return at < period ~/ 2 ? at : period - at;
  }

  int land(int x, int z) =>
      20 + tent(x + 11, 74) ~/ 2 + tent(z * 2 + x, 90) ~/ 3 + mix(x, z) ~/ 700;
  int tree(int x, int z) {
    for (int a = -2; a <= 2; a++) {
      for (int b = -2; b <= 2; b++) {
        final int u = (x + a) ~/ 11 * 11 + 5, v = (z + b) ~/ 13 * 13 + 6;
        if (u == x + a && v == z + b && land(u, v) > sea) return land(u, v);
      }
    }
    return -1;
  }

  final BytesBuilder out = BytesBuilder();
  final ByteData head = ByteData(24)
    ..setUint32(0, 0x49525331)
    ..setInt32(4, -8)
    ..setInt32(8, 16)
    ..setInt32(12, -40)
    ..setUint16(16, height)
    ..setUint16(18, width ~/ 16)
    ..setUint32(20, palette.length);
  out.add(head.buffer.asUint8List());
  for (final String name in palette) {
    out.add((ByteData(2)..setUint16(0, name.length)).buffer.asUint8List());
    out.add(utf8.encode(name));
  }
  for (int i = 0; i < width * width; i++) {
    final int x = ((i >> 11) << 4) | ((i >> 4) & 15);
    final int z = (((i >> 8) & 7) << 4) | (i & 15);
    final int top = land(x, z), noise = mix(x, z);
    final Uint8List column = Uint8List(height);
    for (int y = 0; y < top; y++) {
      column[y] = y < top - 4 ? 1 : 2;
    }
    column[top] = top < sea ? 2 : 3;
    for (int y = top + 1; y <= sea; y++) {
      column[y] = 4;
    }
    final int roof = 10 + tent(x, 40) ~/ 3;
    if (tent(x + z, 36) < 7) {
      for (int y = 6; y < roof && y < top - 2; y++) {
        column[y] = y < 8 ? 4 : 0;
      }
    }
    final int ground = tree(x, z);
    if (ground > 0) {
      for (int y = ground + 4; y < ground + 8; y++) {
        if (y < height && column[y] == 0) column[y] = 5;
      }
    }
    final int above = max(top, sea) + 1;
    if (top > sea && column[above] == 0) {
      if (noise < 60) column[above] = 6;
      if (noise > 60 && noise < 110) column[above] = 7;
      if (overhangs && noise > 1000) column[above] = 9;
    } else if (noise < 40) {
      column[sea] = 8;
    }
    int last = -1;
    for (int y = 0; y < height; y++) {
      if (column[y] == last) continue;
      last = column[y];
      out.add(
        (ByteData(
          4,
        )..setUint32(0, last << 16 | y, Endian.little)).buffer.asUint8List(),
      );
    }
  }
  return RegionVolume.read(out.takeBytes());
}

Model sceneModel() {
  final Model model = Model();
  void add(int x, int y, int z, String block) =>
      model.voxels.add((x: x, y: y, z: z, block: block));
  for (int y = -3; y < 6; y++) {
    add(0, y, 0, 'minecraft:stone');
  }
  for (int x = -4; x <= 4; x++) {
    for (int z = -3; z <= 5; z++) {
      if (x * x + z * z < 20 && (x != 0 || z != 0)) {
        add(x, 4 + (x + z) % 3, z, leaves);
      }
    }
  }
  add(3, 0, 1, slab);
  add(4, 0, 1, wetSlab);
  add(-3, 0, -2, 'minecraft:lightning_rod');
  add(-2, 1, 2, 'minecraft:poppy');
  add(2, -2, 4, 'minecraft:water');
  return model;
}

/// Chains frames into one value, including their size.
class FrameDigest {
  final BytesBuilder _parts = BytesBuilder();
  int frames = 0, filled = 0;
  final Set<int> colors = <int>{};

  void add(Pixels frame) {
    words(<int>[frame.width, frame.height]);
    _parts.add(sha256.convert(frame.rgba.buffer.asUint8List()).bytes);
    frames++;
    for (final int pixel in frame.rgba) {
      if (pixel == 0) continue;
      filled++;
      if (colors.length < 4096) colors.add(pixel);
    }
  }

  void words(List<int> values) {
    _parts.add(Int32List.fromList(values).buffer.asUint8List());
  }

  void bytes(List<int> values) => _parts.add(sha256.convert(values).bytes);

  @override
  String toString() =>
      sha256.convert(_parts.toBytes()).toString().substring(0, 20);
}
