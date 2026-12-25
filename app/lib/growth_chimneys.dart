part of 'recipes.dart';

/// A chimney outside a wall, layer by layer from the floor of its building.
class _Chimney {
  /// Layers its foot is wider in.
  static const int _low = 3;

  /// The least it rises with one step aside, and with two.
  static const int _oneBend = 3, _twoBends = 6;
  final _Body body;
  final (int, int) out;
  final int wide, rise;
  final bool pots;

  /// Whether the walls it follows move, or stand below each other.
  final bool follows;
  final int bend, back;
  const _Chimney(this.body, this.out, this.wide, this.rise, {required this.pots, required this.follows, required this.bend, required this.back});

  _Wing get _wing => body.wings.first;
  int get high => _wing.storeys * body.tall;
  int get foot => wide == 1 || follows || _wing.storeys == 1 ? _low : body.tall;

  /// The line of its wall in a layer. Beside walls that step in it stands before the farthest one.
  int _line(int layer) {
    int line(int at) {
      final _Footing plan = body.outline(_wing, at);
      return switch (out) {
        (1, _) => plan.maxX,
        (-1, _) => plan.minX,
        (_, 1) => plan.maxZ,
        _ => plan.minZ,
      };
    }

    if (follows) return line(math.min(layer, high - 1));
    final Iterable<int> lines = Iterable<int>.generate(high).map(line);
    return out.$1 + out.$2 > 0 ? lines.reduce(math.max) : lines.reduce(math.min);
  }

  /// The columns it fills in a layer, moved [aside] along the wall.
  Set<(int, int)> columns(int layer, [int aside = 0]) {
    final _Footing plan = body.outline(_wing, follows ? layer.clamp(0, high - 1).toInt() : 0);
    final int wider = layer <= foot ? 1 : 0, first = -(wide - 1) ~/ 2 - wider, line = _line(math.max(0, layer));
    return <(int, int)>{
      for (int place = first; place < first + wide + 2 * wider; place++)
        for (int beyond = 1; beyond <= math.min(wide, 2); beyond++)
          out.$1 == 0
              ? ((plan.minX + plan.maxX) ~/ 2 + aside + place, line + out.$2 * beyond)
              : (line + out.$1 * beyond, (plan.minZ + plan.maxZ) ~/ 2 + aside + place),
    };
  }

  /// Whether a window there would stand behind it or right beside it.
  bool isBeside(int x, int z, int layer) => columns(layer).any(((int, int) at) => (at.$1 - x).abs() + (at.$2 - z).abs() <= 2);
}

extension _GrownChimneys on Growth {
  /// The kind of chimney and how wide it should be, for a building with a fireplace.
  (Json, int)? _smoking(_Brush brush) {
    final List<dynamic> rooms = brush.shape['rooms'] as List<dynamic>? ?? const <dynamic>[];
    final bool burns = rooms.expand((dynamic room) => _entries('snippet/procedural-room', room)).any((Json room) => flagOr(room['hearth'], BuildingRoom.hearth));
    if (!burns) return null;
    final Json kind = brush.drawn('chimneys') ?? const <String, dynamic>{};
    return (kind, _v(kind['width'], BuildingChimney.width, brush.from.t).round().clamp(1, PackLimits.MAX_CHIMNEY_WIDTH));
  }

  /// The chimney beside or behind a building, as wide as the plot has room for.
  _Chimney? _chimneyOf(_Brush brush, (Json, int)? smoking, _Body body, _Footing plot, {required bool follows}) {
    if (smoking == null) return null;
    final (Json kind, int wanted) = smoking;
    final bool crooked = flagOr(kind['crooked'], BuildingChimney.crooked);
    final int asked = _v(kind['rise'], BuildingChimney.rise, brush.from.t).round().clamp(0, PackLimits.MAX_CHIMNEY_RISE);
    final int rise = crooked ? math.max(_Chimney._oneBend, asked) : asked, way = _random.nextBool() ? 1 : -1;
    final List<(int, int)> sides = <(int, int)>[(way, 0), (-way, 0), (0, -1)];
    final int bend = !crooked ? 0 : _random.nextBool() ? 1 : -1;
    final int back = rise < _Chimney._twoBends ? 0 : _random.nextInt(3) == 0 ? bend : -bend;
    for (int wide = wanted; wide > 0; wide--) {
      for (final (int, int) out in sides) {
        final _Chimney chimney = _Chimney(body, out, wide, rise,
            pots: flagOr(kind['pots'], BuildingChimney.pots), follows: follows, bend: bend, back: back);
        final bool fits = Iterable<int>.generate(chimney.high).every((int layer) => chimney.columns(layer).every(((int, int) at) =>
            at.$1 >= plot.minX && at.$1 <= plot.maxX && at.$2 >= plot.minZ && at.$2 <= plot.maxZ && !body.covers(at.$1, layer, at.$2)));
        if (fits) return chimney;
      }
    }
    return null;
  }

  /// Draws a chimney up through the roof around it, and gives the height of its top.
  int _drawChimney(_Brush brush, _Chimney chimney, int raised, int peak) {
    final _Body body = chimney.body;
    final Set<(int, int)> top = chimney.columns(chimney.high);
    int roof = raised + chimney.foot;
    for (int y = peak; y > roof; y--) {
      final bool covered = top.any(((int, int) at) => <int>[-1, 0, 1].any((int east) => <int>[-1, 0, 1].any((int south) =>
          _cells.containsKey(brush.spot(at.$1 + east, y, at.$2 + south)))));
      if (covered) roof = y;
    }
    final int highest = math.max(raised + chimney.foot + 1, roof + chimney.rise), above = highest - roof;
    Set<(int, int)> below = <(int, int)>{};
    for (int y = 0; y <= highest; y++) {
      final int aside = (y > roof + above / 3 ? chimney.bend : 0) + (y > roof + above * 2 / 3 ? chimney.back : 0);
      final int layer = y - raised;
      final Set<(int, int)> here = <(int, int)>{};
      for (final (int, int) at in chimney.columns(layer, aside)) {
        // Closes the gap to a round wall behind it.
        (int, int) inward(int steps) => (at.$1 - chimney.out.$1 * steps, at.$2 - chimney.out.$2 * steps);
        final int gap = Iterable<int>.generate(3, (int i) => i + 1).firstWhere((int steps) => body.covers(inward(steps).$1, layer, inward(steps).$2), orElse: () => 1);
        here.addAll(Iterable<(int, int)>.generate(gap, inward));
      }
      for (final (int x, int z) in here) {
        brush.put(x, y, z, as: 'chimney');
      }
      if (below.isNotEmpty) {
        _step(brush, body, raised, below.difference(here), here, y, upper: false);
        _step(brush, body, raised, here.difference(below), below, y - 1, upper: true);
      }
      below = here;
    }
    if (chimney.wide > 1) {
      final Set<(int, int)> around = <(int, int)>{
        for (final (int x, int z) in below)
          for (final (int east, int south) in _sides) (x + east, z + south),
      };
      _step(brush, body, raised, around.difference(below), below, highest, upper: true);
    }
    if (chimney.wide > 1 && !chimney.pots) return highest + 1;
    for (final (int x, int z) in below) {
      final int tall = chimney.pots ? 1 + _random.nextInt(2) : 1;
      for (int up = 1; up <= tall; up++) {
        brush.put(x, highest + up, z, as: 'chimney', cut: const _Cut('WALL', 0));
      }
    }
    return highest + 3;
  }

  /// Stairs on [ledges] with their tall side to the columns of the chimney beside them.
  void _step(_Brush brush, _Body body, int raised, Set<(int, int)> ledges, Set<(int, int)> beside, int y, {required bool upper}) {
    const List<(int, int)> around = <(int, int)>[(0, -1), (1, 0), (0, 1), (-1, 0)];
    for (final (int x, int z) in ledges) {
      final int side = around.indexWhere(((int, int) way) => beside.contains((x + way.$1, z + way.$2)));
      if (side < 0 || body.covers(x, y - raised, z)) continue;
      brush.put(x, y, z, as: 'chimney', cut: _Cut('STAIRS', side, upper: upper));
    }
  }
}
