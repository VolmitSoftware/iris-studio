import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'bound_maps.dart';
import 'height_fields.dart';
import 'host.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'noise.dart';
import 'pack.dart';
import 'preview_inputs.dart';
import 'sketch.dart';
import 'sketch_noise.dart';
import 'water_config.dart';
import 'water_sketch.dart';

part 'water_courses.dart';
part 'water_land.dart';
part 'water_passages.dart';

/// Blocks between two points of a course.
const double _step = 4;

/// An arm of open water: a sea inlet or a channel of a delta.
class WaterLine {
  final HydrologyFeature feature;

  /// The settings that its water, bed and banks follow.
  final Json section;
  final List<double> xs, zs, half, depth;
  const WaterLine(this.feature, this.section, this.xs, this.zs, this.half, this.depth);

  /// Calls [wet] for every column in the water with its depth.
  void cut(double west, double north, double scale, int size, void Function(int index, double depth) wet) {
    final Map<int, double> found = <int, double>{};
    for (int p = 1; p < xs.length; p++) {
      final double ax = xs[p - 1], az = zs[p - 1], dx = xs[p] - ax, dz = zs[p] - az, square = math.max(1e-6, dx * dx + dz * dz);
      _disc(ax + dx / 2, az + dz / 2, math.max(half[p - 1], half[p]) + math.sqrt(square) / 2, west, north, scale, size, (int index, double x, double z) {
        final double t = (((x - ax) * dx + (z - az) * dz) / square).clamp(0, 1), offX = x - ax - t * dx, offZ = z - az - t * dz;
        final double apart = math.sqrt(offX * offX + offZ * offZ) / (half[p - 1] + (half[p] - half[p - 1]) * t);
        if (apart < 1) found[index] = math.max(found[index] ?? 0, (depth[p - 1] + (depth[p] - depth[p - 1]) * t) * (1 - apart * apart));
      });
    }
    found.forEach(wet);
  }
}

void _disc(double x, double z, double reach, double west, double north, double scale, int size,
    void Function(int index, double x, double z) visit) {
  final int u0 = math.max(0, ((x - reach - west) / scale).ceil()), u1 = math.min(size - 1, ((x + reach - west) / scale).floor());
  final int v0 = math.max(0, ((z - reach - north) / scale).ceil()), v1 = math.min(size - 1, ((z + reach - north) / scale).floor());
  for (int v = v0; v <= v1; v++) {
    for (int u = u0; u <= u1; u++) {
      visit(v * size + u, west + u * scale, north + v * scale);
    }
  }
}

/// The settings of one kind of underground water within the limits of Iris.
class _Settings {
  final Json row;
  final String _path;
  const _Settings(this.row, this._path);

  double _held(String key, num value) {
    final (num low, num high) = waterLimits('underground.$_path.$key') ?? (1, HydrologySettings.MAX_REACH_EXTENT);
    return value.clamp(low, high).toDouble();
  }

  double number(String key, num usual) => _held(key, numberOr(row[key], usual));
  (double, double) range(String key, List<num> usual) {
    final Object? value = row[key];
    final bool given = value is List && value.length == 2;
    final double low = _held(key, numberOr(given ? value.first : null, usual.first));
    return (low, math.max(low, _held(key, numberOr(given ? value.last : null, usual.last))));
  }
}

double _between((double, double) range, double share) => range.$1 + (range.$2 - range.$1) * share;

/// The inlets, deltas and water caves of a dimension. Every square of 512 blocks is planned on its own.
class WaterPlan {
  static const int _square = 512, _cells = _square ~/ WaterLand.cell;

  /// Cells around a square in which a passage looks for rock.
  static const int _around = 6;

  final WaterCourses courses;
  final WaterLand land;
  final SketchNoise noise;
  final List<WaterLine> lines = <WaterLine>[];
  final List<WaterCave> caves = <WaterCave>[];

  /// The height of the sea and the lowest block above the floor of the world.
  final int sea, _bedrock;
  WaterPlan._(this.courses, this.land, this.noise, this.sea, this._bedrock);

  WaterSketch get _rivers => courses.rivers;
  double get _density => _rivers.density;

  /// The water of a square of [blocks] and the open water that reaches it from the squares around, or null where nothing but plain rivers and ponds can be.
  static WaterPlan? of(WaterCourses courses, Pack pack, int seed, Json dimension, Map<String, Json> docs, WorldHeight bounds, NoiseAtlas? noise,
      double west, double north, double blocks) {
    final Json hydro = courses.rivers.hydro;
    final Json underground = objectOrEmpty(hydro['underground']);
    final Json inlets = objectOrEmpty(underground['seaInlets']),
        grottos = objectOrEmpty(underground['grottos']),
        sinking = objectOrEmpty(underground['sinkingRivers']);
    final bool carved = mantleWaterEnabled(dimension);
    final bool hasInlets = flagOr(inlets['enabled'], IrisSeaInlets.enabled),
        hasGrottos = carved && flagOr(grottos['enabled'], IrisGrottos.enabled),
        hasSinking = carved && flagOr(sinking['enabled'], IrisSinkingRivers.enabled);
    if (!hasInlets && !hasGrottos && !hasSinking && !courses.rivers.tiers.any((Json tier) => _arms(tier) > 1)) return null;
    // Only the regions of a close map meet, and only at a coast does open water cross their border.
    final int beyond = blocks <= _square && courses.land.hasSea(west - _square, north - _square, blocks + 2 * _square) ? bankReach : 0;
    final int x0 = ((west - beyond) / _square).floor(), z0 = ((north - beyond) / _square).floor();
    final int x1 = ((west + blocks - 1 + beyond) / _square).floor(), z1 = ((north + blocks - 1 + beyond) / _square).floor();
    // The outermost cells of the land are not smoothed with all of their neighbours.
    const int margin = _around + 1;
    final int size = (math.max(x1 - x0, z1 - z0) + 1) * _cells + 2 * margin;
    final WaterPlan plan = WaterPlan._(
        courses,
        WaterLand.sample(pack, seed, dimension, docs, noise, x0 * _cells - margin, z0 * _cells - margin, size),
        SketchNoise(seed), bounds.sea - bounds.floor, bounds.floor);
    for (int wz = z0; wz <= z1; wz++) {
      for (int wx = x0; wx <= x1; wx++) {
        final _Square square = _Square(plan, wx * _cells, wz * _cells);
        final bool beside = (wx + 1) * _square <= west || wx * _square >= west + blocks || (wz + 1) * _square <= north || wz * _square >= north + blocks;
        if (square.hasCoast) {
          square.deltas();
          if (hasInlets) square.inlets(_Settings(inlets, 'seaInlets'));
          if (hasGrottos && !beside) square.grottos(_Settings(grottos, 'grottos'));
        }
        if (hasSinking && !beside) square.sinkingRiver(_Settings(sinking, 'sinkingRivers'));
      }
    }
    return plan;
  }
}

typedef _Site = ({int cell, double x, double z});

/// Places on the coast at which an inlet may begin before it is left out, as in Iris.
const int _tries = 24;

/// One square of the plan while its water is laid out.
class _Square {
  final WaterPlan plan;

  /// Its first cell, counted as the cells of [WaterLand] are.
  final int left, top;

  /// How many lines and caves the squares before it have, which must not change its own.
  final int _lines, _caves;
  _Square(this.plan, this.left, this.top)
      : _lines = plan.lines.length,
        _caves = plan.caves.length;

  late final WaterLand land = plan.land.part(left - WaterPlan._around, top - WaterPlan._around, _cells + 2 * WaterPlan._around);
  SketchNoise get noise => plan.noise;
  static const int _cells = WaterPlan._cells;

  int _at(int i, int j) => (top - land.top + j) * land.size + left - land.left + i;
  double _x(int index) => (land.left + index % land.size) * WaterLand.cell.toDouble();
  double _z(int index) => (land.top + index ~/ land.size) * WaterLand.cell.toDouble();

  bool _inside(double x, double z, double margin) =>
      x >= left * WaterLand.cell + margin &&
      x < (left + _cells) * WaterLand.cell - margin &&
      z >= top * WaterLand.cell + margin &&
      z < (top + _cells) * WaterLand.cell - margin;

  late final List<int> _shore = <int>[
    for (int j = 0; j < _cells; j++)
      for (int i = 0; i < _cells; i++)
        if (_at(i, j) case final int index when land.coastal(index) && land.open(index)) index,
  ];
  bool get hasCoast => _shore.isNotEmpty;

  double _chance(double x, double z, int salt) => noise.point(x.floorToDouble(), z.floorToDouble(), salt);

  /// The shore cells that [fits] accepts, one for each cell of a grid of [spacing] blocks: the best by [worth], then the nearest to a random place.
  List<_Site> _sites(double spacing, int salt, bool Function(int index) fits, [double Function(int index)? worth]) {
    final Map<(double, double), (int, double, double)> best = <(double, double), (int, double, double)>{};
    for (final int index in _shore) {
      if (!fits(index)) continue;
      final double x = _x(index), z = _z(index);
      final double sx = (x / spacing).floorToDouble(), sz = (z / spacing).floorToDouble();
      if (noise.point(sx, sz, salt) >= plan._density) continue;
      final double dx = (sx + noise.point(sx, sz, salt + 1)) * spacing - x, dz = (sz + noise.point(sx, sz, salt + 2)) * spacing - z;
      final double value = worth?.call(index) ?? 0, apart = dx * dx + dz * dz;
      final (int, double, double)? other = best[(sx, sz)];
      if (other == null || value > other.$2 || value == other.$2 && apart < other.$3) best[(sx, sz)] = (index, value, apart);
    }
    return <_Site>[for (final (int index, _, _) in best.values) (cell: index, x: _x(index), z: _z(index))];
  }

  /// The water in and around the square, with the blocks that an inlet keeps away from it.
  List<(double x, double z, double apart)> _streams() {
    final List<(double, double, double)> found = <(double, double, double)>[];
    void add(double x, double z, double apart) {
      if (_inside(x, z, -apart - 32)) found.add((x, z, apart));
    }

    for (final WaterReach reach in plan.courses.reaches) {
      final int last = reach.xs.length - 1;
      final double beside = math.min(24, numberOr(plan._rivers.tiers[reach.rank]['bankBand'], IrisHydrologyTier.bankBand)) + 4;
      for (int p = 0; p <= last; p++) {
        double along(double from, double to) => from + (to - from) * p / last;
        final (double water, _) = plan._rivers.reachOf(reach.rank, reach.catchment, along(reach.tideFrom, reach.tideTo), along(reach.grownFrom, reach.grownTo));
        add(reach.xs[p], reach.zs[p], water + (reach.levels[math.min(p, last - 1)] <= 2 ? 8 : beside));
      }
    }
    for (final WaterPool pool in plan.courses.pools) {
      if (pool.shape.isEmpty) add(pool.x, pool.z, pool.radius + 28);
      for (final int spot in pool.shape) {
        final (int i, int j) = WaterCourses._place(spot);
        add(i * 8, j * 8, 40);
      }
    }
    for (final WaterLine arm in plan.lines.skip(_lines)) {
      for (int p = 0; p < arm.xs.length; p++) {
        add(arm.xs[p], arm.zs[p], arm.half[p] + 8);
      }
    }
    return found;
  }

  void inlets(_Settings settings) {
    final double spacing = settings.number('spacing', IrisSeaInlets.spacing).clamp(IrisSeaInlets.spacingRange.min, IrisSeaInlets.spacingRange.max).toDouble();
    final double band = settings.number('bankBand', IrisSeaInlets.bankBand);
    final double highest = math.min(settings.number('maximumBankHeight', IrisSeaInlets.maximumBankHeight), band * 1.7);
    final (double, double) length = settings.range('length', IrisSeaInlets.length),
        mouth = settings.range('mouthHalfWidth', IrisSeaInlets.mouthHalfWidth),
        head = settings.range('headHalfWidth', IrisSeaInlets.headHalfWidth),
        depth = settings.range('depth', IrisSeaInlets.depth);
    final double bend = settings.number('meanderWidth', IrisSeaInlets.meanderWidth),
        taper = settings.number('taper', IrisSeaInlets.taper),
        sway = settings.number('widthVariation', IrisSeaInlets.widthVariation);
    final Json tier = plan._rivers.tiers.firstOrNull ?? const <String, dynamic>{};
    final Json section = <String, dynamic>{
      for (final String key in const <String>['materials', 'decorators', 'waterfallMinDrop']) key: ?tier[key],
      'bankBand': band,
      'bankStyle': settings.row['bankStyle'] ?? IrisSeaInlets.bankStyle,
    };
    final List<(double x, double z, double apart)> streams = _streams();
    final Uint8List taken = Uint8List(land.ground.length);
    for (final (double x, double z, double apart) in streams) {
      _disc(x, z, apart + 4, land.left * WaterLand.cell.toDouble(), land.top * WaterLand.cell.toDouble(), WaterLand.cell.toDouble(), land.size,
          (int index, double cx, double cz) {
        if ((cx - x) * (cx - x) + (cz - z) * (cz - z) < (apart + 4) * (apart + 4)) taken[index] = 1;
      });
    }
    bool low(int index) => !land.sea(index) && land.open(index) && land.ground[index] <= highest;
    final List<_Site> sites = _sites(spacing, 101, low);
    if (sites.isEmpty) return;
    // Each inlet keeps to the cells that lie clearly nearer to it than to the next one.
    final double between = mouth.$2 + head.$2 + 8;
    final Int32List owner = Int32List(land.ground.length)..fillRange(0, land.ground.length, -1);
    final List<int> order = <int>[];
    for (int j = 1; j < _cells - 1; j++) {
      for (int i = 1; i < _cells - 1; i++) {
        final int index = _at(i, j);
        if (!low(index) || taken[index] == 1 || !_inside(_x(index), _z(index), head.$2 + 4)) continue;
        double nearest = double.infinity, next = double.infinity;
        for (final (int s, _Site site) in sites.indexed) {
          final double dx = site.x - _x(index), dz = site.z - _z(index), apart = math.sqrt(dx * dx + dz * dz);
          if (apart < nearest) {
            next = nearest;
            nearest = apart;
            owner[index] = s;
          } else {
            next = math.min(next, apart);
          }
        }
        if (nearest + between > next) owner[index] = -1;
        order.add(index);
      }
    }
    order.sort((int a, int b) => land.coast[a].compareTo(land.coast[b]));
    for (final (int s, _Site site) in sites.indexed) {
      final double wanted = _between(length, _chance(site.x, site.z, 104));
      final double wide = _between(mouth, _chance(site.x, site.z, 105)), narrow = _between(head, _chance(site.x, site.z, 106)),
          deep = _between(depth, _chance(site.x, site.z, 107)), phase = _chance(site.x, site.z, 108) * 2 * math.pi;
      List<double> widths(int last) => <double>[
            for (int p = 0; p <= last; p++)
              math.max(1.5, (narrow + (wide - narrow) * math.pow(p / last, taper)) * (1 + sway * math.sin(p * _step * 2 * math.pi / 57 + phase)) * math.min(1, (p + 1) / 3)),
          ];
      (List<double>, List<double>)? arm(int start) {
        final List<int>? cells = _trace(order, owner, s, start, length.$1, wanted);
        if (cells == null) return null;
        final (List<double> xs, List<double> zs) = _wind(cells, bend, site);
        final List<double> half = widths(xs.length - 1);
        // Its bends can still lead it to a river. It then starts below that place.
        int from = xs.length;
        while (from > 0 &&
            streams.every(((double x, double z, double apart) stream) {
              final double dx = stream.$1 - xs[from - 1], dz = stream.$2 - zs[from - 1], apart = stream.$3 + half[from - 1];
              return dx * dx + dz * dz >= apart * apart;
            })) {
          from--;
        }
        return (xs.length - from) * _step < length.$1 ? null : (xs.sublist(from), zs.sublist(from));
      }

      double apart(int index) => math.pow(_x(index) - site.x, 2).toDouble() + math.pow(_z(index) - site.z, 2);
      final List<int> starts = <int>[
        for (final int index in _shore)
          if (owner[index] == s) index,
      ]..sort((int a, int b) => apart(a).compareTo(apart(b)));
      final (List<double>, List<double>)? course = starts.take(_tries).map(arm).nonNulls.firstOrNull;
      if (course == null) continue;
      final (List<double> xs, List<double> zs) = course;
      final int last = xs.length - 1;
      plan.lines.add(WaterLine(HydrologyFeatures.seaInlet, section, xs, zs, widths(last), <double>[
        for (int p = 0; p <= last; p++) 1 + (depth.$1 + (deep - depth.$1) * math.min(1, 2 * p / last) - 1) * math.min(1, math.min(p, last - p) / 4),
      ]));
    }
  }

  /// The cheapest way from the sea at [start] over the lowest land, from its inland end to the sea.
  List<int>? _trace(List<int> order, Int32List owner, int own, int start, double shortest, double wanted) {
    final Map<int, (double cost, double length, int from)> reached = <int, (double, double, int)>{start: (0, WaterLand.cell.toDouble(), -1)};
    int chosen = start;
    double cheapest = double.infinity, longest = 0;
    for (final int current in order) {
      final (double, double, int)? here = reached[current];
      if (here == null) continue;
      final (double cost, double length, _) = here;
      if (length >= wanted) {
        if (longest < wanted || cost / length < cheapest) {
          chosen = current;
          cheapest = cost / length;
          longest = length;
        }
        continue;
      }
      if (length > longest) {
        chosen = current;
        longest = length;
      }
      for (int dj = -1; dj <= 1; dj++) {
        for (int di = -1; di <= 1; di++) {
          final int next = current + dj * land.size + di;
          if (owner[next] != own || land.coast[next] <= land.coast[current]) continue;
          final double span = di != 0 && dj != 0 ? WaterLand.cell * math.sqrt2 : WaterLand.cell.toDouble();
          final double total = cost + span * (land.ground[next] + 12 * noise(_x(next) / 80, _z(next) / 80, 61));
          if (total < (reached[next]?.$1 ?? double.infinity)) reached[next] = (total, length + span, current);
        }
      }
    }
    if (longest < shortest || land.coast[chosen] < .4 * longest) return null;
    final List<int> cells = <int>[];
    for (int cell = chosen; cell >= 0; cell = reached[cell]!.$3) {
      cells.add(cell);
    }
    cells.add(<int>[start - 1, start + 1, start - land.size, start + land.size].firstWhere(land.sea));
    return cells;
  }

  /// A smooth line through [cells] whose bends are those of a river with the half-width [bend].
  (List<double>, List<double>) _wind(List<int> cells, double bend, _Site site) {
    List<double> xs = <double>[for (final int cell in cells) _x(cell)], zs = <double>[for (final int cell in cells) _z(cell)];
    for (int pass = 0; pass < 3; pass++) {
      List<double> rounded(List<double> line) => <double>[
            line.first,
            for (int p = 0; p < line.length - 1; p++) ...<double>[.75 * line[p] + .25 * line[p + 1], .25 * line[p] + .75 * line[p + 1]],
            line.last,
          ];
      xs = rounded(xs);
      zs = rounded(zs);
    }
    final List<double> outX = <double>[], outZ = <double>[];
    double walked = 0, wanted = 0, total = 0;
    for (int p = 1; p < xs.length; p++) {
      total += math.sqrt(math.pow(xs[p] - xs[p - 1], 2) + math.pow(zs[p] - zs[p - 1], 2));
    }
    final double wave = 24 * bend, phase = _chance(site.x, site.z, 109) * 2 * math.pi;
    for (int p = 1; p < xs.length; p++) {
      final double dx = xs[p] - xs[p - 1], dz = zs[p] - zs[p - 1], span = math.sqrt(dx * dx + dz * dz);
      if (span == 0) continue;
      while (wanted <= walked + span) {
        final double t = (wanted - walked) / span;
        final double swing = .12 * wave * math.sin(wanted * 2 * math.pi / wave + phase) * math.min(1, math.min(wanted, total - wanted) / 32);
        outX.add(xs[p - 1] + dx * t - dz / span * swing);
        outZ.add(zs[p - 1] + dz * t + dx / span * swing);
        wanted += _step;
      }
      walked += span;
    }
    return (outX, outZ);
  }
}

int _arms(Json tier) => numberOr(objectOrEmpty(tier['delta'])['channels'], IrisHydrologyDelta.channels).round();

/// A place in the middle of a channel, with the stretch it lies on. [heading] follows the channel to higher land.
typedef _Course = ({double x, double z, double heading, Json tier, int rank, double half, WaterReach reach});

extension _Courses on _Square {
  /// The channels in the square, met every 16 blocks or so.
  Iterable<_Course> _courses(bool Function(int index) wanted) sync* {
    for (final WaterReach reach in plan.courses.reaches) {
      if (reach.xs.length < 5) continue;
      for (final int p in const <int>[1, 3]) {
        final double x = reach.xs[p], z = reach.zs[p];
        if (!_inside(x, z, 2.0 * WaterLand.cell) || !wanted(land.at(x, z))) continue;
        yield (
          x: x,
          z: z,
          heading: math.atan2(reach.zs[p - 1] - z, reach.xs[p - 1] - x),
          tier: plan._rivers.tiers[reach.rank],
          rank: reach.rank,
          half: plan._rivers.halfWidth(reach.rank, reach.catchment, reach.grownTo),
          reach: reach,
        );
      }
    }
  }

  /// The arms that a river splits into on low ground before the sea.
  void deltas() {
    final double fill = plan._rivers.fill;
    final Set<WaterReach> split = <WaterReach>{};
    for (final _Course mouth in _courses((int index) => !land.sea(index)).where((_Course course) => course.reach.mouth)) {
      final int count = _arms(mouth.tier);
      if (count < 2 || !split.add(mouth.reach)) continue;
      final Json delta = objectOrEmpty(mouth.tier['delta']);
      final double spread = numberOr(delta['spreadDegrees'], IrisHydrologyDelta.spreadDegrees) * math.pi / 180,
          reach = numberOr(delta['length'], IrisHydrologyDelta.length).toDouble();
      double x = mouth.x, z = mouth.z, walked = 0;
      final double most = math.min(estuaryLength(mouth.tier), .8 * reach);
      up:
      for (WaterReach? at = mouth.reach; at != null; at = at.above) {
        for (int p = at.xs.length - 1; p >= 0; p--) {
          final double nx = at.xs[p], nz = at.zs[p], span = math.sqrt((nx - x) * (nx - x) + (nz - z) * (nz - z));
          if (walked == 0 && p > 1 && identical(at, mouth.reach)) continue;
          if (walked + span > most || land.height(nx, nz) > fill || !_inside(nx, nz, mouth.half + 4)) break up;
          walked += span;
          x = nx;
          z = nz;
        }
      }
      final double seaward = math.atan2(mouth.reach.zs.last - z, mouth.reach.xs.last - x), half = math.max(1.5, mouth.half / math.sqrt(count));
      for (int arm = 0; arm < count; arm++) {
        final int pair = arm ~/ 2 + 1, pairs = (count + 1) ~/ 2;
        double turned = (arm.isEven ? 1 : -1) * spread * pair / pairs * (.8 + .2 * _chance(x + arm, z, 141));
        final List<double> xs = <double>[x], zs = <double>[z];
        bool arrived = false;
        for (double walked = 0; walked < reach && !arrived; walked += _step) {
          final double heading = seaward + turned + .25 * math.sin(walked / 14 + arm);
          xs.add(xs.last + math.cos(heading) * _step);
          zs.add(zs.last + math.sin(heading) * _step);
          turned *= .96;
          final double ground = land.height(xs.last, zs.last);
          if (ground > fill || !_inside(xs.last, zs.last, half + 2)) break;
          arrived = ground < 0;
        }
        if (!arrived) continue;
        plan.lines.add(WaterLine(HydrologyFeatures.mouth, mouth.tier, xs, zs, List<double>.filled(xs.length, half),
            List<double>.filled(xs.length, math.max(1, half * numberOr(mouth.tier['depthRatio'], IrisHydrologyTier.depthRatio)))));
      }
    }
  }
}
