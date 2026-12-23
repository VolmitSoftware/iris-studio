import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'cave_dressing.dart';
import 'cave_stage.dart';
import 'caves.dart';
import 'host.dart' show MapRequest, MapSubject, WorldMap;
import 'materials.dart' show inlineStates;
import 'noise.dart' show NoiseAtlas;
import 'pack.dart';
import 'pixels.dart';
import 'region.dart';
import 'resources.dart' show loadKey;
import 'sketch.dart';

/// A cave with the rock, paint, growth and water that Iris would build around it.
class CaveScene {
  static const int size = CaveVolume.n;

  /// The world block of the lowest corner.
  final int x, y, z;
  final List<String> palette;
  final Uint16List blocks;

  CaveScene(this.x, this.y, this.z, this.palette, this.blocks);

  String block(int x, int y, int z) => palette[blocks[CaveVolume.index(x, y, z)]];

  late final RegionVolume volume = RegionVolume.blocks(size, y, palette, (int x, int y, int z) => blocks[CaveVolume.index(x, y, z)]);

  /// The highest layer to cut the rock at with most of the cave still in view.
  late final int roof = () {
    final List<int> open = List<int>.filled(size, 0);
    for (int i = 0; i < blocks.length; i++) {
      if (blocks[i] == CaveDressing.air) open[i ~/ (size * size)]++;
    }
    final double enough = open.reduce(math.max) * .6;
    return enough == 0 ? size - 1 : open.lastIndexWhere((int count) => count >= enough);
  }();

  /// Whether there is any cave to see.
  late final bool open = blocks.any((int block) => block == CaveDressing.air);

  static const int _cell = 8, _far = 32;

  /// The cut face at [slice], with the cave behind it in the dark.
  Pixels slice(Atlas atlas, CavePlane axis, int slice) {
    final String side = switch (axis) { CavePlane.x => 'north', CavePlane.z => 'west', _ => 'up' };
    final Map<int, Uint32List> faces = <int, Uint32List>{};
    Uint32List face(int id) => faces.putIfAbsent(id, () {
          final String key = palette[id], name = key.split('[').first.split(':').last;
          final Uint32List full = atlas.face(name, inlineStates(key), side);
          return Uint32List.fromList(<int>[
            for (int v = 0; v < _cell; v++)
              for (int u = 0; u < _cell; u++) full[(v * 2 + 1) * 16 + u * 2 + 1],
          ]);
        });
    const int width = size * _cell;
    final Pixels out = Pixels(width, width);
    final Uint32List rgba = out.rgba;
    rgba.fillRange(0, rgba.length, Pixels.opaque(0x070b13));
    final int deepest = axis == CavePlane.top ? slice : size - 1 - slice;
    for (int v = 0; v < size; v++) {
      for (int u = 0; u < size; u++) {
        int open = _cell * _cell;
        final int corner = (v * width + u) * _cell;
        final Uint8List drawn = Uint8List(open);
        for (int away = 0; away <= math.min(deepest, _far) && open > 0; away++) {
          final (int a, int b, int c) = axis.position(u, v, axis == CavePlane.top ? slice - away : slice + away);
          final int id = blocks[CaveVolume.index(a, b, c)];
          if (id == CaveDressing.air) continue;
          final Uint32List texels = face(id);
          final int light = away == 0 ? 256 : math.max(26, 150 - away * 5);
          for (int i = 0; i < texels.length; i++) {
            final int texel = texels[i];
            if (drawn[i] != 0 || texel >>> 24 < 80) continue;
            drawn[i] = 1;
            open--;
            rgba[corner + i ~/ _cell * width + i % _cell] = 0xff000000 |
                ((texel >> 16 & 255) * light >> 8) << 16 |
                ((texel >> 8 & 255) * light >> 8) << 8 |
                (texel & 255) * light >> 8;
          }
        }
      }
    }
    return out;
  }
}

/// The biome, and the region around it, that a cave is looked at in.
typedef CaveHome = ({String biome, String region});

/// Builds a cave into rock. Openings without a biome of their own belong to
/// [home], or else to what the region map has at their place.
class CaveBuild {
  static const int _size = CaveVolume.n;
  final Pack pack;
  final NoiseAtlas? styles;
  final int seed;
  final CaveVolume cave;
  final CaveHome? home;

  /// Whether this is the room of [home], with one of everything it has.
  final bool _staged;
  final Uint16List _regions = Uint16List(_size * _size);
  CaveBuild(this.pack, this.styles, this.seed, CaveVolume? cave, {this.home})
      : _staged = cave == null,
        cave = cave ?? caveRoom(pack, seed, home?.biome ?? '');

  late final WorldMap _map = sketch(
    pack,
    MapRequest('CAVE_LAND', size: _size, scale: 1, x: cave.x + _size ~/ 2, z: cave.z + _size ~/ 2),
    seed,
    styles: styles,
    described: false,
    sampleRegion: (int index, int region) => _regions[index] = region,
  );
  late final Map<int, String> _keys = <int, String>{
    for (final MapEntry<int, MapSubject>(key: int id, value: MapSubject subject) in _map.subjects.entries) id: loadKey(subject.path),
  };
  int _column(int x, int z) => (z - cave.z) * _size + x - cave.x;
  String _biome(int x, int z) => home?.biome ?? _keys[_map.labels.getUint16(_column(x, z) * 2)] ?? '';
  String _region(int x, int z) => home?.region ?? (_map.subjects.isEmpty ? '' : _keys[_regions[_column(x, z)]] ?? '');

  /// What the biomes and the regions of the cave place in it.
  late final CaveObjects objects = CaveObjects(
      pack,
      <String>{
        for (final String biome in <String>[...cave.biomes, ...home == null ? _keys.values : <String>[home!.biome]]) 'biomes/$biome.json',
        for (final String region in home == null ? _keys.values : <String>[home!.region]) 'regions/$region.json',
      },
      staged: _staged);

  CaveScene dress() {
    final Json dimension = pack.read(pack.dimension);
    final WorldHeight world = WorldHeight.read(dimension, pack);
    final int underground = sketchGround(world) - world.floor;
    final CaveDressing dressed = CaveDressing(pack, dimension, CaveSpace.of(cave), seed,
        noise: styles,
        share: _size / math.max(_size, underground),
        flood: _staged ? stageWater : null,
        objects: objects,
        biomeAt: _biome,
        regionAt: _region);
    return CaveScene(cave.x, cave.y, cave.z, dressed.palette, dressed.blocks);
  }
}
