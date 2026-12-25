/// The biomes of the End, which lie by the distance to its islands.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_climate_layout.dart';
import 'mod_ground_noise.dart';
import 'mod_json.dart';

typedef _Choices = ({List<(String, double)> biomes, double all});

/// The areas around the islands, with what mods put into them.
class EndLayout extends ClimateLayout {
  static const int _erosion = 3;

  /// Where the areas of Minecraft begin, the highest first.
  static const double _highlands = .25, _midlands = -.0625, _barrens = -.21875;
  final Map<String, _Choices> _areas = <String, _Choices>{};
  final Rolls _rolls = Rolls(5);
  double _roll = 0;

  /// [areas] as TerraBlender and Fabric keep them. Those of Fabric name the biome that they take the place of.
  EndLayout(List<Object?> areas) : super(1) {
    for (final Json area in areas.whereType<Json>()) {
      final List<(String, double)> biomes = <(String, double)>[
        for (final Json each in asList(area['biomes']).whereType<Json>())
          if (each['biome'] case final String biome) (fullId(biome), math.max(0, asNumber(each['weight']) ?? 1)),
      ];
      final double all = biomes.fold(0, (double sum, (String, double) each) => sum + each.$2);
      if (all > 0) _areas['${area['area']} ${area['of'] ?? ''}'] = (biomes: biomes, all: all);
    }
  }

  // Each of them looks for islands all around.
  @override
  int get places => 2000;

  String _pick(String area, String of, String otherwise) {
    final _Choices? choices = _areas['$area $of'];
    if (choices == null) return otherwise;
    double left = _roll * choices.all;
    for (final (String biome, double weight) in choices.biomes) {
      if ((left -= weight) < 0) return biome;
    }
    return choices.biomes.last.$1;
  }

  @override
  String at(Float64List climate) {
    // The next place is often in the same patch.
    if (_rolls.next() < .5) _roll = _rolls.next();
    final double height = climate[_erosion];
    String replaced(String biome) => _pick('biomes', biome, biome);
    String high() => replaced(_pick('highlands', '', 'minecraft:end_highlands'));
    if (height > _highlands) return high();
    if (height >= _midlands) return _pick('midlands', high(), replaced(_pick('midlands', '', 'minecraft:end_midlands')));
    if (height >= _barrens) return _pick('barrens', high(), replaced(_pick('edge', '', 'minecraft:end_barrens')));
    return replaced(_pick('island', '', 'minecraft:small_end_islands'));
  }
}

/// How high the outer islands of the End are, as Minecraft keeps it: they lie where a noise is lowest.
class EndIslands {
  static const int _around = 12;
  static const double _least = -.9, _lowest = -100, _highest = 80;
  static final double _skew = (math.sqrt(3) - 1) / 2, _back = (3 - math.sqrt(3)) / 6;
  static const List<(int, int)> _slopes = <(int, int)>[
    (1, 1), (-1, 1), (1, -1), (-1, -1), (1, 0), (-1, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (0, 1), (0, -1), //
  ];
  final List<int> _mixed = () {
    final Rolls rolls = Rolls(17);
    final List<int> numbers = List<int>.generate(256, (int i) => i);
    for (int i = numbers.length - 1; i > 0; i--) {
      final int other = rolls.below(i + 1), held = numbers[i];
      numbers[i] = numbers[other];
      numbers[other] = held;
    }
    return numbers;
  }();

  double _corner(int slope, double x, double y) {
    final double near = .5 - x * x - y * y;
    if (near < 0) return 0;
    final (int dx, int dy) = _slopes[slope % 12];
    return near * near * near * near * (dx * x + dy * y);
  }

  double _simplex(int x, int y) {
    final double skewed = (x + y) * _skew;
    final int i = (x + skewed).floor(), j = (y + skewed).floor();
    final double back = (i + j) * _back, fromX = x - i + back, fromY = y - j + back;
    final int stepX = fromX > fromY ? 1 : 0, stepY = 1 - stepX;
    int mixed(int a, int b) => _mixed[(a + _mixed[b & 255]) & 255];
    return 70 *
        (_corner(mixed(i, j), fromX, fromY) +
            _corner(mixed(i + stepX, j + stepY), fromX - stepX + _back, fromY - stepY + _back) +
            _corner(mixed(i + 1, j + 1), fromX - 1 + 2 * _back, fromY - 1 + 2 * _back));
  }

  double at(double x, double z) {
    final int halfX = (x / 8).floor(), halfZ = (z / 8).floor();
    final int cellX = halfX ~/ 2, cellZ = halfZ ~/ 2, restX = halfX.remainder(2), restZ = halfZ.remainder(2);
    double height = _lowest;
    for (int i = -_around; i <= _around; i++) {
      for (int j = -_around; j <= _around; j++) {
        if (_simplex(cellX + i, cellZ + j) >= _least) continue;
        final int steep = ((cellX + i).abs() * 3439 + (cellZ + j).abs() * 147) % 13 + 9;
        final double away = math.sqrt(math.pow(restX - i * 2, 2) + math.pow(restZ - j * 2, 2));
        height = math.max(height, math.min(_highest, 100 - away * steep));
      }
    }
    return (height - 8) / 128;
  }
}
