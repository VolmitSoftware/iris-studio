part of 'recipes.dart';

/// The walk halfway up the walls of a room, with its railing, its posts and the way up.
class _Walk {
  static const int _leastHigh = 8, _headroom = 3, _narrow = 2, _wide = 3, _wideFrom = 15, _leastOpening = 5, _postStep = 4;

  /// How high it lies over the floor.
  final int up;
  final Set<(int, int)> deck, rim, posts;

  /// The stairs from the lowest step to the landing, or the one column of a ladder.
  final List<(int, int)> climb;

  /// The way one climbs, and the side of the climb that the walk is on.
  final (int, int) uphill, side;
  const _Walk._(this.up, this.deck, this.rim, this.posts, this.climb, this.uphill, this.side);

  bool get isLadder => climb.length == 1;

  /// Where one steps onto it.
  (int, int) get gap => (climb.last.$1 + side.$1, climb.last.$2 + side.$2);
  bool takes((int, int) at) => climb.contains(at) || posts.contains(at);

  static Iterable<(int, int)> _around((int, int) at) => <(int, int)>[
    for (int x = -1; x <= 1; x++)
      for (int z = -1; z <= 1; z++)
        if (x != 0 || z != 0) (at.$1 + x, at.$2 + z),
  ];

  /// How wide it is with its railing, or 0 where the room is too low or too small for one.
  static int widthIn(int width, int depth, int height) {
    final int least = math.min(width, depth), wide = least >= _wideFrom ? _wide : _narrow;
    return height < _leastHigh || least - 2 * wide < _leastOpening || height - height ~/ 2 <= _headroom ? 0 : wide;
  }

  /// Null where nothing leads up to it. [level] is the open floor without steps, pools and raised ends.
  static _Walk? of(int width, int depth, int height, Set<(int, int)> open, Set<(int, int)> core, Set<(int, int)> level, math.Random random) {
    final int wide = widthIn(width, depth, height), up = height ~/ 2;
    if (wide == 0) return null;
    final Map<(int, int), int> rings = _Basin._rings(<(int, int)>{...open, ...core});
    final Set<(int, int)> deck = <(int, int)>{for (final (int, int) at in level) if (rings[at]! <= wide) at};
    final Set<(int, int)> rim = <(int, int)>{
      for (final (int, int) at in deck)
        if (_around(at).any(((int, int) near) => open.contains(near) && !deck.contains(near))) at,
    };
    final List<(int, int)> starts = <(int, int)>[for (final (int, int) at in level) if (rings[at] == wide + 1) at]..shuffle(random);
    (List<(int, int)>, (int, int), (int, int))? way;
    for (final (int x, int z) in starts) {
      for (final (int, int) side in _sides) {
        if (!rim.contains((x + side.$1, z + side.$2))) continue;
        for (final int turn in const <int>[1, -1]) {
          final (int, int) uphill = (side.$2 * turn, side.$1 * turn);
          final List<(int, int)> steps = <(int, int)>[for (int step = 0; step <= up; step++) (x + step * uphill.$1, z + step * uphill.$2)];
          final bool fits = level.contains((x - uphill.$1, z - uphill.$2)) &&
              steps.every(((int, int) at) => level.contains(at) && rings[at] == wide + 1 && rim.contains((at.$1 + side.$1, at.$2 + side.$2)));
          if (fits) return _Walk._(up, deck, rim, _postsOf(width, depth, open, deck, rim), steps, uphill, side);
        }
        way ??= (<(int, int)>[(x, z)], side, side);
      }
    }
    if (way case (final List<(int, int)> ladder, final (int, int) uphill, final (int, int) side)) {
      return _Walk._(up, deck, rim, _postsOf(width, depth, open, deck, rim), ladder, uphill, side);
    }
    return null;
  }

  /// At the corners and every few blocks from the middle of a side.
  static Set<(int, int)> _postsOf(int width, int depth, Set<(int, int)> open, Set<(int, int)> deck, Set<(int, int)> rim) {
    bool isPost(int x, int z) {
      final Iterable<(int, int)> free = _sides.where(((int, int) side) => open.contains((x + side.$1, z + side.$2)) && !deck.contains((x + side.$1, z + side.$2)));
      if (free.length != 1) return free.isEmpty;
      final int off = free.first.$1 == 0 ? (2 * x - width + 1).abs() ~/ 2 : (2 * z - depth + 1).abs() ~/ 2;
      return off % _postStep == _postStep ~/ 2;
    }

    return <(int, int)>{for (final (int x, int z) in rim) if (isPost(x, z)) (x, z)};
  }
}

extension _GallerySketch on _LayoutSketch {
  Iterable<Json> _gallery(_Walk walk, _RoomPlan plan) sync* {
    final String wall = _role(<String>['wall']), trim = _role(<String>['trim', 'wall']);
    final String boards = _role(<String>['boards', 'door', 'floor', 'wall']), frame = _role(<String>['frame', 'trim', 'wall']);
    final int deck = walk.up - 1;
    for (final (int, int) at in walk.deck) {
      if (plan.pillars.contains(at)) continue;
      final (int x, int z) = at;
      final bool edge = walk.rim.contains(at);
      yield _LayoutSketch._block(x, deck, z, edge ? frame : boards);
      if (edge && at != walk.gap) yield _LayoutSketch._block(x, deck + 1, z, _role(<String>['fence', 'frame', 'wall']), form: 'FENCE');
      if (!walk.posts.contains(at) && !(walk.isLadder && at == walk.gap)) continue;
      for (int y = 0; y < deck; y++) {
        yield _LayoutSketch._block(x, y, z, y == 0 ? trim : _role(<String>['pillar', 'trim', 'wall']));
      }
    }
    if (walk.isLadder) {
      final String facing = const <(int, int), String>{(0, -1): 'south', (0, 1): 'north', (1, 0): 'west', (-1, 0): 'east'}[walk.side]!;
      for (int y = 0; y < walk.up; y++) {
        yield _LayoutSketch._fixture(walk.climb.single.$1, y, walk.climb.single.$2, 'minecraft:ladder[facing=$facing]');
      }
      return;
    }
    final int turn = const <(int, int), int>{(0, -1): 0, (1, 0): 90, (0, 1): 180, (-1, 0): 270}[walk.uphill]!;
    for (final (int step, (int x, int z)) in walk.climb.indexed) {
      final int top = math.min(step, deck);
      for (int y = 0; y < top; y++) {
        yield _LayoutSketch._block(x, y, z, wall);
      }
      yield step > deck ? _LayoutSketch._block(x, top, z, trim) : _LayoutSketch._block(x, top, z, _role(<String>['steps', 'floor', 'wall']), form: 'STAIRS', turn: turn);
    }
  }
}
