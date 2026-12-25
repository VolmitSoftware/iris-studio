/// A long cut in the ground, built as Minecraft builds it.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

typedef _Column = ({int top, String ground, int depth});

bool buildCrevasse(ShapeRun run, Json config, int x, int y, int z) => _Crevasse(run, config).build(x, y, z);

class _Crevasse {
  final ShapeRun run;
  final Json config;
  final Map<(int, int), _Column> _columns = <(int, int), _Column>{};
  _Crevasse(this.run, this.config);

  double _value(String key) => numberOf(config[key]);
  int _whole(String key) => wholeOf(config[key]);

  int? _surface(int x, int y, int z, int range) {
    int at = y + range ~/ 2;
    final int least = at - range;
    bool free = isAir(run.at(x, at + 1, z));
    for (; at >= least; at--) {
      if (free && run.test(config['carvable_blocks'], x, at, z)) return at;
      free = isAir(run.at(x, at, z));
    }
    return null;
  }

  void _branch(int x, int y, int z, int length, int depth, double yaw) {
    double px = x.toDouble(), pz = z.toDouble(), turn = 0;
    int before = y;
    for (int step = 0; step < length; step++) {
      px += math.cos(yaw);
      pz += math.sin(yaw);
      turn = turn * 0.5 + run.random.nextGaussian() * run.unit * _value('twistiness');
      yaw += turn * _value('turn_factor');
      final int bx = px.floor(), bz = pz.floor();
      final int? surface = _surface(bx, before, bz, _whole('cursor_surface_search_range'));
      if (surface == null) continue;
      final double taper = 1 - step / length * _value('tapering'), radius = math.max(_value('max_width') * 0.5 * taper, 0.5);
      final int most = math.max((depth * taper).toInt(), 1), wide = radius.ceil();
      for (int cx = bx - wide; cx <= bx + wide; cx++) {
        for (int cz = bz - wide; cz <= bz + wide; cz++) {
          if ((cx - bx) * (cx - bx) + (cz - bz) * (cz - bz) > radius * radius || _columns.containsKey((cx, cz))) continue;
          final int? top = _surface(cx, surface, cz, _whole('column_surface_search_range'));
          if (top == null) continue;
          int down = 1;
          while (down < most && run.test(config['carvable_blocks'], cx, top - down, cz)) {
            down++;
          }
          _columns[(cx, cz)] = (top: top, ground: run.at(cx, top, cz), depth: down - 1);
        }
      }
      before = surface;
    }
  }

  bool _steep((int, int) at) => sides.any((Spot side) {
    final _Column? beside = _columns[(at.$1 + side.$1, at.$2 + side.$3)];
    return beside != null && (beside.top - _columns[at]!.top).abs() > 1;
  });

  bool build(int x, int y, int z) {
    final int depth = run.roll(config['carve_depth']);
    final double yaw = run.unit * math.pi * 2;
    final int filled = run.roll(config['fill_depth']);
    for (int way = 0; way < 2; way++) {
      _branch(x, y, z, _whole('max_length') ~/ 2, depth, yaw + way * math.pi);
    }
    // Only what hangs together with the middle stays.
    if (!_columns.containsKey((x, z)) || _steep((x, z))) return false;
    final Set<(int, int)> joined = <(int, int)>{(x, z)};
    final List<(int, int)> open = <(int, int)>[(x, z)];
    for (int i = 0; i < open.length; i++) {
      for (final Spot side in sides) {
        final (int, int) next = (open[i].$1 + side.$1, open[i].$2 + side.$3);
        if (_columns.containsKey(next) && !joined.contains(next) && !_steep(next)) {
          joined.add(next);
          open.add(next);
        }
      }
    }
    _columns.removeWhere(((int, int) at, _) => !joined.contains(at));
    if (_columns.length < _whole('min_footprint')) return false;
    final int fluid = math.min(y - filled, _columns.values.map((_Column column) => column.top).reduce(math.min) - 1);
    final List<(int, int)> order = _columns.keys.toList()
      ..sort(((int, int) a, (int, int) b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
    for (final (int, int) at in order) {
      _carve(at.$1, at.$2, _columns[at]!, fluid);
    }
    return true;
  }

  void _carve(int x, int z, _Column column, int fluid) {
    final int bottom = column.top - column.depth;
    bool any = false;
    void seal(int x, int y, int z, String placed) {
      if (!run.test(config['acceptable_barrier'], x, y, z) && idOf(run.at(x, y, z)) != idOf(placed)) run.put(x, y, z, column.ground);
    }

    for (int y = column.top; y >= bottom; y--) {
      final String? inside = y <= fluid ? run.pick(config['fill_block'], x, y, z) : null;
      if (inside == null && sides.any((Spot side) => isFluid(run.at(x + side.$1, y, z + side.$3)))) break;
      final String placed = inside ?? air;
      for (final Spot side in sides) {
        final _Column? beside = _columns[(x + side.$1, z + side.$3)];
        if (beside == null || y > beside.top || y < beside.top - beside.depth) seal(x + side.$1, y, z + side.$3, placed);
      }
      inside == null || isAir(inside) ? run.world.carve(x, y, z) : run.put(x, y, z, inside);
      if (inside != null && y == bottom) seal(x, y - 1, z, placed);
      any = true;
    }
    final String? top = any ? run.pick(config['surface_block'], x, column.top, z) : null;
    if (top != null) isAir(top) ? run.world.carve(x, column.top, z) : run.put(x, column.top, z, top);
  }
}
