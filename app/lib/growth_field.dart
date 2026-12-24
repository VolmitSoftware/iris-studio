part of 'recipes.dart';

/// A split through a field, [offset] blocks from the middle and open for a share of the way in.
/// What is beyond it has lost some of its height.
typedef _Crack = ({_Vector normal, double offset, double depth, double slip});

/// The form of a field, measured from the block it stands on.
class _Form {
  final double radius, stretch, lean, erosion, scale, ledges, terrace, undercut;
  final int layers, seed;

  /// 1 when it stands on its spot, -1 when it hangs from there.
  final int way;
  final _Vector along, dip;
  final _Curve? profile;
  final List<double> tops;
  final List<(_Vector, double)> facets;
  final List<_Crack> cracks;
  const _Form._({
    required this.radius,
    required this.stretch,
    required this.lean,
    required this.erosion,
    required this.scale,
    required this.ledges,
    required this.terrace,
    required this.undercut,
    required this.layers,
    required this.seed,
    required this.way,
    required this.along,
    required this.dip,
    required this.profile,
    required this.tops,
    required this.facets,
    required this.cracks,
  });

  factory _Form(_Brush brush) {
    final math.Random random = brush.growth._random;
    double drawn(double from, double to) => _blend(from, to, random.nextDouble());
    int many(String name, double usual, int most) => _nearest(brush.read(name, usual)).clamp(0, most);
    final double height = brush.read('height', PartField.height);
    final double radius = brush.read('radius', PartField.radius)
        .clamp(PackLimits.MIN_PROCEDURAL_RADIUS, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS)
        .toDouble();
    final int layers = _nearest(height.abs()).clamp(1, PackLimits.MAX_PROCEDURAL_STEM_LENGTH);
    final double ledges = brush.portion('ledges', PartField.ledges);
    final double tilt = ledges > 0 ? math.tan(brush.read('dip', PartField.dip).clamp(-80, 80) * math.pi / 180) : 0;
    // Enough of them for any dip.
    final int rows = ledges > 0 ? 4 * layers + 8 * radius.ceil() + 8 : 0;
    double top = -rows / 2;
    return _Form._(
      radius: radius,
      stretch: brush.read('stretch', PartField.stretch).clamp(1, PackLimits.MAX_PROCEDURAL_FIELD_STRETCH).toDouble(),
      lean: brush.read('lean', PartField.lean),
      erosion: brush.portion('erosion', PartField.erosion),
      scale: math.max(1, brush.read('scale', PartField.scale)),
      ledges: ledges,
      terrace: brush.read('terraces', PartField.terraces),
      undercut: brush.portion('undercut', PartField.undercut),
      layers: layers,
      seed: brush.seed,
      way: height < 0 ? -1 : 1,
      along: _Vector.heading(0, brush.facing),
      dip: _Vector.heading(0, drawn(0, 360)).times(tilt),
      profile: brush.shape['profile'] == null ? null : brush.curve('profile', 0),
      tops: <double>[
        for (int i = 0; i < rows; i++)
          top += math.max(1, brush.growth._given(brush.shape['layer'] ?? PartField.layer, 0)!),
      ],
      facets: _facets(many('facets', PartField.facets, PackLimits.MAX_PROCEDURAL_FIELD_FACETS), drawn),
      cracks: _cracks(many('cracks', PartField.cracks, PackLimits.MAX_PROCEDURAL_FIELD_CRACKS), radius, drawn),
    );
  }

  /// One over the top, walls that may lean out over their foot, and slopes between them.
  static List<(_Vector, double)> _facets(int count, double Function(double from, double to) drawn) {
    final double start = drawn(0, 360);
    final int walls = (count * .6).ceil();
    return <(_Vector, double)>[
      for (int i = 0; i < count; i++)
        if (i == 0)
          (_Vector.heading(drawn(62, 86), start), drawn(.72, .9))
        else if (i <= walls)
          (_Vector.heading(drawn(-30, 22), start + (i + drawn(-.3, .3)) * 360 / walls), drawn(.55, .9))
        else
          (_Vector.heading(drawn(28, 58), start + i * _golden), drawn(.62, .85)),
    ];
  }

  static List<_Crack> _cracks(int count, double radius, double Function(double from, double to) drawn) {
    final double start = drawn(0, 360);
    return <_Crack>[
      for (int i = 0; i < count; i++)
        (
          normal: _Vector.heading(drawn(-24, 24), start + i * _golden),
          offset: drawn(.05, .55) * radius,
          depth: drawn(.35, .8),
          slip: drawn(0, .3),
        ),
    ];
  }

  double get _depth => radius * erosion * .75;
  double get _middle => layers * .45;
  int get reach =>
      math.min((radius * stretch * (1 + erosion * .75 / 2) + lean.abs()).ceil() + 1, PackLimits.MAX_PROCEDURAL_REACH);

  _Vector middle(double t) => along.times(lean * t) + _up.times(t * (layers - 1));

  /// How far from the middle line a spot is, less far along a stretched form.
  double _across(double x, double z, double t) {
    final double east = x - along.x * lean * t, south = z - along.z * lean * t;
    final double lengthwise = (east * along.x + south * along.z) / stretch, sideways = east * along.z - south * along.x;
    return math.sqrt(lengthwise * lengthwise + sideways * sideways);
  }

  double _width(double t) {
    if (profile case final _Curve own) return own(t);
    // The flat faces are the form then.
    if (facets.isNotEmpty) return 1;
    return t < .28 ? .86 + .14 * t / .28 : math.sqrt(math.max(0, 1 - math.pow((t - .28) / .72, 2)));
  }

  double edge(int x, int y, int z) {
    final double t = (y + .5) / layers;
    return math.min(1, _across(x.toDouble(), z.toDouble(), t) / (_width(t) * radius + 1));
  }

  double _beyond(_Crack crack, int x, int y, int z) =>
      x * crack.normal.x + (y - _middle) * crack.normal.y + z * crack.normal.z - crack.offset;

  bool isSolid(int x, int y, int z) {
    final double depth = _depth, bend = math.min(depth, scale);
    final double widest = profile == null ? 1 : PackLimits.MAX_PROCEDURAL_PROFILE.toDouble();
    // Too far out for any noise to reach, which is most of the grid around a stretched form.
    if (_across(x.toDouble(), z.toDouble(), (y + .5) / layers) > widest * radius + .4 * depth + .75 * bend + lean.abs()) return false;
    double east = x.toDouble(), up = y + .5, south = z.toDouble();
    if (depth > 0) {
      east += bend * (_smooth(x, y, z, scale * 1.7, seed) - .5);
      south += bend * (_smooth(x, y, z, scale * 1.7, seed + 1) - .5);
      up += math.min(bend, layers * .3) * _smooth(x, y / 2, z, scale * 1.7, seed + 2);
    }
    final double stepped = terrace > 1 ? ((up / terrace).floor() + .5) * terrace : up;
    double t = stepped / layers;
    for (final _Crack crack in cracks) {
      if (_beyond(crack, x, y, z) > 0) t = math.max(t, stepped / (layers * (1 - crack.slip)));
    }
    if (t > 1 || !_isWithinFacets(x, y, z)) return false;
    double limit = _width(t) * radius * (1 - _footCut(x, y, z));
    if (ledges > 0) limit *= 1 - ledges * _layerCut(x, y, z);
    final double left = limit - _across(east, south, t);
    if (left <= -depth || left >= depth) return left >= 0;
    return left >= depth * _eroded(x, y, z, scale, seed + 3);
  }

  /// How much of its width the foot has lost, more on some sides than on others.
  double _footCut(int x, int y, int z) {
    final double t = (y + .5) / layers;
    if (undercut <= 0 || t >= .4) return 0;
    final double away = math.max(.001, math.sqrt(x * x + z * z));
    return .65 * undercut * (.35 + .65 * _smooth(x / away * 6, 0, z / away * 6, 6, seed + 6)) * math.sqrt(1 - t / .4);
  }

  /// Soft layers wear back and hard ones stand out.
  double _layerCut(int x, int y, int z) {
    final double height = y + .5 + x * dip.x + z * dip.z;
    int low = 0, high = tops.length - 1;
    while (low < high) {
      final int middle = (low + high) ~/ 2;
      if (tops[middle] < height) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return (.6 + .4 * _hash(low, 0, 0, seed + 4)) * (low.isEven ? .42 : .08);
  }

  bool _isWithinFacets(int x, int y, int z) {
    if (facets.isEmpty) return true;
    final _Vector at = _inHalves(x, y, z);
    return facets.every(((_Vector, double) facet) => at.dot(facet.$1) <= facet.$2);
  }

  /// A block from the middle of the form, where 1 is its edge along its length, up and across.
  _Vector _inHalves(int x, int y, int z) {
    final double shift = lean * (y + .5) / layers, east = x - along.x * shift, south = z - along.z * shift;
    final double up = y + .5 - _middle;
    return _Vector(
      (east * along.x + south * along.z) / (radius * stretch),
      up / (up > 0 ? layers - _middle : _middle),
      (east * along.z - south * along.x) / radius,
    );
  }

  /// Whether a block is in a split. Those narrow toward the middle.
  bool isCracked(int x, int y, int z) {
    final _Vector at = _inHalves(x, y, z);
    final double inward = 1 - math.max(math.sqrt(at.x * at.x + at.z * at.z), math.max(0, at.y));
    for (final (int i, _Crack crack) in cracks.indexed) {
      if (inward >= crack.depth) continue;
      final double wander = 3.2 * (_smooth(x, y, z, 5, seed + 11 + i) - .5);
      final double open = .55 * (1 - math.max(0, inward) / crack.depth / 2);
      if ((_beyond(crack, x, y, z) + wander).abs() < open) return true;
    }
    return false;
  }
}

/// The blocks of a field while it is worked out. Its lowest layer stands on something.
class _Grid {
  static const List<_BlockPoint> steps = <_BlockPoint>[(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)];
  final int reach, layers, side;
  Uint8List _solid;
  _Grid(this.reach, this.layers) : side = 2 * reach + 1, _solid = Uint8List((2 * reach + 1) * (2 * reach + 1) * layers);

  int _index(int x, int y, int z) => (y * side + z + reach) * side + x + reach;
  _BlockPoint _at(int index) => (index % side - reach, index ~/ (side * side), index ~/ side % side - reach);
  bool _isInside(int x, int y, int z) => y >= 0 && y < layers && x.abs() <= reach && z.abs() <= reach;
  bool _has(int x, int y, int z) => _isInside(x, y, z) && _solid[_index(x, y, z)] == 1;

  void each(void Function(int x, int y, int z) visit) {
    for (int i = 0; i < _solid.length; i++) {
      if (_solid[i] == 0) continue;
      final (int x, int y, int z) = _at(i);
      visit(x, y, z);
    }
  }

  void fill(bool Function(int x, int y, int z) isSolid) {
    for (int i = 0; i < _solid.length; i++) {
      final (int x, int y, int z) = _at(i);
      if (isSolid(x, y, z)) _solid[i] = 1;
    }
  }

  void carve(bool Function(int x, int y, int z) isOpen) => each((int x, int y, int z) {
    if (isOpen(x, y, z)) _solid[_index(x, y, z)] = 0;
  });

  /// Leaves a skin of [thick] blocks, without one at the foot.
  void hollow(int thick) {
    Uint8List inner = _solid;
    for (int step = 0; step < thick; step++) {
      final Uint8List shrunk = Uint8List(_solid.length);
      for (int i = 0; i < inner.length; i++) {
        if (inner[i] == 0) continue;
        final (int x, int y, int z) = _at(i);
        final bool closed = steps.every((_BlockPoint step) {
          final (int nx, int ny, int nz) = _moved((x, y, z), step);
          return ny < 0 || _isInside(nx, ny, nz) && inner[_index(nx, ny, nz)] == 1;
        });
        if (closed) shrunk[i] = 1;
      }
      inner = shrunk;
    }
    for (int i = 0; i < inner.length; i++) {
      if (inner[i] == 1) _solid[i] = 0;
    }
  }

  /// Round holes of [size] blocks into a [share] of the surface.
  void bore(double size, double share, double shell, int seed) {
    final List<(_BlockPoint, double)> open = <(_BlockPoint, double)>[];
    each((int x, int y, int z) {
      if (y > 0 && steps.any((_BlockPoint step) => !(y + step.$2 < 0 || _has(x + step.$1, y + step.$2, z + step.$3)))) {
        open.add(((x, y, z), _hash(x, y, z, seed)));
      }
    });
    open.sort(((_BlockPoint, double) a, (_BlockPoint, double) b) => a.$2.compareTo(b.$2));
    final double spacing = size + 1.1;
    final int cell = spacing.ceil();
    final Map<_BlockPoint, List<_BlockPoint>> taken = <_BlockPoint, List<_BlockPoint>>{};
    final List<(_Vector, double)> balls = <(_Vector, double)>[];
    for (final (_BlockPoint mouth, double _) in open) {
      final (int x, int y, int z) = mouth;
      final _BlockPoint home = ((x / cell).floor(), (y / cell).floor(), (z / cell).floor());
      bool isNear(int step) => (taken[_moved(home, (step % 3 - 1, step ~/ 3 % 3 - 1, step ~/ 9 - 1))] ?? const <_BlockPoint>[])
          .any((_BlockPoint other) => _GrownShapes._apart(other, mouth) < spacing);
      if (Iterable<int>.generate(27).any(isNear)) continue;
      (taken[home] ??= <_BlockPoint>[]).add(mouth);
      // They gather in patches.
      if (share < 1 && _smooth(x, y, z, size * 3, seed + 1) > share) continue;
      final _Vector? out = _outward(x, y, z);
      if (out == null) continue;
      final double deep = math.max(size * (.8 + .9 * _hash(x, y, z, seed + 2)), shell > 0 ? shell + size : 0);
      for (double inward = -1; inward <= deep; inward += .5) {
        final double short = math.max(0, size / 2 - (deep - inward));
        balls.add((
          _Vector(x.toDouble(), y.toDouble(), z.toDouble()) - out.times(inward),
          math.sqrt(math.max(0, size * size / 4 - short * short)),
        ));
      }
    }
    for (final (_Vector middle, double radius) in balls) {
      for (int y = math.max(1, (middle.y - radius).ceil()); y <= math.min(layers - 1, middle.y + radius); y++) {
        for (int z = math.max(-reach, (middle.z - radius).ceil()); z <= math.min(reach, middle.z + radius); z++) {
          for (int x = math.max(-reach, (middle.x - radius).ceil()); x <= math.min(reach, middle.x + radius); x++) {
            if ((_Vector(x.toDouble(), y.toDouble(), z.toDouble()) - middle).length <= radius) _solid[_index(x, y, z)] = 0;
          }
        }
      }
    }
  }

  /// The way out of the form at a block, from the open space around it.
  _Vector? _outward(int x, int y, int z) {
    _Vector out = const _Vector(0, 0, 0);
    for (int dx = -2; dx <= 2; dx++) {
      for (int dy = -2; dy <= 2; dy++) {
        for (int dz = -2; dz <= 2; dz++) {
          if (y + dy >= 0 && !_has(x + dx, y + dy, z + dz)) out += _Vector(dx.toDouble(), dy.toDouble(), dz.toDouble());
        }
      }
    }
    return out.length < .5 ? null : out.unitOr(_up);
  }

  /// Takes off single blocks that stick out and fills single pits.
  void settle() {
    for (int pass = 0; pass < 2; pass++) {
      final Uint8List settled = Uint8List.fromList(_solid);
      for (int i = 0; i < _solid.length; i++) {
        final (int x, int y, int z) = _at(i);
        int beside = y == 0 ? 1 : 0;
        for (final _BlockPoint step in steps) {
          if (_has(x + step.$1, y + step.$2, z + step.$3)) beside++;
        }
        if (beside <= 1) settled[i] = 0;
        if (beside >= 5) settled[i] = 1;
      }
      _solid = settled;
    }
  }

  /// Keeps what stands on the lowest layer and the largest piece, let down onto it.
  void dropLoose() {
    final Uint8List kept = Uint8List(_solid.length), seen = Uint8List(_solid.length);
    List<int> largest = const <int>[];
    for (int start = 0; start < _solid.length; start++) {
      if (_solid[start] == 0 || seen[start] == 1) continue;
      seen[start] = 1;
      final List<int> piece = <int>[start];
      for (int next = 0; next < piece.length; next++) {
        final _BlockPoint at = _at(piece[next]);
        for (final _BlockPoint step in steps) {
          final (int x, int y, int z) = _moved(at, step);
          if (!_has(x, y, z)) continue;
          final int beside = _index(x, y, z);
          if (seen[beside] == 1) continue;
          seen[beside] = 1;
          piece.add(beside);
        }
      }
      if (start < side * side) {
        for (final int i in piece) {
          kept[i] = 1;
        }
      }
      if (piece.length > largest.length) largest = piece;
    }
    if (largest.isNotEmpty) {
      final int down = largest.reduce(math.min) ~/ (side * side) * side * side;
      for (final int i in largest) {
        kept[i - down] = 1;
      }
    }
    _solid = kept;
  }

  /// The highest block, the one nearest the middle when there are more.
  _BlockPoint? get summit {
    _BlockPoint? best;
    int out((int, int, int) at) => at.$1 * at.$1 + at.$3 * at.$3;
    each((int x, int y, int z) {
      final _BlockPoint at = (x, y, z);
      if (best == null || y > best!.$2 || y == best!.$2 && out(at) < out(best!)) best = at;
    });
    return best;
  }
}

extension _GrownField on Growth {
  _Host _field(_Brush brush) {
    final _Form form = _Form(brush);
    final _Spot from = brush.from;
    final int side = 2 * form.reach + 1;
    final int layers = math.min(form.layers, math.max(1, (_mostSamples - _samples) ~/ (side * side)));
    if (layers < form.layers) clipped = true;
    final _Grid grid = _Grid(form.reach, layers);
    _samples += side * side * layers;
    final double shell = brush.read('shell', PartField.shell), holes = brush.portion('holes', PartField.holes);
    grid.fill(form.isSolid);
    if (shell > 0) grid.hollow(math.max(1, _nearest(shell)));
    if (form.cracks.isNotEmpty) grid.carve(form.isCracked);
    if (holes > 0) grid.bore(math.max(1, brush.read('holeSize', PartField.holeSize)), holes, shell, brush.seed + 5);
    grid
      ..settle()
      ..dropLoose();
    final (int baseX, int baseY, int baseZ) = from.at.key;
    grid.each((int x, int y, int z) {
      final double along = (y + .5) / form.layers;
      final _Vector middle = from.at + form.middle(along);
      final int height = baseY + form.way * y;
      _place(brush, (baseX + x, height, baseZ + z), along, form.edge(x, y, z), middle: _Vector(middle.x, height.toDouble(), middle.z));
    });
    final _Vector summit = switch (grid.summit) {
      final _BlockPoint top => _Vector(
        (baseX + top.$1).toDouble(),
        (baseY + form.way * top.$2).toDouble(),
        (baseZ + top.$3).toDouble(),
      ),
      null => from.at,
    };
    final _Vector heading = _up.times(form.way.toDouble());
    final double length = form.layers.toDouble();
    return _Host((double t) {
      final _Vector middle = form.middle(t);
      return _Spot(
        t >= 1 ? summit : from.at + _Vector(middle.x, form.way * middle.y, middle.z),
        heading,
        outward: from.outward,
        t: math.min(1, t),
        length: length,
      );
    }, length);
  }
}
