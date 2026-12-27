part of 'region.dart';

/// The highest and lowest block of each column. A column is measured when a
/// ray first gets to it, and later frames of the same volume read the result.
class _Peaks {
  static const int _none = 65535;
  final RegionVolume area;
  final _Overhangs? overhangs;

  /// The only blocks that count, or null for all.
  final Uint8List? marks;

  /// A cell holds [unknown] less its peak, so a new table is all unknown.
  final int pad, span, mask, unknown;
  final Uint16List cells;

  /// Null while every column stands on the floor. Zero is a column that does.
  Uint16List? floors;

  factory _Peaks(RegionVolume area, {_Overhangs? overhangs, Uint8List? marks}) {
    final int pad = overhangs?.pad ?? 0, span = area.width + 2 * pad;
    final bool dense = span <= 2048 && area.height <= 16000;
    return _Peaks._(area, overhangs, marks, pad, span, dense ? -1 : 0, dense ? 49152 : 65536,
        Uint16List(dense ? span * span : 1));
  }
  _Peaks._(this.area, this.overhangs, this.marks, this.pad, this.span, this.mask, this.unknown, this.cells);

  /// One past the highest block. An empty column is far below the volume.
  int measure(int x, int z, int cell) {
    int peak = unknown - _none, floor = area.height;
    if (x >= 0 && z >= 0 && x < area.width && z < area.width) {
      final Uint32List runs = area._runs;
      final int column = area._column(x, z);
      final int start = area._offsets[column], stop = area._offsets[column + 1];
      int end = area.height;
      for (int k = stop - 1; k >= start; k--) {
        final int entry = runs[k];
        if (_counts(entry >>> 16)) {
          peak = end;
          break;
        }
        end = entry & 65535;
      }
      for (int k = start; k < stop; k++) {
        if (!_counts(runs[k] >>> 16)) continue;
        floor = runs[k] & 65535;
        break;
      }
    }
    if (overhangs?.target(x, z) case final _Target target?) {
      for (final _ExtensionRun run in target.runs) {
        if (marks != null && !_has(marks!, run.part.id)) continue;
        peak = math.max(peak, run.hi);
        floor = math.min(floor, run.lo);
      }
    }
    if (mask != 0) {
      cells[cell] = unknown - peak;
      if (floor > 0 && peak > 0) (floors ??= Uint16List(cells.length))[cell] = floor;
    }
    return peak;
  }

  bool _counts(int id) => marks == null ? area._air[id] == 0 : _has(marks!, id);
}

/// Nearest row inside the frame.
@pragma('dart2js:prefer-inline')
int _limit(double value, int h) => value <= 0 ? 0 : value >= h ? h : value.round();

// Rows and cells are clamped before they are used, so the methods marked
// index-bounds:trust drop the checks that compiled JavaScript would repeat.

/// The first row at or below [row] that no closer opaque face covers.
@pragma('dart2js:index-bounds:trust')
int _open(Int32List next, int row) {
  int target = next[row];
  while (target != row) {
    next[row] = target = next[target];
    row = target;
    target = next[row];
  }
  return row;
}

/// Paints one frame strip by strip, walking the X/Z grid front to back. Its
/// distances are fields, since a double argument costs the web an allocation.
class _OrbitPainter {
  static const List<int> _lights = <int>[255, 130, 170, 215, 198, 182];
  final RegionOrbit scene;
  final RegionRenderer region;
  final RegionVolume area;
  final OrbitLens _lens;
  final Uint32List _data, _runs, _offsets, _colors;
  final Uint16List _coverage;
  final Uint8List _air;
  final int _w, _h;
  final (double, double, double)? _pick;
  final Int32List _next;
  final ShapeStrip _strip = ShapeStrip();

  double _left = 0, _top = 0, _scale = 1, _unit = 1, _centerX = 0, _centerZ = 0, _sx = 0, _sz = 0;
  double _vertical = 0, _depth = 0, _midY = 0, _ax = 0, _az = 0;
  double _enter = 0, _leave = 0;
  Uint8List? _selected;
  bool _textured = false, _rising = false;
  _OverhangView? _view;
  _Peaks? _marked;
  late final _Peaks _peaks;
  Uint32List? _tops;
  SliceBox _box = (x: (0, 0), y: (0, 0), z: (0, 0));

  // The grid cells a strip can cross, and the heights anything can draw at.
  int _minX = 0, _maxX = 0, _minZ = 0, _maxZ = 0, _bottom = 0, _limitY = 0, _base = 0, _summit = 0;

  // The strip and the column being painted.
  double _x0 = 0, _z0 = 0, _near = 0, _back = 0, _a = 0, _first = 0, _last = 0;

  /// The rows from [_covered] up to [_ahead] are covered or out of reach. A
  /// column between [_above] and [_below] draws nowhere else.
  int _covered = 0, _ahead = 0, _deepest = 0;
  double _above = 0, _below = 0;

  /// The table cell of the column being painted, its peak, its first open row
  /// and the row where it ends.
  int _cell = 0, _peak = 0, _open0 = 0, _lowest = 0;

  _OrbitPainter(this.scene, Pixels frame, int? cut, RegionCrop? crop, [this._pick])
    : region = scene.region,
      area = scene.area,
      _lens = scene.lens(cut),
      _data = frame.rgba,
      _runs = scene.area._runs,
      _offsets = scene.area._offsets,
      _air = scene.area._air,
      _colors = scene.region._base,
      _coverage = scene.region._coverage,
      _w = frame.width,
      _h = frame.height,
      _next = Int32List(frame.height + 1) {
    final OrbitLens lens = _lens;
    final (double, double, double)? pick = _pick;
    final double scale = _scale = pick?.$3 ?? crop?.scale ?? _w / lens.width;
    _left = (pick == null ? crop?.left ?? 0 : pick.$1 - .5 / scale) - lens.width / 2 + lens.shiftU;
    final double top = _top =
        (pick == null ? crop?.top ?? 0 : pick.$2 - .5 / scale) - lens.height / 2 + lens.shiftV;
    _unit = lens.unit;
    _centerX = lens.centerX;
    _centerZ = lens.centerZ;
    final double sx = _sx = lens.sx, sz = _sz = lens.sz;
    final double px = scale * lens.unit;
    _vertical = px * lens.up;
    _depth = px * lens.tilt;
    _rising = lens.tilt < 0;
    _midY = -top * scale + lens.centerY * _vertical;
    _ax = sx.abs() < 1e-9 ? 1e12 : 1 / sx.abs();
    _az = sz.abs() < 1e-9 ? 1e12 : 1 / sz.abs();
    _box = lens.box;
    _bottom = _box.y.$1;
    _limitY = _box.y.$2 + 1;
    _selected = scene._marks;
    _textured = px >= 3 && area.diagnosticColors == null;
    final _OverhangView? view = _view = _textured ? scene._overhangs.slice(_box) : null;
    _minX = view?.minX ?? _box.x.$1;
    _maxX = (view?.maxX ?? _box.x.$2) + 1;
    _minZ = view?.minZ ?? _box.z.$1;
    _maxZ = (view?.maxZ ?? _box.z.$2) + 1;
    _base = math.min(_bottom, view?.low ?? _bottom);
    _summit = math.max(math.min(_limitY, region._summit), view?.high ?? 0);
    _peaks = scene._peaks(view != null);
    _marked = _selected == null ? null : scene._peaks(view != null, _selected);
    if (!_textured && !_rising && _selected == null && pick == null && _peaks.mask != 0) _tops = region._tops;
    // Distances at which the volume enters and leaves the rows of the frame.
    final bool level = _depth.abs() < 1e-9;
    final double over = level ? 0 : (_midY - _summit * _vertical - _h) / _depth;
    final double below = level ? 0 : (_midY - _base * _vertical) / _depth;
    _enter = level ? double.negativeInfinity : math.min(over, below);
    _leave = level ? double.infinity : math.max(over, below);
  }

  void paint(int start, int end) {
    if (_lens.nearness > 0) return _Cast(this).paint(start, end);
    final Int32List next = _next;
    final int h = _h;
    final Float64List ray = scene._ray;
    ray[3] = -_sx;
    ray[4] = -_depth / _vertical;
    ray[5] = -_sz;
    for (int u = start; u < end; u++) {
      final double side = (_left + (u + .5) / _scale) / _unit;
      _x0 = _centerX + side * _sz;
      _z0 = _centerZ - side * _sx;
      for (int i = 0; i <= h; i++) {
        next[i] = i;
      }
      // The chosen material shows through everything in front of it. Paint it
      // first, then let the faded terrain fill the rows it left open.
      if (_marked case final _Peaks marked?) {
        _trace(u, marked, true);
        if (_pick != null) continue;
      }
      _trace(u, _peaks, false);
    }
  }

  @pragma('dart2js:index-bounds:trust')
  void _trace(int u, _Peaks peaks, bool chosen) {
    final double x0 = _x0, z0 = _z0, sx = _sx, sz = _sz, ax = _ax, az = _az;
    final int minX = _minX, maxX = _maxX, minZ = _minZ, maxZ = _maxZ;
    final double enterX = (sx > 0 ? x0 - maxX : minX - x0) * ax;
    final double enterZ = (sz > 0 ? z0 - maxZ : minZ - z0) * az;
    double near = math.max(enterX, enterZ);
    final double far = math.min(enterX + (maxX - minX) * ax, enterZ + (maxZ - minZ) * az);
    if (near >= far) return;
    final int x = (x0 - (near + 1e-7) * sx).floor().clamp(minX, maxX - 1);
    final int z = (z0 - (near + 1e-7) * sz).floor().clamp(minZ, maxZ - 1);
    final bool west = sx > 0, north = sz > 0;
    // Cells left on each axis, with this one.
    int xs = west ? x - minX + 1 : maxX - x, zs = north ? z - minZ + 1 : maxZ - z;
    double tx = enterX + (west ? maxX - x : x + 1 - minX) * ax;
    double tz = enterZ + (north ? maxZ - z : z + 1 - minZ) * az;
    bool east = enterX >= enterZ;
    final int stepX = west ? -peaks.span : peaks.span, stepZ = north ? -1 : 1;
    int cell = (x + peaks.pad) * peaks.span + z + peaks.pad;
    final double skipped = math.min(_enter, far), until = math.min(_leave, far);
    while (true) {
      if (tx <= tz) {
        if (tx > skipped) break;
        if (--xs == 0) return;
        near = tx;
        tx += ax;
        cell += stepX;
        east = true;
      } else {
        if (tz > skipped) break;
        if (--zs == 0) return;
        near = tz;
        tz += az;
        cell += stepZ;
        east = false;
      }
    }
    if (near >= until) return;
    final bool rising = _rising;
    final double vertical = _vertical, midY = _midY, depth = _depth;
    final int base = _base, summit = _summit, unknown = peaks.unknown, mask = peaks.mask;
    final Uint16List cells = peaks.cells;
    final Uint16List? floors = peaks.floors;
    final double farther = midY - far * depth, floor = base * vertical;
    _deepest = rising ? _limit(farther - floor + 1e-6, _h) : _limit(farther - summit * vertical - 1e-6, _h);
    // Most columns of a distant view only show their top. Its color is known.
    final Uint32List? tops = _tops;
    final Uint32List data = _data;
    final Int32List next = _next;
    final int w = _w, width = area.width;
    final bool field = area.diagnosticColors != null;
    _covered = _ahead = _h;
    double above = _above = double.infinity, below = _below = 0, a = midY - near * depth;
    while (true) {
      final double back = tx < tz ? tx : tz, b = midY - back * depth;
      final int full = unknown - cells[cell & mask], peak = full < summit ? full : summit;
      if (peak > base) {
        final double lift = peak * vertical;
        final int low = floors == null ? 0 : floors[cell & mask];
        final double last = (rising ? b : a) - (low > base && low > 0 ? low * vertical : floor);
        if ((rising ? a : b) - lift < above || last > below) {
          final int x = west ? minX + xs - 1 : maxX - xs, z = north ? minZ + zs - 1 : maxZ - zs;
          final int color =
              tops != null && a - lift >= above && last <= below && full <= summit && peak > base + 1
              ? tops[cell]
              : 0;
          if (color != 0) {
            final int shade = field ? _limit((near / width + .71) * 58, 82) : (x * 13 ^ z * 37) & 7;
            final int lit = RegionRenderer._shade(color, 255 - shade);
            final double top = b - lift;
            final int row = top <= 0 ? 0 : top.round();
            int covered = _covered;
            for (int i = row; i < covered; i++) {
              if (next[i] != i) continue;
              data[i * w + u] = lit;
              next[i] = covered;
            }
            covered = row;
            while (covered > 0 && next[covered - 1] != covered - 1) {
              covered--;
            }
            _covered = covered;
            _above = above = covered == 0 ? double.negativeInfinity : covered - .5;
            if (covered <= _deepest && below == double.infinity) return;
          } else {
            _near = near;
            _back = back;
            if (_visit(u, x, z, cell, east, peaks, chosen)) return;
            above = _above;
            below = _below;
          }
        }
      }
      near = back;
      if (near >= until) return;
      a = b;
      if (tx <= tz) {
        if (--xs == 0) return;
        cell += stepX;
        tx += ax;
        east = true;
      } else {
        if (--zs == 0) return;
        cell += stepZ;
        tz += az;
        east = false;
      }
    }
  }

  /// Paints what shows of one column. True when nothing behind it can show.
  @pragma('dart2js:index-bounds:trust')
  bool _visit(int u, int x, int z, int cell, bool east, _Peaks peaks, bool chosen) {
    int peak = peaks.unknown - peaks.cells[cell & peaks.mask];
    if (peak == peaks.unknown) {
      peak = peaks.measure(x, z, cell);
      if (peak <= _base) return false;
    }
    final double a = _a = _midY - _near * _depth, b = _midY - _back * _depth;
    final double first = _first = a < b ? a : b, last = _last = a < b ? b : a;
    final double vertical = _vertical;
    final Int32List next = _next;
    final int h = _h, low = peaks.floors?[cell & peaks.mask] ?? 0;
    final int lowest = _limit(last - (low > 0 ? math.max(low, _base) : _base) * vertical, h);
    _lowest = lowest <= _ahead ? math.min(lowest, _covered) : lowest;
    final int top = _open0 = _open(next, _limit(first - math.min(peak, _summit) * vertical, h));
    if (top < _lowest) {
      _cell = cell;
      _peak = peak;
      _column(u, x, z, east, chosen);
    }
    int covered = _covered;
    // Farther columns move up the screen from above, down from below. Rows
    // that only nearer columns can reach count as covered.
    final int reach = _rising ? 0 : _limit(last - _base * vertical, h);
    if (!_rising && (peaks.floors == null || covered > reach)) {
      covered = math.min(covered, reach);
      _ahead = h;
      _below = double.infinity;
    } else if (lowest > 0 && next[lowest - 1] != lowest - 1) {
      if (lowest <= covered || lowest > _ahead) covered = lowest - 1;
      final int ahead = _ahead = _open(next, lowest - 1);
      _below = ahead >= (_rising ? h : reach) ? double.infinity : ahead + .5 - 1e-9;
    } else if (_covered == h) {
      return false;
    }
    while (covered > 0 && next[covered - 1] != covered - 1) {
      covered--;
    }
    _covered = covered;
    _above = covered == 0 ? double.negativeInfinity : covered - .5;
    return _rising
        ? top < lowest && _open(next, _limit(first - _summit * vertical, h)) >= _deepest
        : covered <= _deepest && _below == double.infinity;
  }

  /// Whether the chosen blocks show through this one.
  @pragma('dart2js:prefer-inline')
  bool _fades(int id) {
    final Uint8List? selected = _selected;
    return selected != null && !_has(selected, id);
  }

  /// Runs that start above this height end before the first open row.
  double get _cut => (_last - _open0 - .5) / _vertical + 1e-6;

  @pragma('dart2js:index-bounds:trust')
  void _column(int u, int x, int z, bool east, bool chosen) {
    final bool rising = _rising;
    if (_view case final _OverhangView view?) {
      if (view.column(x, z) case final List<_DrawRun> split?) {
        for (int i = 0; i < split.length && _open0 < _lowest; i++) {
          final _DrawRun run = split[rising ? i : split.length - 1 - i];
          if (chosen && !run.shows(_selected!)) continue;
          _run(u, x, z, 0, run.id, run, run.lo, run.hi, east, chosen);
        }
        return;
      }
      if (!_box.x.contains(x) || !_box.z.contains(z)) return;
    }
    final Uint32List runs = _runs;
    final Uint8List air = _air;
    final int column = area._column(x, z), bottom = _bottom, limit = _limitY;
    final int start = _offsets[column], stop = _offsets[column + 1];
    // Runs that end below this height start after the last row.
    final double sunk = (_first - _lowest + .5) / _vertical - 1e-6;
    double cut = _cut;
    if (rising) {
      int k = bottom == 0 ? start : area._run(column, bottom);
      if (stop - k > 16) {
        // Cave columns hold dozens of runs past the end of the frame.
        if (sunk > bottom) k = area._run(column, math.min(sunk.toInt(), limit));
      }
      int lo = math.max(bottom, runs[k] & 65535);
      for (; k < stop && lo < limit && lo <= cut; k++) {
        final int id = runs[k] >>> 16;
        final int hi = k + 1 == stop ? limit : math.min(limit, runs[k + 1] & 65535);
        if (air[id] == 0 && (!chosen || _has(_selected!, id))) {
          _run(u, x, z, k, id, null, lo, hi, east, chosen);
          cut = _cut;
        }
        lo = hi;
      }
      return;
    }
    int k = limit < area.height ? area._run(column, limit - 1) : stop - 1;
    int hi = k + 1 == stop ? limit : math.min(limit, runs[k + 1] & 65535);
    while (k >= start && hi > bottom && hi >= sunk) {
      final int entry = runs[k], id = entry >>> 16;
      final int lo = math.max(bottom, entry & 65535);
      if (lo <= cut) {
        if (air[id] == 0 && (!chosen || _has(_selected!, id))) {
          _run(u, x, z, k, id, null, lo, hi, east, chosen);
          if (_open0 >= _lowest) return;
          cut = _cut;
        }
      } else if (k - start > 16) {
        // Cave columns hold dozens of runs in front of the first open row.
        k = area._run(column, math.max(cut.toInt(), 0));
        hi = math.min(limit, runs[k + 1] & 65535);
        continue;
      }
      hi = lo;
      k--;
    }
  }

  @pragma('dart2js:index-bounds:trust')
  void _run(int u, int x, int z, int k, int id, _DrawRun? split, int lo, int hi, bool east, bool chosen) {
    final int h = _h;
    final double vertical = _vertical;
    final int from = _limit(_first - hi * vertical, h);
    final int until = math.min(_limit(_last - lo * vertical, h), _lowest);
    if (from >= until) return;
    final int row = _open(_next, from);
    if (row >= until) return;
    // Separate overlapping passages by fading deeper spans.
    final int shade = area.diagnosticColors != null
        ? _limit((_near / area.width + .71) * 58, 82)
        : (x * 13 ^ z * 37) & 7;
    final int upper = _limit(_a - hi * vertical, h), lower = _limit(_a - lo * vertical, h);
    final int wall = east ? (_sx > 0 ? 2 : 3) : (_sz > 0 ? 4 : 5);
    final VoxelShape? shape = _textured && id >= 0 ? scene._shapes[id] : null;
    if (shape != null || split != null && split.parts.isNotEmpty) {
      _model(u, x, z, shape, id, split, lo, hi, row, until, upper, lower, wall, shade, chosen);
      _open0 = _open(_next, _open0);
      return;
    }
    final bool faded = _fades(id);
    int top = row;
    while (top < until) {
      final int face = top < upper ? 0 : top >= lower ? 1 : wall;
      final int end = face == 0 ? math.min(until, upper) : face == 1 ? until : math.min(until, lower);
      if (_textured) {
        _texels(u, id, face == 0 ? hi : lo, face, top, end, _lights[face] - shade, faded);
      } else {
        _flat(u, k, id, hi, face, top, end, _lights[face] - shade, faded);
      }
      top = end;
    }
    _open0 = _open(_next, _open0);
  }

  void _pin(double along) {
    final (double, double, double) pick = _pick!;
    scene.anchor = (
      x: _x0 - along * _sx,
      z: _z0 - along * _sz,
      y: (_midY - along * _depth - .5) / _vertical,
      u: pick.$1,
      v: pick.$2,
    );
  }

  @pragma('dart2js:index-bounds:trust')
  void _flat(int u, int k, int id, int hi, int face, int row, int end, int light, bool faded) {
    int color = _colors[id];
    if (color == 0) color = region._color(id);
    if (face == 0 && hi > _bottom + 1) {
      if (_coverage[id] < 256) color = region._surfaceColor(k, hi - 1);
      if (hi == _peak) _tops?[_cell] = color;
    }
    color = RegionRenderer._shade(color, light);
    if (faded) color = (color & 0xffffff) | 0x28000000;
    if (_pick != null) {
      _pin(face < 2 ? (_midY - (face == 0 ? hi : _lowOf(k)) * _vertical - .5) / _depth : _near);
    }
    final Uint32List data = _data;
    final Int32List next = _next;
    final int w = _w;
    for (int i = row; i < end; i++) {
      if (next[i] != i) continue;
      data[i * w + u] = color;
      next[i] = end;
    }
  }

  int _lowOf(int k) => math.max(_bottom, _runs[k] & 65535);

  @pragma('dart2js:index-bounds:trust')
  void _texels(int u, int id, int level, int face, int row, int end, int light, bool faded) {
    final Uint32List tile = scene._tile(id, face), data = _data;
    final Int32List next = _next;
    final int w = _w;
    final double height = _midY - level * _vertical, depth = _depth, vertical = _vertical, a = _a;
    final double x0 = _x0, z0 = _z0, sx = _sx, sz = _sz;
    // A side has one texture column on this strip.
    final int grain =
        face < 2 ? 0 : ((face < 4 ? z0 - _near * sz : x0 - _near * sx) * 16).floor() & 15;
    final bool lying = face < 2;
    int after = _open(next, end);
    for (int i = end - 1; i >= row; i--) {
      if (next[i] != i) continue;
      final int texel;
      if (lying) {
        final double along = (height - i - .5) / depth;
        texel = tile[((((z0 - along * sz) * 16).floor() & 15) << 4) + (((x0 - along * sx) * 16).floor() & 15)];
      } else {
        texel = tile[((((i + .5 - a) / vertical * 16).floor() & 15) << 4) + grain];
      }
      if (texel == 0) {
        after = i;
        continue;
      }
      final int lit = RegionRenderer._shade(texel, light);
      data[i * w + u] = faded ? (lit & 0xffffff) | 0x28000000 : lit;
      next[i] = after;
      if (_pick != null) _pin(lying ? (height - .5) / depth : _near);
    }
  }

  @pragma('dart2js:index-bounds:trust')
  void _model(int u, int x, int z, VoxelShape? shape, int id, _DrawRun? split, int lo, int hi,
      int row, int until, int upper, int lower, int wall, int shade, bool chosen) {
    final Float64List ray = scene._ray;
    final Uint32List data = _data;
    final Int32List next = _next;
    final VoxelHit hit = scene._hit;
    final int w = _w;
    final Uint8List? selected = _selected;
    final double near = _near, back = _back, midY = _midY, vertical = _vertical;
    ray[0] = _x0 - x;
    ray[2] = _z0 - z;
    ray[6] = near;
    ray[7] = back;
    final List<_Fragment> parts = split?.parts ?? const <_Fragment>[];
    ShapeStrip? strip;
    if (shape != null && parts.isEmpty && shape.hasPlanes && !shape.wet) {
      strip = _strip;
      if (!strip.enter(shape, ray)) return;
      if (strip.layered && hi - lo == 1) {
        for (int i = 0; i < strip.count; i++) {
          _sheet(u, strip, strip.layer(i), lo, row, until, shade, _fades(id));
        }
        return;
      }
    }
    int after = _open(next, until);
    for (int i = until - 1; i >= row; i--) {
      if (next[i] != i) continue;
      ray[1] = (midY - i - .5) / vertical;
      ray[6] = near;
      ray[7] = back;
      final int face = i < upper ? 0 : i >= lower ? 1 : wall;
      if (scene._intersectRun(shape, strip, id, parts, selected, face, lo, hi) &&
          (!chosen || _has(selected!, hit.id))) {
        final int lit = RegionRenderer._shade(hit.color, _lights[hit.side] - shade);
        data[i * w + u] = _fades(hit.id) ? (lit & 0xffffff) | 0x28000000 : lit;
        next[i] = after;
        if (_pick != null) _pin(hit.t);
      } else {
        after = i;
      }
    }
  }

  /// One upright face of a model that is one block high.
  @pragma('dart2js:index-bounds:trust')
  void _sheet(int u, ShapeStrip strip, int face, int lo, int row, int until, int shade, bool faded) {
    final Float64List ray = scene._ray;
    final Uint32List data = _data;
    final Int32List next = _next;
    final int w = _w, light = _lights[strip.light(face)] - shade;
    final double near = _near, back = _back, midY = _midY, vertical = _vertical, dy = ray[4];
    final bool level = dy.abs() <= 1e-10;
    final int enter = dy > 0 ? lo : lo + 1, leave = dy > 0 ? lo + 1 : lo;
    int after = _open(next, until);
    for (int i = until - 1; i >= row; i--) {
      if (next[i] != i) continue;
      final double y = (midY - i - .5) / vertical;
      double from = near, to = back;
      if (!level) {
        final double a = (enter - y) / dy, b = (leave - y) / dy;
        if (a > from) from = a;
        if (b < to) to = b;
      }
      int texel = 0;
      if (from < to) {
        ray[1] = y - lo;
        ray[6] = from;
        ray[7] = to;
        texel = strip.look(face, ray);
      }
      if (texel == 0) {
        after = i;
        continue;
      }
      final int lit = RegionRenderer._shade(texel, light);
      data[i * w + u] = faded ? (lit & 0xffffff) | 0x28000000 : lit;
      next[i] = after;
      if (_pick != null) _pin(strip.distance(face));
    }
  }
}
