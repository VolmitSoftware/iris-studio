part of 'water_plan.dart';

/// One winding passage of a [WaterCave], described at points along its middle.
class WaterArm {
  final List<double> xs, zs, half, roof;

  /// Blocks from the water down to the floor. Below 0 the floor stands dry above the water.
  final List<double> deep;
  final List<int> level;
  const WaterArm(this.xs, this.zs, this.half, this.roof, this.deep, this.level);
}

/// What a cave leaves of a column: its lowest open block, its water and its highest open block. Water falls from [spill] where that is above the water.
typedef WaterCut = void Function(int index, int low, int level, int high, int spill);

/// A grotto, or the cave that a sinking river ends in.
class WaterCave {
  final HydrologyFeature feature;

  /// The settings that its water and bed follow where it lies open.
  final Json section;
  final double roughness;
  final List<WaterArm> arms;
  const WaterCave(this.feature, this.section, this.roughness, this.arms);

  void cut(double west, double north, double scale, int size, SketchNoise noise, WaterCut open) {
    final Map<int, (double, int, double, double, int)> found = <int, (double, int, double, double, int)>{};
    for (final WaterArm arm in arms) {
      for (int p = 0; p < arm.xs.length; p++) {
        final double x0 = arm.xs[p], z0 = arm.zs[p];
        final int level = arm.level[p], above = p == 0 ? level : arm.level[p - 1];
        final double reach = arm.half[p] * (1 + .3 * roughness);
        _disc(x0, z0, reach, west, north, scale, size, (int index, double x, double z) {
          final double away = (x - x0) * (x - x0) + (z - z0) * (z - z0);
          if (away >= reach * reach) return;
          final double rough = noise(x / 9, z / 9, 62) * 2 - 1;
          final double apart = math.sqrt(away) / (arm.half[p] * (1 + .3 * roughness * rough));
          if (apart >= 1) return;
          final double arch = math.sqrt(1 - apart * apart);
          final double deep = arm.deep[p], low = level - (deep > 0 ? deep * arch : deep);
          final double high = level + arm.roof[p] * arch * (1 + .25 * roughness * rough);
          final (double, int, double, double, int)? other = found[index];
          final int spill = apart < .7 ? above : level;
          found[index] = other == null
              ? (apart, level, low, high, spill)
              : apart < other.$1
                  ? (apart, level, math.min(low, other.$3), math.max(high, other.$4), spill)
                  : (other.$1, other.$2, math.min(low, other.$3), math.max(high, other.$4), other.$5);
        });
      }
    }
    found.forEach((int index, (double, int, double, double, int) column) {
      open(index, column.$3.ceil(), column.$2, column.$4.floor(), column.$5);
    });
  }
}

/// Opens a column of rock from [low] to [high] over a solid floor and fills it with [contents]. A run lasts from its height to the next one.
List<(int, int)> hollowed(List<(int, int)> runs, int low, int high, List<(int, int)> contents) {
  int after = -1;
  for (final (int from, int id) in runs) {
    if (from <= high + 1) after = id;
  }
  return <(int, int)>[
    for (final (int, int) run in runs)
      if (run.$1 < low - 3) run,
    if (low > 3) (low - 3, -1),
    ...contents,
    (high + 1, after),
    for (final (int, int) run in runs)
      if (run.$1 > high + 1) run,
  ];
}

/// Takes the next point of a passage, or refuses it.
typedef _Room = bool Function(double x, double z, double walked);

extension _Passages on _Square {
  /// Walks from a place in steps, bends as it goes and turns aside where [room] refuses the way ahead.
  (List<double>, List<double>) _walk(double x, double z, double heading, double length, double wave, double phase, double angle,
      double Function(double x, double z, double base) lead, _Room room) {
    final List<double> xs = <double>[x], zs = <double>[z];
    double base = heading, facing = heading;
    for (double walked = _step; walked <= length; walked += _step) {
      base = lead(x, z, base);
      final double bend = angle * math.min(1, walked / 24) * (math.sin(walked * 2 * math.pi / wave + phase) + .35 * math.sin(walked * 4.7 * math.pi / wave + 2 * phase));
      final double turn = _turn(base + bend - facing).clamp(-.3, .3);
      bool moved = false;
      for (int option = 0; option <= 8 && !moved; option++) {
        final double next = facing + turn + (option.isEven ? -1 : 1) * (bend >= 0 ? 1 : -1) * .45 * ((option + 1) ~/ 2);
        final double nx = x + math.cos(next) * _step, nz = z + math.sin(next) * _step;
        if (!room(nx, nz, walked) || !_clear(xs, zs, xs.length - 8, nx, nz, 18)) continue;
        facing = next;
        xs.add(x = nx);
        zs.add(z = nz);
        moved = true;
      }
      if (!moved) break;
    }
    return (xs, zs);
  }

  double _turn(double angle) => math.atan2(math.sin(angle), math.cos(angle));

  bool _clear(List<double> xs, List<double> zs, int count, double x, double z, double apart) {
    for (int p = 0; p < count; p++) {
      if ((xs[p] - x) * (xs[p] - x) + (zs[p] - z) * (zs[p] - z) < apart * apart) return false;
    }
    return true;
  }

  bool _clearOfCaves(double x, double z, double apart) => plan.caves.skip(_caves).every((WaterCave cave) =>
      cave.arms.every((WaterArm arm) => _clear(arm.xs, arm.zs, arm.xs.length, x, z, apart)));

  bool _clearOfLines(double x, double z, double apart) => plan.lines.skip(_lines).every((WaterLine line) => _clear(line.xs, line.zs, line.xs.length, x, z, apart));

  /// The highest ground within 100 blocks.
  double _peak(int index) {
    double highest = 0;
    for (int dj = -WaterPlan._around; dj <= WaterPlan._around; dj++) {
      for (int di = -WaterPlan._around; di <= WaterPlan._around; di++) {
        highest = math.max(highest, land.ground[index + dj * land.size + di]);
      }
    }
    return highest;
  }

  void grottos(_Settings settings) {
    final double spacing = settings.number('spacing', IrisGrottos.spacing);
    final (double, double) length = settings.range('length', IrisGrottos.length),
        radius = settings.range('radius', IrisGrottos.radius),
        headroom = settings.range('headroom', IrisGrottos.headroom),
        mouth = settings.range('mouthWidth', IrisGrottos.mouthWidth);
    final double roughness = settings.number('roughness', IrisGrottos.roughness);
    final int sides = settings.number('arms', IrisGrottos.arms).round();
    final Map<int, double> peaks = <int, double>{};
    double peak(int index) => peaks[index] ??= _peak(index);
    final List<_Site> sites = _sites(spacing, 121, (int index) => peak(index) >= headroom.$2 + 8, (int index) => (peak(index) / 12).floorToDouble())
      ..sort((_Site a, _Site b) => peak(b.cell).compareTo(peak(a.cell)));
    for (final _Site site in sites) {
      if (!_clearOfCaves(site.x, site.z, 5.4 * radius.$2 + 74) || !_clearOfLines(site.x, site.z, 44)) continue;
      double roll(int salt) => _chance(site.x, site.z, salt);
      final double wanted = _between(length, roll(124));
      double along(double walked, int salt) => noise(site.x + walked / 34, site.z, salt);
      double width(double walked) => _between(radius, along(walked, 63)) + 7 * _cavern(walked, roll(125));
      double lead(double x, double z, double base) {
        final double away = land.inland(x, z), up = land.uphill(x, z);
        return math.atan2(math.sin(away) + .6 * math.sin(up), math.cos(away) + .6 * math.cos(up));
      }

      bool room(double x, double z, double walked) =>
          _inside(x, z, radius.$2 + 12) &&
          land.toSea(x, z) >= math.min(14, .4 * walked) &&
          land.height(x, z) >= (walked > 56 ? headroom.$1 + 4 : 0) &&
          _clearOfCaves(x, z, 2 * radius.$2 + 12) &&
          _clearOfLines(x, z, radius.$2 + 20);
      final double inland = land.inland(site.x, site.z);
      final (List<double> xs, List<double> zs) = _walk(site.x, site.z, inland, wanted, 48 + 36 * roll(126), 2 * math.pi * roll(127), 1.1, lead, room);
      if ((xs.length - 1) * _step < length.$1) continue;
      final int offshore = 4;
      final List<double> allX = <double>[for (int p = offshore; p > 0; p--) site.x - math.cos(inland) * _step * p, ...xs];
      final List<double> allZ = <double>[for (int p = offshore; p > 0; p--) site.z - math.sin(inland) * _step * p, ...zs];
      final double door = _between(mouth, roll(128)), end = (xs.length - 1) * _step;
      final List<WaterArm> arms = <WaterArm>[
        _arm(allX, allZ, (double s) {
          final double walked = s - offshore * _step, funnel = (walked / 26).clamp(0, 1).toDouble(), bump = _cavern(walked, roll(125));
          return (
            door + (width(walked) - door) * funnel,
            _between(headroom, along(walked, 64)) + 9 * bump,
            (3 + 3 * along(walked, 65) + 3 * bump) - (end - walked < 14 ? (14 - end + walked) * .6 : 0),
          );
        }),
      ];
      for (int side = 0; side < sides; side++) {
        if (roll(130 + 4 * side) >= .65) continue;
        final int from = (xs.length * (.25 + .5 * roll(131 + 4 * side))).floor();
        final double share = .3 + .3 * roll(132 + 4 * side), swing = (side.isEven ? 1 : -1) * (.95 + .8 * roll(133 + 4 * side));
        final double heading = math.atan2(zs[math.min(from + 1, zs.length - 1)] - zs[from], xs[math.min(from + 1, xs.length - 1)] - xs[from]) + swing;
        final (List<double> armX, List<double> armZ) = _walk(xs[from], zs[from], heading, math.max(28, share * wanted), 60, 2 * math.pi * roll(129), .7,
            (double x, double z, double base) => base, (double x, double z, double walked) => room(x, z, 60) && (walked < 24 || _clear(xs, zs, xs.length, x, z, 18)));
        if ((armX.length - 1) * _step < 28) continue;
        final double close = (armX.length - 1) * _step;
        arms.add(_arm(armX, armZ, (double s) => (
              _between(radius, .7 * along(s, 66)),
              _between(headroom, .7 * along(s, 67)),
              3 + 2 * along(s, 65) - (close - s < 12 ? (12 - close + s) * .5 : 0),
            )));
      }
      plan.caves.add(WaterCave(HydrologyFeatures.grotto, _bare(plan._rivers.tiers.firstOrNull), roughness, arms));
    }
  }

  /// How much of a cavern there is after [walked] blocks, from 0 to 1.
  double _cavern(double walked, double phase) {
    final double past = ((walked / 90 + phase) % 1 - .5) * 90 / 14;
    return walked < 30 ? 0 : math.exp(-past * past);
  }

  /// A passage at the height of the sea that stays 4 blocks below the ground once it has a roof.
  WaterArm _arm(List<double> xs, List<double> zs, (double, double, double) Function(double along) shape) {
    final List<double> half = <double>[], roof = <double>[], deep = <double>[];
    for (int p = 0; p < xs.length; p++) {
      final (double wide, double high, double down) = shape(p * _step);
      final double over = land.height(xs[p], zs[p]) - 4;
      half.add(math.max(2.5, wide));
      roof.add(over > 3 ? math.min(high, over) : high);
      deep.add(down);
    }
    return WaterArm(xs, zs, half, roof, deep, List<int>.filled(xs.length, plan.sea));
  }

  /// The bed and the water of [tier] without its banks.
  Json _bare(Json? tier) => <String, dynamic>{
        for (final String key in const <String>['materials', 'fluid', 'waterfallMinDrop']) key: ?tier?[key],
        'bankBand': 0,
      };

  /// A side river that leaves the surface under a hillside of this square.
  void sinkingRiver(_Settings settings) {
    if (noise.point(left.toDouble(), top.toDouble(), 151) >= settings.number('chance', IrisSinkingRivers.chance)) return;
    final (double, double) length = settings.range('length', IrisSinkingRivers.length),
        drop = settings.range('drop', IrisSinkingRivers.drop),
        radius = settings.range('radius', IrisSinkingRivers.radius),
        headroom = settings.range('headroom', IrisSinkingRivers.headroom),
        fall = settings.range('fallHeight', IrisSinkingRivers.fallHeight),
        hall = settings.range('hallRadius', IrisSinkingRivers.hallRadius);
    final double lowest = math.max(settings.number('lowestY', IrisSinkingRivers.lowestY) - plan._bedrock, 12) + 8;
    final double roughness = settings.number('roughness', IrisSinkingRivers.roughness);
    final List<(double, _Course)> places = <(double, _Course)>[];
    for (final _Course course in _courses((int index) => !land.sea(index))) {
      if (course.rank == plan._rivers.tiers.length - 1) continue;
      final double rise = _peakNear(course.x, course.z) - land.height(course.x, course.z);
      if (rise < headroom.$1 + 4) continue;
      places.add(((rise / 8).floorToDouble() + _chance(course.x, course.z, 152), course));
    }
    places.sort((((double, _Course) a, (double, _Course) b) => b.$1.compareTo(a.$1)));
    for (final (_, _Course course) in places.take(6)) {
      double roll(int salt) => _chance(course.x, course.z, salt);
      final double entrance = land.height(course.x, course.z) - numberOr(course.tier['inset'], IrisHydrologyTier.inset);
      final int start = plan.sea + entrance.round();
      final double hallHalf = _between(hall, roll(153)), hallSpan = 2.3 * hallHalf;
      final double deep = math.min(_between(drop, roll(154)), start - lowest);
      if (deep < drop.$1) continue;
      final double wanted = math.max(_between(length, roll(155)), 60 + hallSpan);
      // Rapids lead down through the mouth, then falls follow between level runs.
      final List<(double, int)> steps = <(double, int)>[];
      int left = deep.round();
      for (double at = 8; at < 56 && left > 0; at += 8) {
        steps.add((at, math.min(2, left)));
        left -= math.min(2, left);
      }
      final List<int> falls = <int>[];
      while (left > 0) {
        final double share = _chance(course.x + falls.length, course.z, 156);
        int height = math.min(left, _between(fall, share * share).round());
        if (left - height < fall.$1) height = left;
        falls.add(height);
        left -= height;
      }
      final double runs = math.max(13, (wanted - hallSpan - 60) / (falls.length + 1));
      for (final (int f, int height) in falls.indexed) {
        steps.add((60 + runs * (f + .5 + .4 * _chance(course.x + f, course.z, 157)), height));
      }
      int levelAt(double walked) {
        int level = start;
        for (final (double at, int height) in steps) {
          if (at <= walked) level -= height;
        }
        return level;
      }

      double lead(double x, double z, double base) => base + _turn(land.uphill(x, z) - base).clamp(-.15, .15) * (_inside(x, z, 90) ? .5 : 0) +
          (_inside(x, z, 60) ? 0 : _turn(math.atan2(top * 16 + 256 - z, this.left * 16 + 256 - x) - base).clamp(-.3, .3));
      bool room(double x, double z, double walked) {
        final double over = plan.sea + land.height(x, z) - levelAt(walked);
        return _inside(x, z, radius.$2 + 6) && over >= (walked < 60 ? 1 : headroom.$1 + 5) && _clearOfCaves(x, z, 2 * radius.$2 + 12);
      }

      final double wave = 90 + 60 * roll(158);
      final (List<double> xs, List<double> zs) = _walk(course.x, course.z, course.heading, wanted, wave, 2 * math.pi * roll(159), .8, lead, room);
      final double end = (xs.length - 1) * _step;
      if (end < length.$1 || start - levelAt(end - hallSpan) < drop.$1) continue;
      double along(double walked, int salt) => noise(course.x + walked / 30, course.z, salt);
      final List<double> half = <double>[], roof = <double>[], floor = <double>[];
      final List<int> level = <int>[];
      final double door = course.half + .5, middle = end - .55 * hallSpan;
      double ceiling = 0;
      for (int p = 0; p < xs.length; p++) {
        final double walked = p * _step, inside = (walked / 22).clamp(0, 1).toDouble();
        final double off = (walked - middle) / (.38 * hallSpan), room = math.exp(-off * off * off * off);
        final double wide = door + (_between(radius, along(walked, 68)) - door) * inside;
        level.add(levelAt(math.min(walked, end - hallSpan)));
        half.add(math.max(2, wide + room * math.max(0, hallHalf - wide)));
        final double high = _between(headroom, along(walked, 69));
        ceiling = math.max(level.last + high + room * math.max(0, 5 + .75 * hallHalf - high), ceiling - 1.1 * _step);
        final double over = plan.sea + land.height(xs[p], zs[p]) - 4;
        if (over > level.last + 3 && walked > 24) ceiling = math.min(ceiling, over);
        roof.add(ceiling - level.last);
        floor.add(2.2 + 1.8 * along(walked, 70) + 3 * room - (end - walked < 13 ? (13 - end + walked) * .5 : 0));
      }
      plan.caves.add(WaterCave(HydrologyFeatures.sinkingRiver, _bare(course.tier), roughness, <WaterArm>[WaterArm(xs, zs, half, roof, floor, level)]));
      return;
    }
  }

  double _peakNear(double x, double z) {
    double highest = 0;
    for (int dj = -3; dj <= 3; dj++) {
      for (int di = -3; di <= 3; di++) {
        highest = math.max(highest, land.height(x + di * WaterLand.cell, z + dj * WaterLand.cell));
      }
    }
    return highest;
  }
}
