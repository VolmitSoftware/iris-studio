part of 'recipes.dart';

/// What lies in the hollow of a hand, and what runs over its edge.
class _HandPool {
  /// How many of the lowest spots it is tried at.
  static const int _tries = 6;
  static const _BlockPoint _down = (0, -1, 0), _up = (0, 1, 0);
  static const List<_BlockPoint> _ways = <_BlockPoint>[(1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1)];

  /// A shorter fall than this is none.
  static const int _shortestFall = 3;

  /// What stands over the pool's edge is cut away this far up, as a multiple of the size.
  static const double _highestCut = .1;

  /// A fall is one block wider for every so many blocks of the hand.
  static const double _sizePerWidth = 45;

  final _HandCells hand;
  final double size;
  int minX = 0, minY = 0, minZ = 0, maxX = 0, maxY = 0, maxZ = 0;
  _HandPool(this.hand, this.size);

  bool _isOpen(_BlockPoint at) => !hand.cells.containsKey(at);

  /// Fills the deepest hollow below the points as far up as nothing runs out of it.
  void fill(List<_Vector> points, String role, String fallRole) {
    if (hand.cells.isEmpty) return;
    _measure();
    Set<_BlockPoint> deepest = <_BlockPoint>{};
    for (final _BlockPoint start in _lowest(points)) {
      if (deepest.contains(start)) continue;
      final Set<_BlockPoint> filled = _filledFrom(start);
      if (filled.length > deepest.length) deepest = filled;
    }
    for (final _BlockPoint at in deepest) {
      _put(at, role);
    }
    if (deepest.isNotEmpty && fallRole.isNotEmpty) _spill(deepest, role, fallRole);
  }

  void _put(_BlockPoint at, String role) =>
      hand.put(at, role, 0, 0, _Vector(at.$1.toDouble(), at.$2.toDouble(), at.$3.toDouble()));

  void _measure() {
    final (int x, int y, int z) = hand.cells.keys.first;
    minX = maxX = x;
    minY = maxY = y;
    minZ = maxZ = z;
    for (final (int x, int y, int z) in hand.cells.keys) {
      minX = math.min(minX, x);
      minY = math.min(minY, y);
      minZ = math.min(minZ, z);
      maxX = math.max(maxX, x);
      maxY = math.max(maxY, y);
      maxZ = math.max(maxZ, z);
    }
  }

  /// Where what falls from the points comes to rest, the lowest spots first.
  Iterable<_BlockPoint> _lowest(List<_Vector> points) {
    final List<_BlockPoint> starts = <_BlockPoint>[];
    for (final _Vector point in points) {
      _BlockPoint at = point.key;
      while (_isOpen(_moved(at, _down)) && at.$2 > minY) {
        at = _moved(at, _down);
      }
      if (_isOpen(at) && at.$2 > minY && !starts.contains(at)) starts.add(at);
    }
    return (starts..sort(_inOrder)).take(_tries);
  }

  static int _inOrder(_BlockPoint a, _BlockPoint b) =>
      <int>[a.$2 - b.$2, a.$1 - b.$1, a.$3 - b.$3].firstWhere((int by) => by != 0, orElse: () => 0);

  Set<_BlockPoint> _filledFrom(_BlockPoint start) {
    final Set<_BlockPoint> filled = <_BlockPoint>{};
    List<_BlockPoint> surface = <_BlockPoint>[start];
    for (int level = start.$2; level <= maxY && surface.isNotEmpty; level++) {
      final List<_BlockPoint>? added = _flooded(surface, filled, level);
      if (added == null) break;
      surface = <_BlockPoint>[
        for (final _BlockPoint at in added)
          if (at.$2 == level) _moved(at, _up),
      ];
    }
    return filled;
  }

  /// What more fills up when the pool rises to [level]. Null, and nothing filled, when it runs out.
  List<_BlockPoint>? _flooded(List<_BlockPoint> from, Set<_BlockPoint> filled, int level) {
    final List<_BlockPoint> added = <_BlockPoint>[
      for (final _BlockPoint at in from)
        if (_isOpen(at) && filled.add(at)) at,
    ];
    for (int i = 0; i < added.length; i++) {
      final (int x, int y, int z) = added[i];
      if (x <= minX || x >= maxX || z <= minZ || z >= maxZ || y <= minY) {
        filled.removeAll(added);
        return null;
      }
      for (final _BlockPoint side in _HandCells._around) {
        final _BlockPoint next = _moved(added[i], side);
        if (next.$2 <= level && _isOpen(next) && filled.add(next)) added.add(next);
      }
    }
    return added;
  }

  /// Cuts through the edge where little is in the way and the way down is long, and lets the pool fall to the ground there.
  void _spill(Set<_BlockPoint> pool, String role, String fallRole) {
    final int level = pool.map((_BlockPoint at) => at.$2).reduce(math.max);
    final List<_BlockPoint> surface = pool.where((_BlockPoint at) => at.$2 == level).toList()..sort(_inOrder);
    ({_BlockPoint from, _BlockPoint way, int worth})? best;
    for (final _BlockPoint from in surface) {
      for (final _BlockPoint way in _ways) {
        if (_over(pool, from, way) case final _Spill over when best == null || over.worth > best.worth) {
          best = (from: from, way: way, worth: over.worth);
        }
      }
    }
    if (best == null) return;
    final (int wayX, _, int wayZ) = best.way;
    final int width = 1 + (size / _sizePerWidth).floor();
    for (int beside = -(width ~/ 2); beside < width - width ~/ 2; beside++) {
      final _BlockPoint from = _moved(best.from, (wayZ * beside, 0, wayX * beside));
      if (!pool.contains(from)) continue;
      if (_over(pool, from, best.way) case final _Spill over) {
        over.cut.forEach(hand.cells.remove);
        for (final _BlockPoint at in over.edge) {
          _put(at, role);
        }
        for (final _BlockPoint at in over.fall) {
          _put(at, fallRole);
        }
      }
    }
  }

  /// What is in the way on that side and where it goes down behind it. Null where nothing can run over.
  _Spill? _over(Set<_BlockPoint> pool, _BlockPoint from, _BlockPoint way) {
    final double highest = math.max(2, size * _highestCut);
    final _Spill over = _Spill();
    _BlockPoint at = _moved(from, way);
    for (; !_isOpen(at); at = _moved(at, way)) {
      if (pool.contains(at) || _isOpen(_moved(at, _down))) return null;
      over.edge.add(at);
      for (_BlockPoint above = _moved(at, _up); !_isOpen(above); above = _moved(above, _up)) {
        if (above.$2 - at.$2 > highest) return null;
        over.cut.add(above);
      }
    }
    for (; _isOpen(at) && at.$2 >= 0; at = _moved(at, _down)) {
      over.fall.add(at);
    }
    return over.edge.isEmpty || over.fall.length < _shortestFall ? null : over;
  }
}

/// One block's width of a pool that runs over: the edge it cuts through, what stood over it, and the fall.
class _Spill {
  final List<_BlockPoint> edge = <_BlockPoint>[], cut = <_BlockPoint>[], fall = <_BlockPoint>[];

  /// A block in the way weighs as much as two of the fall.
  int get worth => fall.length - 2 * (edge.length + cut.length);
}
