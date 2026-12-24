part of 'recipes.dart';

/// The least radius that takes more than the blocks on the middle line.
const double _thin = .5;

/// How far apart a stem or a branch is drawn, in blocks.
const double _drawnEvery = .25;

/// How far out a spot is on a slice of a shape.
double _norm(Object? section, double u, double w) {
  final double a = u.abs(), b = w.abs();
  return switch (section) {
    'SQUARE' => math.max(a, b),
    'DIAMOND' => a + b,
    'HEX' => math.max(b, a * math.sqrt(3) / 2 + b / 2),
    'ROUND' || _ => math.sqrt(a * a + b * b),
  };
}

extension _GrownSolids on Growth {
  _Host _stem(_Brush brush) {
    final _Spot from = brush.from;
    final double share = brush.read('lengthScale', PartStem.lengthScale);
    final double length =
        (share > 0 && from.length > 0 ? from.length * share : brush.read('length', PartStem.length))
            .clamp(1, PackLimits.MAX_PROCEDURAL_STEM_LENGTH)
            .toDouble();
    // The first and the last block count too.
    final double path = length - 1;
    final int last = math.max(2, (path / _drawnEvery).ceil());
    final double radius = brush.read('radius', PartStem.radius);
    final double rough = brush.read('roughness', PartStem.roughness), jitter = brush.read('jitter', PartStem.jitter);
    final double lean = math.tan(brush.read('lean', PartStem.lean).clamp(-85, 85) * math.pi / 180);
    final double bend = brush.read('bend', PartStem.bend) * math.pi / 180;
    final double droop = brush.read('droop', PartStem.droop), sway = brush.read('sway', PartStem.sway);
    final double wave = brush.read('wave', PartStem.wave), waves = brush.read('wavePeriods', PartStem.wavePeriods);
    final double turns = brush.read('helixTurns', PartStem.helixTurns), phase = _random.nextDouble();
    final _Curve taper = brush.curve('taper', PartStem.taper), coil = brush.curve('helixRadius', PartStem.helixRadius);
    final _Curve leant = brush.curve('leanCurve', PartStem.leanCurve), bent = brush.curve('bendCurve', PartStem.bendCurve);
    final double facing = brush.facing;
    final _Vector heading = brush.turned(from.heading.isUpright ? facing : from.heading.azimuth);
    final _Vector toward = heading.across(_Vector.heading(0, facing)), beside = heading.cross(toward);
    final List<_Vector> middles = <_Vector>[], headings = <_Vector>[];
    _Vector base = from.at;
    for (int i = 0; i <= last; i++) {
      final double t = i / last;
      if (i > 0) {
        final double angle = bend * bent((i - .5) / last);
        base += (heading.times(math.cos(angle)) + toward.times(math.sin(angle))).times(path / last);
      }
      double swayed(int side) => sway * (_line(t * path * .35, brush.seed + side) * 2 - 1);
      final double turn = 2 * math.pi * turns * t, wide = coil(t);
      middles.add(
        base +
            toward.times(path * lean * leant(t) + wide * math.cos(turn) + swayed(1)) +
            beside.times(wide * math.sin(turn) + wave * math.sin(2 * math.pi * (waves * t + phase)) + swayed(2)) +
            _up.times(-droop * path * t * t),
      );
    }
    for (int i = 0; i <= last; i++) {
      headings.add((middles[math.min(last, i + 1)] - middles[math.max(0, i - 1)]).unitOr(i > 0 ? headings.last : heading));
    }
    for (int i = 0; i <= last && !_full; i++) {
      final double t = i / last, r = radius * taper(t);
      if (r <= _thin && rough <= 0) {
        _samples++;
        _place(brush, middles[i].key, t, 0, middle: middles[i]);
      } else {
        _slice(brush, middles[i], headings[i], math.max(_thin, r), t, rough, jitter);
      }
    }
    _tips.add((middles.last.key, headings.last, brush.handed.role));
    return _Host((double t) {
      final double place = t.clamp(0, 1).toDouble() * last;
      final int i = place.floor();
      final _Vector way = headings[i], next = middles[math.min(last, i + 1)];
      return _Spot(
        middles[i] + (next - middles[i]).times(place - i),
        way,
        outward: way.isUpright ? facing : way.azimuth,
        t: t,
        length: length,
      );
    }, length);
  }

  /// A slice at a right angle to [heading], thick enough to touch the next one.
  void _slice(_Brush brush, _Vector middle, _Vector heading, double radius, double t, double rough, double jitter) {
    const double thick = _drawnEvery / 2 + .5;
    final double behind = t == 0 ? .5 : thick, ahead = t == 1 ? .5 : thick;
    final Object? section = brush.shape['section'];
    final bool square = section == 'SQUARE';
    final int side = math.max(1, _nearest(radius * 2));
    final double shift = square && side.isEven ? .5 : 0, wide = square ? side / 2 : radius;
    final int reach = math.min((radius * (1 + rough) + 1.5).ceil(), PackLimits.MAX_PROCEDURAL_REACH);
    final _Vector across = heading.across(const _Vector(1, 0, 0)), beside = heading.cross(across);
    final _BlockPoint core = middle.key;
    final List<double> way = <double>[heading.x, heading.y, heading.z];
    final List<double> off = <double>[core.$1 - middle.x, core.$2 - middle.y, core.$3 - middle.z];
    final List<int> step = <int>[0, 0, 0];
    // Along the axis that the heading is nearest to, a slice is only a few blocks deep.
    final int deep = way[1].abs() >= way[0].abs() && way[1].abs() >= way[2].abs() ? 1 : (way[0].abs() >= way[2].abs() ? 0 : 2);
    final int first = deep == 0 ? 1 : 0, second = deep == 2 ? 1 : 2;
    for (int i = -reach; i <= reach && !_full; i++) {
      step[first] = i;
      for (int j = -reach; j <= reach; j++) {
        step[second] = j;
        final double level = (i + off[first]) * way[first] + (j + off[second]) * way[second];
        final double from = (-behind - level) / way[deep] - off[deep], to = (ahead - level) / way[deep] - off[deep];
        final int end = math.min(reach, (math.max(from, to) + 1e-9).floor());
        for (int k = math.max(-reach, (math.min(from, to) - 1e-9).ceil()); k <= end; k++) {
          _samples++;
          step[deep] = k;
          final _Vector out = _Vector(step[0] + off[0], step[1] + off[1], step[2] + off[2]);
          final double edge = _norm(section, out.dot(across) - shift, out.dot(beside) - shift);
          final _BlockPoint at = (core.$1 + step[0], core.$2 + step[1], core.$3 + step[2]);
          double limit = wide;
          if (rough > 0) limit += (_hash(at.$1, at.$2, at.$3, brush.seed + 3) - .5) * rough * (radius + 1);
          // The middle stays, however thin the part is.
          if (at != core) {
            if (edge > limit) continue;
            if (jitter > 0 && edge > limit - 1 && _hash(at.$1, at.$2, at.$3, brush.seed + 4) < jitter / 2) continue;
          }
          _place(brush, at, t, math.min(edge, limit) / (limit + 1), middle: middle);
        }
      }
    }
  }

  _Host _blob(_Brush brush) {
    final _Vector middle = brush.from.at;
    double size(String name, double usual) => brush.read(name, usual).clamp(0, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS).toDouble();
    final double radius = size('radius', PartBlob.radius), up = size('height', radius), down = size('depth', up);
    final double wide = math.max(.05, radius * brush.read('stretchX', PartBlob.stretchX));
    final double long = math.max(.05, radius * brush.read('stretchZ', PartBlob.stretchZ));
    final double shell = brush.read('shell', PartBlob.shell);
    final double rough = brush.read('roughness', PartBlob.roughness), jitter = brush.read('jitter', PartBlob.jitter);
    final double outward = brush.from.outward ?? _random.nextDouble() * 360;
    final _Curve? profile = brush.shape['profile'] == null ? null : brush.curve('profile', 0);
    final Object? section = brush.shape['section'];
    double share(double y) => (y + down + .5) / (up + down + 1);

    /// Where 1 is the surface.
    double edge(int x, int y, int z) {
      final double height = y - middle.y, over = height / ((height < 0 ? down : up) + .5);
      if (over.abs() > 1) return double.infinity;
      final double width = profile == null ? math.sqrt(1 - over * over) : profile(share(height));
      return width <= 0 ? double.infinity : _norm(section, (x - middle.x) / wide, (z - middle.z) / long) / width;
    }

    bool inside(int x, int y, int z) =>
        edge(x, y, z) <= 1 + (rough > 0 ? (_hash(x, y, z, brush.seed + 3) - .5) * rough * 1.2 : 0);
    final int thick = math.max(1, _nearest(shell));
    final List<_BlockPoint> ways = <_BlockPoint>[
      for (final (int x, int z) in _sides) (x, 0, z),
      (0, 1, 0),
      if (!brush.flag('open', PartBlob.open)) (0, -1, 0),
    ];
    bool nearSurface(int x, int y, int z) {
      for (int step = 1; step <= thick; step++) {
        for (final (int east, int rise, int south) in ways) {
          if (!inside(x + east * step, y + rise * step, z + south * step)) return true;
        }
      }
      return false;
    }

    final (int cx, int cy, int cz) = middle.key;
    int reach(double radius) => math.min((radius * (1 + rough) + 1).ceil(), PackLimits.MAX_PROCEDURAL_REACH);
    final int east = reach(wide), south = reach(long);
    for (int y = cy - down.ceil() - 1; y <= cy + up.ceil() + 1; y++) {
      for (int x = cx - east; x <= cx + east && !_full; x++) {
        for (int z = cz - south; z <= cz + south; z++) {
          _samples++;
          if (!inside(x, y, z) || shell > 0 && !nearSurface(x, y, z)) continue;
          if (jitter > 0 &&
              edge(x, y, z) > 1 - 1 / (math.max(wide, long) + 1) &&
              _hash(x, y, z, brush.seed + 4) < jitter * .35) {
            continue;
          }
          final double height = y - middle.y;
          final _Vector out = _Vector(
            (x - middle.x) / (wide + 1),
            height / ((height < 0 ? down : up) + 1),
            (z - middle.z) / (long + 1),
          );
          _place(brush, (x, y, z), share(height), out.length, middle: _Vector(middle.x, y.toDouble(), middle.z));
        }
      }
    }
    final double length = up + down + 1;
    return _Host(
      (double t) => _Spot(middle + _up.times(t.clamp(0, 1) * (up + down) - down), _up, outward: outward, t: t, length: length),
      length,
    );
  }
}
