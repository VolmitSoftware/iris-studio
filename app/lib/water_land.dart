part of 'water_plan.dart';

/// The land around a map in square cells, with its distance to the sea.
class WaterLand {
  static const int cell = 16;

  /// The distance to the sea where the map has none.
  static const double _inland = 1e6;

  /// The first cell to the west and the north, how many follow it in each direction, and the blocks in one.
  final int left, top, size, grid;

  /// Blocks above the sea.
  final Float32List ground;

  /// Blocks to the nearest sea.
  late final Float32List coast = _measure();
  final Uint16List _policy;
  final List<Json> _policies;
  final Land _land;
  WaterLand._(this._land, this.left, this.top, this.size, this.grid, this._policies)
      : ground = Float32List(size * size),
        _policy = Uint16List(size * size);

  /// The land of a smaller square, which knows no sea beyond its own cells.
  WaterLand part(int left, int top, int size) {
    final WaterLand land = WaterLand._(_land, left, top, size, grid, _policies);
    for (int j = 0; j < size; j++) {
      final int from = (top - this.top + j) * this.size + left - this.left;
      land.ground.setRange(j * size, (j + 1) * size, ground, from);
      land._policy.setRange(j * size, (j + 1) * size, _policy, from);
    }
    return land;
  }

  /// Throws once [active] is false.
  static Future<WaterLand> sample(LandDocs world, int left, int top, int size, bool Function() active, [int grid = cell]) async {
    final LandCells? cells = await world.land.cells(grid, left, top, size, active);
    if (cells == null) throw const FormatException('Estimate cancelled');
    final WaterLand land = WaterLand._(world.land, left, top, size, grid, <Json>[]);
    final int sea = world.land.world.fluid;
    final int count = size * size;
    final Map<int, int> policies = <int, int>{};
    final Float32List raw = Float32List(count);
    for (int i = 0; i < count; i++) {
      final int region = cells.regions[i], biome = cells.biomes[i];
      land._policy[i] = policies[region << 16 | biome] ??= () {
        land._policies.add(world.policy(region + world.regions, biome));
        return land._policies.length - 1;
      }();
      raw[i] = cells.heights[i] - sea;
    }
    // A single hill or hole between the cells would turn a river away.
    void soften(Float32List from, Float32List to, int stride) {
      for (int i = 0; i < count; i++) {
        final int k = i ~/ stride % size;
        to[i] = (from[k == 0 ? i : i - stride] + 4 * from[i] + from[k == size - 1 ? i : i + stride]) / 6;
      }
    }

    final Float32List row = Float32List(count);
    soften(raw, row, 1);
    soften(row, land.ground, size);
    return land;
  }

  Float32List _measure() {
    final Float32List coast = Float32List(ground.length);
    final double diagonal = grid * math.sqrt2;
    for (int i = 0; i < coast.length; i++) {
      coast[i] = sea(i) ? 0 : _inland;
    }
    for (final int step in const <int>[1, -1]) {
      for (int b = 0; b < size; b++) {
        final int j = step > 0 ? b : size - 1 - b;
        for (int a = 0; a < size; a++) {
          final int i = step > 0 ? a : size - 1 - a, at = j * size + i;
          final bool behind = i - step >= 0 && i - step < size, ahead = i + step >= 0 && i + step < size;
          double best = coast[at];
          if (behind) best = math.min(best, coast[at - step] + grid);
          if (j - step >= 0 && j - step < size) {
            final int row = at - step * size;
            best = math.min(best, coast[row] + grid);
            if (behind) best = math.min(best, coast[row - step] + diagonal);
            if (ahead) best = math.min(best, coast[row + step] + diagonal);
          }
          coast[at] = best;
        }
      }
    }
    return coast;
  }

  /// The nearest cell.
  int at(double x, double z) => ((z / grid).round() - top).clamp(0, size - 1) * size + ((x / grid).round() - left).clamp(0, size - 1);

  /// The height of one block.
  double exact(double x, double z) => _land.height(x.floor(), z.floor()) - _land.world.fluid;

  bool sea(int index) => ground[index] < 0;

  /// Whether a square of [blocks] has sea in it.
  bool hasSea(double west, double north, double blocks) {
    for (double z = north; z <= north + blocks; z += grid) {
      for (double x = west; x <= west + blocks; x += grid) {
        if (sea(at(x, z))) return true;
      }
    }
    return false;
  }

  /// Whether the policy of the place lets streams through.
  bool open(int index) => policy(index)['streams'] != 'BLOCK';
  Json policy(int index) => _policies[_policy[index]];

  /// Whether the land comes from another dimension. Rivers go around it.
  bool borrowed(int index) => identical(policy(index), LandDocs.borrowed);

  bool coastal(int index) =>
      !sea(index) && (sea(index - 1) || sea(index + 1) || sea(index - size) || sea(index + size));

  double _read(Float32List values, double x, double z) {
    final double u = (x / grid - left).clamp(0, size - 1.001), v = (z / grid - top).clamp(0, size - 1.001);
    final int i = u.floor(), j = v.floor(), at = j * size + i;
    final double a = u - i, b = v - j;
    return (values[at] * (1 - a) + values[at + 1] * a) * (1 - b) + (values[at + size] * (1 - a) + values[at + size + 1] * a) * b;
  }

  double height(double x, double z) => _read(ground, x, z);
  double toSea(double x, double z) => _read(coast, x, z);

  /// The direction in which [values] rise.
  double _rise(double Function(double x, double z) values, double x, double z) =>
      math.atan2(values(x, z + cell) - values(x, z - cell), values(x + cell, z) - values(x - cell, z));

  double inland(double x, double z) => _rise(toSea, x, z);
  double uphill(double x, double z) => _rise(height, x, z);
}
