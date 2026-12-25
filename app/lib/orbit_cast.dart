part of 'region.dart';

/// The picture of an eye. Its rays spread, so every pixel has one of its own. A
/// ray goes from column to column and looks into those that it does not pass
/// above. Neighbors share the way to the first block that one of them can meet.
class _Cast {
  /// The sides of the squares of pixels that go together, each within the one before.
  static const List<int> _squares = <int>[16, 4];
  final _OrbitPainter to;
  final RegionOrbit scene;
  final RegionVolume area;

  /// The eye, the ray of the first pixel, and what it changes by to the next one
  /// in the row and in the column. All rays get as far from the eye in one step.
  final double ex, ey, ez, dx, dy, dz, ax, az, bx, by, bz;
  final Float64List _free = Float64List(_squares.length + 1);
  _Peaks _peaks;
  bool _chosen = false;

  factory _Cast(_OrbitPainter to) {
    final OrbitLens lens = to._lens;
    final Point eye = lens.eye!;
    final double sx = lens.sx, sz = lens.sz, up = lens.up, tilt = lens.tilt, step = lens.nearness / to._unit / to._scale;
    final double ax = sz * step, az = -sx * step, bx = sx * tilt * step, by = -up * step, bz = sz * tilt * step;
    final double left = to._left * to._scale + .5, top = to._top * to._scale + .5;
    return _Cast._(to, to.scene, to.area, eye.x, eye.y, eye.z, -sx * up + ax * left + bx * top, -tilt + by * top,
        -sz * up + az * left + bz * top, ax, az, bx, by, bz, to._peaks);
  }
  _Cast._(this.to, this.scene, this.area, this.ex, this.ey, this.ez, this.dx, this.dy, this.dz, this.ax, this.az,
      this.bx, this.by, this.bz, this._peaks);

  void paint(int start, int end) {
    final Float64List ray = scene._ray;
    ray[0] = ex;
    ray[1] = ey;
    ray[2] = ez;
    // The chosen material shows through everything in front of it.
    if (to._marked case final _Peaks marked?) {
      _peaks = marked;
      _chosen = true;
      _divide(start, end, 0, to._h, 0);
      _peaks = to._peaks;
      _chosen = false;
      if (to._pick != null) return;
    }
    _divide(start, end, 0, to._h, 0);
  }

  void _divide(int left, int right, int top, int bottom, int level) {
    final int side = _squares[level];
    for (int j = top; j < bottom; j += side) {
      for (int i = left; i < right; i += side) {
        _beam(i, math.min(i + side, right), j, math.min(j + side, bottom), level);
      }
    }
  }

  /// When the first and the last of rays between [low] and [high] pass [min] and [max] on one axis.
  static double _enter(double low, double high, double from, int min, int max) => from < min
      ? high > 0 ? (min - from) / high : double.infinity
      : from > max
      ? low < 0 ? (max - from) / low : double.infinity
      : 0;
  static double _leave(double low, double high, double from, int min, int max) =>
      low > 0 ? (max - from) / low : high < 0 ? (min - from) / high : double.infinity;

  void _beam(int left, int right, int top, int bottom, int level) {
    final int wide = right - left - 1, tall = bottom - top - 1;
    final double x = dx + ax * left + bx * top, y = dy + by * top, z = dz + az * left + bz * top;
    final double x0 = x + math.min(0, ax * wide) + math.min(0, bx * tall), x1 = x + math.max(0, ax * wide) + math.max(0, bx * tall);
    final double y0 = y + math.min(0, by * tall), y1 = y + math.max(0, by * tall);
    final double z0 = z + math.min(0, az * wide) + math.min(0, bz * tall), z1 = z + math.max(0, az * wide) + math.max(0, bz * tall);
    final int minX = to._minX, maxX = to._maxX, minZ = to._minZ, maxZ = to._maxZ, base = to._base, summit = to._summit;
    final double enter = math.max(_enter(x0, x1, ex, minX, maxX),
        math.max(_enter(y0, y1, ey, base, summit), _enter(z0, z1, ez, minZ, maxZ)));
    final double leave = math.min(_leave(x0, x1, ex, minX, maxX),
        math.min(_leave(y0, y1, ey, base, summit), _leave(z0, z1, ez, minZ, maxZ)));
    double near = math.max(_free[level], enter * (1 - 1e-9));
    final double fastest = math.max(math.max(x1, -x0), math.max(math.max(z1, -z0), math.max(y1, -y0)));
    final double spread = math.max(x1 - x0, z1 - z0);
    while (true) {
      if (near >= leave) return;
      final double next = near + math.max(1, spread * near) / fastest;
      if (!_clear(
        math.max(minX, (ex + x0 * (x0 < 0 ? next : near) - 1e-6).floor()),
        math.min(maxX - 1, (ex + x1 * (x1 < 0 ? near : next) + 1e-6).floor()),
        math.max(minZ, (ez + z0 * (z0 < 0 ? next : near) - 1e-6).floor()),
        math.min(maxZ - 1, (ez + z1 * (z1 < 0 ? near : next) + 1e-6).floor()),
        (ey + y0 * (y0 < 0 ? next : near) - 1e-6).floor(),
        (ey + y1 * (y1 < 0 ? near : next) + 1e-6).floor(),
      )) {
        break;
      }
      near = next;
    }
    _free[level + 1] = near;
    level + 1 < _squares.length ? _divide(left, right, top, bottom, level + 1) : _rays(left, right, top, bottom);
  }

  /// Whether no block stands between these columns and heights.
  @pragma('dart2js:index-bounds:trust')
  bool _clear(int x0, int x1, int z0, int z1, int low, int high) {
    final _Peaks peaks = _peaks;
    final Uint16List cells = peaks.cells;
    final int mask = peaks.mask, unknown = peaks.unknown;
    for (int x = x0; x <= x1; x++) {
      int cell = (x + peaks.pad) * peaks.span + z0 + peaks.pad;
      for (int z = z0; z <= z1; z++, cell++) {
        final int known = cells[cell & mask];
        if ((known == 0 ? peaks.measure(x, z, cell) : unknown - known) <= low) continue;
        if (peaks.floors case final Uint16List floors? when floors[cell & mask] > high) continue;
        if (!_open(x, z, low, high)) return false;
      }
    }
    return true;
  }

  @pragma('dart2js:index-bounds:trust')
  bool _open(int x, int z, int low, int high) {
    final int selected = to._selected;
    if (to._view case final _OverhangView view?) {
      if (view.column(x, z) case final List<_DrawRun> split?) {
        for (int i = 0; i < split.length; i++) {
          final _DrawRun run = split[i];
          if (run.lo <= high && run.hi > low && (!_chosen || run.id == selected || run.holds(selected))) return false;
        }
        return true;
      }
      if (!to._box.x.contains(x) || !to._box.z.contains(z)) return true;
    }
    if (low < to._bottom) low = to._bottom;
    if (high >= to._limitY) high = to._limitY - 1;
    if (low > high) return true;
    final Uint32List runs = to._runs;
    final int column = area._column(x, z), stop = to._offsets[column + 1];
    for (int k = area._run(column, low); k < stop && (runs[k] & 65535) <= high; k++) {
      final int id = runs[k] >>> 16;
      if (to._air[id] == 0 && (!_chosen || id == selected)) return false;
    }
    return true;
  }

  /// Every pixel of a square, from the place that all of them get to.
  @pragma('dart2js:index-bounds:trust')
  void _rays(int left, int right, int top, int bottom) {
    final double ex = this.ex, ey = this.ey, ez = this.ez, free = _free[_squares.length];
    final int w = to._w, minX = to._minX, maxX = to._maxX, minZ = to._minZ, maxZ = to._maxZ;
    final int base = to._base, summit = to._summit;
    final Float64List ray = scene._ray;
    final Uint32List data = to._data;
    final _Peaks peaks = _peaks;
    final Uint16List cells = peaks.cells;
    final Uint16List? floors = peaks.floors;
    final int unknown = peaks.unknown, mask = peaks.mask;
    for (int j = top; j < bottom; j++) {
      final double dy = this.dy + by * j, ay = 1 / math.max(1e-12, dy.abs());
      final bool falling = dy <= 0;
      final double enterY = (falling ? ey - summit : base - ey) * ay, leaveY = (falling ? ey - base : summit - ey) * ay;
      pixels:
      for (int i = left; i < right; i++) {
        if (data[j * w + i] != 0) continue;
        final double dx = this.dx + bx * j + ax * i, dz = this.dz + bz * j + az * i;
        final bool east = dx > 0, south = dz > 0;
        final double fx = 1 / math.max(1e-12, dx.abs()), fz = 1 / math.max(1e-12, dz.abs());
        final double enterX = (east ? minX - ex : ex - maxX) * fx, enterZ = (south ? minZ - ez : ez - maxZ) * fz;
        double near = enterY > enterX ? enterY : enterX;
        if (enterZ > near) near = enterZ;
        double far = (east ? maxX - ex : ex - minX) * fx;
        final double leaveZ = (south ? maxZ - ez : ez - minZ) * fz;
        if (leaveZ < far) far = leaveZ;
        if (leaveY < far) far = leaveY;
        int side = near == enterY || near < free ? (falling ? 0 : 1) : near == enterX ? (east ? 3 : 2) : south ? 5 : 4;
        if (near < free) near = free;
        if (near >= far) continue;
        int x = (ex + dx * near).floor().clamp(minX, maxX - 1), z = (ez + dz * near).floor().clamp(minZ, maxZ - 1);
        int cell = (x + peaks.pad) * peaks.span + z + peaks.pad;
        // Cells left on each axis, with this one.
        int xs = east ? maxX - x : x - minX + 1, zs = south ? maxZ - z : z - minZ + 1;
        final int stepX = east ? peaks.span : -peaks.span, stepZ = south ? 1 : -1;
        double nextX = (east ? x + 1 - ex : ex - x) * fx, nextZ = (south ? z + 1 - ez : ez - z) * fz;
        ray[3] = dx;
        ray[4] = dy;
        ray[5] = dz;
        while (near < far) {
          double back = nextX < nextZ ? nextX : nextZ;
          if (back > far) back = far;
          final double from = ey + dy * near, to = ey + dy * back;
          if ((falling ? to : from) < unknown - cells[cell & mask] &&
              (floors == null || (falling ? from : to) > floors[cell & mask])) {
            ray[6] = near;
            ray[7] = back;
            final int color = _meet(x, z, cell, side);
            if (color != 0) {
              data[j * w + i] = color;
              if (this.to._pick case (final double u, final double v, double _)) {
                final double t = ray[6];
                scene.anchor = (x: ex + dx * t, y: ey + dy * t, z: ez + dz * t, u: u, v: v);
              }
              continue pixels;
            }
          }
          near = back;
          // From the grid, so that a pixel does not depend on where its ray starts.
          if (nextX < nextZ) {
            if (--xs == 0) break;
            x += east ? 1 : -1;
            nextX = (east ? x + 1 - ex : ex - x) * fx;
            cell += stepX;
            side = east ? 3 : 2;
          } else {
            if (--zs == 0) break;
            z += south ? 1 : -1;
            nextZ = (south ? z + 1 - ez : ez - z) * fz;
            cell += stepZ;
            side = south ? 5 : 4;
          }
        }
      }
    }
  }

  /// The color of what the ray meets in one column between its near and far
  /// value, or zero. The near value moves to the place where it does.
  @pragma('dart2js:index-bounds:trust')
  int _meet(int x, int z, int cell, int side) {
    final Float64List ray = scene._ray;
    final double dy = ray[4], from = ray[1] + dy * ray[6], till = ray[1] + dy * ray[7];
    final bool falling = dy <= 0;
    if (_peaks.cells[cell & _peaks.mask] == 0 && _peaks.measure(x, z, cell) <= (falling ? till : from)) return 0;
    final int selected = to._selected;
    if (to._view case final _OverhangView view?) {
      if (view.column(x, z) case final List<_DrawRun> split?) {
        for (int i = 0; i < split.length; i++) {
          final _DrawRun run = split[falling ? split.length - 1 - i : i];
          if (falling ? run.lo >= from : run.hi <= from) continue;
          if (falling ? run.hi <= till : run.lo >= till) return 0;
          if (_chosen && run.id != selected && !run.holds(selected)) continue;
          final int color = _strike(x, z, 0, run.id, run, run.lo, run.hi, falling ? (run.hi < from ? 0 : side) : run.lo > from ? 1 : side);
          if (color != 0) return color;
        }
        return 0;
      }
      if (!to._box.x.contains(x) || !to._box.z.contains(z)) return 0;
    }
    final Uint32List runs = to._runs;
    final Uint8List air = to._air;
    final int column = area._column(x, z), bottom = to._bottom, limit = to._limitY;
    final int start = to._offsets[column], stop = to._offsets[column + 1];
    if (falling) {
      if (from <= bottom) return 0;
      int k = from < limit ? area._run(column, from.floor()) : limit < area.height ? area._run(column, limit - 1) : stop - 1;
      int hi = k + 1 == stop ? limit : math.min(limit, runs[k + 1] & 65535);
      while (k >= start && hi > bottom && hi > till) {
        final int entry = runs[k], id = entry >>> 16, lo = math.max(bottom, entry & 65535);
        if (air[id] == 0 && (!_chosen || id == selected)) {
          final int color = _strike(x, z, k, id, null, lo, hi, hi < from ? 0 : side);
          if (color != 0) return color;
        }
        hi = lo;
        k--;
      }
      return 0;
    }
    if (from >= limit) return 0;
    int k = area._run(column, math.max(from.floor(), bottom)), lo = math.max(bottom, runs[k] & 65535);
    for (; k < stop && lo < limit && lo < till; k++) {
      final int id = runs[k] >>> 16, hi = k + 1 == stop ? limit : math.min(limit, runs[k + 1] & 65535);
      if (air[id] == 0 && (!_chosen || id == selected)) {
        final int color = _strike(x, z, k, id, null, lo, hi, lo > from ? 1 : side);
        if (color != 0) return color;
      }
      lo = hi;
    }
    return 0;
  }

  /// As [_meet], for one run of blocks that the ray enters through [face].
  @pragma('dart2js:index-bounds:trust')
  int _strike(int x, int z, int k, int id, _DrawRun? split, int lo, int hi, int face) {
    final Float64List ray = scene._ray;
    final double near = ray[6], dx = ray[3], dy = ray[4], dz = ray[5];
    double t = face > 1 ? near : math.max(near, ((face == 0 ? hi : lo) - ray[1]) / dy);
    final int shade = area.diagnosticColors != null
        ? _limit((((to._centerX - ex - dx * t) * to._sx + (to._centerZ - ez - dz * t) * to._sz) / area.width + .71) * 58, 82)
        : (x * 13 ^ z * 37) & 7;
    final int selected = to._selected;
    int color, shown = id;
    if (to._textured) {
      final VoxelShape? shape = id >= 0 ? scene._shapes[id] : null;
      if (shape != null || split != null && split.parts.isNotEmpty) {
        final double back = ray[7];
        ray[0] = ex - x;
        ray[2] = ez - z;
        final VoxelHit hit = scene._hit;
        final bool found =
            scene._intersectRun(shape, null, id, split?.parts ?? const <_Fragment>[], selected, face, lo, hi) &&
            (!_chosen || hit.id == selected);
        ray[0] = ex;
        ray[1] = ey;
        ray[2] = ez;
        ray[6] = near;
        ray[7] = back;
        if (!found) return 0;
        t = hit.t;
        face = hit.side;
        shown = hit.id;
        color = hit.color;
      } else {
        color = scene._tile(id, face)[_texel(face, ray, t)];
        if (color == 0) return 0;
      }
    } else {
      color = to._colors[id];
      if (color == 0) color = to.region._color(id);
      if (face == 0 && hi > to._bottom + 1 && to._coverage[id] < 256) color = to.region._surfaceColor(k, hi - 1);
    }
    ray[6] = t;
    color = RegionRenderer._shade(color, _OrbitPainter._lights[face] - shade);
    return selected >= 0 && shown != selected ? (color & 0xffffff) | 0x28000000 : color;
  }
}
