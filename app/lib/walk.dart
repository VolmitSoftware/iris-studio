part of 'region.dart';

/// First-person inspection of the same read-only voxel runs as the orbit view.
/// All positions here are local block coordinates, with Y at the feet.
class RegionWalk {
  final RegionOrbit scene;
  RegionVolume get area => scene.area;
  late final box = area.local(scene.bounds ?? area.limits);
  double x = 0, y = 0, z = 0, yaw = 0, pitch = -.14, fov = 75;
  double _velocity = 0;
  bool grounded = true;
  final keys = <String>{};
  RegionWalk(this.scene);
  String get location =>
      'X ${area.startX + x.floor()}   Y ${area.floor + y.floor()}   Z ${area.startZ + z.floor()}';
  late final _solid = [
    for (final (id, block) in area.palette.indexed)
      !isAir(block) &&
          scene._shapes[id]?.crossed != true &&
          !const {
            'vine',
            'torch',
          }.contains(block.split('[').first.split(':').last),
  ];

  // Return the top of the highest intersecting element. This lets a foot
  // land on a half slab without also lifting it onto the missing half.
  double? _contact(double a, double b, double c) {
    double? top;
    for (int i = (a - .29).floor(); i <= (a + .29).floor(); i++) {
      for (int j = (c - .29).floor(); j <= (c + .29).floor(); j++) {
        if (!box.x.contains(i) || !box.z.contains(j)) return double.infinity;
        final column = area._column(i, j);
        for (int k = (b + .00001).floor(); k <= (b + 1.79).floor(); k++) {
          if (k > box.y.$2) break;
          if (k < box.y.$1) {
            top = box.y.$1.toDouble();
            continue;
          }
          final id = area._runs[area._run(column, k)] >>> 16;
          if (!_solid[id]) continue;
          final shape = scene._shapes[id];
          if (shape == null) {
            top = math.max(top ?? 0, k + 1.0);
            continue;
          }
          for (final part in shape.boxes) {
            if (a + .29 <= i + part.x0 ||
                a - .29 >= i + part.x1 ||
                c + .29 <= j + part.z0 ||
                c - .29 >= j + part.z1 ||
                b + 1.79 <= k + part.y0 ||
                b + .00001 >= k + part.y1) {
              continue;
            }
            top = math.max(top ?? 0, k + part.y1);
          }
        }
      }
    }
    return top;
  }

  bool _blocked(double a, double b, double c) => _contact(a, b, c) != null;

  /// Prefer the clicked surface. A wall or a plant may need a nearby
  /// landing with two clear cells above a supporting block.
  bool spawn({OrbitAnchor? hit}) {
    final u = (hit?.x.floor() ?? (box.x.$1 + box.x.$2 + 1) ~/ 2).clamp(
      box.x.$1,
      box.x.$2,
    );
    final w = (hit?.z.floor() ?? (box.z.$1 + box.z.$2 + 1) ~/ 2).clamp(
      box.z.$1,
      box.z.$2,
    );
    var best = double.infinity;
    for (int r = 0; r <= 12 && r * r <= best; r++) {
      for (int a = u - r; a <= u + r; a++) {
        for (int c = w - r; c <= w + r; c++) {
          if (!box.x.contains(a) ||
              !box.z.contains(c) ||
              (a - u).abs() < r && (c - w).abs() < r) {
            continue;
          }
          final col = area._column(a, c);
          var end = box.y.$2 + 1;
          for (
            int k = area._offsets[col + 1] - 1;
            k >= area._offsets[col];
            k--
          ) {
            final entry = area._runs[k], start = entry & 65535;
            if (start >= end) continue;
            if (end <= box.y.$1) break;
            final id = entry >>> 16;
            double landing = end.toDouble();
            if (scene._shapes[id] case final shape?) {
              landing = double.negativeInfinity;
              for (final part in shape.boxes) {
                if (part.x0 < .79 &&
                    part.x1 > .21 &&
                    part.z0 < .79 &&
                    part.z1 > .21) {
                  landing = math.max(landing, end - 1 + part.y1);
                }
              }
            }
            if (_solid[id] &&
                landing.isFinite &&
                !_blocked(a + .5, landing, c + .5)) {
              final dy = hit == null ? 0.0 : landing - hit.y;
              final d = (a - u) * (a - u) + (c - w) * (c - w) + dy * dy;
              if (d < best) {
                best = d;
                x = a + .5;
                y = landing;
                z = c + .5;
              }
              if (hit == null) break;
            }
            end = start;
          }
        }
      }
    }
    yaw = -scene.yaw;
    _velocity = 0;
    grounded = true;
    return best.isFinite;
  }

  void look(double dx, double dy) {
    yaw += dx * .004;
    pitch = (pitch - dy * .004).clamp(-1.54, 1.54);
  }

  /// One past the highest solid block over or under a place.
  double _roof(double a, double b) {
    final int column = area._column(a.floor(), b.floor());
    int end = box.y.$2 + 1;
    for (int k = area._offsets[column + 1] - 1; k >= area._offsets[column]; k--) {
      final int entry = area._runs[k], start = entry & 65535;
      if (start >= end) continue;
      if (_solid[entry >>> 16]) return end.toDouble();
      end = start;
    }
    return box.y.$1.toDouble();
  }

  /// Goes on where [old] stood. Only ground that is there now lifts the player.
  void resume(RegionWalk old) {
    x = old.x;
    y = old.y + old.area.floor - area.floor;
    z = old.z;
    pitch = old.pitch;
    yaw = old.yaw;
    fov = old.fov;
    _velocity = old._velocity;
    keys.addAll(old.keys);
    // Under the open sky the way out is on top, in a cave it is the next gap.
    if (_blocked(x, y, z) && old._roof(x, z) <= old.y + .01) y = math.max(y, _roof(x, z));
    for (double? top = _contact(x, y, z); top != null && top.isFinite && top > y; top = _contact(x, y, z)) {
      y = top;
    }
    grounded = old.grounded && _blocked(x, y - .02, z);
  }

  bool step(double seconds) {
    if (keys.isEmpty && grounded) return false;
    int key(String a, [String? b]) =>
        keys.contains(a) || keys.contains(b) ? 1 : 0;
    final forward = key('W', 'ARROWUP') - key('S', 'ARROWDOWN');
    final right = key('D') - key('A');
    final strafe = key('ARROWRIGHT') - key('ARROWLEFT');
    final speed =
        (key('SHIFT') == 1 ? 6.6 : 4.3) /
        (forward != 0 && right != 0 ? math.sqrt2 : 1);
    for (double left = seconds.clamp(0, .12); left > 0; left -= .012) {
      final dt = math.min(.012, left);
      yaw += strafe * dt * 1.8;
      final s = math.sin(yaw), c = math.cos(yaw);
      if (grounded && key('SPACE') == 1) {
        _velocity = 8.5;
        grounded = false;
      }
      void move(double a, double b) {
        if (_contact(a, y, b) case final top?) {
          if (!grounded ||
              top > y + 1 ||
              _blocked(a, top, b) ||
              _blocked(x, top, z)) {
            return;
          }
          y = top;
        }
        x = a;
        z = b;
      }

      move(x + speed * dt * (forward * s + right * c), z);
      move(x, z + speed * dt * (right * s - forward * c));
      if (area.missing(x.floor(), z.floor())) {
        _velocity = 0;
        grounded = true;
        continue;
      }
      _velocity = math.max(-32, _velocity - 26 * dt);
      final next = y + _velocity * dt;
      grounded = false;
      if (_contact(x, next, z) case final top?) {
        if (_velocity < 0) {
          grounded = true;
          y = top;
        }
        _velocity = 0;
      } else {
        y = next;
      }
    }
    return true;
  }

  // A small moving window avoids binary-searching the column runs at every
  // ray step. Zero is empty and material IDs are offset by one.
  late final Uint32List _cells = Uint32List(128 * 128 * 128);
  // Material IDs fit in 16 bits. Larger values point to a shared run of
  // neighboring faces, keeping empty steps and ordinary cubes inexpensive.
  static const int _extended = 65537;
  final List<_DrawRun> _extra = <_DrawRun>[];
  int _x = 0, _y = 0, _z = 0;
  // Vertical extent of the occupied cells.
  int _low = 128, _high = 0;
  bool _ready = false;

  // The web's list fillRange stores through a checked setter for each cell.
  void _fill(int from, int to, int value) {
    final Uint32List cells = _cells;
    for (int i = from; i < to; i++) {
      cells[i] = value;
    }
  }

  void _occupy(int column, int from, int to, int value) {
    _fill((column << 7) + from, (column << 7) + to, value);
    _low = math.min(_low, from);
    _high = math.max(_high, to);
  }

  void _cache() {
    if (_ready &&
        (x - _x - 64).abs() < 10 &&
        (y - _y - 64).abs() < 10 &&
        (z - _z - 64).abs() < 10) {
      return;
    }
    _x = x.floor() - 64;
    _y = y.floor() - 64;
    _z = z.floor() - 64;
    if (_ready) _fill(0, _cells.length, 0);
    _ready = true;
    _low = 128;
    _high = 0;
    for (
      int a = math.max(_x, box.x.$1);
      a <= math.min(_x + 127, box.x.$2);
      a++
    ) {
      for (
        int c = math.max(_z, box.z.$1);
        c <= math.min(_z + 127, box.z.$2);
        c++
      ) {
        final int i = area._column(a, c), column = ((a - _x) << 7) + c - _z;
        int end = math.min(_y + 128, box.y.$2 + 1);
        for (int k = area._offsets[i + 1] - 1; k >= area._offsets[i]; k--) {
          final int entry = area._runs[k], id = entry >>> 16;
          final int start = math.max(math.max(_y, box.y.$1), entry & 65535);
          if (start >= end) continue;
          if (area._air[id] == 0) _occupy(column, start - _y, end - _y, id + 1);
          end = start;
          if (end <= _y) break;
        }
      }
    }
    _extra.clear();
    final _OverhangView? view = scene._overhangs.slice(box);
    if (view == null) return;
    for (final _Target target in view.index.targets) {
      final int a = target.x - _x, c = target.z - _z;
      if (a < 0 || a >= 128 || c < 0 || c >= 128) continue;
      for (final _DrawRun run in view.column(target.x, target.z) ?? const <_DrawRun>[]) {
        if (run.parts.isEmpty) continue;
        final int lo = math.max(0, run.lo - _y), hi = math.min(128, run.hi - _y);
        if (lo >= hi) continue;
        _occupy((a << 7) + c, lo, hi, _extended + _extra.length);
        _extra.add(run);
      }
    }
  }

  /// Pinhole camera with horizontal field of view. Traverse voxel boundaries
  /// in distance order and continue through transparent texture samples.
  Pixels render(int width, int height) {
    _cache();
    final Pixels frame = Pixels(width, height);
    _rows(frame, 0, height);
    return frame;
  }

  /// The frame [render] draws, without holding up input.
  Future<Pixels?> finish(int width, int height, bool Function() active) async {
    await nextTurn();
    return active() ? glance(width, height, active) : null;
  }

  Future<Pixels?> glance(int width, int height, bool Function() active, [PaintPace? pace]) =>
      scene.region._paint(WalkJob(this, width, height), _begin, active, pace);

  void Function(int from, int to) _begin(Pixels frame) {
    _cache();
    return (int from, int to) => _rows(frame, from, to);
  }

  // A ray stays within 51 blocks, so it cannot leave the window of cells.
  @pragma('dart2js:index-bounds:trust')
  void _rows(Pixels frame, int top, int bottom) {
    final int width = frame.width, height = frame.height;
    final Uint32List cells = _cells, pixels = frame.rgba;
    final Float64List ray = scene._ray;
    final double scale = 2 * math.tan(fov * math.pi / 360) / width;
    final double sy = math.sin(yaw), cy = math.cos(yaw);
    final double sp = math.sin(pitch), cp = math.cos(pitch);
    final double eye = y + 1.62;
    final int origin = ((x.floor() - _x) << 14) + ((z.floor() - _z) << 7) + eye.floor() - _y;
    final double fx = x - x.floor(), fy = eye - eye.floor(), fz = z - z.floor();
    for (int j = top; j < bottom; j++) {
      final double v = (height / 2 - j - .5) * scale;
      final double dy = sp + v * cp, front = cp - v * sp;
      final double ay = 1 / math.max(1e-12, dy.abs());
      final double firstY = (dy > 0 ? 1 - fy : fy) * ay;
      final int stepY = dy > 0 ? 1 : -1;
      // A ray past the highest or lowest block meets nothing more.
      final double leave = math.max(0, (dy > 0 ? _y + _high - eye : eye - _y - _low) * ay) + .001;
      final int sky = RegionRenderer._shade(
        0xffffd9ab,
        (250 - 55 * dy).round().clamp(155, 255),
      );
      for (int i = 0; i < width; i++) {
        final double u = (i + .5 - width / 2) * scale;
        final double dx = sy * front + cy * u, dz = -cy * front + sy * u;
        final double ax = 1 / math.max(1e-12, dx.abs());
        final double az = 1 / math.max(1e-12, dz.abs());
        final int stepX = dx > 0 ? 16384 : -16384, stepZ = dz > 0 ? 128 : -128;
        double tx = (dx > 0 ? 1 - fx : fx) * ax, ty = firstY, tz = (dz > 0 ? 1 - fz : fz) * az;
        final double far = 51 / math.sqrt(1 + u * u + v * v);
        final double reach = far < leave ? far : leave;
        int cell = origin, color = sky;
        trace:
        while (true) {
          double t;
          int side, value;
          // Most steps are through air, so this loop holds nothing else.
          do {
            if (tx < ty && tx < tz) {
              t = tx;
              tx += ax;
              cell += stepX;
              side = 2;
            } else if (ty < tz) {
              t = ty;
              ty += ay;
              cell += stepY;
              side = 0;
            } else {
              t = tz;
              tz += az;
              cell += stepZ;
              side = 4;
            }
            if (t > reach) break trace;
            value = cells[cell];
          } while (value == 0);
          if (side == 2 ? dx > 0 : side == 0 ? dy > 0 : dz > 0) side++;
          final _DrawRun? run = value >= _extended ? _extra[value - _extended] : null;
          final int id = run == null ? value - 1 : run.id;
          final VoxelShape? shape = id < 0 ? null : scene._shapes[id];
          int texel = 0;
          double distance = t;
          if (run != null || shape != null) {
            ray[0] = x - ((cell >> 14) + _x);
            ray[1] = eye - ((cell & 127) + _y);
            ray[2] = z - (((cell >> 7) & 127) + _z);
            ray[3] = dx;
            ray[4] = dy;
            ray[5] = dz;
            ray[6] = t;
            ray[7] = math.min(tx, math.min(ty, tz));
            if (!scene._intersectCell(shape, id, run == null ? const <_Fragment>[] : run.parts, null, side)) continue;
            distance = scene._hit.t;
            texel = scene._hit.color;
            side = scene._hit.side;
          } else {
            final double a = side == 2 || side == 3 ? z + dz * t : x + dx * t;
            final double b = side < 2 ? z + dz * t : -(eye + dy * t);
            texel = scene._tile(id, side)[((b * 16).floor() & 15) * 16 + ((a * 16).floor() & 15)];
          }
          if (texel == 0) continue;
          final int light = const <int>[255, 132, 178, 215, 198, 182][side];
          final double haze = distance / far * 1.6 - .6;
          final double fog = haze <= 0 ? 0 : haze >= 1 ? 1 : haze;
          color =
              RegionRenderer._shade(texel, (light * (1 - fog)).round()) +
              (RegionRenderer._shade(sky, (fog * 255).round()) & 0xffffff);
          break;
        }
        pixels[j * width + i] = color;
      }
    }
  }
}
