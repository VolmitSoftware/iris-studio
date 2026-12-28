import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_noise.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'preview.dart' show isAir;
import 'region_grid.dart';
import 'water_config.dart' show flagOr, numberOr, objectOrEmpty;

/// The name of 3D terrain in [IrisWorld.missing].
const String shapedTerrain = 'terrain3D';

/// The solid blocks of a square of 512 blocks with their 3D terrain. Heights count from the bottom of the world.
class ShapedGround {
  static const int width = 512;

  /// How far its columns lie apart, and how many lie in a row.
  final int step, side;

  /// Where the runs of each column start in [_runs], and where those of the last one end.
  final Uint32List _starts;

  /// The lowest and the highest block of every run, in each column from the lowest run up.
  final Int32List _runs;
  ShapedGround._(this.step, this._starts, this._runs) : side = width ~/ step;

  /// How many runs lie in a column.
  int count(int column) => (_starts[column + 1] - _starts[column]) >> 1;
  int low(int column, int run) => _runs[_starts[column] + run * 2];
  int high(int column, int run) => _runs[_starts[column] + run * 2 + 1];

  /// The highest block, -1 in a column without one.
  int top(int column) => _starts[column] == _starts[column + 1] ? -1 : _runs[_starts[column + 1] - 1];

  /// The lowest and the highest block of every run in a column.
  Iterable<int> column(int column) => Int32List.sublistView(_runs, _starts[column], _starts[column + 1]);

  bool solid(int column, int y) {
    for (int at = _starts[column]; at < _starts[column + 1]; at += 2) {
      if (y < _runs[at]) return false;
      if (y <= _runs[at + 1]) return true;
    }
    return false;
  }

  /// Whether a side of a block is open. Those at the edge of the square are.
  bool open(int column, int y) {
    final int u = column % side;
    return !solid(column, y + 1) ||
        y == 0 ||
        !solid(column, y - 1) ||
        u == 0 ||
        !solid(column - 1, y) ||
        u == side - 1 ||
        !solid(column + 1, y) ||
        column < side ||
        !solid(column - side, y) ||
        column >= side * (side - 1) ||
        !solid(column + side, y);
  }

  /// The same ground, solid up to its height in [heights] wherever that is not the one in [natural] or [wet] says so.
  ShapedGround flooded(Int32List heights, Int32List natural, bool Function(int column) wet) {
    final _Runs out = _Runs(step);
    for (int column = 0; column < side * side; column++) {
      if (heights[column] != natural[column] || wet(column)) {
        out.add(0, heights[column]);
      } else {
        out.copy(this, column);
      }
      out.close();
    }
    return out.ground;
  }
}

/// Collects the runs of one column after the other.
class _Runs {
  final int _step;
  final Uint32List _starts;
  Int32List _runs;
  int _column = 0, _size = 0;
  _Runs(this._step)
      : _starts = Uint32List((ShapedGround.width ~/ _step) * (ShapedGround.width ~/ _step) + 1),
        _runs = Int32List((ShapedGround.width ~/ _step) * (ShapedGround.width ~/ _step) * 3);

  void add(int low, int high) {
    if (_size + 2 > _runs.length) _runs = Int32List(_runs.length * 2)..setAll(0, _runs);
    _runs[_size++] = low;
    _runs[_size++] = high;
  }

  void copy(ShapedGround ground, int column) {
    for (int run = 0; run < ground.count(column); run++) {
      add(ground.low(column, run), ground.high(column, run));
    }
  }

  void close() => _starts[++_column] = _size;

  ShapedGround get ground => ShapedGround._(_step, _starts, Int32List.sublistView(_runs, 0, _size));
}

/// The ground of a square as Iris gives it, row by row, so that a first look at it is no lost work.
class SolidRows {
  final IrisWorld _world;
  final int _x, _z, _together;
  final List<Int32List?> _rows = List<Int32List?>.filled(ShapedGround.width, null);

  /// The square with its corner at the block [_x], [_z]. [_together] are the rows worth asking for at once.
  SolidRows(this._world, this._x, this._z, this._together);

  /// Its columns [step] blocks apart. Null once [active] is false.
  Future<ShapedGround?> every(int step, bool Function() active) async {
    // A process shares the rows of one request between its threads.
    final int stride = _together > 4 ? 1 : step;
    final int side = ShapedGround.width ~/ stride, piece = stride == 1 ? math.max(4, _together) : 1;
    final bool done = await inPieces(0, side, piece, active, (int from, int to) {
      for (int row = from; row < to; row++) {
        if (_rows[row * stride] != null) continue;
        int end = row + 1;
        while (end < to && _rows[end * stride] == null) {
          end++;
        }
        _read(row * stride, stride == 1 ? end - row : 1);
        if (stride == 1) row = end - 1;
      }
    });
    if (!done) return null;
    final _Runs out = _Runs(step);
    for (int row = 0; row < ShapedGround.width; row += step) {
      final Int32List numbers = _rows[row]!;
      for (int u = 0, at = 0; u < ShapedGround.width; u++) {
        final int count = numbers[at++];
        if (u % step == 0) {
          for (int run = 0; run < count; run++) {
            out.add(numbers[at + run * 2], numbers[at + run * 2 + 1]);
          }
          out.close();
        }
        at += count * 2;
      }
    }
    return out.ground;
  }

  void _read(int from, int count) {
    final Int32List numbers = _world.solids(_x, _z + from, ShapedGround.width, count);
    for (int row = 0, at = 0; row < count; row++) {
      final int start = at;
      for (int u = 0; u < ShapedGround.width; u++) {
        at += 1 + numbers[at] * 2;
      }
      _rows[from + row] = count == 1 ? numbers : numbers.sublist(start, at);
    }
  }
}

/// The square with land nearest to [x], [z], which can be that one. 3D terrain leaves the rest of a world of islands
/// empty down to its lowest blocks. Null once [active] is false.
Future<(int, int)?> squareWithLand(IrisWorld world, RegionGrid grid, int x, int z, bool Function() active) async {
  const int far = 4, across = 4, apart = ShapedGround.width ~/ across, enough = across;
  (int, int) best = (x, z);
  int most = 0;
  for (int ring = 0; ring <= far && most < enough; ring++) {
    final List<(int, int)> squares = <(int, int)>[
      for (int v = -ring; v <= ring; v++)
        for (int u = -ring; u <= ring; u++)
          if (math.max(u.abs(), v.abs()) == ring) (u, v),
    ]..sort(((int, int) a, (int, int) b) => a.$1 * a.$1 + a.$2 * a.$2 - b.$1 * b.$1 - b.$2 * b.$2);
    final bool done = await inPieces(0, squares.length, 1, active, (int from, int _) {
      final int u = x + squares[from].$1, v = z + squares[from].$2;
      final int west = grid.chunk(u) * 16 + apart ~/ 2, north = grid.chunk(v) * 16 + apart ~/ 2;
      final List<int> tops = <int>[];
      int land = 0;
      for (int i = 0; i < across * across; i++) {
        final Int32List runs = world.solids(west + i % across * apart, north + i ~/ across * apart, 1, 1);
        runs[0] > 1 ? land++ : tops.add(runs[0] == 0 ? -1 : runs[2]);
      }
      if (tops.isNotEmpty) {
        final int lowest = tops.reduce(math.min);
        land += tops.where((int top) => top > lowest).length;
      }
      if (land > most) (best, most) = ((u, v), land);
    });
    if (!done) return null;
  }
  return best;
}

/// The ores of a column that lie on the surface, the first ones before the others.
class _OreList {
  final IrisOres _places;
  final List<int> _palettes;

  /// Where the ores lie that are air, and where the others do.
  final (int, int) air, blocks;
  const _OreList(this._places, this._palettes, this.air, this.blocks);
}

/// Shaped ground with the ores on its surface.
class ShapedLand {
  static const int _rowsTogether = 8;
  final ShapedGround ground;

  /// The palettes of [ores].
  final List<Json> palettes;

  /// The ores on open sides by their column: `height << 16 | palette`, from the lowest up.
  final Map<int, List<int>> ores;

  /// The highest block of every column before ores took it.
  final Int32List _tops;
  const ShapedLand._(this.ground, this.palettes, this.ores, this._tops);

  /// Whether a column only ends below [level] because of its ores. Such a hole stays without water.
  bool drained(int column, int level) => ground.top(column) < level && _tops[column] >= level;

  /// Ores that are air leave holes in [ground]. [biome] and [region] have the documents of a column, one for each
  /// number of [area]. Null once [active] is false.
  static Future<ShapedLand?> of(
    ShapedGround ground,
    PackNoise noise,
    Pack pack,
    int seed,
    int x,
    int z,
    bool Function() active, {
    required int Function(int column) area,
    required List<Json> Function(int area) documents,
  }) async {
    final int side = ground.side;
    final List<Json> palettes = <Json>[];
    final Map<int, _OreList?> lists = <int, _OreList?>{};
    _OreList? of(int column) {
      final int id = area(column);
      return lists.containsKey(id) ? lists[id] : lists[id] = _list(noise, pack, seed, documents(id), palettes);
    }

    // Asks for the blocks of some rows that lie between two heights, one list after the other.
    void ask(ShapedGround land, int from, int to, (int, int) Function(_OreList list) range, bool Function(int column, int y) wanted,
        void Function(int column, int y, int palette) found) {
      final Map<_OreList, List<int>> asked = <_OreList, List<int>>{};
      for (int column = from * side; column < to * side; column++) {
        final _OreList? list = of(column);
        if (list == null) continue;
        final (int least, int most) = range(list);
        final List<int> blocks = asked[list] ??= <int>[];
        for (int run = 0; run < land.count(column); run++) {
          final int end = math.min(most, land.high(column, run));
          for (int y = math.max(least, land.low(column, run)); y <= end; y++) {
            if (!wanted(column, y)) continue;
            blocks
              ..add(column)
              ..add(y);
          }
        }
      }
      asked.forEach((_OreList list, List<int> blocks) {
        if (blocks.isEmpty) return;
        final Int32List places = Int32List(blocks.length ~/ 2 * 3);
        for (int i = 0, at = 0; i < blocks.length; i += 2) {
          places[at++] = x + blocks[i] % side * ground.step;
          places[at++] = z + blocks[i] ~/ side * ground.step;
          places[at++] = blocks[i + 1];
        }
        final Int32List ores = list._places.read(places);
        for (int i = 0; i < ores.length; i++) {
          if (ores[i] >= 0) found(blocks[i * 2], blocks[i * 2 + 1], list._palettes[ores[i]]);
        }
      });
    }

    final _Runs left = _Runs(ground.step);
    final bool holed = await inPieces(0, side, _rowsTogether, active, (int from, int to) {
      final Map<int, List<int>> holes = <int, List<int>>{};
      ask(ground, from, to, (_OreList list) => list.air, (int _, int _) => true, (int column, int y, int palette) {
        if (palette < 0) (holes[column] ??= <int>[]).add(y);
      });
      for (int column = from * side; column < to * side; column++) {
        final List<int>? gone = holes[column];
        if (gone == null) {
          left.copy(ground, column);
        } else {
          int next = 0;
          for (int run = 0; run < ground.count(column); run++) {
            int low = ground.low(column, run);
            final int high = ground.high(column, run);
            for (; next < gone.length && gone[next] <= high; next++) {
              if (gone[next] > low) left.add(low, gone[next] - 1);
              low = gone[next] + 1;
            }
            if (low <= high) left.add(low, high);
          }
        }
        left.close();
      }
    });
    if (!holed) return null;
    final ShapedGround solid = left.ground;
    final Map<int, List<int>> ores = <int, List<int>>{};
    final bool laid = await inPieces(0, side, _rowsTogether, active, (int from, int to) {
      ask(solid, from, to, (_OreList list) => list.blocks, solid.open, (int column, int y, int palette) {
        if (palette >= 0) (ores[column] ??= <int>[]).add(y << 16 | palette);
      });
    });
    if (!laid) return null;
    return ShapedLand._(solid, palettes, ores, Int32List.fromList(<int>[for (int column = 0; column < side * side; column++) ground.top(column)]));
  }

  static const (int, int) _nowhere = (0, -1);

  /// Null without ores on the surface.
  static _OreList? _list(PackNoise noise, Pack pack, int seed, List<Json> documents, List<Json> palettes) {
    final List<Json> rows = <Json>[];
    final List<int> places = <int>[];
    (int, int) air = _nowhere, blocks = _nowhere;
    for (final Json document in documents) {
      if (document['ores'] case final List<dynamic> list) {
        for (final Object? item in list) {
          final Json? row = resolveMaterial(pack, item);
          final Json? palette = resolveMaterial(pack, row?['palette']);
          if (row == null || palette == null || !flagOr(row['generateSurface'], IrisOreGenerator.generateSurface)) continue;
          final List<String> names = <String>[
            if (palette['palette'] case final List<dynamic> entries)
              for (final Object? entry in entries)
                if (resolveMaterial(pack, entry) case final Json block) resolveBlock(pack, blockWithState(block)).key,
          ];
          if (names.isEmpty) continue;
          final Json range = objectOrEmpty(row['range']);
          final int low = numberOr(range['min'], IrisOreGenerator.range['min'] as num).floor();
          final int high = numberOr(range['max'], IrisOreGenerator.range['max'] as num).ceil();
          (int, int) grown((int, int) span) => span == _nowhere ? (low, high) : (math.min(span.$1, low), math.max(span.$2, high));
          rows.add(row);
          if (names.every(isAir)) {
            air = grown(air);
            places.add(-1);
          } else {
            blocks = grown(blocks);
            places.add(palettes.length);
            palettes.add(palette);
          }
        }
      }
    }
    if (rows.isEmpty) return null;
    try {
      return _OreList(noise.ores(pack, rows, seed), places, air, blocks);
    } on NoiseProblem {
      // Such as an image map, which only a server has.
      return null;
    }
  }
}
