part of 'cave_dressing.dart';

/// Grows in single blocks, also where a cell of the space is wider.
extension _CaveGrowing on CaveDressing {
  void _grow() {
    final int step = space.step;
    final List<(int, int, int, int, int)> walls = <(int, int, int, int, int)>[];
    for (int z = 0; z < space.depth; z++) {
      for (int x = 0; x < space.width; x++) {
        int floor = -1;
        for (int y = 0; y <= space.height; y++) {
          final bool open = y < space.height && space.open(x, y, z);
          if (open) {
            if (floor < 0) floor = y;
            continue;
          }
          if (floor < 0) continue;
          final int roof = y - 1;
          // The box can cut a column off. Then its real height is not known.
          if (floor > 0 && y < space.height) {
            final CaveSkin low = skin(biome(x, floor, z)), high = skin(biome(x, roof, z));
            final bool stands = low.grows('NONE'), hangs = high.grows('CEILING');
            for (int v = z * step; (stands || hangs) && v < (z + 1) * step; v++) {
              for (int u = x * step; u < (x + 1) * step; u++) {
                if (stands) _column(low, u, floor, v, roof - floor + 1, 'NONE', 1);
                if (hangs) _column(high, u, roof, v, roof - floor + 1, 'CEILING', -1);
              }
            }
            for (int at = floor; at <= roof; at++) {
              if (_sides.any(((String, int, int) side) => space.solid(x + side.$2, at, z + side.$3)) &&
                  skin(biome(x, at, z)).grows('WALL')) {
                walls.add((x, at, z, floor, roof));
              }
            }
          }
          floor = -1;
        }
      }
    }
    for (final (int x, int y, int z, int floor, int roof) in walls) {
      for (int v = z * step; v < (z + 1) * step; v++) {
        for (int u = x * step; u < (x + 1) * step; u++) {
          if (step == 1 || _sides.any(((String, int, int) side) => _solid(u + side.$2, y, v + side.$3))) _cling(u, y, v, floor, roof);
        }
      }
    }
  }

  int _cell(int at) => space.step == 1 ? at : at < 0 ? -1 : at ~/ space.step;
  bool _open(int x, int y, int z) => space.open(_cell(x), y, _cell(z));
  bool _solid(int x, int y, int z) => space.solid(_cell(x), y, _cell(z));
  CaveSkin _skinAt(int x, int y, int z) => skin(biome(_cell(x), y, _cell(z)));
  int _thin(int x, int y, int z) => (y * space.depth * space.step + z) * space.width * space.step + x;

  int _at(int x, int y, int z) => (space.step == 1 ? null : grown[_thin(x, y, z)]) ?? blocks[space.at(_cell(x), y, _cell(z))];
  String _block(int x, int y, int z) => palette[_at(x, y, z)];

  void _put(int x, int y, int z, String key) => _set(x, y, z, id(key));
  void _set(int x, int y, int z, int block) {
    if (space.step == 1) {
      blocks[space.at(x, y, z)] = block;
    } else {
      grown[_thin(x, y, z)] = block;
    }
  }

  CaveGrowth? _choose(List<CaveGrowth> rows, String part, int x, int y, int z, bool Function(CaveGrowth row) fits, int salt) {
    CaveGrowth? found;
    int count = 0;
    for (final (int i, CaveGrowth row) in rows.indexed) {
      if (row.part != part || !fits(row) || !row.grows(x, y, z, salt + 32 * i)) continue;
      count++;
      if (rolls.at(x, y, z, salt + 32 * i + 1) * count < 1) found = row;
    }
    return found;
  }

  bool _empty(int x, int y, int z) => _open(x, y, z) && _at(x, y, z) == CaveDressing.air;

  /// Grows from the floor up or from the ceiling down.
  void _column(CaveSkin skin, int x, int y, int z, int room, String part, int way) {
    if (!_empty(x, y, z)) return;
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z, salt = way > 0 ? 1000 : 3000;
    final CaveGrowth? row = _choose(skin.growth, part, wx, wy, wz, (CaveGrowth row) => row.headroom.allows(room), salt);
    if (row == null || !space.holds(_cell(x), y - way, _cell(z)) || !row.standsOn(_block(x, y - way, z))) return;
    grow(row, x, y, z, room, way);
  }

  /// Places [row] from [y] on, in the direction of [way].
  void grow(CaveGrowth row, int x, int y, int z, int room, int way) {
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z;
    double roll(int salt) => rolls.at(wx, wy, wz, salt);
    if (!row.stacks) {
      final String pick = palette[row.blocks.at(wx, wy, wz, 20)];
      if (spikeBlocks.contains(pick.split('[').first)) {
        _put(x, y, z, pick);
        _shape(x, y, z, 1, way);
      } else if (way > 0 && doubleBlocks.contains(pick.split('[').first)) {
        if (room < 2 || !_empty(x, y + 1, z)) return;
        _put(x, y, z, withStates(pick, const <String, String>{'half': 'lower'}));
        _put(x, y + 1, z, withStates(pick, const <String, String>{'half': 'upper'}));
      } else {
        _put(x, y, z, _faced(pick, x, y, z));
      }
      return;
    }
    final int stack = math.max(0, row.length(roll(21), room));
    final String lower = palette[row.blocks.at(wx, wy, wz, 20)], upper = palette[row.top.at(wx, wy, wz, 22)];
    int placed = 0;
    while (placed < stack && _empty(x, y + placed * way, z)) {
      final double share = stack == 1 ? 1 : placed / (stack - 1);
      _put(x, y + placed * way, z, share >= row.topThreshold ? upper : lower);
      placed++;
    }
    if (placed == 0) return;
    for (int i = 0; i < placed; i++) {
      final String here = _block(x, y + i * way, z), name = here.split('[').first;
      final String? stem = stemBlocks[name];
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
    final CaveGrowth? row = _choose(rows, part, space.x + x, space.y + y, space.z + z, (CaveGrowth row) => row.standsOn(_block(x, y, z)), 7600);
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
        _choose(rows, 'SEA_FLOOR', wx, space.y + bottom, wz, (CaveGrowth row) => row.standsOn(_block(x, bottom - 1, z)), 7700);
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
    final String name = _block(x, y, z).split('[').first;
    if (!spikeBlocks.contains(name)) return;
    int length = 0;
    while (length < count && _block(x, y + length * way, z).split('[').first == name) {
      length++;
    }
    final int beyond = y + length * way;
    final bool meets = space.holds(_cell(x), beyond, _cell(z)) &&
        _block(x, beyond, z).split('[').first == name &&
        inlineStates(_block(x, beyond, z))['vertical_direction'] == (way > 0 ? 'down' : 'up');
    for (int i = 0; i < length; i++) {
      final int fromTip = length - 1 - i;
      final String thickness = fromTip == 0
          ? meets ? 'tip_merge' : 'tip'
          : fromTip == 1 ? 'frustum' : i == 0 ? 'base' : 'middle';
      _put(x, y + i * way, z, withStates(_block(x, y + i * way, z), <String, String>{
        'thickness': thickness,
        'vertical_direction': way > 0 ? 'up' : 'down',
      }));
    }
    if (meets) {
      _put(x, beyond, z, withStates(_block(x, beyond, z), const <String, String>{'thickness': 'tip_merge'}));
    }
  }

  /// Vines and lichen take hold of the rock they touch.
  String _faced(String pick, int x, int y, int z) {
    final int? turn = wallBlocks[pick.split('[').first];
    if (turn == null || !wallTurns[turn].manySided) return pick;
    final Iterable<String> faces = wallTurns[turn].sides[_sides.first.$1]!.keys;
    return withStates(pick, <String, String>{
      for (final String face in faces) face: 'false',
      for (final (String side, int dx, int dz) in _sides)
        if (_solid(x + dx, y, z + dz)) side: 'true',
      if (_solid(x, y + 1, z) && faces.contains('up')) 'up': 'true',
      if (_solid(x, y - 1, z) && faces.contains('down')) 'down': 'true',
    });
  }

  /// The sides whose wall can carry [row].
  List<(String, int, int)> _carrying(CaveGrowth row, int x, int y, int z) => <(String, int, int)>[
        for (final (String, int, int) side in _sides)
          if (_solid(x + side.$2, y, z + side.$3) && row.standsOn(_block(x + side.$2, y, z + side.$3))) side,
      ];

  void _cling(int x, int y, int z, int floor, int roof) {
    final int cell = _at(x, y, z);
    if (cell != CaveDressing.air && !_fluids.contains(cell)) return;
    final int wx = space.x + x, wy = space.y + y, wz = space.z + z, height = roof - floor + 1;
    bool fits(CaveGrowth row, int at) => row.headroom.allows(height) && row.band.allows(at - floor, height);
    final CaveGrowth? row = _choose(_skinAt(x, y, z).growth, 'WALL', wx, wy, wz, (CaveGrowth row) => fits(row, y), 5000);
    if (row == null) return;
    final List<(String, int, int)> sides = _carrying(row, x, y, z);
    if (sides.isEmpty) return;
    final (String, int, int) side = sides[(rolls.at(wx, wy, wz, 30) * sides.length).floor()];
    final int stack = math.max(1, row.length(rolls.at(wx, wy, wz, 21), height));
    int length = 1;
    while (length < stack && y - length >= floor && _at(x, y - length, z) == cell && fits(row, y - length) &&
        _carrying(row, x, y - length, z).contains(side)) {
      length++;
    }
    for (int i = 0; i < length; i++) {
      final int at = y - i;
      final double share = length == 1 ? 1 : i / (length - 1);
      final CavePalette from = row.stacks && share >= row.topThreshold ? row.top : row.blocks;
      final String pick = palette[from.at(wx, space.y + at, wz, 20)];
      if (isAir(pick) || _aquatic(pick) != (cell != CaveDressing.air)) return;
      final String? hung = hangOnWall(pick, side.$1, <String>{for (final (String name, int _, int _) in _carrying(row, x, at, z)) name});
      if (hung == null) return;
      _put(x, at, z, hung);
    }
  }
}
