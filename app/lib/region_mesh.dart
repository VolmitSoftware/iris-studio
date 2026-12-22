import 'dart:math' as math;
import 'dart:typed_data';

/// How a palette entry closes its cell. Waterlogged shapes always return a
/// color from the ray caster, so they occlude like a cube of water.
abstract final class CellKind {
  static const int air = 0, solid = 1, cutout = 2, plant = 3;
}

/// Bucket order inside one face direction. The flat overview draws plants as
/// cubes and skips [inner], the textured view skips [plantCube]. Both stay
/// one contiguous range, and only cutouts need a discarding shader. [stacked]
/// faces lie inside one run of leaves. The orbit ray crosses a run in one
/// step and never shows them, the walking ray visits each cell.
abstract final class FaceBucket {
  static const int plantCube = 0, opaque = 1, cutout = 2, inner = 3, stacked = 4, count = 5;
}

/// Quads of one square of columns, 8 bytes each.
///
/// word 0: x 6 bits, z 6 bits, y 12 bits (the owner cell, local to the section)
/// word 1: look 16 bits, across - 1 5 bits, down - 1 6 bits, side 3 bits
///
/// Sheets of a block model keep the cell in word 0 and the row of the plane
/// table in word 1.
class SectionMesh {
  final Uint32List quads;

  /// Starts of the 30 face ranges, then sheets of dry and wet shapes, the same
  /// for sheets that only show once a cut removes a neighbor, then the end.
  final Int32List ranges;
  const SectionMesh(this.quads, this.ranges);

  static const int shapes = 30, wetShapes = 31, buried = 32, wetBuried = 33, end = 34;
  static int range(int side, int bucket) => side * FaceBucket.count + bucket;
  int get length => ranges[end];
}

/// Look numbers of one side of the cut box, across then down.
class CutImage {
  final int side, at, width, height;
  final Uint16List looks;
  const CutImage(this.side, this.at, this.width, this.height, this.looks);
}

/// The faces an uncut region can show from above, or the remaining ones that
/// a cut, the walking camera or a view from below also needs.
enum MeshPart { lit, dark }

/// Vertical runs with their addressing. Plain typed data, so a worker can
/// hold the same thing.
class MeshColumns {
  final int width, height, chunks;
  final Uint32List runs, offsets;
  final Uint32List? chunkColumns;

  /// Objects list only occupied columns. Index zero is empty.
  final Map<int, int>? sparse;
  const MeshColumns(this.width, this.height, this.chunks, this.runs, this.offsets, {this.chunkColumns, this.sparse});

  int column(int u, int v) {
    if (sparse case final Map<int, int> columns?) return columns[u * width + v] ?? 0;
    final int chunk = (u >> 4) * chunks + (v >> 4);
    return (chunkColumns?[chunk] ?? (chunk << 8)) + ((u & 15) << 4) + (v & 15);
  }
}

/// What the mesher has to know about each palette entry.
class MeshTables {
  /// Indexed by palette id, with an air entry after the last.
  final Uint8List kinds;
  final Uint16List looks;

  /// 1 where the block covers only part of its top from a distance.
  final Uint8List thin;
  final Int32List shapeStart;

  /// The side that hides a plane when its neighbor is a full block, or 6.
  final Uint8List planeSides;

  /// Free look numbers start here.
  final int count;
  final bool wetShapes;
  const MeshTables(this.kinds, this.looks, this.thin, this.shapeStart, this.planeSides, this.count, this.wetShapes);
}

/// Who adds looks to the shared table. Each numbers its own third.
enum BlendLane { whole, half, page }

/// Thin cover shows the block below it from a distance. Pairs are few, so each
/// gets its own look instead of a second lookup per pixel.
class CoverBlends {
  final Map<int, int> _numbers = <int, int>{};
  final List<int> _fresh = <int>[];
  int _next;
  CoverBlends(int count, BlendLane lane) : _next = count + lane.index;

  int of(int look, int below) => _numbers.putIfAbsent(look << 16 | below, () {
    final int number = _next;
    _next += BlendLane.values.length;
    _fresh..add(number)..add(look << 16 | below);
    return number;
  });

  /// Number and cover << 16 | ground of each pair since the last call.
  Uint32List take() {
    final Uint32List pairs = Uint32List.fromList(_fresh);
    _fresh.clear();
    return pairs;
  }
}

/// Reads only the vertical runs, so buried rock costs one comparison per
/// interval and the world height does not matter.
class RegionMesher {
  final MeshColumns area;
  final MeshTables tables;
  final CoverBlends blends;
  static const int size = 64;
  RegionMesher(this.area, this.tables, this.blends);

  int get across => (area.width + size - 1) ~/ size;
  static const int _edge = size + 2;
  final Int32List _starts = Int32List(_edge * _edge), _ends = Int32List(_edge * _edge), _from = Int32List(_edge * _edge);
  final List<_Quads> _out = List<_Quads>.generate(SectionMesh.end, (_) => _Quads());
  late final _Strips _forward = _Strips(area.height), _back = _Strips(area.height);
  late final _Reach _reach = _Reach(area, tables);

  // The bucket + 1 a face goes to: owner kind * 4 + the kind it looks at.
  static final Uint8List _exposed = Uint8List.fromList(<int>[
    0, 0, 0, 0,
    2, 0, 2, 2,
    3, 0, 4, 3,
    1, 0, 0, 0,
  ]);

  SectionMesh build(int sectionX, int sectionZ, MeshPart part) {
    for (final _Quads q in _out) {
      q.length = 0;
    }
    final int x0 = sectionX * size, z0 = sectionZ * size, n = area.width;
    final Uint16List lit = _reach.lit;
    final bool dark = part == MeshPart.dark;
    for (int u = -1; u <= size; u++) {
      for (int v = -1; v <= size; v++) {
        final int x = x0 + u, z = z0 + v, i = (u + 1) * _edge + v + 1;
        if (x < 0 || z < 0 || x >= n || z >= n) {
          _starts[i] = _ends[i] = -1;
          continue;
        }
        final int column = area.column(x, z);
        _starts[i] = area.offsets[column];
        _ends[i] = area.offsets[column + 1];
        _from[i] = dark ? _starts[i] : _reach.lowest[column];
      }
    }
    _walls(x0, z0, true, lit, dark);
    _walls(x0, z0, false, lit, dark);
    _levels(x0, z0, lit, dark);
    final Int32List ranges = Int32List(SectionMesh.end + 1);
    int total = 0;
    for (int i = 0; i < SectionMesh.end; i++) {
      ranges[i] = total;
      total += _out[i].length >> 1;
    }
    ranges[SectionMesh.end] = total;
    final Uint32List quads = Uint32List(total * 2);
    for (int i = 0; i < SectionMesh.end; i++) {
      quads.setRange(ranges[i] * 2, ranges[i] * 2 + _out[i].length, _out[i].data);
    }
    return SectionMesh(quads, ranges);
  }

  void _walls(int x0, int z0, bool east, Uint16List lit, bool dark) {
    final int height = area.height;
    final Uint32List runs = area.runs;
    final Uint8List kinds = tables.kinds, exposed = _exposed;
    final Uint16List looks = tables.looks;
    final int step = east ? _edge : 1;
    final _Strips ahead = _forward, behind = _back;
    ahead.begin(east ? 2 : 4, _out);
    behind.begin(east ? 3 : 5, _out);
    for (int plane = 0; plane <= size; plane++) {
      ahead.start(plane - 1);
      behind.start(plane);
      final bool first = plane > 0, second = plane < size;
      for (int along = 0; along < size; along++) {
        final int a = east ? plane * _edge + along + 1 : (along + 1) * _edge + plane;
        final int b = a + step;
        int i = _starts[a], j = _starts[b];
        // The outer faces of a region come from the cut images.
        if (i < 0 || j < 0) {
          ahead.next(along);
          behind.next(along);
          continue;
        }
        final int iEnd = _ends[a], jEnd = _ends[b];
        // Both walks start at the lower one of their first runs.
        int y = 0;
        if (!dark) {
          final int from = _from[a], other = _from[b];
          if (from == iEnd && other == jEnd) {
            ahead.next(along);
            behind.next(along);
            continue;
          }
          final int high = from == iEnd ? height : runs[from] & 65535, low = other == jEnd ? height : runs[other] & 65535;
          y = high < low ? high : low;
          i = _at(from, i, iEnd, y);
          j = _at(other, j, jEnd, y);
        }
        int left = runs[i] >>> 16, right = runs[j] >>> 16;
        int iNext = i + 1 < iEnd ? runs[i + 1] & 65535 : height;
        int jNext = j + 1 < jEnd ? runs[j + 1] & 65535 : height;
        while (true) {
          final int p = kinds[left], q = kinds[right];
          final int top = iNext < jNext ? iNext : jNext;
          if (p != q || p > 1) {
            if (first) {
              final int e = exposed[p * 4 + q], light = lit[j];
              final int low = dark && light > y ? light : y, high = !dark && light < top ? light : top;
              if (e != 0 && high > low) ahead.add(low, high, looks[left] | (e - 1) << 16);
            }
            if (second) {
              final int e = exposed[q * 4 + p], light = lit[i];
              final int low = dark && light > y ? light : y, high = !dark && light < top ? light : top;
              if (e != 0 && high > low) behind.add(low, high, looks[right] | (e - 1) << 16);
            }
          }
          if (top >= height) break;
          y = top;
          if (iNext == top) {
            i++;
            left = runs[i] >>> 16;
            iNext = i + 1 < iEnd ? runs[i + 1] & 65535 : height;
          }
          if (jNext == top) {
            j++;
            right = runs[j] >>> 16;
            jNext = j + 1 < jEnd ? runs[j + 1] & 65535 : height;
          }
        }
        ahead.next(along);
        behind.next(along);
      }
      ahead.finish(size);
      behind.finish(size);
    }
  }

  /// The run that holds level [y], searched downwards from [run].
  int _at(int run, int start, int end, int y) {
    final Uint32List runs = area.runs;
    int k = run < end ? run : end - 1;
    while (k > start && (runs[k] & 65535) > y) {
      k--;
    }
    return k;
  }

  void _levels(int x0, int z0, Uint16List lit, bool dark) {
    final Uint32List runs = area.runs;
    final Uint8List kinds = tables.kinds, exposed = _exposed, thin = tables.thin;
    final Uint16List looks = tables.looks;
    final bool wet = tables.wetShapes;
    final _Strips up = _forward, down = _back;
    up.begin(0, _out);
    down.begin(1, _out);
    for (int u = 0; u < size; u++) {
      up.start(u);
      down.start(u);
      for (int v = 0; v < size; v++) {
        final int c = (u + 1) * _edge + v + 1;
        final int start = _starts[c], end = _ends[c], from = _from[c];
        if (start < 0 || from == end) {
          up.next(v);
          down.next(v);
          continue;
        }
        int below = runs[from > start ? from - 1 : start], lower = kinds[below >>> 16];
        // Holes show the next leaf of the same run.
        void inside(int run) {
          final int entry = runs[run], look = looks[entry >>> 16] | FaceBucket.stacked << 16;
          final int top = run + 1 < end ? runs[run + 1] & 65535 : area.height;
          for (int y = (entry & 65535) + 1; y < top; y++) {
            if (lit[run] > y != dark) up.add(y - 1, y, look);
            if (dark) down.add(y, y + 1, look);
          }
        }

        if (from == start) {
          if (lower == CellKind.cutout) inside(start);
          if (lower == CellKind.plant || lower == CellKind.solid && wet) {
            _sheets(x0 + u, z0 + v, c, start, end, lit, dark);
          }
        }
        for (int k = from > start ? from : start + 1; k < end; k++) {
          final int entry = runs[k], upper = kinds[entry >>> 16];
          if (upper == CellKind.plant || upper == CellKind.solid && wet) {
            _sheets(x0 + u, z0 + v, c, k, end, lit, dark);
          }
          if (lower != upper || lower > 1) {
            final int y = entry & 65535;
            final int e = exposed[lower * 4 + upper];
            if (e != 0 && lit[k] > y != dark) {
              final int id = below >>> 16;
              int look = looks[id];
              // Only one-block cover blends with the ground.
              if (thin[id] != 0 && k - 1 > start && (below & 65535) == y - 1) {
                final int ground = looks[runs[k - 2] >>> 16];
                if (ground != 0) look = blends.of(look, ground);
              }
              up.add(y - 1, y, look | (e - 1) << 16);
            }
            final int f = exposed[upper * 4 + lower];
            if (f != 0 && dark) down.add(y, y + 1, looks[entry >>> 16] | (f - 1) << 16);
          }
          if (upper == CellKind.cutout) inside(k);
          below = entry;
          lower = upper;
        }
        up.next(v);
        down.next(v);
      }
      up.finish(size);
      down.finish(size);
    }
  }

  bool _blocked(int column, int y) {
    int lo = _starts[column];
    if (lo < 0) return false;
    int hi = _ends[column];
    final Uint32List runs = area.runs;
    while (hi - lo > 1) {
      final int mid = (hi + lo) >> 1;
      if ((runs[mid] & 65535) > y) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return tables.kinds[runs[lo] >>> 16] == CellKind.solid;
  }

  void _sheets(int x, int z, int column, int run, int end, Uint16List lit, bool dark) {
    final Uint32List runs = area.runs;
    final Uint8List kinds = tables.kinds;
    final int id = runs[run] >>> 16;
    final int from = tables.shapeStart[id], to = tables.shapeStart[id + 1];
    if (from == to) return;
    final int lo = runs[run] & 65535;
    final int hi = run + 1 < end ? runs[run + 1] & 65535 : area.height;
    final bool wet = kinds[id] == CellKind.solid;
    for (int y = lo; y < hi; y++) {
      int hidden = 64;
      if (y > lo ? wet : y > 0 && kinds[runs[run - 1] >>> 16] == CellKind.solid) hidden |= 2;
      if (y < hi - 1 ? wet : run + 1 < end && kinds[runs[run + 1] >>> 16] == CellKind.solid) hidden |= 1;
      if (_blocked(column + _edge, y)) hidden |= 4;
      if (_blocked(column - _edge, y)) hidden |= 8;
      if (_blocked(column + 1, y)) hidden |= 16;
      if (_blocked(column - 1, y)) hidden |= 32;
      final int word = x & 63 | (z & 63) << 6 | y << 12;
      // Submerged cells are never swept, so their sheets count as lit.
      final bool light = wet || y < lit[run];
      for (int p = from; p < to; p++) {
        final int side = tables.planeSides[p];
        final bool covered = hidden == 127 || side < 6 && hidden & (1 << side) != 0;
        if ((light && !covered) == dark) continue;
        _out[(covered ? SectionMesh.buried : SectionMesh.shapes) + (wet ? 1 : 0)].add(word, p);
      }
    }
  }

  /// The last horizontal cut, and the levels where each column keeps its look.
  /// A dragged cut moves a few blocks, so most columns stay as they are.
  Uint16List? _plane;
  late final Uint32List _cursor = Uint32List.fromList(Uint32List.sublistView(area.offsets, 0, area.offsets.length - 1));
  late final Uint16List _low = Uint16List(_cursor.length), _high = Uint16List(_cursor.length);

  Uint16List _floor(int at) {
    final int n = area.width, height = area.height;
    final Uint16List out = _plane ??= Uint16List(n * n), low = _low, high = _high;
    int cell(int column) {
      final Uint32List runs = area.runs, offsets = area.offsets;
      final int start = offsets[column], end = offsets[column + 1];
      int k = _cursor[column];
      while (k > start && (runs[k] & 65535) > at) {
        k--;
      }
      while (k + 1 < end && (runs[k + 1] & 65535) <= at) {
        k++;
      }
      _cursor[column] = k;
      final int entry = runs[k], id = entry >>> 16, look = tables.looks[id];
      low[column] = entry & 65535;
      high[column] = k + 1 < end ? runs[k + 1] & 65535 : height;
      if (tables.thin[id] == 0 || k == start) return look;
      if ((entry & 65535) != at) {
        low[column]++;
        return look;
      }
      high[column] = at + 1;
      final int ground = tables.looks[runs[k - 1] >>> 16];
      return ground == 0 ? look : blends.of(look, ground);
    }

    if (area.sparse case final Map<int, int> columns?) {
      columns.forEach((int key, int column) => out[key % n * n + key ~/ n] = cell(column));
      return out;
    }
    for (int cx = 0; cx < area.chunks; cx++) {
      for (int cz = 0; cz < area.chunks; cz++) {
        final int base = area.column(cx << 4, cz << 4);
        for (int i = 0; i < 256; i++) {
          final int column = base + i;
          if (at >= low[column] && at < high[column]) continue;
          out[((cz << 4) + (i & 15)) * n + (cx << 4) + (i >> 4)] = cell(column);
        }
      }
    }
    return out;
  }

  /// The first level with nothing but air from there on.
  late final int _sky = () {
    final Uint32List runs = area.runs, offsets = area.offsets;
    int top = 0;
    for (int i = 1; i < offsets.length; i++) {
      final int last = runs[offsets[i] - 1];
      if (tables.looks[last >>> 16] != 0) return area.height;
      if (last & 0xffff > top) top = last & 0xffff;
    }
    return top;
  }();

  /// Looks of the cells just inside one side of the box, or null where all of
  /// them are air. The image of a horizontal side is reused by the next call.
  CutImage? cut(int side, int at) {
    final int n = area.width, height = area.height;
    final Uint32List runs = area.runs, offsets = area.offsets;
    final Uint16List looks = tables.looks;
    if (side < 2) return at >= _sky ? null : CutImage(side, at, n, n, _floor(at));
    final Uint16List out = Uint16List(n * height);
    for (int i = 0; i < n; i++) {
      final int column = side < 4 ? area.column(at, i) : area.column(i, at);
      int top = height;
      for (int k = offsets[column + 1] - 1; k >= offsets[column]; k--) {
        final int low = runs[k] & 65535, look = looks[runs[k] >>> 16];
        if (look != 0) {
          for (int y = low, p = low * n + i; y < top; y++, p += n) {
            out[p] = look;
          }
        }
        top = low;
      }
    }
    return CutImage(side, at, n, height, out);
  }

  /// Two blocks per cell along each axis, for a slow GPU while the overview
  /// turns. A cell is filled when at least half of its blocks are. Plants count,
  /// since the overview draws them as cubes. Small volumes end in empty columns,
  /// because the result is stored in whole chunks.
  RegionMesher halved() {
    final int chunks = (area.width + 31) >> 5, n = chunks * 16, height = (area.height + 1) ~/ 2;
    final Uint32List offsets = Uint32List(n * n + 1), source = area.runs;
    final Uint8List kinds = tables.kinds;
    final int air = kinds.length - 1;
    Uint32List out = Uint32List(n * n * 8);
    int length = 0;
    final Int32List at = Int32List(4), stop = Int32List(4), next = Int32List(4), id = Int32List(4);
    for (int i = 0; i < n * n; i++) {
      final int chunk = i >> 8;
      final int x = (chunk ~/ chunks * 16 + ((i >> 4) & 15)) * 2, z = (chunk % chunks * 16 + (i & 15)) * 2;
      for (int c = 0; c < 4; c++) {
        final int u = x + (c >> 1), v = z + (c & 1);
        if (u >= area.width || v >= area.width) {
          at[c] = stop[c] = 0;
          id[c] = air;
          next[c] = area.height;
          continue;
        }
        final int column = area.column(u, v);
        at[c] = area.offsets[column];
        stop[c] = area.offsets[column + 1];
        id[c] = source[at[c]] >>> 16;
        next[c] = at[c] + 1 < stop[c] ? source[at[c] + 1] & 65535 : area.height;
      }
      offsets[i] = length;
      if (length + height > out.length) out = Uint32List(out.length * 2)..setAll(0, out);
      int last = -1;
      for (int y = 0; y < height;) {
        int filled = 0, best = 0, change = area.height;
        for (int level = 0; level < 2; level++) {
          for (int c = 0; c < 4; c++) {
            while (next[c] <= y * 2 + level && at[c] + 1 < stop[c]) {
              at[c]++;
              id[c] = source[at[c]] >>> 16;
              next[c] = at[c] + 1 < stop[c] ? source[at[c] + 1] & 65535 : area.height;
              // An odd boundary leaves this cell mixed and the next one not.
              if (level == 1) change = 0;
            }
            if (kinds[id[c]] != CellKind.air) {
              filled++;
              best = id[c];
            }
            if (level == 1 && next[c] < change) change = next[c];
          }
        }
        final int entry = filled >= 4 ? best : air;
        if (entry != last) out[length++] = entry << 16 | y;
        last = entry;
        // Skip ahead while no column changes.
        y = math.max(y + 1, change >> 1);
      }
    }
    offsets[n * n] = length;
    return RegionMesher(MeshColumns(n, height, chunks, Uint32List.sublistView(out, 0, length), offsets), tables, blends);
  }
}

/// Cells an orthographic ray can enter from above without crossing a full
/// block, for every yaw. The sides of the region are open.
///
/// A ray only ever steps one way along each axis, so one sweep per quadrant
/// settles it. Inside an open interval everything below the first lit cell is
/// lit as well, which leaves one height per run.
class _Reach {
  final MeshColumns area;
  final MeshTables tables;

  /// Exclusive top of the lit part of each run. Zero is dark.
  late final Uint16List lit = Uint16List(area.runs.length);

  /// The first run of each column that the lit part of the mesh has to visit,
  /// or the end of the column.
  late final Uint32List lowest = Uint32List.fromList(Uint32List.sublistView(area.offsets, 1));

  _Reach(this.area, this.tables) {
    for (int quadrant = 0; quadrant < 4; quadrant++) {
      _sweep(quadrant & 1 == 0 ? 1 : -1, quadrant & 2 == 0 ? 1 : -1);
    }
    if (tables.wetShapes) _submerged();
  }

  /// Sheets under water are lit without a sweep.
  void _submerged() {
    final Uint32List runs = area.runs, offsets = area.offsets;
    final Uint8List wet = Uint8List(tables.kinds.length);
    for (int id = 0; id < wet.length; id++) {
      if (tables.kinds[id] == CellKind.solid && tables.shapeStart[id] != tables.shapeStart[id + 1]) wet[id] = 1;
    }
    for (int column = 0; column < lowest.length; column++) {
      for (int k = offsets[column]; k < lowest[column]; k++) {
        if (wet[runs[k] >>> 16] != 0) lowest[column] = k;
      }
    }
  }

  void _sweep(int dx, int dz) {
    final int n = area.width, height = area.height;
    final Uint32List runs = area.runs, offsets = area.offsets;
    final Uint8List kinds = tables.kinds;
    final Int32List rowStart = Int32List(n), rowEnd = Int32List(n);
    Int32List low = Int32List(1 << 16), high = Int32List(1 << 16);
    Int32List low2 = Int32List(1 << 16), high2 = Int32List(1 << 16);
    final int x0 = dx > 0 ? 0 : n - 1, z0 = dz > 0 ? 0 : n - 1;
    for (int u = 0, x = x0; u < n; u++, x += dx) {
      int write = 0, beforeStart = 0, beforeEnd = 0;
      for (int v = 0, z = z0; v < n; v++, z += dz) {
        if (write + height > low2.length) {
          low2 = Int32List(low2.length * 2)..setAll(0, low2);
          high2 = Int32List(high2.length * 2)..setAll(0, high2);
        }
        final int column = area.column(x, z), start = offsets[column];
        final bool edge = u == 0 || v == 0;
        int a = u == 0 ? 0 : rowStart[z], b = beforeStart;
        final int aStop = u == 0 ? 0 : rowEnd[z], bStop = v == 0 ? 0 : beforeEnd;
        final int own = write;
        int top = height, k = offsets[column + 1] - 1;
        bool above = true;
        while (k >= start) {
          if (kinds[runs[k] >>> 16] == CellKind.solid) {
            top = runs[k] & 65535;
            above = false;
            k--;
            continue;
          }
          final int last = k;
          while (k > start && kinds[runs[k - 1] >>> 16] != CellKind.solid) {
            k--;
          }
          final int bottom = runs[k] & 65535;
          int light = above || edge ? top : 0;
          if (light == 0) {
            while (a < aStop && low[a] >= top) {
              a++;
            }
            while (b < bStop && low2[b] >= top) {
              b++;
            }
            if (a == aStop && b == bStop) break;
            if (a < aStop && high[a] > bottom) light = math.min(top, high[a]);
            if (b < bStop && high2[b] > bottom) light = math.max(light, math.min(top, high2[b]));
          }
          if (light > bottom) {
            low2[write] = bottom;
            high2[write++] = light;
            for (int r = last; r >= k; r--) {
              if (lit[r] < light) lit[r] = light;
            }
            if (k < lowest[column]) lowest[column] = k;
          }
          top = bottom;
          k--;
        }
        rowStart[z] = beforeStart = own;
        rowEnd[z] = beforeEnd = write;
      }
      Int32List swap = low; low = low2; low2 = swap;
      swap = high; high = high2; high2 = swap;
      if (low2.length < low.length) {
        low2 = Int32List(low.length);
        high2 = Int32List(low.length);
      }
    }
  }
}

class _Quads {
  Uint32List data = Uint32List(4096);
  int length = 0;
  void add(int a, int b) {
    if (length == data.length) data = Uint32List(length * 2)..setAll(0, data);
    data[length++] = a;
    data[length++] = b;
  }
}

/// Merges equal intervals of neighboring columns into one rectangle. Walls
/// widen in one direction. Tops and bottoms also stack over the next row.
class _Strips {
  Int32List _lo = Int32List(256), _hi = Int32List(256), _look = Int32List(256), _from = Int32List(256);
  Int32List _lo2 = Int32List(256), _hi2 = Int32List(256), _look2 = Int32List(256), _from2 = Int32List(256);
  int _open = 0, _count = 0;
  int _side = 0, _plane = 0;
  late List<_Quads> _out;

  // Last rectangle that started at each (level, z) or 0, for the second merge.
  final Int32List _rows;
  _Strips(int height) : _rows = Int32List((height + 1) << 6);

  void begin(int side, List<_Quads> out) {
    _side = side;
    _out = out;
    if (side < 2) _rows.fillRange(0, _rows.length, 0);
  }

  void start(int plane) {
    _plane = plane;
    _open = _count = 0;
  }

  void add(int lo, int hi, int look) {
    final int n = _count;
    if (n > 0 && _hi2[n - 1] == lo && _look2[n - 1] == look && _side > 1) {
      _hi2[n - 1] = hi;
      return;
    }
    if (n == _lo2.length) _grow();
    _lo2[n] = lo;
    _hi2[n] = hi;
    _look2[n] = look;
    _count = n + 1;
  }

  void _grow() {
    Int32List twice(Int32List old) => Int32List(old.length * 2)..setAll(0, old);
    _lo = twice(_lo); _hi = twice(_hi); _look = twice(_look); _from = twice(_from);
    _lo2 = twice(_lo2); _hi2 = twice(_hi2); _look2 = twice(_look2); _from2 = twice(_from2);
  }

  /// Column [along] is complete. Carry matching intervals forward.
  void next(int along) {
    int i = 0;
    final int open = _open, count = _count;
    for (int j = 0; j < count; j++) {
      final int lo = _lo2[j];
      while (i < open && _lo[i] < lo) {
        _flush(i++, along);
      }
      if (i < open && _lo[i] == lo && _hi[i] == _hi2[j] && _look[i] == _look2[j] && along - _from[i] < 32) {
        _from2[j] = _from[i++];
      } else {
        _from2[j] = along;
      }
    }
    while (i < open) {
      _flush(i++, along);
    }
    Int32List swap = _lo; _lo = _lo2; _lo2 = swap;
    swap = _hi; _hi = _hi2; _hi2 = swap;
    swap = _look; _look = _look2; _look2 = swap;
    swap = _from; _from = _from2; _from2 = swap;
    _open = count;
    _count = 0;
  }

  void finish(int along) {
    for (int i = 0; i < _open; i++) {
      _flush(i, along);
    }
    _open = 0;
  }

  void _flush(int i, int end) {
    final int from = _from[i], wide = end - from - 1, look = _look[i];
    final int bucket = look >> 16, side = _side;
    final _Quads out = _out[SectionMesh.range(side, bucket)];
    if (side < 2) {
      final int y = _lo[i], key = y << 6 | from, last = _rows[key];
      if (last != 0) {
        final int b = last & 7, at = (last >> 3) - 1;
        final Uint32List data = _out[SectionMesh.range(side, b)].data;
        final int second = data[at + 1];
        final int tall = (second >>> 21) & 63;
        if (b == bucket && (second & 0xffff) == (look & 0xffff) && ((second >>> 16) & 31) == wide &&
            (data[at] & 63) + tall + 1 == _plane && tall < 63) {
          data[at + 1] = second + (1 << 21);
          return;
        }
      }
      _rows[key] = (out.length + 1) << 3 | bucket;
      out.add(_plane | from << 6 | y << 12, look & 0xffff | wide << 16 | side << 27);
      return;
    }
    final int x = side < 4 ? _plane : from, z = side < 4 ? from : _plane;
    for (int lo = _lo[i]; lo < _hi[i]; lo += 64) {
      final int tall = math.min(64, _hi[i] - lo) - 1;
      out.add(x | z << 6 | lo << 12, look & 0xffff | wide << 16 | tall << 21 | side << 27);
    }
  }
}
