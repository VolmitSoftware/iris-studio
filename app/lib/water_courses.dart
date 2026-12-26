part of 'water_plan.dart';

/// A stretch of a river, laid out downstream with a point about every 8 blocks.
class WaterReach {
  final List<double> xs, zs;

  /// The water between two points in blocks above the sea. It never rises.
  final List<int> levels;
  final double catchment;
  final int rank;

  /// How much of the sea is in the water at both ends, from 0 to 1.
  final double tideFrom, tideTo;

  /// The share of its full width that the river has at both ends.
  final double grownFrom, grownTo;

  /// The water at both ends in blocks above the sea, with its drops spread along the river. The land beside it follows this.
  final double gradeFrom, gradeTo;

  /// The stretch that brings most of its water.
  final WaterReach? above;

  /// Whether it runs out into the sea.
  final bool mouth;
  /// Whether this is the end of a river within a larger one.
  bool get joins => xs.length == 2;
  const WaterReach(this.xs, this.zs, this.levels, this.catchment, this.rank, this.tideFrom, this.tideTo, this.grownFrom, this.grownTo, this.gradeFrom, this.gradeTo, this.above, this.mouth);
}

/// Standing water with one surface.
class WaterPool {
  final HydrologyFeature feature;

  /// Blocks above the sea.
  final int level;

  /// The cells under water in a filled hollow, or none for a dug pond.
  final Set<int> cells;
  final double x, z, radius, depth, turn;

  /// The places under water in a filled hollow, 8 blocks apart.
  final Set<int> shape;
  const WaterPool(this.feature, this.level, this.cells, this.x, this.z, this.radius, this.depth, this.turn, [this.shape = const <int>{}]);

  WaterPool at(int level) => WaterPool(feature, level, cells, x, z, radius, depth, turn, shape);

  /// Whether a place lies within 8 blocks of the water in a filled hollow.
  bool covers(double x, double z) {
    final int key = WaterCourses._key((x / 8).floor(), (z / 8).floor());
    return shape.contains(key) || shape.contains(key + 1) || shape.contains(key + WaterCourses._row) || shape.contains(key + WaterCourses._row + 1);
  }
}

/// The rivers, ponds and lakes of the land. Water runs from cell to cell down to the sea, out of a hollow over its lowest rim.
class WaterCourses {
  static const int cell = 32;

  /// Cells over which a place feeds the river below it.
  static const int _feeds = 16;

  /// Cells around the lowest place of a hollow in which its outlet may lie.
  static const int _search = 9;
  static const int _margin = _feeds + _search + 8 + bankReach ~/ cell;

  /// How many times the land behind a source has to fill the smallest stream.
  static const double _spring = 2;

  /// Square blocks from which on a river has more land behind it than the cells that count.
  static const double _whole = 32000;

  /// Dug ponds need ground that is nearly level.
  static const double _level = .16;

  final WaterSketch rivers;
  final WaterLand land;
  final SketchNoise noise;

  /// Whether the map is close enough to show the height of single blocks.
  final bool _near;
  final List<WaterReach> reaches = <WaterReach>[];
  final List<WaterPool> pools = <WaterPool>[];
  final Float64List _height;
  final Int32List _next;
  final Float32List _area, _kept;
  final Map<int, int> _flooded = <int, int>{};
  final Map<int, WaterReach> _wet = <int, WaterReach>{};
  final Set<int> _ponded = <int>{};
  final Map<int, double> _ground = <int, double>{};
  WaterCourses._(this.rivers, this.land, this.noise, this._near)
      : _height = Float64List(land.ground.length),
        _next = Int32List(land.ground.length)..fillRange(0, land.ground.length, -1),
        _area = Float32List(land.ground.length),
        _kept = Float32List(land.ground.length);

  /// The water of a square of [blocks]. Every stretch of land gives the same water in every square.
  static Future<WaterCourses> of(LandDocs world, int seed, double west, double north, double blocks, bool Function() active) async {
    final int left = (west / cell).floor() - _margin, top = (north / cell).floor() - _margin, size = (blocks / cell).ceil() + 1 + 2 * _margin;
    final WaterCourses courses = WaterCourses._(WaterSketch(objectOrEmpty(world.dimension['hydrology'])),
        await WaterLand.sample(world, left, top, size, active, cell), SketchNoise(seed), blocks <= 2048);
    courses
      .._route()
      .._gather()
      .._flow()
      .._widen()
      .._dig();
    return courses;
  }

  int get _size => land.size;
  double _x(int at) => (land.left + at % _size) * cell.toDouble();
  double _z(int at) => (land.top + at ~/ _size) * cell.toDouble();
  double _chance(int at, int salt) => noise.point((land.left + at % _size).toDouble(), (land.top + at ~/ _size).toDouble(), salt);
  num _rain(int at) => rivers.wetness(land.policy(at), noise, _x(at) / waterCell, _z(at) / waterCell);

  static const List<(int, int)> _around = <(int, int)>[(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)];

  void _route() {
    for (int at = 0; at < _height.length; at++) {
      // Level land and land full of small hollows still have to send their water somewhere.
      _height[at] = land.ground[at] + 1.2 * (noise(_x(at) / 190, _z(at) / 190, 41) - .5) + 16 * (noise(_x(at) / 900, _z(at) / 900, 44) - .5);
    }
    final List<int> pits = <int>[];
    for (int j = 1; j < _size - 1; j++) {
      for (int i = 1; i < _size - 1; i++) {
        final int at = j * _size + i;
        if (land.sea(at) || land.borrowed(at)) continue;
        double steepest = 0;
        for (final (int di, int dj) in _around) {
          final int to = at + dj * _size + di;
          if (land.borrowed(to)) continue;
          final double fall = (_height[at] - _height[to]) * (di != 0 && dj != 0 ? math.sqrt1_2 : 1);
          if (fall <= steepest) continue;
          steepest = fall;
          _next[at] = to;
        }
        if (steepest == 0) pits.add(at);
      }
    }
    final Map<int, double> claims = <int, double>{};
    final List<WaterPool> filled = <WaterPool>[for (final int pit in pits) ?_drain(pit, claims)];
    filled.sort((WaterPool a, WaterPool b) => b.level != a.level ? b.level.compareTo(a.level) : a.x != b.x ? a.x.compareTo(b.x) : a.z.compareTo(b.z));
    for (final WaterPool pool in filled) {
      if (pool.cells.any(_flooded.containsKey)) continue;
      for (final int at in pool.cells) {
        _flooded[at] = pools.length;
      }
      pools.add(pool);
    }
    _ponded.addAll(_flooded.keys);
  }

  /// Leads the water of a hollow out over its lowest rim and returns the pond in it, if one stays.
  WaterPool? _drain(int pit, Map<int, double> claims) {
    final int pi = pit % _size, pj = pit ~/ _size;
    if (math.min(pi, pj) <= _search || math.max(pi, pj) >= _size - 1 - _search) return null;
    final Map<int, int> from = <int, int>{pit: -1};
    final List<int> edge = <int>[pit], seen = <int>[];
    double level = _height[pit];
    int out = -1;
    while (edge.isNotEmpty) {
      int lowest = 0;
      for (int k = 1; k < edge.length; k++) {
        if (_height[edge[k]] < _height[edge[lowest]]) lowest = k;
      }
      final int at = edge[lowest], i = at % _size, j = at ~/ _size;
      edge[lowest] = edge.last;
      edge.removeLast();
      if (_height[at] < _height[pit]) {
        out = at;
        break;
      }
      level = math.max(level, _height[at]);
      if (math.max((i - pi).abs(), (j - pj).abs()) == _search) break;
      seen.add(at);
      for (final (int di, int dj) in _around) {
        final int to = at + dj * _size + di;
        if (from.containsKey(to) || land.borrowed(to)) continue;
        from[to] = at;
        edge.add(to);
      }
    }
    // Where two hollows share a rim, the water of the lower one decides.
    for (int to = out, at = out < 0 ? -1 : from[out]!; at >= 0; to = at, at = from[at]!) {
      if ((claims[at] ?? double.infinity) <= _height[pit]) continue;
      claims[at] = _height[pit];
      _next[at] = to;
    }
    final Set<int> hollow = <int>{
      for (final int at in seen)
        if (_height[at] < level) at,
    };
    final Json scope = land.policy(pit);
    final num wet = _rain(pit);
    final HydrologyFeature? feature = rivers.fills(hollow.length * cell * cell, level - _height[pit]);
    if (feature == null || _chance(pit, 42) >= rivers.keeps(scope, wet)) return null;
    final (double rim, Set<int> spots) = _fill(hollow, level);
    final int surface = (rim - rivers.freeboard(scope, wet)).floor();
    // Behind the rim lies another hollow.
    final Set<int> shape = <int>{};
    final List<int> open = spots.take(1).toList();
    while (open.isNotEmpty) {
      final int spot = open.removeLast();
      if (!spots.contains(spot) || _ground[spot]! >= surface || !shape.add(spot)) continue;
      open.addAll(<int>[spot + 1, spot - 1, spot + _row, spot - _row]);
    }
    if (surface < 1 || shape.length < 4) return null;
    for (int j = pj - _search; j <= pj + _search; j++) {
      for (int i = pi - _search; i <= pi + _search; i++) {
        if (shape.contains(_key((land.left + i) * 4, (land.top + j) * 4))) hollow.add(j * _size + i);
      }
    }
    return WaterPool(feature, surface, hollow, _x(pit), _z(pit), 0, rivers.deepest, 0, shape);
  }

  /// Room for places up to 33 million blocks away.
  static int _key(int i, int j) => (i + 0x400000) * _row + j + 0x400000;
  static const int _row = 0x800000;
  static (int, int) _place(int key) => (key ~/ _row - 0x400000, key % _row - 0x400000);

  /// The generators' height at a place, counted in steps of 8 blocks. Next to a lower biome the land is lower than that.
  double _spot(int i, int j) => _ground[_key(i, j)] ??= _near ? math.min(land.exact(i * 8.0, j * 8.0), land.height(i * 8.0, j * 8.0) + 5) : land.height(i * 8.0, j * 8.0);

  /// Fills a hollow on the ground itself up to [level] or to the rim over which it runs out, and returns the height with the places below it, the lowest one first.
  (double, Set<int>) _fill(Set<int> hollow, double level) {
    (int, int)? start;
    double lowest = level;
    bool inside(int i, int j) => hollow.contains((((j + 2) / 4).floor() - land.top) * _size + ((i + 2) / 4).floor() - land.left);
    for (final int at in hollow) {
      final int i = (land.left + at % _size) * 4, j = (land.top + at ~/ _size) * 4;
      for (int dj = -2; dj < 2; dj++) {
        for (int di = -2; di < 2; di++) {
          final double height = _spot(i + di, j + dj);
          if (height >= lowest) continue;
          lowest = height;
          start = (i + di, j + dj);
        }
      }
    }
    final Set<int> filled = <int>{};
    if (start == null) return (0, filled);
    final Set<int> seen = <int>{_key(start.$1, start.$2)};
    final List<(int, int, double)> edge = <(int, int, double)>[(start.$1, start.$2, lowest)];
    double water = lowest;
    while (edge.isNotEmpty) {
      int next = 0;
      for (int k = 1; k < edge.length; k++) {
        if (edge[k].$3 < edge[next].$3) next = k;
      }
      final (int i, int j, double height) = edge[next];
      edge[next] = edge.last;
      edge.removeLast();
      if (height >= level) return (level, filled);
      if (!inside(i, j) && (height <= water || math.max((i - start.$1).abs(), (j - start.$2).abs()) > 8 * _search)) break;
      water = math.max(water, height);
      filled.add(_key(i, j));
      for (final (int di, int dj) in const <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        if (seen.add(_key(i + di, j + dj))) edge.add((i + di, j + dj, _spot(i + di, j + dj)));
      }
    }
    return (water, filled);
  }

  void _gather() {
    for (int at = 0; at < _next.length; at++) {
      if (land.sea(at) || _next[at] < 0) continue;
      final double rain = rivers.rainfall(land.policy(at)) * _rain(at) * cell * cell;
      if (rain <= 0) continue;
      final double source = noise.point(((land.left + at % _size) / 2).floorToDouble(), ((land.top + at ~/ _size) / 2).floorToDouble(), 43);
      final double kept = source < rivers.density ? rain : 0;
      for (int step = 0, to = at; step <= _feeds && to >= 0 && !land.sea(to); step++, to = _next[to]) {
        _area[to] += rain;
        _kept[to] += kept;
      }
    }
  }

  double _catchment(int at) => _area[at] * math.max(1, _area[at] / _whole);

  int _rank(int at) {
    if (at < 0 || land.sea(at) || _next[at] < 0 || !land.open(at) || _kept[at] < _spring * rivers.firstCatchment) return -1;
    return rivers.rankOf(_catchment(at));
  }

  /// Blocks of ground above the sea, from the generators at places that lie 8 blocks apart.
  double _groundAt(double x, double z) {
    final double u = x / 8, v = z / 8;
    final int i = u.floor(), j = v.floor();
    final double a = u - i, b = v - j;
    return (_spot(i, j) * (1 - a) + _spot(i + 1, j) * a) * (1 - b) + (_spot(i, j + 1) * (1 - a) + _spot(i + 1, j + 1) * a) * b;
  }

  /// The lowest ground across a channel at its point [p].
  double _lowest(List<double> xs, List<double> zs, int p, double half) {
    final double middle = _groundAt(xs[p], zs[p]);
    if (half < 3) return middle;
    final int a = math.max(0, p - 1), b = math.min(xs.length - 1, p + 1);
    final double dx = xs[b] - xs[a], dz = zs[b] - zs[a], span = math.max(1, math.sqrt(dx * dx + dz * dz));
    final double sideX = -dz / span * half, sideZ = dx / span * half;
    double beside(double x, double z) => _spot((x / 8).round(), (z / 8).round());
    return math.min(middle, math.min(beside(xs[p] + sideX, zs[p] + sideZ), beside(xs[p] - sideX, zs[p] - sideZ)));
  }

  /// The height that the ground at point [p] gives the water of a channel on its way to [pool].
  int _surface(List<double> xs, List<double> zs, int p, double half, int inset, WaterPool? pool) {
    final double ground = _lowest(xs, zs, p, half);
    if (pool != null && ground < pool.level + inset && (ground >= pool.level || pool.covers(xs[p], zs[p]))) return pool.level;
    return ground.floor() - inset;
  }

  /// Blocks from the middle of a cell to the middle of the next one.
  double _span(int at) => (_next[at] - at).abs() == 1 || (_next[at] - at).abs() == _size ? cell.toDouble() : cell * math.sqrt2;

  /// Whether the ground falls enough for a river within [blocks] below its source.
  bool _falls(int head, int blocks) {
    if (rivers.headRelief <= 0 || _flooded.containsKey(head)) return true;
    double walked = 0, highest = double.negativeInfinity;
    for (int at = head; _next[at] >= 0 && walked + _span(at) <= blocks; at = _next[at]) {
      final int to = _next[at];
      walked += _span(at);
      if (land.ground[head] - land.ground[to] >= rivers.headRelief) return true;
      // Iris reads the ground itself every 8 blocks, which falls more than that of whole cells.
      for (int p = at == head ? 0 : 1; p <= 4; p++) {
        final double height = land.exact(_x(at) + (_x(to) - _x(at)) * p / 4, _z(at) + (_z(to) - _z(at)) * p / 4);
        if (at == head) highest = math.max(highest, height);
        if (highest - height >= rivers.headRelief) return true;
      }
    }
    return false;
  }

  /// The cells with a river, each with its rank.
  Map<int, int> _ranks() {
    final Map<int, int> ranks = <int, int>{
      for (int at = 0; at < _next.length; at++)
        if (_rank(at) case final int rank when rank >= 0) at: rank,
    };
    final int largest = rivers.tiers.length - 1;
    final Set<int> fed = <int>{for (final int at in ranks.keys) _next[at]}, kept = <int>{};
    final Set<int> trunk = <int>{
      for (final int at in ranks.keys)
        if (ranks[at] == largest) _next[at],
    };
    for (final int head in ranks.keys) {
      // Iris lays out its largest rivers first, on a grid twice as coarse as this one, and looks four cells ahead on both.
      final bool begins = !fed.contains(head) && _falls(head, 4 * cell) || ranks[head] == largest && !trunk.contains(head) && _falls(head, 8 * cell);
      if (!begins) continue;
      for (int at = head; ranks.containsKey(at) && kept.add(at); at = _next[at]) {}
    }
    if (rivers.dropsShort) _shorten(ranks, kept);
    return ranks..removeWhere((int at, _) => !kept.contains(at));
  }

  /// Leaves out the rivers that are shorter than their tier allows. One that takes in another or leaves a pond stays.
  void _shorten(Map<int, int> ranks, Set<int> kept) {
    final Map<int, List<int>> feeders = <int, List<int>>{};
    for (final int at in kept) {
      (feeders[_next[at]] ??= <int>[]).add(at);
    }
    bool isMain(int at) => feeders[_next[at]]!.every((int other) => _area[other] <= _area[at]);
    bool changed = true;
    while (changed) {
      changed = false;
      for (final int end in kept.toList()) {
        if (!kept.contains(end)) continue;
        final int to = _next[end];
        final bool pond = _flooded.containsKey(to) && !_flooded.containsKey(end), joins = !pond && kept.contains(to);
        if (joins ? isMain(end) : !pond && !land.sea(to)) continue;
        final double wanted = rivers.shortest(ranks[end]!) + (joins ? rivers.halfWidth(ranks[to]!, _catchment(to)) : 0);
        final List<int> river = <int>[];
        double length = 0;
        for (int? at = end; at != null; at = feeders[at]?.firstOrNull) {
          length += _span(at);
          river.add(at);
          if (length < wanted && !_flooded.containsKey(at) && (feeders[at]?.length ?? 0) < 2) continue;
          river.clear();
          break;
        }
        if (river.isEmpty) continue;
        kept.removeAll(river);
        feeders[to]!.remove(end);
        changed = true;
      }
    }
  }

  /// How many blocks the ground around a cell rises per block.
  double _steepness(int at) {
    double steep = 0;
    for (final (int di, int dj) in _around) {
      final int to = at + dj * _size + di;
      if (!land.sea(to)) steep = math.max(steep, (land.ground[to] - land.ground[at]).abs() / (di != 0 && dj != 0 ? cell * math.sqrt2 : cell));
    }
    return steep;
  }

  void _flow() {
    final Map<int, int> ranks = _ranks();
    final Map<int, List<int>> feeders = <int, List<int>>{};
    for (final int at in ranks.keys) {
      (feeders[_next[at]] ??= <int>[]).add(at);
    }
    // Rivers from their sources down, so that each one knows what comes from above.
    final List<int> order = <int>[], ready = <int>[
      for (final int at in ranks.keys)
        if (!feeders.containsKey(at)) at,
    ];
    final Map<int, int> waiting = <int, int>{for (final MapEntry<int, List<int>>(:int key, :List<int> value) in feeders.entries) key: value.length};
    while (ready.isNotEmpty) {
      final int at = ready.removeLast(), to = _next[at];
      order.add(at);
      if ((waiting[to] = waiting[to]! - 1) == 0 && ranks.containsKey(to)) ready.add(to);
    }
    (double, double) spot(int at) => land.sea(at) ? (_x(at), _z(at)) : (_x(at) + 14 * (_chance(at, 45) - .5), _z(at) + 14 * (_chance(at, 46) - .5));

    // The pond that a river runs into next, and its way to the sea.
    final Map<int, int> ahead = <int, int>{};
    final Map<int, double> toSea = <int, double>{};
    for (final int at in order.reversed) {
      final int to = _next[at];
      if (_flooded[at] ?? ahead[to] ?? _flooded[to] case final int pond) ahead[at] = pond;
      toSea[at] = land.sea(to) ? 0 : (toSea[to] ?? double.infinity) + cell;
    }
    final Map<int, WaterReach> done = <int, WaterReach>{};
    final Map<int, double> tides = <int, double>{};
    final Map<int, List<int>> heads = <int, List<int>>{};
    final Map<int, (double, double, double)> bends = <int, (double, double, double)>{};
    final Map<int, double> walked = <int, double>{};
    final Map<int, int> above = <int, int>{};
    double swing(int at, double x, double z) {
      final (double most, double length, double loose) = bends[at]!;
      return most * (2.8 * noise(2 * x / length, 2 * z / length, 59) - 1.4).clamp(-1, 1) + loose * (noise(x / 48, z / 48, 78) - .5);
    }

    for (final int at in order) {
      final int to = _next[at], rank = ranks[at]!;
      final List<int> from = feeders[at] ?? const <int>[];
      int main = -1, level = 1 << 20;
      for (final int feeder in from) {
        if (main < 0 || _area[feeder] > _area[main]) main = feeder;
        level = math.min(level, heads[feeder]!.last);
      }
      above[at] = main;
      final (double x, double z) = spot(at);
      final (double nextX, double nextZ) = spot(land.sea(to) ? _offshore(to) : to);
      final (double lastX, double lastZ) = main < 0 ? (x, z) : spot(main);
      final bool ends = land.sea(to) || !ranks.containsKey(to);
      if (_flooded.containsKey(at)) {
        bends[at] = (0, 1, 0);
      } else {
        // On level ground nothing holds a river to the straight way from cell to cell.
        final (double most, double length) = rivers.bends(rank, _catchment(at), (land.ground[at] - land.ground[to]).abs() / _span(at));
        final double inX = x - lastX, inZ = z - lastZ, outX = nextX - x, outZ = nextZ - z, turned = inX * outX + inZ * outZ;
        final double onward = main < 0 ? 1 : math.max(0, turned / math.sqrt((inX * inX + inZ * inZ) * (outX * outX + outZ * outZ)));
        bends[at] = (most * onward, length, 40 * onward * math.max(0, 1 - _steepness(at) / .3));
      }
      final double fromX = (lastX + x) / 2, fromZ = (lastZ + z) / 2, toX = ends ? nextX : (x + nextX) / 2, toZ = ends ? nextZ : (z + nextZ) / 2;
      final List<double> xs = <double>[], zs = <double>[];
      for (int p = 0; p <= 4; p++) {
        final double t = p / 4, s = 1 - t;
        final double midX = s * s * fromX + 2 * s * t * x + t * t * toX, midZ = s * s * fromZ + 2 * s * t * z + t * t * toZ;
        final double dx = main < 0 ? toX - x : s * (x - fromX) + t * (toX - x), dz = main < 0 ? toZ - z : s * (z - fromZ) + t * (toZ - z);
        final double aside = (s * swing(main < 0 ? at : main, midX, midZ) + t * swing(at, midX, midZ)) * (ends ? 1 - t * t : 1) / math.max(1e-6, math.sqrt(dx * dx + dz * dz));
        xs.add(midX - dz * aside);
        zs.add(midZ + dx * aside);
      }
      final double before = main >= 0 ? walked[main]! : _flooded.containsKey(at) ? double.infinity : 0;
      walked[at] = before + math.sqrt((toX - fromX) * (toX - fromX) + (toZ - fromZ) * (toZ - fromZ));
      final WaterPool? pool = ahead[at] == null ? null : pools[ahead[at]!];
      final List<int> levels = <int>[];
      if (pool != null && _flooded.containsKey(at)) {
        // A river that comes in lower cuts the rim of the pond.
        level = math.min(level, pool.level);
        if (level < pool.level) pools[ahead[at]!] = pool.at(level);
        levels.addAll(List<int>.filled(4, level));
      } else {
        final (int inset, int step, int run) = rivers.falls(rank, _catchment(at));
        final double half = .8 * rivers.halfWidth(rank, _catchment(at));
        final List<int> surface = <int>[for (int p = 0; p <= 4; p++) _surface(xs, zs, p, half, inset, pool)];
        for (int p = 0; p < 4; p += run) {
          for (int q = p; q <= math.min(4, p + run); q++) {
            level = math.min(level, math.max(surface[q] - surface[q] % step, pool?.level ?? 0));
            if (surface[q] < (pool?.level ?? 0)) level = math.min(level, surface[q]);
          }
          for (int q = p; q < math.min(4, p + run); q++) {
            levels.add(math.max(0, level));
          }
        }
      }
      heads[at] = levels;
      tides[at] = levels.first > rivers.fill || pool != null || toSea[at]! >= rivers.estuary(rank) ? 0 : math.max(0, 1 - toSea[at]! / rivers.estuary(rank));
      done[at] = WaterReach(xs, zs, levels, _catchment(at), rank, 0, 0, rivers.grown(rank, before), rivers.grown(rank, walked[at]!), 0, 0, done[main], land.sea(to));
    }
    final Map<int, double> reached = <int, double>{};
    for (final int at in order.reversed) {
      final int to = _next[at];
      final double end = land.sea(to) ? 1 : reached[to] ?? 0;
      reached[at] = end > 0 ? tides[at]! : 0;
    }
    double mean(int at) => done[at]!.levels.fold<int>(0, (int sum, int level) => sum + level) / 4;
    double grade(int from, int to) => _flooded.containsKey(from)
        ? mean(from)
        : !done.containsKey(to)
            ? mean(from) / (land.sea(to) ? 2 : 1)
            : _flooded.containsKey(to)
                ? mean(to)
                : (mean(from) + mean(to)) / 2;
    for (final int at in order) {
      final WaterReach plain = done[at]!;
      final int to = _next[at];
      final double gradeTo = grade(at, to);
      final double end = plain.mouth ? (tides[at]! > 0 ? 1 : 0) : reached[to] ?? 0, start = reached[at]!;
      final WaterReach reach = _wet[at] = WaterReach(plain.xs, plain.zs, end > 0 ? <int>[for (int p = 0; p < 4; p++) start + (end - start) * p / 4 > 0 ? 0 : plain.levels[p]] : plain.levels,
          plain.catchment, plain.rank, start, end, plain.grownFrom, plain.grownTo, above[at]! < 0 ? mean(at) : grade(above[at]!, at), gradeTo, _wet[above[at]], plain.mouth);
      reaches.add(reach);
      if (!plain.mouth && ranks.containsKey(to) && above[to] != at) {
        final WaterReach main = done[to]!;
        final int last = math.min(reach.levels.last, main.levels.first);
        reaches.add(WaterReach(<double>[reach.xs.last, main.xs[2]], <double>[reach.zs.last, main.zs[2]], <int>[end > 0 ? 0 : last], plain.catchment, plain.rank, end, end, plain.grownTo, plain.grownTo, gradeTo, mean(to), reach, false));
      }
    }
  }

  /// The deepest place next to [at], because the cell at the coast itself can lie on the beach.
  int _offshore(int at) {
    final int i = at % _size, j = at ~/ _size;
    if (math.min(i, j) < 1 || math.max(i, j) >= _size - 1) return at;
    int deepest = at;
    for (final (int di, int dj) in _around) {
      final int to = at + dj * _size + di;
      if (land.ground[to] < land.ground[deepest]) deepest = to;
    }
    return deepest;
  }

  /// Ponds on nearly level ground, away from the rivers.
  void _dig() {
    final double pitch = rivers.pondPitch;
    if (!pitch.isFinite) return;
    final double west = _x(0), north = _z(0), reach = _size * cell - 4.0 * cell;
    for (int j = ((north + 4 * cell) / pitch).ceil(); j * pitch + pitch < north + reach; j++) {
      for (int i = ((west + 4 * cell) / pitch).ceil(); i * pitch + pitch < west + reach; i++) {
        double roll(int salt) => noise.point(i.toDouble(), j.toDouble(), salt);
        final double x = (i + .25 + .5 * roll(47)) * pitch, z = (j + .25 + .5 * roll(48)) * pitch;
        final int at = land.at(x, z);
        final Json scope = land.policy(at);
        final num wet = _rain(at);
        if (roll(49) >= rivers.digs(scope, wet)) continue;
        bool free = true;
        for (int dj = -2; dj <= 2 && free; dj++) {
          for (int di = -2; di <= 2 && free; di++) {
            final int near = at + dj * _size + di;
            free = !land.borrowed(near) && !_ponded.contains(near) && (math.max(di.abs(), dj.abs()) > 1 || !land.sea(near) && !_wet.containsKey(near));
          }
        }
        if (!free) continue;
        final double radius = math.min(.19 * pitch, rivers.pondRadius(roll(50)));
        final double? rim = _shoreOf(x, z, radius);
        final int level = rim == null ? 0 : (rim - rivers.freeboard(scope, wet)).floor();
        if (level > 0) pools.add(WaterPool(HydrologyFeatures.pond, level, const <int>{}, x, z, radius, rivers.pondDepth(roll(51)), roll(52) * 2 * math.pi));
      }
    }
  }

  /// The lowest ground around a pond, or null where the ground is too steep for one.
  double? _shoreOf(double x, double z, double radius) {
    double low = _groundAt(x, z), high = low;
    for (int k = 0; k < 8; k++) {
      final double height = _groundAt(x + 1.2 * radius * math.cos(k * math.pi / 4), z + 1.2 * radius * math.sin(k * math.pi / 4));
      low = math.min(low, height);
      high = math.max(high, height);
    }
    return high - low > 2.4 * radius * math.min(_level, rivers.pondSlope) ? null : low;
  }

  /// Ponds that a river runs through, most of them where one rises, and one where it ends inland.
  void _widen() {
    if (!rivers.pondPitch.isFinite || !rivers.pondsOnRivers) return;
    final Map<int, double> places = <int, double>{};
    _wet.forEach((int at, WaterReach reach) {
      final double roll = _chance(at, 54), most = rivers.digs(land.policy(at), _rain(at)) * cell / rivers.pondSpacing(_chance(at, 55));
      if (_flooded.containsKey(at) || reach.tideTo > 0) return;
      if (_ends(at)) {
        places[at] = -roll;
      } else if (roll < (reach.above == null ? 4 : 1) * most) {
        places[at] = roll;
      }
    });
    places.forEach((int at, double roll) {
      final int i = at % _size, j = at ~/ _size;
      if (math.min(i, j) < 2 || math.max(i, j) >= _size - 2) return;
      for (int dj = -2; dj <= 2; dj++) {
        for (int di = -2; di <= 2; di++) {
          final int near = at + dj * _size + di;
          if (_flooded.containsKey(near) || land.sea(near) || (places[near] ?? 1) < roll) return;
        }
      }
      final WaterReach reach = _wet[at]!;
      final bool last = _ends(at);
      final int p = last ? 4 : 1;
      final double radius = rivers.pondRadius(last ? 1 : _chance(at, 56)), x = reach.xs[p], z = reach.zs[p];
      final double? rim = _shoreOf(x, z, radius);
      if (rim == null) return;
      final int level = math.min(reach.levels[last ? 3 : 1], last ? rim.floor() - 1 : math.max(_below(at, x, z, radius), rim.floor() - 1));
      if (level < 1 || rim < level) return;
      _ponded.add(at);
      pools.add(WaterPool(HydrologyFeatures.pond, level, const <int>{}, x, z, radius, rivers.pondDepth(_chance(at, 57)), _chance(at, 58) * 2 * math.pi));
    });
  }

  bool _ends(int at) => !_wet.containsKey(_next[at]) && !land.sea(_next[at]);

  /// The height of a river where it leaves a pond at [x], [z].
  int _below(int at, double x, double z, double radius) {
    int level = 0;
    for (int to = at, first = 1; to >= 0 && _wet.containsKey(to); to = _next[to], first = 0) {
      final WaterReach reach = _wet[to]!;
      for (int p = first; p < reach.levels.length; p++) {
        final double dx = reach.xs[p + 1] - x, dz = reach.zs[p + 1] - z;
        level = reach.levels[p];
        if (dx * dx + dz * dz > radius * radius) return level;
      }
    }
    return level;
  }

  /// The squares of rocks in which a river ends within a larger one.
  late final Set<(int, int)> _joins = <(int, int)>{
    for (final WaterReach reach in reaches)
      if (reach.joins)
        for (int j = ((math.min(reach.zs.first, reach.zs.last) - 8) / rockCell).floor(); j * rockCell < math.max(reach.zs.first, reach.zs.last) + 8; j++)
          for (int i = ((math.min(reach.xs.first, reach.xs.last) - 8) / rockCell).floor(); i * rockCell < math.max(reach.xs.first, reach.xs.last) + 8; i++) (i, j),
  };

  WaterRaster raster(double west, double north, double scale, int size) => WaterRaster._(this, west, north, scale, size);
}

/// The water of [WaterCourses] in the pixels of a map and those around it.
class WaterRaster {
  final WaterCourses _courses;
  final double _west, _north, _scale;
  final int _size;
  final Int32List _of;
  final Float32List _inner, _aside, _tide, _grown;

  /// Blocks of the water above the sea, and the same with the drops of a river spread along it.
  final Int16List levels;
  final Float32List grades;
  WaterRaster._(this._courses, this._west, this._north, this._scale, this._size)
      : _of = Int32List(_size * _size),
        _inner = Float32List(_size * _size),
        _aside = Float32List(_size * _size),
        _tide = Float32List(_size * _size),
        _grown = Float32List(_size * _size),
        levels = Int16List(_size * _size),
        grades = Float32List(_size * _size) {
    for (final (int r, WaterReach reach) in _courses.reaches.indexed) {
      _river(r + 1, reach);
    }
    for (final (int p, WaterPool pool) in _courses.pools.indexed) {
      pool.cells.isEmpty ? _dug(_courses.reaches.length + p + 1, pool) : _filled(_courses.reaches.length + p + 1, pool);
    }
  }

  void _box(double left, double top, double right, double bottom, void Function(int index, double x, double z) visit) {
    final int u0 = math.max(0, ((left - _west) / _scale).ceil()), u1 = math.min(_size - 1, ((right - _west) / _scale).floor());
    final int v0 = math.max(0, ((top - _north) / _scale).ceil()), v1 = math.min(_size - 1, ((bottom - _north) / _scale).floor());
    for (int v = v0; v <= v1; v++) {
      for (int u = u0; u <= u1; u++) {
        visit(v * _size + u, _west + u * _scale, _north + v * _scale);
      }
    }
  }

  void _river(int id, WaterReach reach) {
    final int last = reach.xs.length - 1;
    (double, double) wide(int p) => _courses.rivers.reachOf(reach.rank, reach.catchment, reach.tideFrom + (reach.tideTo - reach.tideFrom) * p / last, reach.grownFrom + (reach.grownTo - reach.grownFrom) * p / last);
    for (int p = 0; p < last; p++) {
      final (double from, double fromBed) = wide(p);
      final (double to, double toBed) = wide(p + 1);
      final double most = math.max(fromBed, toBed);
      final double ax = reach.xs[p], az = reach.zs[p], dx = reach.xs[p + 1] - ax, dz = reach.zs[p + 1] - az, square = dx * dx + dz * dz;
      if (square == 0) continue;
      _box(math.min(ax, ax + dx) - most, math.min(az, az + dz) - most, math.max(ax, ax + dx) + most, math.max(az, az + dz) + most, (int index, double x, double z) {
        final double t = (((x - ax) * dx + (z - az) * dz) / square).clamp(0, 1), offX = x - ax - t * dx, offZ = z - az - t * dz;
        final double aside = math.sqrt(offX * offX + offZ * offZ), inner = from + (to - from) * t - aside;
        if (aside > fromBed + (toBed - fromBed) * t) return;
        // Where two rivers meet, the dry edge of one never covers the water of the other.
        if (_of[index] != 0 && (inner < _inner[index] || inner == _inner[index] && reach.levels[p] >= levels[index])) return;
        _inner[index] = inner;
        _of[index] = id;
        _aside[index] = aside;
        _tide[index] = reach.tideFrom + (reach.tideTo - reach.tideFrom) * (p + t) / last;
        _grown[index] = reach.grownFrom + (reach.grownTo - reach.grownFrom) * (p + t) / last;
        levels[index] = reach.levels[p];
        grades[index] = reach.gradeFrom + (reach.gradeTo - reach.gradeFrom) * (p + t) / last;
      });
    }
  }

  void _pool(int index, int id, WaterPool pool, double depth) {
    _of[index] = id;
    _aside[index] = depth;
    grades[index] = (levels[index] = pool.level).toDouble();
  }

  void _dug(int id, WaterPool pool) {
    final double most = 1.25 * pool.radius;
    _box(pool.x - most, pool.z - most, pool.x + most, pool.z + most, (int index, double x, double z) {
      final double dx = x - pool.x, dz = z - pool.z, angle = math.atan2(dz, dx);
      final double apart = math.sqrt(dx * dx + dz * dz) / (pool.radius * (1 + .14 * math.sin(2 * angle + pool.turn) + .08 * math.sin(3 * angle + 2 * pool.turn)));
      if (apart < 1) _pool(index, id, pool, pool.depth * (1 - apart * apart));
    });
  }

  void _filled(int id, WaterPool pool) {
    int left = 1 << 30, right = -left, top = left, bottom = right;
    for (final int spot in pool.shape) {
      final (int i, int j) = WaterCourses._place(spot);
      left = math.min(left, i);
      right = math.max(right, i);
      top = math.min(top, j);
      bottom = math.max(bottom, j);
    }
    _box((left - 1) * 8, (top - 1) * 8, (right + 1) * 8, (bottom + 1) * 8, (int index, double x, double z) {
      if (!pool.covers(x, z)) return;
      final double depth = pool.level + .5 - _courses._groundAt(x, z);
      // Water does not run down the other side of the rim.
      if (depth > 3 && !pool.shape.contains(WaterCourses._key((x / 8).round(), (z / 8).round()))) return;
      if (depth > 0) _pool(index, id, pool, 1 + (pool.depth - 1) * depth / (depth + 3));
    });
  }

  /// The water at [index] under the policy that its part of the land has, or null on dry ground and in the sea.
  WaterColumn? near(int index, WaterLand land) {
    if (_of[index] == 0) return null;
    final double x = _west + index % _size * _scale, z = _north + index ~/ _size * _scale;
    return land.height(x, z) < -.5 ? null : column(index, _courses.land.policy(_courses.land.at(x, z)));
  }

  /// Whether a river or a pond reaches [index].
  bool wet(int index) => _of[index] != 0;

  /// The water at [index] under the policy [scope] of its place.
  WaterColumn? column(int index, Json scope) {
    final int id = _of[index] - 1;
    if (id < 0) return null;
    final int rivers = _courses.reaches.length;
    if (id >= rivers) return _courses.rivers.basin(scope, _courses.pools[id - rivers].feature, _aside[index]);
    final WaterReach reach = _courses.reaches[id];
    final double x = _west + index % _size * _scale, z = _north + index ~/ _size * _scale;
    return _courses.rivers.channel(scope, _aside[index], reach.rank, reach.catchment, _tide[index], _grown[index], ChannelPlace(_courses.noise, x / waterCell, z / waterCell),
        joins: _courses._joins.contains(((x / rockCell).floor(), (z / rockCell).floor())));
  }
}
