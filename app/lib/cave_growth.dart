part of 'cave_dressing.dart';

/// Grows in single blocks, also where a cell of the space is wider.
extension _CaveGrowing on CaveDressing {
  void _grow() {
    final int step = space.step, width = space.width, height = space.height, layer = width * space.depth;
    final Uint8List cells = space.cells;
    // The column, the floor and the roof of every gap in the rock.
    final List<(int, int, int)> gaps = <(int, int, int)>[];
    for (int column = 0; column < layer; column++) {
      int floor = -1;
      for (int y = 0; y <= height; y++) {
        if (y < height && CaveSpace.isOpen(cells[y * layer + column])) {
          if (floor < 0) floor = y;
          continue;
        }
        // The box can cut a column off. Then its real height is not known.
        if (floor > 0 && y < height) gaps.add((column, floor, y - 1));
        floor = -1;
      }
    }
    // The cell, the floor and the roof of every place beside a wall.
    final List<(int, int, int)> walls = <(int, int, int)>[];
    List<(int, CaveGrowth)> standing((int, int, int) gap) => _skinOf(gap.$2 * layer + gap.$1).stand;
    List<(int, CaveGrowth)> hanging((int, int, int) gap) => _skinOf(gap.$3 * layer + gap.$1).hang;
    for (final List<(int, int, int)> part in _parts(gaps)) {
      _expect(<(int, int, List<(int, CaveGrowth)>)>[
        for (final (int, int, int) gap in part) ...<(int, int, List<(int, CaveGrowth)>)>[
          (gap.$2 * layer + gap.$1, gap.$3 - gap.$2 + 1, standing(gap)),
          (gap.$3 * layer + gap.$1, gap.$3 - gap.$2 + 1, hanging(gap)),
        ],
      ]);
      for (final (int, int, int) gap in part) {
        final (int column, int floor, int roof) = gap;
        final int x = column % width, z = column ~/ width, room = roof - floor + 1;
        bool fits(CaveGrowth row) => row.headroom.allows(room);
        final List<(int, CaveGrowth)> stand = standing(gap), hang = hanging(gap);
        for (int v = z * step; (stand.isNotEmpty || hang.isNotEmpty) && v < (z + 1) * step; v++) {
          for (int u = x * step; u < (x + 1) * step; u++) {
            if (stand.isNotEmpty) _column(stand, u, floor, v, room, 1, fits);
            if (hang.isNotEmpty) _column(hang, u, roof, v, room, -1, fits);
          }
        }
        for (int cell = floor * layer + column; cell <= roof * layer + column; cell += layer) {
          if (_walled(cell, x, z) != 0 && _skinOf(cell).cling.isNotEmpty) walls.add((cell, floor, roof));
        }
      }
    }
    for (final List<(int, int, int)> part in _parts(walls)) {
      _expect(<(int, int, List<(int, CaveGrowth)>)>[
        for (final (int cell, int floor, int roof) in part) (cell, roof - floor + 1, _skinOf(cell).cling),
      ]);
      for (final (int cell, int floor, int roof) in part) {
        final int x = cell % width, z = cell % layer ~/ width, sides = _walled(cell, x, z);
        final List<(int, CaveGrowth)> rows = _skinOf(cell).cling;
        for (int v = 0; v < step; v++) {
          for (int u = 0; u < step; u++) {
            if (v == 0 && sides & 1 != 0 || u == step - 1 && sides & 2 != 0 || v == step - 1 && sides & 4 != 0 || u == 0 && sides & 8 != 0) {
              _cling(rows, x * step + u, cell ~/ layer, z * step + v, floor, roof);
            }
          }
        }
      }
    }
  }

  /// As many at once as a [FieldReader] remembers.
  static Iterable<List<T>> _parts<T>(List<T> all) sync* {
    for (int from = 0; from < all.length; from += FieldReader.squares) {
      yield all.sublist(from, math.min(all.length, from + FieldReader.squares));
    }
  }

  /// Reads the patterns of all [rows] that may grow in these cells, which a process answers far quicker in one go.
  void _expect(List<(int cell, int room, List<(int, CaveGrowth)> rows)> places) {
    final int layer = space.width * space.depth;
    final Map<CaveGrowth, List<int>> wanted = <CaveGrowth, List<int>>{};
    for (final (int cell, int room, List<(int, CaveGrowth)> rows) in places) {
      for (final (int _, CaveGrowth row) in rows) {
        if (!row.headroom.allows(room)) continue;
        (wanted[row] ??= <int>[])
          ..add(space.east(cell % space.width))
          ..add(space.y + cell ~/ layer)
          ..add(space.south(cell % layer ~/ space.width));
      }
    }
    wanted.forEach((CaveGrowth row, List<int> cells) => row.expect(Int32List.fromList(cells)));
  }

  /// The [_sides] of an open cell that are rock, one bit each.
  int _walled(int cell, int x, int z) {
    final Uint8List cells = space.cells;
    final int width = space.width;
    return (z > 0 && !CaveSpace.isOpen(cells[cell - width]) ? 1 : 0) |
        (x + 1 < width && !CaveSpace.isOpen(cells[cell + 1]) ? 2 : 0) |
        (z + 1 < space.depth && !CaveSpace.isOpen(cells[cell + width]) ? 4 : 0) |
        (x > 0 && !CaveSpace.isOpen(cells[cell - 1]) ? 8 : 0);
  }

  int _cell(int at) => space.step == 1 ? at : at < 0 ? -1 : at ~/ space.step;
  bool _open(int x, int y, int z) => space.open(_cell(x), y, _cell(z));
  bool _solid(int x, int y, int z) => space.solid(_cell(x), y, _cell(z));
  int _thin(int x, int y, int z) => (y * space.depth * space.step + z) * space.width * space.step + x;

  int _at(int x, int y, int z) {
    final int cell = space.at(_cell(x), y, _cell(z));
    return _overgrown[cell] == 0 ? blocks[cell] : grown[_thin(x, y, z)] ?? blocks[cell];
  }

  /// The name of a block in the palette without its states.
  String _name(int block) {
    for (int i = _names.length; i < palette.length; i++) {
      _names.add(palette[i].split('[').first);
    }
    return _names[block];
  }

  /// [block] with [states] on top. The [change] names them.
  int _with(int block, String change, Map<String, String> states) =>
      (_changed[change] ??= <int, int>{})[block] ??= id(withStates(palette[block], states));

  void _put(int x, int y, int z, String key) => _set(x, y, z, id(key));
  void _set(int x, int y, int z, int block) {
    final int cell = space.at(_cell(x), y, _cell(z));
    if (space.step == 1) {
      blocks[cell] = block;
    } else {
      _overgrown[cell] = 1;
      grown[_thin(x, y, z)] = block;
    }
  }

  CaveGrowth? _choose(List<(int, CaveGrowth)> rows, int x, int y, int z, bool Function(CaveGrowth row) fits, int salt) {
    CaveGrowth? found;
    int count = 0;
    for (int k = 0; k < rows.length; k++) {
      final (int i, CaveGrowth row) = rows[k];
      if (!fits(row) || !row.grows(x, y, z, salt + 32 * i)) continue;
      count++;
      if (rolls.at(x, y, z, salt + 32 * i + 1) * count < 1) found = row;
    }
    return found;
  }

  bool _empty(int x, int y, int z) => _open(x, y, z) && _at(x, y, z) == CaveDressing.air;

  /// Grows from the floor up or from the ceiling down.
  void _column(List<(int, CaveGrowth)> rows, int x, int y, int z, int room, int way, bool Function(CaveGrowth row) fits) {
    if (_at(x, y, z) != CaveDressing.air) return;
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z, salt = way > 0 ? 1000 : 3000;
    final CaveGrowth? row = _choose(rows, wx, wy, wz, fits, salt);
    if (row == null || !space.holds(_cell(x), y - way, _cell(z)) || !row.standsOn(_name(_at(x, y - way, z)))) return;
    grow(row, x, y, z, room, way);
  }

  /// Places [row] from [y] on, in the direction of [way].
  void grow(CaveGrowth row, int x, int y, int z, int room, int way) {
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z;
    double roll(int salt) => rolls.at(wx, wy, wz, salt);
    if (!row.stacks) {
      final int pick = row.blocks.at(wx, wy, wz, 20);
      final String name = _name(pick);
      if (spikeBlocks.contains(name)) {
        _set(x, y, z, pick);
        _shape(x, y, z, 1, way);
      } else if (way > 0 && doubleBlocks.contains(name)) {
        if (room < 2 || !_empty(x, y + 1, z)) return;
        _set(x, y, z, _with(pick, 'lower', const <String, String>{'half': 'lower'}));
        _set(x, y + 1, z, _with(pick, 'upper', const <String, String>{'half': 'upper'}));
      } else {
        _set(x, y, z, _faced(pick, x, y, z));
      }
      return;
    }
    final int stack = math.max(0, row.length(roll(21), room));
    final int lower = row.blocks.at(wx, wy, wz, 20), upper = row.top.at(wx, wy, wz, 22);
    int placed = 0;
    while (placed < stack && _empty(x, y + placed * way, z)) {
      final double share = stack == 1 ? 1 : placed / (stack - 1);
      _set(x, y + placed * way, z, share >= row.topThreshold ? upper : lower);
      placed++;
    }
    if (placed == 0) return;
    for (int i = 0; i < placed; i++) {
      final String? stem = stemBlocks[_name(_at(x, y + i * way, z))];
      if (stem == null) continue;
      _put(x, y + i * way, z, i < placed - 1 ? stem : stemBlocks.entries.firstWhere((MapEntry<String, String> pair) => pair.value == stem).key);
    }
    _shape(x, y, z, placed, way);
  }

  bool _wet(int x, int y, int z) => _open(x, y, z) && _fluids.contains(_at(x, y, z));

  void _plant(CaveWaterworks works) {
    void each(Map<int, CavePoolStyle> cells, void Function(int x, int y, int z, List<CaveGrowth> plants) plant) {
      final int step = space.step;
      cells.forEach((int cell, CavePoolStyle style) {
        if (style.plants.isEmpty) return;
        final int x = cell % space.width * step, z = cell ~/ space.width % space.depth * step, y = cell ~/ (space.width * space.depth);
        for (int v = z; v < z + step; v++) {
          for (int u = x; u < x + step; u++) {
            plant(u, y, v, style.plants);
          }
        }
      });
    }

    each(works.surfaces, (int x, int y, int z, List<CaveGrowth> plants) {
      final bool covered = !_open(x, y, z);
      if (_wet(x, covered ? y - 1 : y, z)) _root(plants, x, covered ? y - 1 : y, z, covered);
      if (!covered && _wet(x, y, z)) _float(plants, 'SEA_SURFACE', x, y, z);
    });
    each(works.shores, (int x, int y, int z, List<CaveGrowth> plants) => _float(plants, 'SHORE_LINE', x, y, z));
  }

  /// Grows on top of the block at [y].
  void _float(List<CaveGrowth> rows, String part, int x, int y, int z) {
    if (!_empty(x, y + 1, z)) return;
    int room = 1;
    while (_empty(x, y + 1 + room, z)) {
      room++;
    }
    final CaveGrowth? row = _choose(rowsFor(rows, part), space.x + x, space.y + y, space.z + z, (CaveGrowth row) => row.standsOn(_name(_at(x, y, z))), 7600);
    if (row != null) grow(row, x, y + 1, z, room, 1);
  }

  /// Grows from the bed. Plants that also live in air may rise out of the water.
  void _root(List<CaveGrowth> rows, int x, int top, int z, bool covered) {
    int bottom = top;
    while (_wet(x, bottom - 1, z)) {
      bottom--;
    }
    if (!_solid(x, bottom - 1, z)) return;
    final int wx = space.x + x, wz = space.z + z;
    final CaveGrowth? row =
        _choose(rowsFor(rows, 'SEA_FLOOR'), wx, space.y + bottom, wz, (CaveGrowth row) => row.standsOn(_name(_at(x, bottom - 1, z))), 7700);
    if (row == null) return;
    double roll(int salt) => rolls.at(wx, space.y + bottom, wz, salt);
    final String first = palette[row.blocks.at(wx, space.y + bottom, wz, 20)], tip = palette[row.top.at(wx, space.y + bottom, wz, 22)];
    int room = top - bottom + 1;
    if (!covered && _rises(first)) {
      while (_empty(x, bottom + room, z)) {
        room++;
      }
    } else {
      room = math.max(1, room - 1);
    }
    void put(int y, String key) => _put(x, y, z,
        inlineStates(key).containsKey('waterlogged') ? withStates(key, <String, String>{'waterlogged': '${_wet(x, y, z)}'}) : key);
    if (doubleBlocks.contains(first.split('[').first)) {
      if (room < 2) return;
      put(bottom, withStates(first, const <String, String>{'half': 'lower'}));
      put(bottom + 1, withStates(first, const <String, String>{'half': 'upper'}));
      return;
    }
    final int stack = row.stacks ? math.max(0, row.length(roll(21), room)) : 1;
    for (int i = 0; i < stack; i++) {
      final String key = (stack == 1 ? 1 : i / (stack - 1)) >= row.topThreshold ? tip : first;
      if (bottom + i > top && !_rises(key)) return;
      put(bottom + i, key);
    }
  }

  static bool _rises(String block) =>
      inlineStates(block).containsKey('waterlogged') && !_aquatic(withStates(block, const <String, String>{'waterlogged': 'false'})) &&
      !Atlas.containsWater(block.split('[').first.split(':').last, null);

  /// Turns [count] spikes from the rock to the tip into one long spike.
  void _shape(int x, int y, int z, int count, int way) {
    final String name = _name(_at(x, y, z));
    if (!spikeBlocks.contains(name)) return;
    int length = 0;
    while (length < count && _name(_at(x, y + length * way, z)) == name) {
      length++;
    }
    final int beyond = y + length * way;
    final int? tip = space.holds(_cell(x), beyond, _cell(z)) ? _at(x, beyond, z) : null;
    final bool meets = tip != null && _name(tip) == name &&
        inlineStates(palette[tip])['vertical_direction'] == (way > 0 ? 'down' : 'up');
    final String direction = way > 0 ? 'up' : 'down';
    for (int i = 0; i < length; i++) {
      final int fromTip = length - 1 - i;
      final String thickness = fromTip == 0
          ? meets ? 'tip_merge' : 'tip'
          : fromTip == 1 ? 'frustum' : i == 0 ? 'base' : 'middle';
      _set(x, y + i * way, z, _with(_at(x, y + i * way, z), '$thickness $direction', <String, String>{
        'thickness': thickness,
        'vertical_direction': direction,
      }));
    }
    if (meets) _set(x, beyond, z, _with(tip, 'tip_merge', const <String, String>{'thickness': 'tip_merge'}));
  }

  /// Vines and lichen take hold of the rock they touch.
  int _faced(int pick, int x, int y, int z) {
    final int? turn = wallBlocks[_name(pick)];
    if (turn == null || !wallTurns[turn].manySided) return pick;
    final Iterable<String> faces = wallTurns[turn].sides[_sides.first.$1]!.keys;
    return id(withStates(palette[pick], <String, String>{
      for (final String face in faces) face: 'false',
      for (final (String side, int dx, int dz) in _sides)
        if (_solid(x + dx, y, z + dz)) side: 'true',
      if (_solid(x, y + 1, z) && faces.contains('up')) 'up': 'true',
      if (_solid(x, y - 1, z) && faces.contains('down')) 'down': 'true',
    }));
  }

  /// The [_sides] whose wall can carry [row], one bit each.
  int _carrying(CaveGrowth row, int x, int y, int z) {
    int sides = 0;
    for (int side = 0; side < _sides.length; side++) {
      final (String _, int dx, int dz) = _sides[side];
      if (_solid(x + dx, y, z + dz) && row.standsOn(_name(_at(x + dx, y, z + dz)))) sides |= 1 << side;
    }
    return sides;
  }

  void _cling(List<(int, CaveGrowth)> rows, int x, int y, int z, int floor, int roof) {
    final int cell = _at(x, y, z);
    if (cell != CaveDressing.air && !_fluids.contains(cell)) return;
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z, height = roof - floor + 1;
    bool fits(CaveGrowth row, int at) => row.headroom.allows(height) && row.band.allows(at - floor, height);
    final CaveGrowth? row = _choose(rows, wx, wy, wz, (CaveGrowth row) => fits(row, y), 5000);
    if (row == null) return;
    final List<int> sides = <int>[
      for (int side = 0, carrying = _carrying(row, x, y, z); side < _sides.length; side++)
        if (carrying & 1 << side != 0) side,
    ];
    if (sides.isEmpty) return;
    final int side = sides[(rolls.at(wx, wy, wz, 30) * sides.length).floor()];
    final int stack = math.max(1, row.length(rolls.at(wx, wy, wz, 21), height));
    int length = 1;
    while (length < stack && y - length >= floor && _at(x, y - length, z) == cell && fits(row, y - length) &&
        _carrying(row, x, y - length, z) & 1 << side != 0) {
      length++;
    }
    for (int i = 0; i < length; i++) {
      final int at = y - i;
      final double share = length == 1 ? 1 : i / (length - 1);
      final CavePalette from = row.stacks && share >= row.topThreshold ? row.top : row.blocks;
      final int pick = from.at(wx, space.y + at, wz, 20);
      final int hung = _hung(pick, side, _carrying(row, x, at, z), wet: cell != CaveDressing.air);
      if (hung < 0) return;
      _set(x, at, z, hung);
    }
  }

  /// The block as it hangs on a wall between the [others], or -1 where it cannot.
  int _hung(int pick, int side, int others, {required bool wet}) =>
      _hanging[(pick * 16 + others) * 8 + side * 2 + (wet ? 1 : 0)] ??= () {
        final String block = palette[pick];
        final String? hung = isAir(block) || _aquatic(block) != wet
            ? null
            : hangOnWall(block, _sides[side].$1, <String>{
                for (int other = 0; other < _sides.length; other++)
                  if (others & 1 << other != 0) _sides[other].$1,
              });
        return hung == null ? -1 : id(hung);
      }();
}
