import 'dart:math' as math;

import 'host.dart';
import 'map_colours.dart' show readOrEmpty;
import 'pack.dart';
import 'region_grid.dart';

// Samples along one side of a region of 512 blocks.
const int _side = 8;

/// The six by six regions around 0, 0.
const MapRequest nearbyLand = MapRequest(
  'BIOME',
  size: 6 * _side,
  scale: 512 / _side,
  shading: false,
  borders: false,
  water: false,
);

/// The region nearest to 0, 0 that is half land and shows three biomes, or the one that comes closest. In the End it
/// is always the main island.
(int, int) openingRegion(Pack pack, WorldMap map) {
  if (RegionGrid.of(pack).centered) return (0, 0);
  final Set<String> sea = <String>{}, land = <String>{};
  for (final String path in pack.files.keys) {
    if (!path.startsWith('regions/')) continue;
    final Map<String, dynamic> region = readOrEmpty(pack, path);
    for (final (String key, Set<String> found) in <(String, Set<String>)>[('seaBiomes', sea), ('landBiomes', land)]) {
      found.addAll((region[key] as List<dynamic>? ?? const <dynamic>[]).map((dynamic biome) => 'biomes/$biome.json'));
    }
  }
  sea.removeAll(land);

  const int most = _side * _side ~/ 2;
  final int size = map.request.size, half = size ~/ _side ~/ 2;
  (int, int) best = (0, 0);
  int top = -1, nearest = 0;
  for (int rz = -half; rz < half; rz++) {
    for (int rx = -half; rx < half; rx++) {
      int dry = 0;
      final Set<int> biomes = <int>{};
      for (int i = 0; i < _side * _side; i++) {
        final int x = (rx + half) * _side + i % _side, z = (rz + half) * _side + i ~/ _side;
        final int id = map.labels.getInt16((z * size + x) * 2);
        if (map.subjects[id] case final MapSubject subject when !sea.contains(subject.path)) {
          dry++;
          biomes.add(id);
        }
      }
      final int score = math.min(dry, most) + most * math.min(biomes.length, 3) ~/ 2;
      final int distance = rx * rx + rz * rz;
      if (score > top || score == top && distance < nearest) (best, top, nearest) = ((rx, rz), score, distance);
    }
  }
  return best;
}
