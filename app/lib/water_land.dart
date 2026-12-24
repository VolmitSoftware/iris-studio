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
  late final double Function(double x, double z) _exact;
  WaterLand._(this.left, this.top, this.size, this.grid, [this._policies = const <Json>[]])
      : ground = Float32List(size * size),
        _policy = Uint16List(size * size);

  /// The land of a smaller square, which knows no sea beyond its own cells.
  WaterLand part(int left, int top, int size) {
    final WaterLand land = WaterLand._(left, top, size, grid, _policies).._exact = _exact;
    for (int j = 0; j < size; j++) {
      final int from = (top - this.top + j) * this.size + left - this.left;
      land.ground.setRange(j * size, (j + 1) * size, ground, from);
      land._policy.setRange(j * size, (j + 1) * size, _policy, from);
    }
    return land;
  }

  factory WaterLand.sample(Pack pack, int seed, Json dimension, Map<String, Json> docs, NoiseAtlas? noise, int left, int top, int size, [int grid = cell]) {
    final WaterLand land = WaterLand._(left, top, size, grid, <Json>[]);
    final int count = size * size;
    final Uint16List biomes = Uint16List(count), regions = Uint16List(count);
    final Float32List raw = Float32List(count);
    final WorldMap map = sketch(
      pack,
      MapRequest('BIOME', size: size, scale: grid.toDouble(), water: false),
      seed,
      styles: noise,
      described: false,
      sampleCache: docs,
      sampleOrigin: (x: (left * grid).toDouble(), z: (top * grid).toDouble()),
      sampleRegion: (int i, int region) => regions[i] = region,
      sample: (int i, int biome, double altitude, _) {
        biomes[i] = biome;
        raw[i] = altitude;
      },
    );
    final Map<int, List<HeightField>> shapes = noise == null ? const <int, List<HeightField>>{} : _Relief.fill(pack, noise, seed, land, raw, biomes, map.subjects);
    final WorldHeight bounds = WorldHeight.read(dimension, pack);
    final BoundMaps? maps = BoundMaps.of(pack, dimension);
    final Map<int, int> policies = <int, int>{};
    int policy(int region, int biome) {
      land._policies.add(<String, dynamic>{
        for (final Json? scope in <Json?>[dimension, docs[map.subjects[region]?.path], docs[map.subjects[biome]?.path]])
          ...objectOrEmpty(scope?['hydrologyPolicy']),
      });
      return land._policies.length - 1;
    }

    for (int i = 0; i < count; i++) {
      land._policy[i] = policies[regions[i] << 16 | biomes[i]] ??= policy(regions[i], biomes[i]);
      if (maps != null) raw[i] = maps.height((left + i % size) * grid.toDouble(), (top + i ~/ size) * grid.toDouble(), raw[i] + bounds.sea) - bounds.sea;
    }
    // About the width over which the map blends neighbouring biomes.
    void soften(Float32List from, Float32List to, int stride) {
      for (int i = 0; i < count; i++) {
        final int k = i ~/ stride % size;
        to[i] = (from[k == 0 ? i : i - stride] + 4 * from[i] + from[k == size - 1 ? i : i + stride]) / 6;
      }
    }

    final Float32List row = Float32List(count);
    soften(raw, row, 1);
    soften(row, land.ground, size);
    double own(int at, double x, double z) {
      final List<HeightField> shape = shapes[biomes[at]] ?? const <HeightField>[];
      return shape.isEmpty ? double.nan : HeightFields.at(shape, x, z);
    }

    land._exact = (double x, double z) {
      final double u = (x / grid - left).clamp(0, size - 1.001), v = (z / grid - top).clamp(0, size - 1.001);
      final int at = v.floor() * size + u.floor(), biome = biomes[at];
      final double a = u - u.floor(), b = v - v.floor();
      double height = 0;
      if (biome == biomes[at + 1] && biome == biomes[at + size] && biome == biomes[at + size + 1]) {
        height = own(at, x, z);
      } else {
        height += (1 - a) * (1 - b) * own(at, x, z);
        if (a > 0) height += a * (1 - b) * own(at + 1, x, z);
        if (b > 0) height += (1 - a) * b * own(at + size, x, z);
        if (a > 0 && b > 0) height += a * b * own(at + size + 1, x, z);
      }
      if (!height.isFinite) return land.height(x, z);
      return maps == null ? height : maps.height(x, z, height + bounds.sea) - bounds.sea;
    };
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

  /// The height that the generators give a block, with one biome running into the next over the width of a cell.
  double exact(double x, double z) => _exact(x, z);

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

/// The heights that the generators gave a stretch of land. The next map often shows most of it again.
class _Relief {
  static final List<_Relief> _kept = <_Relief>[];
  final PreviewInputs inputs;
  final int seed, left, top, size, grid;
  final Uint16List biomes;
  final Map<int, String> paths;
  final Float32List heights;
  _Relief(this.inputs, this.seed, this.left, this.top, this.size, this.grid, this.biomes, this.paths, this.heights);

  static Map<int, List<HeightField>> fill(Pack pack, NoiseAtlas noise, int seed, WaterLand land, Float32List raw, Uint16List biomes, Map<int, MapSubject> subjects) {
    final Pack source = pack is PackTrace ? pack.source : pack;
    final PackTrace trace = PackTrace(source, noise);
    final HeightFields fields = HeightFields(trace, noise, seed);
    final Map<int, String> paths = <int, String>{for (final int id in biomes.toSet()) id: subjects[id]!.path};
    final Map<int, List<HeightField>> shapes = <int, List<HeightField>>{
      for (final MapEntry<int, String>(key: int id, value: String path) in paths.entries)
        id: trace.files.containsKey(path) ? fields.of(readOrEmpty(trace, path)) : const <HeightField>[],
    };
    bool near(_Relief other) =>
        other.seed == seed && other.grid == land.grid &&
        other.left < land.left + land.size && land.left < other.left + other.size &&
        other.top < land.top + land.size && land.top < other.top + other.size;
    final _Relief? known = _kept.reversed.where((_Relief other) => near(other) && identical(other.inputs.noise, noise) && other.inputs.matches(source)).firstOrNull;
    final Map<int, int> same = <int, int>{
      if (known != null)
        for (final MapEntry<int, String>(key: int id, value: String path) in paths.entries)
          for (final MapEntry<int, String> old in known.paths.entries)
            if (old.value == path) id: old.key,
    };
    if (known != null) trace.absorb(known.inputs);
    final Float32List heights = Float32List(raw.length);
    for (int i = 0; i < raw.length; i++) {
      final List<HeightField> shape = shapes[biomes[i]]!;
      if (shape.isEmpty) {
        heights[i] = double.nan;
        continue;
      }
      final int x = land.left + i % land.size, z = land.top + i ~/ land.size;
      if (known != null && x >= known.left && z >= known.top && x < known.left + known.size && z < known.top + known.size) {
        final int at = (z - known.top) * known.size + x - known.left;
        if (known.biomes[at] == same[biomes[i]]) {
          heights[i] = known.heights[at];
          if (heights[i].isFinite) raw[i] = heights[i];
          continue;
        }
      }
      heights[i] = HeightFields.at(shape, x * land.grid.toDouble(), z * land.grid.toDouble());
      if (heights[i].isFinite) raw[i] = heights[i];
    }
    final PreviewInputs inputs = trace.inputs;
    if (pack is PackTrace) pack.absorb(inputs);
    _kept
      ..remove(known)
      ..add(_Relief(inputs, seed, land.left, land.top, land.size, land.grid, biomes, paths, heights));
    if (_kept.length > 8) _kept.removeAt(0);
    return shapes;
  }
}
