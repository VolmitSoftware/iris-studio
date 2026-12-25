part of 'recipes.dart';

final Set<String> _loose = unjoinedBlocks.toSet();

/// A block that touches another only at an edge or a corner, [step] away from it.
class _Meeting {
  final _BlockPoint step;

  /// The steps to it one axis at a time, without those along an axis the two share.
  final List<_BlockPoint> legs;

  /// Every shortest row of blocks between the two, those that start lower first.
  final List<List<_BlockPoint>> ways;
  _Meeting(this.step, this.legs) : ways = _waysOver(step);

  /// Across the plane of an edge.
  _BlockPoint get beside => step.$1 == 0 ? (1, 0, 0) : step.$2 == 0 ? (0, 1, 0) : (0, 0, 1);

  static _BlockPoint _along(_BlockPoint step, int axis) => switch (axis) {
    0 => (step.$1, 0, 0),
    1 => (0, step.$2, 0),
    _ => (0, 0, step.$3),
  };

  static List<List<_BlockPoint>> _waysOver(_BlockPoint step) {
    final List<int> axes = step.$2 > 0 ? const <int>[0, 2, 1] : const <int>[1, 0, 2];
    final List<List<_BlockPoint>> ways = <List<_BlockPoint>>[];
    for (final int first in axes) {
      for (final int second in axes) {
        final _BlockPoint next = _along(step, first), turn = _along(step, second);
        if (first == second || next == (0, 0, 0) || turn == (0, 0, 0)) continue;
        final _BlockPoint last = _moved(next, turn);
        ways.add(<_BlockPoint>[next, if (last != step) last]);
      }
    }
    return ways;
  }

  /// Those that differ along so many axes, in the order of Iris.
  static List<_Meeting> _across(int axes) => <_Meeting>[
    for (int y = -1; y <= 1; y++)
      for (int x = -1; x <= 1; x++)
        for (int z = -1; z <= 1; z++)
          if (x.abs() + y.abs() + z.abs() == axes)
            _Meeting((x, y, z), <_BlockPoint>[if (x != 0) (x, 0, 0), if (y != 0) (0, y, 0), if (z != 0) (0, 0, z)]),
  ];

  static final List<_Meeting> edges = _across(2), corners = _across(3);
}

_BlockPoint _moved(_BlockPoint at, _BlockPoint step, [int times = 1]) =>
    (at.$1 + step.$1 * times, at.$2 + step.$2 * times, at.$3 + step.$3 * times);

extension _GrownJoins on Growth {
  /// Paints a model with joined parts, and once more with the blocks that it takes to join them.
  void _paintJoined(int seed) {
    _paint(seed);
    if (!_join()) return;
    _blocks.clear();
    _paint(seed);
  }

  /// Where a joined block meets another only at an edge or corner, adds the
  /// block between them that lies nearer the middle of the part.
  bool _join() {
    const double same = 1e-6;
    final Set<_BlockPoint> added = <_BlockPoint>{};
    final Map<String, bool> firm = <String, bool>{};
    bool holds(_BlockPoint at) {
      if (added.contains(at)) return true;
      final String? block = _blocks[at]?.block;
      return block != null && (firm[block] ??= !_loose.contains(_Hung(block).name));
    }

    // Built parts, placed objects and what a rule left out stay as they are.
    bool isFree(_BlockPoint at) =>
        !_cleared.contains(at) &&
        switch (_cells[at]) {
          null => true,
          final _Cell cell => !cell.fixed && _blocks.containsKey(at),
        };
    bool leadsOver(_BlockPoint at, _Meeting to) => to.legs.any((_BlockPoint leg) => holds(_moved(at, leg)));
    bool leadsBack(_BlockPoint at, _Meeting to) =>
        to.legs.any((_BlockPoint leg) => holds(_moved(_moved(at, to.step), leg, -1)));
    bool isHeldBeside(_BlockPoint at, _Meeting to) => const <int>[-1, 1].any((int side) {
      final _BlockPoint beside = _moved(at, to.beside, side);
      return holds(beside) && holds(_moved(beside, to.step)) && leadsOver(beside, to);
    });

    final Queue<_BlockPoint> open = Queue<_BlockPoint>.of(<_BlockPoint>[
      for (final MapEntry<_BlockPoint, _Cell> cell in _cells.entries)
        if (cell.value.middle != null) cell.key,
    ]..sort(_inOrder));

    void add(_BlockPoint from, _Meeting meeting) {
      final _BlockPoint to = _moved(from, meeting.step);
      final _Vector start = _cells[from]!.middle!, end = _cells[to]!.middle ?? start;
      List<_BlockPoint>? nearest;
      double least = double.infinity;
      for (final List<_BlockPoint> way in meeting.ways) {
        final List<_BlockPoint> blocks = <_BlockPoint>[for (final _BlockPoint step in way) _moved(from, step)];
        if (!blocks.every(isFree)) continue;
        final double distance =
            blocks.fold(0, (double sum, _BlockPoint block) => sum + _fromLine(block, start, end));
        if (distance < least - same) {
          least = distance;
          nearest = blocks;
        }
      }
      for (final _BlockPoint block in nearest ?? const <_BlockPoint>[]) {
        final _Cell source = _cells[_fromLine(block, end, end) < _fromLine(block, start, start) - same ? to : from]!;
        _cells[block] = (
          role: source.role,
          part: source.part,
          along: source.along,
          block: null,
          fixed: false,
          middle: source.middle ?? start,
          cut: null,
        );
        added.add(block);
        open.add(block);
      }
    }

    while (open.isNotEmpty && !_full) {
      final _BlockPoint at = open.removeFirst();
      if (!holds(at) || _Side.values.every((_Side side) => holds(side.of(at)))) continue;
      for (final _Meeting edge in _Meeting.edges) {
        if (!leadsOver(at, edge) && holds(_moved(at, edge.step)) && !isHeldBeside(at, edge)) add(at, edge);
      }
      for (final _Meeting corner in _Meeting.corners) {
        if (!leadsOver(at, corner) && holds(_moved(at, corner.step)) && !leadsBack(at, corner)) add(at, corner);
      }
    }
    return added.isNotEmpty;
  }

  /// How far a block is from the line between two points.
  static double _fromLine(_BlockPoint block, _Vector start, _Vector end) {
    final _Vector line = end + start.times(-1);
    final _Vector offset = _Vector(block.$1.toDouble(), block.$2.toDouble(), block.$3.toDouble()) + start.times(-1);
    final double length = line.dot(line);
    final double along = length == 0 ? 0 : (offset.dot(line) / length).clamp(0, 1).toDouble();
    final _Vector apart = offset + line.times(-along);
    return math.sqrt(apart.dot(apart));
  }
}
