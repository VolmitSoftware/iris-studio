part of 'recipes.dart';

/// Radius at a height along the crown, before hollowing or flattening.
double crownRadius(Json colony, Map<String,double> params, double t) =>
    colony['profile'] == null ? _Crown._form(colony['crown'],t) :
      recipeValue(colony['profile'],t,fallback:0,params:params);

/// The space that a colony grows into.
class _Crown {
  final _Vector base, axis, across, beside, near;
  final double? outward;
  final double trunk, sweep, radius, height, hollow, flat;
  final _Curve width;
  final CrownInfluence influence;
  const _Crown._(this.base, this.axis, this.across, this.beside, this.near, this.outward, this.trunk, this.sweep,
      this.radius, this.height, this.hollow, this.flat, this.width,this.influence);

  factory _Crown(_Brush brush) {
    double within(String name, double usual, num least, num most) => brush.read(name, usual).clamp(least, most).toDouble();
    const int long = PackLimits.MAX_PROCEDURAL_STEM_LENGTH;
    final _Vector axis = brush.turned(brush.facing);
    final _Vector across = axis.across(_Vector.heading(0, brush.facing));
    final double trunk = within('trunk', PartColony.trunk, 0, long), sweep = brush.read('sweep', PartColony.sweep);
    final Object? crown = brush.shape['crown'];
    final wind = brush.growth._step(brush.shape['bias']);
    final center = brush.from.at + brush.growth._step(brush.shape['avoid']);
    return _Crown._(
      brush.from.at,
      axis,
      across,
      axis.cross(across),
      brush.from.at + axis.times(trunk) + across.times(sweep),
      brush.from.outward,
      trunk,
      sweep,
      within('radius', PartColony.radius, PackLimits.MIN_PROCEDURAL_RADIUS, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS),
      within('height', PartColony.height, 1, long),
      within('hollow', PartColony.hollow, 0, .95),
      within('flatten', PartColony.flatten, 0, 1),
      brush.shape['profile'] == null ? (double t) => _form(crown, t) : brush.curve('profile', 0),
      CrownInfluence(wind.x,wind.y,wind.z,center.x,center.y,center.z,brush.read('clearance', PartColony.clearance)),
    );
  }

  static double _form(Object? crown, double t) => switch (crown) {
    'DOME' => math.sqrt(1 - t * t),
    'CONE' => 1 - .95 * t,
    'VASE' => t < .8 ? .15 + .85 * t / .8 : math.sqrt(1 - math.pow((t - .8) / .2, 2) * .75),
    'COLUMN' => 1,
    'UMBRELLA' => t < .72 ? 0 : 1 - .35 * (t - .72) / .28,
    'TIERS' => t * 3 % 1 < .72 ? 0 : 1 - .25 * math.min(2, (t * 3).floor()),
    'ROUND' || _ => math.sqrt(math.max(0, 1 - (2 * t - 1) * (2 * t - 1))),
  };

  bool _holds(double t, double u, double w) {
    if (t < 0 || t > 1) return false;
    final double wide = width(t);
    return wide > 0 && u * u + w * w <= wide * wide;
  }

  /// Up to [count] spots all through the crown.
  List<_Vector> scatter(int count, math.Random random) {
    final List<_Vector> spots = <_Vector>[];
    for (int left = count * 40; left > 0 && spots.length < count; left--) {
      final double t = random.nextDouble(), u = random.nextDouble() * 2 - 1, w = random.nextDouble() * 2 - 1;
      if (!_holds(t, u, w) || hollow > 0 && _holds(.5 + (t - .5) / hollow, u / hollow, w / hollow)) continue;
      final point = near + axis.times(t * height) + across.times(u * radius) + beside.times(w * radius * (1 - flat));
      if (!influence.excludes(point.x,point.y,point.z)) spots.add(point);
    }
    return spots;
  }

  /// The middle of the trunk, which bends toward a crown that is off to one side.
  _Vector trunkAt(int blocks) {
    final double bent = trunk <= 0 ? 0 : blocks / trunk;
    return base + axis.times(blocks.toDouble()) + across.times(sweep * .6 * bent * bent);
  }

  /// From the near end of the crown to the far one.
  double along(_Vector at) => ((at - near).dot(axis) / height).clamp(0, 1);

  /// From the middle line of the crown to its edge.
  double out(_Vector at) {
    final _Vector offset = at - near;
    return math.min(1, (offset - axis.times(offset.dot(axis))).length / radius);
  }

  double? away(_Vector at) {
    final _Vector offset = at - near;
    return offset.x * offset.x + offset.z * offset.z < .75 * .75 ? outward : offset.azimuth;
  }
}

/// A free spot in the crown and the branch that is nearest to it.
class _Pull {
  /// Rounds that it pulls without a branch coming nearer.
  static const int patient = 5;
  final _Vector spot;
  int nearest = 0, patience = patient;
  double distance = double.infinity;
  _Pull(this.spot);
}

/// The branches of a colony: a tree of nodes about a block apart, each after the one it grows from.
class _Boughs {
  final _Crown crown;
  final List<_Vector> at = <_Vector>[], _ways = <_Vector>[];
  final List<int> parents = <int>[];
  final List<List<int>> children = <List<int>>[];

  /// How many nodes hang on each, and how far each is from the base.
  late final List<int> loads;
  late final List<double> distances;

  /// The nodes from the base to a tip along the branches that carry the most.
  late final List<int> main;
  final double avoidance;
  final bool Function(_BlockPoint) occupied;
  _Boughs(this.crown, this.avoidance, this.occupied);

  double steer(_Vector at, int axis) {
    if (avoidance <= 0) return 0;
    final (x, y, z) = at.key;
    bool obstacle(int step) => occupied((x + (axis == 0 ? step : 0), y + (axis == 1 ? step : 0), z + (axis == 2 ? step : 0)));
    return FormRules.steer(avoidance, obstacle(-1), obstacle(1), obstacle(-2), obstacle(2));
  }

  bool get isFull => at.length >= PackLimits.MAX_PROCEDURAL_COLONY_NODES;

  void _add(_Vector position, int parent, _Vector way) {
    if (parent >= 0) children[parent].add(at.length);
    at.add(position);
    parents.add(parent);
    _ways.add(way);
    children.add(<int>[]);
  }

  void rise(double gnarl, int seed) {
    _add(crown.trunkAt(0), -1, crown.axis);
    for (int step = 1; step <= _nearest(crown.trunk); step++) {
      final double sway = gnarl * math.min(1, step / 3) * 1.5;
      double swayed(int side) => sway * (_line(step * .4, seed + side) * 2 - 1);
      final _Vector position = crown.trunkAt(step) + crown.across.times(swayed(1)) + crown.beside.times(swayed(2));
      _add(position, at.length - 1, (position - at.last).unitOr(crown.axis));
    }
  }

  /// Each spot pulls the branch that is nearest to it, until one comes within [spacing].
  void spread(List<_Vector> spots, {required double spacing, required double reach, required double gnarl, required _Curve droop, required int seed}) {
    final List<_Pull> pulls = <_Pull>[for (final _Vector spot in spots) _Pull(spot)];
    // Only the end of the trunk splits.
    int measured = at.length - 1;
    while (pulls.isNotEmpty && !isFull) {
      for (final _Pull pull in pulls) {
        for (int node = measured; node < at.length; node++) {
          final double distance = (at[node] - pull.spot).length;
          if (distance >= pull.distance) continue;
          pull
            ..distance = distance
            ..nearest = node
            ..patience = _Pull.patient;
        }
      }
      measured = at.length;
      pulls.removeWhere((_Pull pull) => pull.distance <= spacing || pull.patience <= 0);
      if (pulls.isEmpty) return;
      final double noticed = math.max(reach, pulls.map((_Pull pull) => pull.distance).reduce(math.min));
      final SplayTreeMap<int, _Vector> pulled = SplayTreeMap<int, _Vector>();
      for (final _Pull pull in pulls) {
        pull.patience--;
        if (pull.distance > noticed) continue;
        final _Vector way = (pull.spot - at[pull.nearest]).unitOr(crown.axis);
        pulled.update(pull.nearest, (_Vector sum) => sum + way, ifAbsent: () => way);
      }
      for (final MapEntry<int, _Vector>(key: int node, value: _Vector sum) in pulled.entries) {
        if (isFull) return;
        final _Vector toward = sum.unitOr(_ways[node]);
        final p = at[node];
        double knot(int axis) =>
            steer(p, axis) + crown.influence.force(axis, p.x, p.y, p.z) + gnarl * 1.6 * (_hash(node, axis, 0, seed + 3) - .5);
        final _Vector way = (toward + _ways[node].times(.35) + _up.times(-droop(crown.out(at[node]))) + _Vector(knot(0), knot(1), knot(2)))
            .unitOr(toward);
        final _Vector next = at[node] + way;
        if (!crown.influence.excludes(next.x, next.y, next.z) &&
            (avoidance <= 0 || !occupied(next.key)) &&
            children[node].every((int other) => (at[other] - next).length >= .5)) {
          _add(next, node, way);
        }
      }
      if (measured == at.length && pulls.every((_Pull pull) => pull.patience <= 0)) return;
    }
  }

  /// Evens out the steps that the branches grew in.
  void _even() {
    final List<_Vector> before = at.toList();
    for (int node = 1; node < at.length; node++) {
      if (isTip(node)) continue;
      _Vector sum = const _Vector(0, 0, 0);
      for (final int child in children[node]) {
        sum += before[child];
      }
      at[node] = before[node].times(.5) + (before[parents[node]] + sum.times(1 / children[node].length)).times(.25);
    }
  }

  void finish() {
    _even();
    _even();
    loads = List<int>.filled(at.length, 1);
    for (int node = at.length - 1; node > 0; node--) {
      loads[parents[node]] += loads[node];
    }
    distances = List<double>.filled(at.length, 0);
    for (int node = 1; node < at.length; node++) {
      distances[node] = distances[parents[node]] + (at[node] - at[parents[node]]).length;
    }
    main = <int>[0];
    while (!isTip(main.last)) {
      main.add(children[main.last].reduce((int a, int b) => loads[b] > loads[a] ? b : a));
    }
  }

  double get length => distances[main.last];
  bool isTip(int node) => children[node].isEmpty;
  _Vector heading(int node) => node == 0 ? crown.axis : (at[node] - at[parents[node]]).unitOr(crown.axis);

  /// The nodes from the last fork to [tip].
  List<int> _twig(int tip) {
    final List<int> nodes = <int>[tip];
    for (int node = tip; node != 0 && (node == tip || children[node].length == 1); node = parents[node]) {
      nodes.add(parents[node]);
    }
    return nodes.reversed.toList();
  }

  /// Each branch from its fork to its tip.
  Iterable<_Host> get twigs sync* {
    for (int tip = 0; tip < at.length; tip++) {
      if (!isTip(tip)) continue;
      final List<int> nodes = _twig(tip);
      yield _Host((double t) {
        final int node = nodes[_nearest(t.clamp(0, 1) * (nodes.length - 1))];
        final (int x, int y, int z) = at[node].key;
        return _Spot(
          _Vector(x.toDouble(), y.toDouble(), z.toDouble()),
          heading(node),
          outward: crown.away(at[node]),
          t: crown.along(at[node]),
          length: length,
        );
      }, distances[tip] - distances[nodes.first]);
    }
  }

  _Host get host => _Host((double t) {
    final double place = t.clamp(0, 1) * (main.length - 1);
    final int i = place.floor(), next = main[math.min(main.length - 1, i + 1)];
    final _Vector middle = at[main[i]] + (at[next] - at[main[i]]).times(place - i);
    return _Spot(middle, heading(next), outward: crown.away(middle), t: t, length: length);
  }, length);
}

extension _GrownColony on Growth {
  _Host _colony(_Brush brush, int depth) {
    final _Crown crown = _Crown(brush);
    final double spacing = math.max(1, brush.read('spacing', PartColony.spacing));
    final double gnarl = brush.read('gnarl', PartColony.gnarl);
    final int points = brush.read('points', PartColony.points).round().clamp(1, PackLimits.MAX_PROCEDURAL_COLONY_POINTS);
    final avoidance = brush.read('avoidance', PartColony.avoidance);
    final sunlight = brush.read('sunlight', PartColony.sunlight);
    final targets = crown.scatter(points, _random);
    if (avoidance > 0) targets.removeWhere((p) => _cells.containsKey(p.key));
    if (sunlight > 0) {
      final lit = _skyColumns();
      targets.removeWhere((p) => !lit(p.key) && _random.nextDouble() < sunlight);
    }
    final _Boughs boughs = _Boughs(crown, avoidance, _cells.containsKey)
      ..rise(gnarl, brush.seed)
      ..spread(
        targets,
        spacing: spacing,
        reach: math.max(spacing, brush.given('reach') ?? double.infinity),
        gnarl: gnarl,
        droop: brush.curve('droop', PartColony.droop),
        seed: brush.seed,
      )
      ..finish();
    final double thick = brush.read('trunkRadius', PartColony.trunkRadius);
    final double taper = brush.read('taper', PartColony.taper)
        .clamp(PackLimits.MIN_PROCEDURAL_COLONY_TAPER, PackLimits.MAX_PROCEDURAL_COLONY_TAPER)
        .toDouble();
    double radius(int node) => thick * math.pow(boughs.loads[node] / boughs.loads.first, 1 / taper);
    final double farthest = boughs.distances.fold(1, math.max);
    final List<int> thinFirst = <int>[for (int node = 1; node < boughs.at.length; node++) node]
      ..sort((int a, int b) => boughs.loads[a] == boughs.loads[b] ? a - b : boughs.loads[a] - boughs.loads[b]);
    for (final int node in thinFirst) {
      if (_full) break;
      _bough(brush, boughs, node, radius(node), farthest);
    }
    for (int node = 0; node < boughs.at.length; node++) {
      if (boughs.isTip(node)) _tips.add((boughs.at[node].key, boughs.heading(node), brush.handed.role));
    }
    if (_part(brush.shape['part']) case final Json tip) {
      for (final _Host twig in boughs.twigs) {
        if (_full) break;
        _growPlaced(tip, '${brush.key}.colony.part', _Place.on(twig, twig.spotAt(1)), brush.handed, depth + 1);
      }
    }
    clipped = clipped || boughs.isFull;
    return boughs.host;
  }

  void _bough(_Brush brush, _Boughs boughs, int node, double radius, double farthest) {
    final _Vector from = boughs.at[boughs.parents[node]], span = boughs.at[node] - from;
    final double start = boughs.distances[boughs.parents[node]];
    double along(double t) => math.min(1, (start + span.length * t) / farthest);
    if (radius > _thin) {
      final int steps = math.max(1, (span.length / _drawnEvery).ceil());
      for (int step = 0; step <= steps && !_full; step++) {
        _ball(brush, boughs.crown, from + span.times(step / steps), radius, along(step / steps));
      }
    }
    // A thin ball can miss every block, so the blocks that the line passes are always there.
    final (int x, int y, int z) = from.key;
    final (int endX, int endY, int endZ) = boughs.at[node].key;
    final List<int> block = <int>[x, y, z], end = <int>[endX, endY, endZ];
    final List<double> begin = <double>[from.x, from.y, from.z], way = <double>[span.x, span.y, span.z];
    double t = 0;
    while (true) {
      _samples++;
      _place(brush, (block[0], block[1], block[2]), along(t), 0, middle: from + span.times(t));
      int? next;
      double nearest = double.infinity;
      for (int axis = 0; axis < 3; axis++) {
        if (block[axis] == end[axis]) continue;
        final double crossing = (block[axis] + .5 * (end[axis] - block[axis]).sign - begin[axis]) / way[axis];
        if (crossing < nearest) {
          nearest = crossing;
          next = axis;
        }
      }
      if (next == null) return;
      block[next] += (end[next] - block[next]).sign;
      t = nearest;
    }
  }

  void _ball(_Brush brush, _Crown crown, _Vector middle, double radius, double along) {
    for (int x = (middle.x - radius).ceil(); x <= middle.x + radius; x++) {
      for (int y = (middle.y - radius).ceil(); y <= middle.y + radius; y++) {
        final double dx = x - middle.x, dy = y - middle.y, left = radius * radius - dx * dx - dy * dy;
        if (left < 0) continue;
        final double deep = math.sqrt(left);
        for (int z = (middle.z - deep).ceil(); z <= middle.z + deep; z++) {
          _samples++;
          final _Vector at = _Vector(x.toDouble(), y.toDouble(), z.toDouble());
          // Nothing goes below the block that it grows from.
          if ((at - crown.base).dot(crown.axis) < -.5) continue;
          _place(brush, (x, y, z), along, (at - middle).length / (radius + 1), middle: middle);
        }
      }
    }
  }
}
