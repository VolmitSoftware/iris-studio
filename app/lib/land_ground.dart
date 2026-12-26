import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_noise.dart' show IrisWorld;
import 'pack.dart';
import 'pack_noise.dart';
import 'surface_layers.dart';

/// What a biome from another dimension is made of.
class LandGround {
  static const int _deepest = 1 << 16;

  /// The block over the ground, or empty where that is air.
  final String fluid;

  /// A biome of a pack with the same blocks. Its last layer reaches the bottom of the world.
  final Json biome;

  /// From the answer of [IrisWorld.ground].
  factory LandGround(List<String> blocks) {
    final List<(String, int)> runs = <(String, int)>[];
    for (final String block in blocks.skip(1)) {
      if (runs.isNotEmpty && runs.last.$1 == block) {
        runs.last = (block, runs.last.$2 + 1);
      } else {
        runs.add((block, 1));
      }
    }
    if (runs.length > SurfaceLayers.most) runs.removeRange(SurfaceLayers.most - 1, runs.length - 1);
    return LandGround._(blocks.firstOrNull ?? '', <String, dynamic>{
      'layers': <Json>[
        for (final (int i, (String block, int count)) in runs.indexed)
          <String, dynamic>{
            'minHeight': i == runs.length - 1 ? _deepest : count,
            'maxHeight': i == runs.length - 1 ? _deepest : count,
            'palette': <Json>[<String, dynamic>{'block': block}],
          },
      ],
    });
  }
  const LandGround._(this.fluid, this.biome);
}

/// The biomes from other dimensions in one picture, by their numbers.
class LandGrounds {
  static const int _width = 512, _farthest = 3;
  final Set<int> _borrowed = <int>{};

  /// How they are above the sea and below it, where the picture has them there.
  final Map<int, LandGround> dry = <int, LandGround>{}, wet = <int, LandGround>{};

  /// Columns [step] apart from the corner [x], [z]. Heights and the highest block of the [sea] count from the bottom.
  LandGrounds(PackNoise noise, Pack pack, int seed, Map<int, String> biomes, {
    required int x,
    required int z,
    int step = 1,
    required int sea,
    required int Function(int u, int v) biome,
    required int Function(int u, int v) height,
  }) {
    for (final MapEntry<int, String>(key: int id, value: String path) in biomes.entries) {
      if (path.contains(':')) _borrowed.add(id);
    }
    if (_borrowed.isEmpty) return;
    // At its edges a biome can have the ground of the next one, so the column farthest from them speaks for all.
    final int reach = math.max(step, 4);
    bool alike(int u, int v, int id, bool under) =>
        u >= 0 && v >= 0 && u < _width && v < _width && biome(u, v) == id && height(u, v) > 0 && height(u, v) < sea == under;
    final Map<(int, bool), ({int u, int v, int margin})> places = <(int, bool), ({int u, int v, int margin})>{};
    for (int v = 0; v < _width; v += step) {
      for (int u = 0; u < _width; u += step) {
        final int id = biome(u, v), high = height(u, v);
        if (high <= 0 || !_borrowed.contains(id)) continue;
        final bool under = high < sea;
        final int best = places[(id, under)]?.margin ?? -1;
        if (best == _farthest) continue;
        int margin = 0;
        for (int far = reach; margin < _farthest; margin++, far += reach) {
          if (!alike(u - far, v, id, under) || !alike(u + far, v, id, under) || !alike(u, v - far, id, under) || !alike(u, v + far, id, under)) break;
        }
        if (margin > best) places[(id, under)] = (u: u, v: v, margin: margin);
      }
    }
    final Land land = noise.land(pack, seed);
    for (final MapEntry<(int, bool), ({int u, int v, int margin})>(key: (int id, bool under), value: (:int u, :int v, margin: _)) in places.entries) {
      (under ? wet : dry)[id] = land.ground(biomes[id]!, x + u, z + v, wet: under);
    }
  }

  bool has(int id) => _borrowed.contains(id);

  /// Whether a column of the biome [id] has no ground at all.
  bool hollow(int id, int height) => height <= 0 && has(id);

  /// Whether the sea of Iris stays out of the biome [id].
  bool sealess(int id) => has(id) && (wet[id]?.fluid ?? '').isEmpty;
}
