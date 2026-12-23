import 'dart:math' as math;

import 'cave_dressing.dart';
import 'cave_water_style.dart';
import 'caves.dart' show CaveCell;
import 'iris_engine.dart';
import 'iris_values.dart';

const List<(int, int)> _around = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)];
const int _beside = 4;

/// The pools and crevasses of a cave, opened in its cells before they are painted.
class CaveWaterworks {
  final CaveSpace space;
  final CaveRolls rolls;
  final CaveWaterStyles styles;
  final CaveWaterStyle? Function(int x, int y, int z) styleAt;

  /// How much of the underground this space shows. A chunk spreads its sites
  /// over all of it.
  final double share;

  /// Blocks that lie over the paint of the cave biome.
  final Map<int, int> blocks = <int, int>{};

  /// The top water cells, with what grows there.
  final Map<int, CavePoolStyle> surfaces = <int, CavePoolStyle>{};

  /// The solid cells level with a pool beside them.
  final Map<int, CavePoolStyle> shores = <int, CavePoolStyle>{};
  final Set<int> _taken = <int>{};

  /// Cells that were rock before.
  final Set<int> _opened = <int>{};

  CaveWaterworks(this.space, this.rolls, this.styles, this.styleAt, {this.share = 1});

  int _at(int x, int y, int z) => space.at(x, y, z);
  int _x(int cell) => cell % space.width;
  int _z(int cell) => cell ~/ space.width % space.depth;
  int _y(int cell) => cell ~/ (space.width * space.depth);
  double _roll(int x, int y, int z, int salt) => rolls.at(space.east(x), space.y + y, space.south(z), salt);
  double _drift(int x, int z, double scale, int salt) => rolls.drift(space.east(x), space.south(z), scale, salt);
  bool _air(int x, int y, int z) => space.holds(x, y, z) && space.cells[_at(x, y, z)] == CaveCell.open.index;
  bool _solid(int x, int y, int z) => space.solid(x, y, z);
  int _draw(CaveSpan span, double roll) => span.$1 + (roll * (span.$2 - span.$1 + 1)).floor();

  /// Opens what every chunk of the space would hold.
  void run() {
    for (final void Function(int x0, int z0) open in <void Function(int, int)>[_crack, _sites]) {
      for (int z = 0; z + _chunk <= space.depth; z += _chunk) {
        for (int x = 0; x + _chunk <= space.width; x += _chunk) {
          open(x, z);
        }
      }
    }
  }

  late final int _chunk = 16 ~/ space.step;

  void _crack(int x0, int z0) {
    final double roll = _roll(x0, 0, z0, 7000);
    for (int attempt = 0; attempt < 6; attempt++) {
      final int x = x0 + (_roll(x0, attempt, z0, 7001) * _chunk).floor(), z = z0 + (_roll(x0, attempt, z0, 7002) * _chunk).floor();
      if (_roll(x0, attempt, z0, 7004) >= share) continue;
      final List<int> floors = <int>[
        for (final int y in _floors(x, z))
          if (styleAt(x, y, z)?.crevasses case final CrevasseStyle style when roll < style.chance) y,
      ];
      final int y = _pick(floors, x, z, 7003);
      if (y > 0 && crevasse(x, y - 1, z, styleAt(x, y, z)!.crevasses!)) return;
    }
  }

  void _sites(int x0, int z0) {
    final double left = _roll(x0, 0, z0, 7100);
    int attempts(double density) => density.floor() + (left < density - density.floor() ? 1 : 0);
    for (int attempt = 0; attempt < attempts(IrisCavePoolPolicy.MAX_DENSITY.toDouble()); attempt++) {
      if (_roll(x0, attempt, z0, 7101) >= styles.thinning * share) continue;
      final int x = x0 + (_roll(x0, attempt, z0, 7102) * _chunk).floor(), z = z0 + (_roll(x0, attempt, z0, 7103) * _chunk).floor();
      final List<int> floors = _floors(x, z);
      final int any = _pick(floors, x, z, 7104);
      for (final int y in floors) {
        final CavePoolStyle? style = styleAt(x, y, z)?.pools;
        if (style == null || !style.own && y != any || attempt >= attempts(style.density)) continue;
        if (_roll(x, attempt + y, z, 7105) < style.streamChance && _stream(x, y - 1, z, style)) continue;
        pool(x, y, z, style);
      }
    }
  }

  /// The open block above each floor in a column.
  List<int> _floors(int x, int z) => <int>[
        for (int y = 1; y < space.height; y++)
          if (_air(x, y, z) && _solid(x, y - 1, z)) y,
      ];

  /// One of these floors, or -1.
  int _pick(List<int> floors, int x, int z, int salt) {
    int chosen = -1;
    for (final (int i, int y) in floors.indexed) {
      if (_roll(x, y, z, salt) * (i + 1) < 1) chosen = y;
    }
    return chosen;
  }

  /// Fills the cave around the open block at ([x], [y], [z]).
  bool pool(int x, int y, int z, CavePoolStyle style) {
    final int radius = _draw(style.radius, _roll(x, y, z, 7200));
    int site = _at(x, y, z);
    if (style.cut == 0 || !_level(x, y, z)) site = _settle(x, y, z, radius, style.cut > 0 ? 2 : 0) ?? -1;
    if (site < 0) return false;
    final int sx = _x(site), sy = _y(site), sz = _z(site);
    final int? fluid = styles.fluid(style.fluid, space.y + sy);
    if (fluid == null) return false;
    final _Pool? natural = _flood(sx, sy, sz, radius, style);
    final List<_Pool> flight = style.cut == 0 ? <_Pool>[?natural] : _PoolCutter(this, style, sx, sz, radius).cut(natural, sy - 1);
    if (flight.isEmpty || flight.fold<int>(0, (int sum, _Pool pool) => sum + pool.area) < style.minArea) return false;
    _dress(flight, style, fluid);
    return true;
  }

  bool _level(int x, int y, int z) {
    for (final (int dx, int dz) in _around.take(_beside)) {
      for (int step = 0; step * space.step <= 3; step++) {
        if (!_air(x + dx * step, y, z + dz * step) || !_solid(x + dx * step, y - 1, z + dz * step)) return false;
      }
    }
    return true;
  }

  /// The lowest floor a drop of water reaches from here.
  int? _settle(int startX, int startY, int startZ, int radius, int margin) {
    int? best;
    final List<int> queue = <int>[_at(startX, startY, startZ)];
    final Set<int> visited = <int>{queue.first};
    for (int head = 0; head < queue.length && queue.length <= 4096; head++) {
      final int cell = queue[head], x = _x(cell), y = _y(cell), z = _z(cell);
      if (_air(x, y - 1, z)) {
        if (visited.add(_at(x, y - 1, z))) queue.add(_at(x, y - 1, z));
        continue;
      }
      if (!_solid(x, y - 1, z)) continue;
      final bool inside = x >= margin && z >= margin && x < space.width - margin && z < space.depth - margin;
      if (inside && (best == null || y < _y(best))) best = cell;
      for (final (int dx, int dz) in _around.take(_beside)) {
        final int nx = x + dx, nz = z + dz;
        if ((nx - startX).abs() <= radius && (nz - startZ).abs() <= radius && _air(nx, y, nz) && visited.add(_at(nx, y, nz))) {
          queue.add(_at(nx, y, nz));
        }
      }
    }
    return best;
  }

  /// The highest level at which the rock holds a pool on its own, less its freeboard.
  _Pool? _flood(int x, int y, int z, int radius, CavePoolStyle style) {
    final List<_Pool> passed = <_Pool>[];
    for (int level = y; level < y + style.maxDepth; level++) {
      final List<int> cells = <int>[_at(x, y, z)];
      final Set<int> seen = <int>{cells.first}, columns = <int>{_at(x, 0, z)};
      bool holds = true;
      for (int head = 0; head < cells.length && holds; head++) {
        final int cell = cells[head], cx = _x(cell), cy = _y(cell), cz = _z(cell);
        for (final (int dx, int dy, int dz) in const <(int, int, int)>[(1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1), (0, 1, 0), (0, -1, 0)]) {
          final int nx = cx + dx, ny = cy + dy, nz = cz + dz;
          if (ny > level || _solid(nx, ny, nz)) continue;
          if (!_air(nx, ny, nz) || ny <= level - style.maxDepth || (nx - x).abs() > radius || (nz - z).abs() > radius) {
            holds = false;
            break;
          }
          if (!seen.add(_at(nx, ny, nz))) continue;
          cells.add(_at(nx, ny, nz));
          if (columns.add(_at(nx, 0, nz)) && columns.length > style.maxArea) {
            holds = false;
            break;
          }
        }
      }
      if (!holds) break;
      passed.add(_Pool(level, seen, const <int>{}, columns.length));
    }
    final int chosen = passed.length - 1 - _draw(style.freeboard, _roll(x, y, z, 7201));
    return chosen < 0 ? null : passed[chosen];
  }

  late final int _water = styles.materials.id('minecraft:water'), _lava = styles.materials.id('minecraft:lava');

  void _wet(int cell, int fluid) {
    if (!CaveSpace.isOpen(space.cells[cell])) _opened.add(cell);
    space.cells[cell] = (fluid == _water ? CaveCell.water : fluid == _lava ? CaveCell.lava : CaveCell.palette).index;
    blocks[cell] = fluid;
  }

  void _open(int cell) {
    if (!CaveSpace.isOpen(space.cells[cell])) _opened.add(cell);
    space.cells[cell] = CaveCell.open.index;
  }

  /// Whatever opened under a cave belongs to the biome of the air above it.
  void label() {
    final int layer = space.width * space.depth;
    for (final int cell in _opened.toList()..sort((int a, int b) => b.compareTo(a))) {
      if (cell + layer < space.labels.length) space.labels[cell] = space.labels[cell + layer];
    }
    _opened.clear();
  }

  void _lay(CavePalette palette, int cell, int salt) =>
      blocks[cell] = palette.at(space.east(_x(cell)), space.y + _y(cell), space.south(_z(cell)), salt);

  /// The cells of [cells] that make up [share] of them, in rounded patches.
  Set<int> _patches(Iterable<int> cells, double share, double scale, int salt) {
    final List<int> ranked = cells.toList();
    final Map<int, double> noise = <int, double>{for (final int cell in ranked) cell: _drift(_x(cell), _z(cell), scale, salt)};
    ranked.sort((int a, int b) => noise[a]!.compareTo(noise[b]!));
    return ranked.take((ranked.length * share).round()).toSet();
  }

  bool _isFloor(int x, int y, int z) => _solid(x, y, z) && _air(x, y + 1, z);

  void _dress(List<_Pool> flight, CavePoolStyle style, int fluid) {
    final Set<int> columns = <int>{
      for (final _Pool pool in flight)
        for (final int cell in pool.wet) _at(_x(cell), 0, _z(cell)),
    };
    for (final _Pool pool in flight) {
      for (final int cell in pool.cleared) {
        _open(cell);
      }
      for (final int cell in pool.wet) {
        _wet(cell, fluid);
      }
      _taken.addAll(pool.wet);
    }
    for (final _Pool pool in flight) {
      final List<int> top = <int>[for (final int cell in pool.wet) if (_y(cell) == pool.level) cell];
      final Set<int> crusted = style.crust == null ? const <int>{} : _patches(top, style.crustCover, CavePoolDresser.CRUST_SCALE, 7300);
      for (final int cell in top) {
        if (crusted.contains(cell)) {
          space.cells[cell] = CaveCell.rock.index;
          _lay(style.crust!, cell, 7301);
        }
        surfaces[cell] = style;
      }
      for (final int cell in pool.wet) {
        final int x = _x(cell), y = _y(cell), z = _z(cell);
        for (final (int dx, int dy, int dz) in const <(int, int, int)>[(1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1), (0, -1, 0)]) {
          final int beside = _at(x + dx, y + dy, z + dz);
          if (pool.wet.contains(beside) || !_solid(x + dx, y + dy, z + dz)) continue;
          if (y + dy < pool.level) {
            if (style.bed != null) _lay(style.bed!, beside, 7302);
          } else if (_isFloor(x + dx, y + dy, z + dz)) {
            shores[beside] = style;
            if (style.rim != null) _lay(style.rim!, beside, 7303);
          }
        }
      }
      if (style.rim != null) _rim(top, pool.level, columns, style);
    }
  }

  /// Spreads from the shore over floor within one block of the surface.
  void _rim(List<int> top, int level, Set<int> columns, CavePoolStyle style) {
    final List<(int, int)> queue = <(int, int)>[for (final int cell in top) (cell, cell)];
    final Set<int> seen = <int>{for (final int cell in top) _at(_x(cell), 0, _z(cell))};
    for (int head = 0; head < queue.length; head++) {
      final (int from, int shore) = queue[head];
      for (final (int dx, int dz) in _around) {
        final int x = _x(from) + dx, z = _z(from) + dz;
        if (!space.holds(x, 0, z)) continue;
        final double away = math.sqrt(math.pow(x - _x(shore), 2) + math.pow(z - _z(shore), 2));
        if (away > 1 && away > style.rimWidth + CavePoolDresser.RIM_WOBBLE * _drift(x, z, CavePoolDresser.RIM_SCALE, 7304)) continue;
        final int y = <int>[level + 1, level, level - 1].firstWhere((int y) => _isFloor(x, y, z), orElse: () => -1);
        if (y < 0 || !seen.add(_at(x, 0, z))) continue;
        final int cell = _at(x, y, z);
        if (!columns.contains(_at(x, 0, z)) && !shores.containsKey(cell)) _lay(style.rim!, cell, 7303);
        queue.add((cell, shore));
      }
    }
  }

  /// A shallow run of water that follows the floor down.
  bool _stream(int x, int y, int z, CavePoolStyle style) {
    final int radius = _draw(style.radius, _roll(x, y, z, 7200));
    final int? fluid = styles.fluid(style.fluid, space.y + y);
    bool carries(int x, int y, int z) =>
        _isFloor(x, y, z) && _air(x, y + 2, z) && _solid(x, y - 1, z) && _around.take(_beside).every(((int, int) side) => space.holds(x + side.$1, y, z + side.$2));
    if (fluid == null || radius < 5 || !carries(x, y, z)) return false;
    final List<int> path = <int>[_at(x, y, z)];
    int heading = (_roll(x, y, z, 7400) * _beside).floor();
    for (int step = 0; step < radius * 2; step++) {
      final int last = path.last;
      int next = -1, turned = heading;
      double best = -1;
      for (final (int side, (int dx, int dz)) in _around.take(_beside).indexed) {
        final int nx = _x(last) + dx, nz = _z(last) + dz;
        int ny = _y(last);
        while (ny > _y(last) - 3 && _air(nx, ny, nz)) {
          ny--;
        }
        if ((nx - x).abs() > radius || (nz - z).abs() > radius || !carries(nx, ny, nz) || path.contains(_at(nx, ny, nz))) continue;
        final double score = _roll(nx, step, nz, 7401) + (side == heading ? .6 : 0) + (_y(last) - ny) * .2;
        if (score > best) {
          best = score;
          next = _at(nx, ny, nz);
          turned = side;
        }
      }
      if (next < 0) break;
      path.add(next);
      heading = turned;
    }
    if (path.length < 6) return false;
    final Set<int> bed = <int>{...path};
    for (final (int i, int cell) in path.indexed) {
      for (final (int dx, int dz) in _around.take(_beside)) {
        final int nx = _x(cell) + dx, ny = _y(cell), nz = _z(cell) + dz;
        if ((i <= 2 || _roll(nx, 0, nz, 7402) < .33) && carries(nx, ny, nz)) bed.add(_at(nx, ny, nz));
      }
    }
    for (final int cell in bed) {
      _wet(cell, fluid);
    }
    return true;
  }

  /// Cracks the floor open around the floor block at ([x], [floor], [z]).
  bool crevasse(int x, int floor, int z, CrevasseStyle style) {
    if (styleAt(x, floor + 1, z)?.crevasses != style) return false;
    return _Crevasse(this, style, x, floor, z).open();
  }
}

class _Pool {
  final int level, area;
  final Set<int> wet, cleared;
  const _Pool(this.level, this.wet, this.cleared, this.area);
}

/// Cuts a pool into the floor, and the pools of a flight above it.
class _PoolCutter {
  final CaveWaterworks _cave;
  final CavePoolStyle _style;
  final int _siteX, _siteZ, _reach, _smallest;
  final double _spread, _along, _across, _stretch;
  final Set<int> _taken;

  _PoolCutter._(this._cave, this._style, this._siteX, this._siteZ, this._reach, this._spread, double turn, this._stretch)
      : _smallest = _style.steps > 1 ? math.min((CavePoolCutter.SMALLEST_IN_FLIGHT / (_cave.space.step * _cave.space.step)).ceil(), _style.minArea) : _style.minArea,
        _along = math.cos(turn),
        _across = math.sin(turn),
        _taken = _cave._taken;

  factory _PoolCutter(CaveWaterworks cave, CavePoolStyle style, int x, int z, int reach) {
    final double widest = math.sqrt(style.maxArea / math.pi);
    return _PoolCutter._(
        cave,
        style,
        x,
        z,
        reach,
        style.steps > 1 ? reach.toDouble() : math.min(reach.toDouble(), widest * (1 + CavePoolCutter.MOST_STRETCH)),
        cave._roll(x, 0, z, 7202) * math.pi,
        1 + CavePoolCutter.MOST_STRETCH * cave._roll(x, 0, z, 7203));
  }

  late final double _shore = (_spread * _cave.space.step * .6).clamp(4, 12).toDouble();

  double _distance(int x, int z) {
    if ((x - _siteX).abs() > _reach || (z - _siteZ).abs() > _reach) return double.infinity;
    final double length = (x - _siteX) * _along + (z - _siteZ) * _across, width = ((z - _siteZ) * _along - (x - _siteX) * _across) * _stretch;
    return math.sqrt(length * length + width * width) * (1 + CavePoolCutter.SHORE_WOBBLE * math.max(0, _cave._drift(x, z, _shore, 7204) + .4));
  }

  int _column(int x, int z) => _cave._at(x, 0, z);

  List<_Pool> cut(_Pool? natural, int floor) {
    final List<_Pool> flight = <_Pool>[];
    Set<int> standing = <int>{...?natural?.wet};
    int level = natural?.level ?? floor;
    Set<int> edge = <int>{
      if (natural == null) _column(_siteX, _siteZ),
      for (final int cell in standing) if (_cave._y(cell) == level) _column(_cave._x(cell), _cave._z(cell)),
    };
    for (int step = 0; step < _style.steps; step++) {
      final Set<int> region = _region(edge, level);
      final _Pool? pool = _pool(region, level, step == 0 ? natural : null, standing);
      if (pool != null) flight.add(pool);
      if (region.isEmpty) break;
      edge = region;
      level += _style.cut;
      standing = <int>{};
    }
    return flight;
  }

  Set<int> _region(Set<int> edge, int level) {
    final Set<int> seen = <int>{...edge}, region = <int>{};
    final List<int> queue = <int>[...edge];
    region.addAll(edge.where((int column) => _top(_cave._x(column), level, _cave._z(column)) >= 0));
    for (int head = 0; head < queue.length; head++) {
      for (final (int dx, int dz) in _around.take(_beside)) {
        final int x = _cave._x(queue[head]) + dx, z = _cave._z(queue[head]) + dz;
        if (!_cave.space.holds(x, 0, z) || _distance(x, z) > _spread || !seen.add(_column(x, z)) || _top(x, level, z) < 0) continue;
        region.add(_column(x, z));
        queue.add(_column(x, z));
      }
    }
    if (region.length <= _style.maxArea) return region;
    final List<int> nearest = region.toList()
      ..sort((int a, int b) => _distance(_cave._x(a), _cave._z(a)).compareTo(_distance(_cave._x(b), _cave._z(b))));
    return nearest.take(_style.maxArea).toSet();
  }

  /// The floor block of a column that a pool at this level can cut, or -1.
  int _top(int x, int level, int z) {
    if (level < 1 || !_cave._solid(x, level, z)) return -1;
    int top = level;
    while (_cave._solid(x, top + 1, z)) {
      if (++top == level + _style.cut) return -1;
    }
    return _cave._air(x, top + 1, z) && _cave._air(x, top + 2, z) ? top : -1;
  }

  bool _closed(int x, int y, int z, Set<int> standing) {
    if (!_cave.space.holds(x, y, z)) return y < 0;
    final int cell = _cave._at(x, y, z);
    return standing.contains(cell) || !_taken.contains(cell) && _cave._solid(x, y, z);
  }

  bool _holds(int x, int y, int z, Set<int> standing) =>
      _cave._solid(x, y, z) &&
      !_taken.contains(_cave._at(x, y, z)) &&
      _around.take(_beside).every(((int, int) side) => _closed(x + side.$1, y, z + side.$2, standing)) &&
      _closed(x, y - 1, z, standing) &&
      (y > 0 && standing.contains(_cave._at(x, y - 1, z)) || _closed(x, y - 2, z, standing));

  _Pool? _pool(Set<int> region, int level, _Pool? natural, Set<int> standing) {
    Set<int> cut = <int>{
      for (final int column in region) if (_holds(_cave._x(column), level, _cave._z(column), standing)) column,
    };
    final int joined = _dropPuddles(cut, level, standing);
    if (natural != null && natural.area + joined < _smallest) return _pool(region, level, null, <int>{});
    if (cut.isEmpty) return natural;
    final Set<int> wet = <int>{...standing}, cleared = <int>{};
    for (final int column in cut) {
      final int x = _cave._x(column), z = _cave._z(column);
      wet.add(_cave._at(x, level, z));
      for (int y = _top(x, level, z); y > level; y--) {
        cleared.add(_cave._at(x, y, z));
      }
    }
    final int area = cut.length + (natural?.area ?? 0);
    for (int y = level - 1; y > level - _style.maxDepth && cut.isNotEmpty; y--) {
      cut = _deepen(cut, y, standing);
      wet.addAll(cut.map((int column) => _cave._at(_cave._x(column), y, _cave._z(column))));
    }
    _taken.addAll(wet);
    return _Pool(level, wet, cleared, area);
  }

  int _dropPuddles(Set<int> cut, int level, Set<int> standing) {
    final Set<int> seen = <int>{};
    int joined = 0;
    for (final int start in cut.toList()) {
      if (!seen.add(start)) continue;
      final List<int> body = <int>[start];
      bool joins = false;
      for (int i = 0; i < body.length; i++) {
        for (final (int dx, int dz) in _around.take(_beside)) {
          final int x = _cave._x(body[i]) + dx, z = _cave._z(body[i]) + dz;
          if (!_cave.space.holds(x, level, z)) continue;
          joins |= standing.contains(_cave._at(x, level, z));
          if (cut.contains(_column(x, z)) && seen.add(_column(x, z))) body.add(_column(x, z));
        }
      }
      if (joins) {
        joined += body.length;
      } else if (body.length < _smallest) {
        cut.removeAll(body);
      }
    }
    return joined;
  }

  /// The bed slopes in from the shore and wavers.
  Set<int> _deepen(Set<int> above, int y, Set<int> standing) => <int>{
        for (final int column in above)
          if (_holds(_cave._x(column), y, _cave._z(column), standing) &&
              _around.take(_cave._drift(_cave._x(column), _cave._z(column), CavePoolCutter.BED_SCALE, 7205 + y) > 0 ? _around.length : _beside).every(
                  ((int, int) side) {
                final int x = _cave._x(column) + side.$1, z = _cave._z(column) + side.$2;
                return above.contains(_column(x, z)) || standing.contains(_cave._at(x, y + 1, z));
              }))
            column,
      };
}

class _Shaft {
  final int floor;
  final bool path;
  int bottom, middle;
  _Shaft(this.floor, this.path, this.bottom, this.middle);
}

typedef _Point = ({double x, double z, int floor, int rock});

/// One crack in a floor, with its side crack.
class _Crevasse {
  final CaveWaterworks _cave;
  final CrevasseStyle _style;
  final int _x, _floorY, _z;
  late final double _half = (_style.width.$1 + _unit(1) * (_style.width.$2 - _style.width.$1)) / 2;
  late final int _depth = _cave._draw(_style.depth, _unit(2));
  late final int _wide = _cave.space.step;
  final Map<int, _Shaft> _shafts = <int, _Shaft>{};

  _Crevasse(this._cave, this._style, this._x, this._floorY, this._z);

  double _unit(int roll) => _cave._roll(_x, _floorY, _z, 7500 + roll);
  double _wander(int step, int salt, double scale) => _cave.rolls.drift(step + _unit(16) * 4096, _x * 64 + _z, scale, 7550 + salt);

  bool open() {
    final int length = _cave._draw(_style.length, _unit(3));
    final double heading = _unit(4) * 2 * math.pi;
    List<_Point> line = const <_Point>[];
    for (int turn = 0; turn < 2 && line.length < _style.length.$1; turn++) {
      line = _line(heading + turn * .5 * math.pi, length);
    }
    if (line.length < _style.length.$1) return false;
    final List<int> depths = _depths(line);
    if (depths.reduce(math.max) < _style.depth.$1) return false;
    _path(line, depths);
    for (final (int i, _Point point) in line.indexed) {
      final double along = (i + .5) / line.length;
      _widen(point, math.max(CaveCrevasses.TIP, _half * math.pow(math.sin(math.pi * along), .6)), depths[i]);
    }
    _fork(line, depths);
    _dress();
    return true;
  }

  List<_Point> _line(double heading, int length) {
    final _Point? start = _point(_x + _unit(5) - .5, _floorY, _z + _unit(6) - .5);
    if (start == null) return const <_Point>[];
    final int ahead = length ~/ 4 + (_unit(7) * length / 2).floor();
    List<_Point> forward = _trace(start, heading, ahead, 0);
    final List<_Point> back = _trace(start, heading + math.pi, length - 1 - forward.length, 1);
    if (forward.length == ahead && forward.length + 1 + back.length < length) {
      forward = _trace(start, heading, length - 1 - back.length, 0);
    }
    return <_Point>[...back.reversed, start, ...forward];
  }

  List<_Point> _trace(_Point start, double heading, int steps, int salt) {
    final List<_Point> points = <_Point>[];
    _Point last = start;
    double lean = 0;
    for (int step = 1; step <= steps; step++) {
      final double wander = .75 * _wander(step, salt, 9);
      _Point? next;
      for (final double turn in const <double>[0, .45, -.45]) {
        final double direction = heading + lean + wander + turn;
        next = _point(last.x + math.cos(direction), last.floor, last.z + math.sin(direction));
        if (next != null) {
          lean += turn * .6;
          break;
        }
      }
      if (next == null) break;
      points.add(next);
      last = next;
    }
    return points;
  }

  _Point? _point(double x, int near, double z) {
    final int bx = x.round(), bz = z.round(), margin = _half.ceil() + 1;
    if (bx < margin || bz < margin || bx >= _cave.space.width - margin || bz >= _cave.space.depth - margin) return null;
    final int top = _floor(bx, near, bz);
    final int rock = top < 0 || !_ours(bx, top, bz) ? 0 : _rock(bx, top, bz);
    return rock < CaveCrevasses.LEAST_DEPTH ? null : (x: x, z: z, floor: top, rock: rock);
  }

  bool _ours(int x, int floor, int z) => identical(_cave.styleAt(x, floor + 1, z)?.crevasses, _style);

  /// A slope out at one end, a steep face at the other.
  List<int> _depths(List<_Point> line) {
    final int count = line.length;
    final bool slopeFirst = _unit(8) < .5;
    final double most = math.min(_depth.toDouble(), 1 + count * _wide / CaveCrevasses.RUN_PER_DEPTH);
    final List<int> depths = List<int>.filled(count, 0);
    int before = 0;
    for (int step = 0; step < count; step++) {
      final int index = slopeFirst ? step : count - 1 - step;
      final _Point point = line[index];
      final double uneven = 1.1 * _wander(index, 2, 5);
      int wanted = math.min(most + math.min(0, uneven), math.min(1 + step * _wide * .9, 1 + (count - 1 - step) * _wide * 2.4)).round();
      if (step > 0) {
        final _Point outside = line[slopeFirst ? index - 1 : index + 1];
        final bool same = outside.x.round() == point.x.round() && outside.z.round() == point.z.round();
        wanted = math.min(wanted, before + point.floor - outside.floor + (same ? 0 : _wide));
      }
      before = depths[index] = wanted.clamp(1, math.min(point.rock, _depth)).toInt();
    }
    return depths;
  }

  void _path(List<_Point> line, List<int> depths) {
    for (final (int i, _Point point) in line.indexed) {
      _shaft(point.x.round(), point.floor, point.z.round(), depths[i], point.floor - depths[i] + 1, true);
      final _Point last = line[math.max(0, i - 1)];
      if (point.x.round() != last.x.round() && point.z.round() != last.z.round()) {
        final int corner = math.min(depths[i], depths[i - 1]);
        _shaft(last.x.round(), last.floor, point.z.round(), corner, last.floor - corner + 1, true);
      }
    }
  }

  void _fork(List<_Point> line, List<int> depths) {
    if (_unit(9) >= _style.forkChance) return;
    final int from = (line.length * (.35 + .3 * _unit(10))).floor();
    final _Point next = line[math.min(line.length - 1, from + 2)], previous = line[math.max(0, from - 2)];
    final double side = (_unit(11) < .5 ? -1 : 1) * (.6 + .45 * _unit(12));
    final double heading = math.atan2(next.z - previous.z, next.x - previous.x) + (_unit(13) < .5 ? math.pi : 0) + side;
    final List<_Point> branch = _trace(line[from], heading, (line.length * (.35 + .25 * _unit(14))).floor(), 3);
    if (branch.length * _wide < CaveCrevasses.LEAST_FORK) return;
    final List<double> left = <double>[for (int i = 0; i < branch.length; i++) 1 - (i + .5) / branch.length];
    final List<int> deep = <int>[
      for (final (int i, _Point point) in branch.indexed) (depths[from] * math.min(1, left[i] * 1.6)).round().clamp(1, point.rock),
    ];
    _path(branch, deep);
    for (final (int i, _Point point) in branch.indexed) {
      _widen(point, math.max(CaveCrevasses.TIP, .75 * _half * math.pow(left[i], .6)), deep[i]);
    }
  }

  /// The sides close in toward the bottom and the edge is ragged.
  void _widen(_Point point, double half, int deep) {
    final int extent = half.ceil() + 1;
    for (int z = point.z.round() - extent; z <= point.z.round() + extent; z++) {
      for (int x = point.x.round() - extent; x <= point.x.round() + extent; x++) {
        final double distance = math.sqrt(math.pow(x - point.x, 2) + math.pow(z - point.z, 2));
        final double edge = half + (half > 1 ? .35 * _cave._drift(x, z, 3, 7560) : 0);
        if (distance > edge) continue;
        final double out = math.max(0, distance / edge - .5) * 2;
        _shaft(x, point.floor, z, math.max(1, (deep * (1 - .45 * out * out)).round()), point.floor - deep + 1, false);
      }
    }
  }

  void _shaft(int x, int near, int z, int deep, int middle, bool path) {
    if (!_cave.space.holds(x, 0, z)) return;
    final int column = _cave._at(x, 0, z);
    final _Shaft? known = _shafts[column];
    if (known != null && known.path) return;
    final int floor = known?.floor ?? _floor(x, near, z);
    if (floor < 0 || !_ours(x, floor, z)) return;
    final int rock = _rock(x, floor, z);
    if (rock < 1) return;
    final int bottom = floor - math.min<int>(deep, rock) + 1;
    if (known == null) {
      _shafts[column] = _Shaft(floor, path, bottom, middle);
    } else {
      known.bottom = math.min(known.bottom, bottom);
      known.middle = math.min(known.middle, middle);
    }
  }

  int _floor(int x, int near, int z) {
    for (int y = near + _wide + 1; y >= near - _wide - 1; y--) {
      if (_cave._isFloor(x, y, z)) return _cave._air(x, y + 2, z) ? y : -1;
    }
    return -1;
  }

  /// How far this column opens downward with rock around and under it.
  int _rock(int x, int floor, int z) {
    int open = 0;
    while (open < _depth && _sound(x, floor, floor - open, z)) {
      open++;
    }
    int below = 0;
    while (below < CaveCrevasses.ROCK_BELOW && _cave._solid(x, floor - open - below, z)) {
      below++;
    }
    return open - (CaveCrevasses.ROCK_BELOW - below);
  }

  bool _sound(int x, int floor, int y, int z) {
    if (!_cave._solid(x, y, z)) return false;
    for (final (int side, (int dx, int dz)) in _around.indexed) {
      if (_cave._solid(x + dx, y, z + dz)) continue;
      if (!_cave._air(x + dx, y, z + dz) || side < _beside && y <= floor - CaveCrevasses.OPEN_ABOVE_FILL) return false;
    }
    return true;
  }

  void _dress() {
    final int? fluid = _style.fluid == null ? null : _cave.styles.fluid(_style.fluid, 0);
    final int filling = _cave._draw(_style.filling, _unit(15));
    int waterline = -1;
    if (fluid != null) {
      final int lowest = _shafts.values.map((_Shaft shaft) => shaft.bottom).reduce(math.min);
      final int highest = _shafts.values.map((_Shaft shaft) => shaft.floor - CaveCrevasses.OPEN_ABOVE_FILL).reduce(math.min);
      waterline = math.min(highest, lowest + filling - 1);
    }
    final Set<int> lid = _lid();
    _shafts.forEach((int column, _Shaft shaft) {
      final int x = _cave._x(column), z = _cave._z(column);
      final bool bridged = lid.contains(column);
      final int filled = fluid != null || _style.fill == null
          ? shaft.bottom - 1
          : math.min(shaft.floor - CaveCrevasses.OPEN_ABOVE_FILL, shaft.middle + filling - 1);
      final bool rubble = !bridged && !shaft.path && _style.lid != null &&
          shaft.floor - math.max(shaft.bottom, filled) >= CaveCrevasses.LEAST_DEPTH && _cave._roll(x, 0, z, 7561) < .4;
      for (int y = shaft.bottom; y <= shaft.floor; y++) {
        final int cell = _cave._at(x, y, z);
        final CavePalette? block = y == shaft.floor && bridged
            ? _style.lid
            : y <= filled
                ? _style.fill
                : rubble && y == math.max(shaft.bottom, filled + 1) ? _style.lid : null;
        if (block != null) {
          _cave._lay(block, cell, 7562);
        } else if (y <= waterline) {
          _cave._wet(cell, fluid!);
        } else {
          _cave._open(cell);
        }
      }
    });
    _shafts.forEach((int column, _Shaft shaft) {
      final int x = _cave._x(column), z = _cave._z(column);
      _wall(x, shaft.bottom - 1, z, _style.floor ?? _style.walls);
      for (final (int dx, int dz) in _around.take(_beside)) {
        final _Shaft? beside = _shafts[_cave._at(x + dx, 0, z + dz)];
        for (int y = shaft.bottom; y < shaft.floor; y++) {
          if (beside == null || y < beside.bottom - 1) _wall(x + dx, y, z + dz, _style.walls);
        }
      }
    });
    _cave._taken.addAll(<int>[
      for (final MapEntry<int, _Shaft> shaft in _shafts.entries)
        for (int y = shaft.value.bottom; y <= shaft.value.floor; y++) _cave._at(_cave._x(shaft.key), y, _cave._z(shaft.key)),
    ]);
  }

  void _wall(int x, int y, int z, CavePalette? palette) {
    if (palette != null && _cave._solid(x, y, z)) _cave._lay(palette, _cave._at(x, y, z), 7563);
  }

  /// The columns the lid still covers. Pieces without a hold on the edge fell.
  Set<int> _lid() {
    if (_style.lid == null) return const <int>{};
    final Set<int> kept = _cave._patches(_shafts.keys, _style.lidCover, 4.5, 7564);
    int beside(int column, (int, int) side) => _cave._at(_cave._x(column) + side.$1, 0, _cave._z(column) + side.$2);
    final List<int> queue = <int>[
      for (final int column in kept)
        if (_around.take(_beside).any(((int, int) side) => !_shafts.containsKey(beside(column, side)))) column,
    ];
    final Set<int> held = <int>{...queue};
    for (int head = 0; head < queue.length; head++) {
      for (final (int, int) side in _around.take(_beside)) {
        final int next = beside(queue[head], side);
        if (kept.contains(next) && held.add(next)) queue.add(next);
      }
    }
    return held;
  }
}
