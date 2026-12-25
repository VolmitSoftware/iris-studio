import 'dart:typed_data';

import 'iris_noise.dart';
import 'pack.dart';
import 'pack_noise.dart';

/// The region and the cave biome under the places of a square, [step] blocks apart.
class CaveLand {
  final int _x, _z, _step, _size;
  final IrisWorld _world;
  final Uint16List _regions, _biomes;
  CaveLand._(this._x, this._z, this._step, this._size, this._world)
      : _regions = Uint16List(_size * _size),
        _biomes = Uint16List(_size * _size) {
    _world.fill(<Ground, TypedData>{Ground.region: _regions, Ground.cave: _biomes},
        NoiseArea(x: _x.toDouble(), z: _z.toDouble(), step: _step.toDouble(), width: _size, height: _size), 0, _size);
  }

  /// Null for a world that Iris cannot draw here. [x] and [z] are the first block.
  static CaveLand? of(PackNoise noise, Pack pack, int seed, int x, int z, int step, int size) {
    try {
      return CaveLand._(x, z, step, size, noise.land(pack, seed).world);
    } on NoiseProblem {
      return null;
    }
  }

  static String _key(List<String> keys, int id) => id < keys.length ? keys[id] : '';
  int _at(int blockX, int blockZ) => (blockZ - _z) ~/ _step * _size + (blockX - _x) ~/ _step;

  /// Empty where the region has no cave biome.
  String biome(int blockX, int blockZ) => _key(_world.biomes, _biomes[_at(blockX, blockZ)]);
  String region(int blockX, int blockZ) => _key(_world.regions, _regions[_at(blockX, blockZ)]);

  /// All that lie in the square.
  late final Set<String> biomes = <String>{for (final int id in _biomes.toSet()) if (id != Ground.none) _world.biomes[id]};
  late final Set<String> regions = <String>{for (final int id in _regions.toSet()) _world.regions[id]};
}
