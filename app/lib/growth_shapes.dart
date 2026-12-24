part of 'recipes.dart';

/// What a shape draws with: the part it is for and where that part starts.
class _Brush {
  final Growth growth;
  final RecipePart node;
  final _Handed handed;
  final String key;
  final _Vector start;
  final double t;

  /// How often it is turned clockwise by a quarter, seen from above.
  final int quarters;
  const _Brush(this.growth, this.node, this.handed, this.key, this.start, this.t, this.quarters);

  Json get part => node.data;
  Json get shape => node.shape;

  double read(String name, num fallback) => growth._v(shape[name], fallback, t);

  double? given(String name, [double? at]) => growth._given(shape[name], at ?? t);
  int blocks(String name, num fallback) => read(name, fallback).round().clamp(1, PackLimits.MAX_BUILDING_SIZE);
  bool flag(String name, bool fallback) => flagOr(shape[name], fallback);
  bool rolls(String name, num fallback) => growth._random.nextDouble() < read(name, fallback);
  List<Json> entries(String name) => <Json>[
    ...(shape[name] as List<dynamic>? ?? const <dynamic>[]).whereType<Json>(),
  ];
  Json? drawn(String name) {
    final List<Json> choices = entries(name);
    return choices.isEmpty ? null : choices[growth._random.nextInt(choices.length)];
  }

  _Vector spot(num x, num y, num z) {
    final (num east, num south) = Growth._turned(x, z, quarters);
    return start + _Vector(east.toDouble(), y.toDouble(), south.toDouble());
  }

  void put(num x, num y, num z, {String? as, double along = 0, double edge = 0, String? block, _Vector? middle}) {
    growth._samples++;
    growth._place(this, spot(x, y, z), along, edge, middle: middle, as: as, block: block);
  }

  void clear(num x, num y, num z) {
    final _BlockPoint at = spot(x, y, z).key;
    growth._cells.remove(at);
    growth._cleared.add(at);
  }
}

typedef _Wing = ({int minX, int minZ, int maxX, int maxZ, int storeys});

extension _GrownShapes on Growth {
  /// Each copy of a cluster: where it is, how far out, and its heading.
  Iterable<(_Vector, double, double, double)> _copies(_Brush brush, _Vector start) {
    final int count = brush.read('count', PartCluster.count).round().clamp(0, PackLimits.MAX_PROCEDURAL_COPIES);
    double tilted(double u) => 90 - _v(brush.shape['tilt'], PartCluster.tilt, u);
    final double? spacing = brush.given('spacing');
    final double? given = brush.given('radius');
    final double radius = given ?? PartCluster.radius;
    final double facing = brush.given('facing') ?? _random.nextDouble() * 360;
    Iterable<(_Vector, double, double, double)> around(double Function(int i) turn, double Function(double u) out) sync* {
      for (int i = 0; i < count; i++) {
        final double u = (i + .5) / count, heading = facing + turn(i);
        yield (start + _Vector.heading(0, heading).times(radius * out(u)), u, tilted(u), heading);
      }
    }

    Iterable<(_Vector, double, double, double)> grid() sync* {
      final int rows = (brush.given('rows') ?? math.sqrt(count)).round().clamp(1, math.max(1, count));
      final int columns = math.max(1, (count / rows).ceil());
      final double apart = spacing ?? 2 * radius / math.max(1, math.max(rows, columns) - 1);
      final _Vector ahead = _Vector.heading(0, facing), aside = _Vector.heading(0, facing + 90);
      for (int i = 0; i < count; i++) {
        final double u = (i + .5) / count;
        final _Vector at = aside.times((i % columns - (columns - 1) / 2) * apart) +
            ahead.times((i ~/ columns - (rows - 1) / 2) * apart);
        yield (start + at, u, tilted(u), facing);
      }
    }

    Iterable<(_Vector, double, double, double)> surface() sync* {
      final Object? on = brush.shape['on'];
      final List<(_BlockPoint, _BlockPoint)> open = <(_BlockPoint, _BlockPoint)>[
        for (final MapEntry<_BlockPoint, _Cell> cell in _cells.entries)
          if ((on == null || on == '' || cell.value.role == on) &&
              (given == null ||
                  math.sqrt(math.pow(cell.key.$1 - start.x, 2) + math.pow(cell.key.$3 - start.z, 2)) <= given))
            for (final _BlockPoint side in _faces(brush.shape['face']))
              if (!_cells.containsKey((cell.key.$1 + side.$1, cell.key.$2 + side.$2, cell.key.$3 + side.$3)))
                (cell.key, side),
      ]..shuffle(_random);
      final List<_BlockPoint> taken = <_BlockPoint>[];
      for (final (_BlockPoint at, _BlockPoint side) in open) {
        if (taken.length >= count) break;
        if (taken.any((_BlockPoint other) => _apart(other, at) < (spacing ?? 0))) continue;
        taken.add(at);
        final double u = taken.length / count, pitch = tilted(u);
        yield (
          _Vector((at.$1 + side.$1).toDouble(), (at.$2 + side.$2).toDouble(), (at.$3 + side.$3).toDouble()),
          u,
          side.$2 == 0 ? 90 - pitch : side.$2 * pitch,
          side.$2 == 0 ? math.atan2(side.$3, side.$1) * 180 / math.pi : _random.nextDouble() * 360,
        );
      }
    }

    return switch (brush.shape['layout']) {
      'GRID' => grid(),
      'SURFACE' => surface(),
      'RING' => around((int i) => 360.0 * i / count, (_) => 1),
      'LINE' => around((int i) => i < count / 2 ? 180 : 0, (double u) => (2 * u - 1).abs()),
      'GOLDEN' => around((int i) => 137.507764 * i, math.sqrt),
      'RANDOM' || _ => around((_) => _random.nextDouble() * 360, (_) => math.sqrt(_random.nextDouble())),
    };
  }

  static double _apart(_BlockPoint a, _BlockPoint b) =>
      math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2) + math.pow(a.$3 - b.$3, 2));

  static List<_BlockPoint> _faces(Object? face) => <_BlockPoint>[
    if (face != 'DOWN' && face != 'SIDE') (0, 1, 0),
    if (face != 'UP' && face != 'SIDE') (0, -1, 0),
    if (face != 'UP' && face != 'DOWN')
      for (final (int x, int z) in _sides) (x, 0, z),
  ];

  void _limb(_Brush brush, List<_Vector> points, double from, double to, double start, double end) {
    double length = 0;
    for (int i = 1; i < points.length; i++) {
      final _Vector step = points[i] + points[i - 1].times(-1);
      length += math.sqrt(step.x * step.x + step.y * step.y + step.z * step.z);
    }
    final int n = math.max(1, (length * 1.5).ceil());
    for (int i = 0; i <= n && !_full; i++) {
      final double t = i / n, place = t * (points.length - 1);
      final int leg = place.floor().clamp(0, points.length - 2);
      final _Vector at = points[leg].times(1 - (place - leg)) + points[leg + 1].times(place - leg);
      final double r = from + (to - from) * t;
      for (int x = -r.floor(); x <= r.floor(); x++) {
        for (int y = -r.floor(); y <= r.floor(); y++) {
          for (int z = -r.floor(); z <= r.floor(); z++) {
            _samples++;
            if (x * x + y * y + z * z > r * r) continue;
            _place(brush, at + _Vector(x.toDouble(), y.toDouble(), z.toDouble()),
                start + (end - start) * t, math.sqrt(x * x + y * y + z * z) / math.max(1, r), middle: at);
          }
        }
      }
    }
  }

  /// A trunk with limbs that end inside the crown, each tip with its place in it.
  (_Axis, List<(_Vector, double)>) _colony(_Brush brush, _Vector start, double pitch, double yaw, double facing) {
    final Json shape = brush.shape;
    final double radius = brush.read('radius', PartColony.radius), height = brush.read('height', PartColony.height);
    final double trunk = brush.read('trunk', PartColony.trunk);
    final double thick = brush.read('trunkRadius', PartColony.trunkRadius);
    final double hollow = brush.read('hollow', PartColony.hollow), flat = brush.read('flatten', PartColony.flatten);
    final double sweep = brush.read('sweep', PartColony.sweep), droop = brush.read('droop', PartColony.droop);
    final double gnarl = brush.read('gnarl', PartColony.gnarl);
    final _Vector up = _Vector.heading(pitch, yaw);
    final double lie = pitch.abs() > 89 ? facing : yaw + 90;
    final _Vector side = _Vector.heading(0, lie);
    final _Vector across = _Vector(
      up.y * side.z - up.z * side.y,
      up.z * side.x - up.x * side.z,
      up.x * side.y - up.y * side.x,
    ).times(1 - flat);
    final _Vector bent = _Vector.heading(0, facing).times(sweep);
    double width(double t) => brush.given('profile', t) ??
        switch (shape['crown']) {
          'DOME' => math.sqrt(1 - t * t),
          'CONE' => 1 - t,
          'VASE' => t,
          'COLUMN' => 1,
          'UMBRELLA' => t > .75 ? 1 : 0,
          'TIERS' => t * 3 % 1 > .7 ? 1 - t / 2 : 0,
          'ROUND' || _ => math.sqrt(1 - (2 * t - 1) * (2 * t - 1)),
        };
    final List<double> layers = <double>[
      for (int i = 1; i < 40; i++)
        if (width(i / 40) > .1) i / 40,
    ];
    _Vector spine(double t) =>
        start + up.times(trunk + height * t) + bent.times(math.max(0, t));
    final double top = layers.isEmpty ? 0 : layers.last * .8;
    _limb(brush, <_Vector>[start, start + up.times(trunk), spine(top)], thick, .5, 0, .5);
    final int count = layers.isEmpty
        ? 0
        : (brush.read('points', PartColony.points) / 5).round().clamp(3, 48);
    final double limb = math.max(.5, thick * math.pow(1 / math.max(1, count), 1 / math.max(1, brush.read('taper', PartColony.taper))));
    final List<(_Vector, double)> tips = <(_Vector, double)>[];
    for (int i = 0; i < count && !_full; i++) {
      final double t = layers[(i + .5) * layers.length ~/ count];
      final double out = radius * width(t) * (hollow + (1 - hollow) * math.sqrt(_random.nextDouble()));
      final double turn = (137.507764 * i + _random.nextDouble() * 20) * math.pi / 180;
      final _Vector reach = side.times(math.cos(turn) * out) + across.times(math.sin(turn) * out);
      final _Vector from = spine(math.min(top, math.max(-trunk / 3 / math.max(1, height), t - out / math.max(1, height))));
      final _Vector tip = spine(t) + reach + _Vector(0, -droop * out, 0);
      double jitter() => (_random.nextDouble() * 2 - 1) * gnarl * out / 2;
      final _Vector middle = (from + tip).times(.5) + _Vector(jitter(), droop * out * .4 + jitter(), jitter());
      _limb(brush, <_Vector>[from, middle, tip], limb, .5, .5, 1);
      tips.add((tip, t));
    }
    return (_Axis(<_Vector>[start, start + up.times(trunk), spine(top)], pitch, yaw, trunk + height), tips);
  }

  _Axis _field(_Brush brush, _Vector start, double facing) {
    final Json shape = brush.shape;
    final double tall = brush.read('height', PartField.height);
    final int layers = tall.abs().round().clamp(1, PackLimits.MAX_PROCEDURAL_STEM_LENGTH);
    final int way = tall < 0 ? -1 : 1;
    final double radius = brush.read('radius', PartField.radius).clamp(.5, PackLimits.MAX_PROCEDURAL_BLOB_RADIUS).toDouble();
    final double stretch = brush.read('stretch', PartField.stretch).clamp(1, PackLimits.MAX_PROCEDURAL_FIELD_STRETCH).toDouble();
    final _Vector along = _Vector.heading(0, facing);
    final double lean = brush.read('lean', PartField.lean);
    final double erosion = brush.read('erosion', PartField.erosion), scale = math.max(1, brush.read('scale', PartField.scale));
    final double ledges = brush.read('ledges', PartField.ledges);
    final double layer = math.max(1, _v(shape['layer'], PartField.layer.first, brush.t));
    final double dip = math.tan(brush.read('dip', PartField.dip) * math.pi / 180);
    final double holes = brush.read('holes', PartField.holes), pocket = math.max(1, brush.read('holeSize', PartField.holeSize));
    final double shell = brush.read('shell', PartField.shell), step = brush.read('terraces', PartField.terraces);
    final List<_Vector> cuts = <_Vector>[
      for (int i = 0; i < brush.read('facets', PartField.facets).round().clamp(0, PackLimits.MAX_PROCEDURAL_FIELD_FACETS); i++)
        _Vector.heading(_random.nextDouble() * 80 - 15, 137.507764 * i),
    ];
    final double undercut = brush.read('undercut', PartField.undercut).clamp(0, 1).toDouble();
    final List<(_Vector, double)> cracks = <(_Vector, double)>[
      for (int i = 0; i < brush.read('cracks', PartField.cracks).round().clamp(0, PackLimits.MAX_PROCEDURAL_FIELD_CRACKS); i++)
        (_Vector.heading(0, _random.nextDouble() * 180), (_random.nextDouble() - .5) * radius),
    ];
    // One drawing of the noise for each part, as they share the grid.
    final int shift = _random.nextInt(4096);
    double noise(int x, int y, int z, double size, int layer) => _patches((x + shift, y + layer * 512, z + shift), size);
    double width(double t) =>
        brush.given('profile', t) ??
        (t < .3 ? .85 + t / 2 : math.sqrt(math.max(0, 1 - math.pow((t - .3) / .7, 2))));
    final int reach = (radius * stretch + lean.abs()).ceil() + 1;
    final List<_Vector> middle = <_Vector>[];
    for (int y = 0; y < layers && !_full; y++) {
      final double t = step > 1 ? ((y / step).floor() + .5) * step / layers : (y + .5) / layers;
      final _Vector center = along.times(lean * y / layers);
      middle.add(start + center + _Vector(0, (y * way).toDouble(), 0));
      for (int x = -reach; x <= reach; x++) {
        for (int z = -reach; z <= reach; z++) {
          _samples++;
          final double dx = x - center.x, dz = z - center.z;
          final double lengthwise = (dx * along.x + dz * along.z) / stretch, sideways = dx * along.z - dz * along.x;
          final double out = math.sqrt(lengthwise * lengthwise + sideways * sideways);
          final double wide = radius * width(math.min(1, t));
          if (out > wide) continue;
          double limit = wide;
          if (ledges > 0 && ((y + x * dip) / layer).floor().isEven) limit *= 1 - ledges * .4;
          if (t < .4) limit -= undercut * wide * .6 * math.sqrt(1 - t / .4);
          limit -= erosion * radius * .7 * noise(x, y, z, scale, 0);
          if (out > limit ||
              cuts.any((_Vector cut) =>
                  dx / radius / stretch * cut.x + (y / layers - .45) * 1.8 * cut.y + dz / radius / stretch * cut.z > .7) ||
              cracks.any(((_Vector, double) crack) => (dx * crack.$1.x + dz * crack.$1.z - crack.$2).abs() < .5) ||
              holes > 0 && noise(x, y, z, pocket, 1) < holes * .55 ||
              shell > 0 && out < limit - shell && y >= shell && y < layers - shell) {
            continue;
          }
          brush.put(x, y * way, z,
              along: t.clamp(0, 1).toDouble(), edge: out / math.max(.5, wide), middle: middle.last.level);
        }
      }
    }
    return _Axis(middle, 90.0 * way, facing, layers.toDouble());
  }

  /// The variants of another object, or its one model.
  List<Model> _loaded(String key) => _objects[key] ??= () {
    final String base = key.split('#').first, file = '$base.json';
    try {
      if (base.startsWith('procedural/') && pack.files.containsKey(file)) {
        if (_owners.contains(base) || _owners.length >= PackLimits.MAX_PROCEDURAL_OBJECT_DEPTH) return const <Model>[];
        final Recipe other = Recipe(pack.read(file));
        final int? only = key.contains('#') ? int.tryParse(key.split('#').last) : null;
        return <Model>[
          // One of a few variants is enough to see the parts.
          for (final int variant in only == null ? Iterable<int>.generate(math.min(4, other.variants)) : <int>[only])
            Growth(pack, other, other.seed, variant, owners: <String>[..._owners, base]).model(),
        ];
      }
      return switch (pack.files['objects/$base.iob']) {
        final Uint8List bytes => <Model>[FixedObject.read(bytes).model],
        null => const <Model>[],
      };
    } on FormatException {
      return const <Model>[];
    }
  }();

  _Axis? _embed(_Brush brush, _Vector start, double facing) {
    final List<dynamic> place = brush.shape['place'] as List<dynamic>;
    final List<Model> models = _loaded('${place[_random.nextInt(place.length)]}');
    if (models.isEmpty) return null;
    final Model model = models[_random.nextInt(models.length)];
    if (model.voxels.isEmpty) return null;
    final int low = model.voxels.map((Voxel v) => v.y).reduce(math.min);
    final int turns = (facing / 90).round() % 4;
    final bool flipped = brush.shape['mirror'] == 'RANDOM' && _random.nextBool();
    int minX = 1 << 30, minZ = 1 << 30, maxX = -minX, maxZ = -minZ, top = 0;
    for (final Voxel v in model.voxels) {
      if (_full) break;
      final (int x, int z) = Growth._turned(flipped ? -v.x : v.x, v.z, turns);
      final String block = flipped ? flippedBlock(v.block) : v.block;
      brush.put(x, v.y - low, z, block: turnedBlock(block, turns + brush.quarters));
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minZ = math.min(minZ, z);
      maxZ = math.max(maxZ, z);
      top = math.max(top, v.y - low);
    }
    return _standing(brush, start, (minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, top: top));
  }

  static _Footing _turnedFooting(_Footing plan, int quarters) {
    final (num x0, num z0) = Growth._turned(plan.minX, plan.minZ, quarters);
    final (num x1, num z1) = Growth._turned(plan.maxX, plan.maxZ, quarters);
    return (
      minX: math.min(x0, x1).toInt(),
      minZ: math.min(z0, z1).toInt(),
      maxX: math.max(x0, x1).toInt(),
      maxZ: math.max(z0, z1).toInt(),
      top: plan.top,
    );
  }

  _Axis _single(_Brush brush, _Vector start) {
    int minX = 0, minZ = 0, maxX = 0, maxZ = 0, top = 0;
    for (final Json block in (brush.part['blocks'] as List<dynamic>).whereType<Json>()) {
      int at(String name, int usual) => (block[name] as num? ?? usual).round();
      final int x = at('right', FurnitureBlock.right), y = at('up', FurnitureBlock.up), z = at('out', FurnitureBlock.out);
      final Object? fixture = snippetEntry(pack, 'snippet/procedural-fixture', block['fixture']) ?? block['fixture'];
      final String role = '${block['role'] ?? FurnitureBlock.role}';
      final String? placed = switch (fixture) {
        final Json held => '${held['block'] ?? ProceduralFixture.block}',
        final String name => name,
        _ => null,
      };
      final int turns = brush.quarters + at('turn', FurnitureBlock.turn) ~/ 90;
      brush.put(x, y, z, as: role.isEmpty ? null : role, block: placed == null ? null : turnedBlock(placed, turns));
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minZ = math.min(minZ, z);
      maxZ = math.max(maxZ, z);
      top = math.max(top, y);
    }
    return _standing(brush, start, (minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, top: top));
  }

  /// What grows from a part that stands on its spot.
  _Axis _standing(_Brush brush, _Vector start, _Footing plan) {
    final _Footing own = _turnedFooting(plan, brush.quarters);
    final (int x, int y, int z) = start.key;
    return _Axis(
      <_Vector>[start, brush.spot(0, own.top, 0)],
      90,
      0,
      own.top.toDouble(),
      (minX: x + own.minX, minZ: z + own.minZ, maxX: x + own.maxX, maxZ: z + own.maxZ, top: y + own.top),
    );
  }

  static _Footing _centered(int width, int depth, int height) {
    final int minX = -(width ~/ 2), minZ = -(depth ~/ 2);
    return (minX: minX, minZ: minZ, maxX: minX + width - 1, maxZ: minZ + depth - 1, top: height - 1);
  }

  /// How far out a column is on a round plan, where 1 is the edge.
  static double _round(_Footing plan, int x, int z, [double inset = 0]) {
    final double dx = (x - (plan.minX + plan.maxX) / 2) / math.max(.5, (plan.maxX - plan.minX + 1) / 2 - inset);
    final double dz = (z - (plan.minZ + plan.maxZ) / 2) / math.max(.5, (plan.maxZ - plan.minZ + 1) / 2 - inset);
    return math.sqrt(dx * dx + dz * dz);
  }

  _Axis _box(_Brush brush, _Vector start) {
    final _Footing box = _centered(
      brush.blocks('width', PartBox.width),
      brush.blocks('depth', PartBox.depth),
      brush.blocks('height', PartBox.height),
    );
    final double taper = brush.read('taper', PartBox.taper);
    final bool round = brush.flag('round', PartBox.round);
    final int walls = math.max(0, brush.given('walls')?.round() ?? 0);
    int top = 0, narrow = 0;
    bool inside(int x, int z, int inset) =>
        x >= box.minX + inset &&
        x <= box.maxX - inset &&
        z >= box.minZ + inset &&
        z <= box.maxZ - inset &&
        (!round || _round(box, x, z, inset.toDouble()) <= 1);
    for (int y = 0; y <= box.top && !_full; y++) {
      final int inset = (taper * y).round();
      if (box.minX + inset > box.maxX - inset || box.minZ + inset > box.maxZ - inset) break;
      top = y;
      narrow = inset;
      for (int x = box.minX + inset; x <= box.maxX - inset; x++) {
        for (int z = box.minZ + inset; z <= box.maxZ - inset; z++) {
          if (!inside(x, z, inset)) continue;
          final double along = y / math.max(1, box.top);
          if (walls == 0 ||
              !inside(x, z, inset + walls) ||
              y == box.top && brush.flag('lid', PartBox.lid)) {
            brush.put(x, y, z, along: along);
          } else if (y == 0 && brush.flag('floor', PartBox.floor)) {
            brush.put(x, y, z, as: 'floor');
          } else {
            brush.clear(x, y, z);
          }
        }
      }
    }
    return _standing(brush, start, (
      minX: box.minX + narrow,
      minZ: box.minZ + narrow,
      maxX: box.maxX - narrow,
      maxZ: box.maxZ - narrow,
      top: top,
    ));
  }

  _Axis _wall(_Brush brush, _Vector start) {
    final _Footing wall = _centered(
      brush.blocks('length', PartWall.length),
      brush.blocks('thickness', PartWall.thickness),
      brush.blocks('height', PartWall.height),
    );
    final double broken = brush.read('broken', PartWall.broken);
    final int length = wall.maxX - wall.minX + 1;
    int crown(int x) => broken <= 0
        ? wall.top
        : (wall.top * (1 - broken * _patches((x + brush.start.key.$1, 7, brush.start.key.$3), 3) * 1.4)).round().clamp(0, wall.top);
    for (int x = wall.minX; x <= wall.maxX; x++) {
      for (int y = 0; y <= crown(x); y++) {
        for (int z = wall.minZ; z <= wall.maxZ; z++) {
          brush.put(x, y, z,
              as: y == wall.top && brush.flag('coping', PartWall.coping) ? 'trim' : null,
              along: y / math.max(1, wall.top));
        }
      }
      if (crown(x) == wall.top && brush.flag('battlements', PartWall.battlements) && x.isEven) {
        brush.put(x, wall.top + 1, wall.maxZ, along: 1);
      }
    }
    for (final Json gap in brush.entries('openings')) {
      final int count = _v(gap['count'], WallGaps.count).round().clamp(0, length ~/ 2);
      final int wide = math.max(1, _v(gap['width'], WallGaps.width).round());
      final int tall = math.max(1, _v(gap['height'], WallGaps.height).round()), sill = _v(gap['sill'], WallGaps.sill).round();
      for (int i = 0; i < count; i++) {
        final int left = wall.minX + ((i + .5) * length / count - wide / 2).round();
        for (int x = left; x < left + wide; x++) {
          for (int y = sill; y < sill + tall; y++) {
            for (int z = wall.minZ; z <= wall.maxZ; z++) {
              brush.clear(x, y, z);
            }
          }
        }
      }
    }
    if (brush.given('pillars') case final double pillars) {
      final int apart = math.max(1, pillars.round());
      final int tall = brush.flag('sloped', PartWall.sloped) ? wall.top * 2 ~/ 3 : wall.top;
      for (int x = wall.minX; x <= wall.maxX; x += apart + 1) {
        for (int y = 0; y <= math.min(tall, crown(x)); y++) {
          brush.put(x, y, wall.maxZ + 1, as: 'trim');
        }
      }
    }
    return _standing(brush, start, wall);
  }

  _Axis _steps(_Brush brush, _Vector start) {
    final int height = brush.blocks('height', PartSteps.height), width = brush.blocks('width', PartSteps.width);
    if (brush.shape['shape'] == 'SPIRAL') {
      for (int y = 0; y < height; y++) {
        brush.put(0, y, 0);
        final double turn = y * 50 * math.pi / 180;
        for (int r = 1; r <= width; r++) {
          brush.put((math.sin(turn) * r).round(), y, (math.cos(turn) * r).round());
        }
      }
      return _standing(brush, start, (minX: -width, minZ: -width, maxX: width, maxZ: width, top: height - 1));
    }
    final int left = -(width ~/ 2), right = left + width - 1;
    for (int y = 0; y < height; y++) {
      for (int x = left; x <= right; x++) {
        for (int below = brush.flag('solid', PartSteps.solid) ? 0 : y; below <= y; below++) {
          brush.put(x, below, -y);
        }
      }
      if (brush.flag('railing', PartSteps.railing)) {
        for (final int x in <int>[left - 1, right + 1]) {
          brush.put(x, y, -y);
          brush.put(x, y + 1, -y, as: 'fence');
        }
      }
    }
    return _standing(brush, start, (minX: left, minZ: 1 - height, maxX: right, maxZ: 0, top: height - 1));
  }

  _Axis _roof(_Brush brush, _Vector start, _Footing? parent) {
    final Json shape = brush.shape;
    final (int x, int y, int z) = start.key;
    int size(double? given) => (given ?? 1).round().clamp(1, PackLimits.MAX_BUILDING_SIZE);
    final double? width = brush.given('width'), depth = brush.given('depth');
    final _Footing own = _centered(size(width), size(depth), 1);
    // Without a size of its own it covers its parent, and then sits on it.
    final bool covers = parent != null && width == null && depth == null;
    final _Footing plan = covers
        ? _turnedFooting((
            minX: parent.minX - x,
            minZ: parent.minZ - z,
            maxX: parent.maxX - x,
            maxZ: parent.maxZ - z,
            top: 0,
          ), 4 - brush.quarters)
        : own;
    final int top = _cover(brush, plan, covers ? parent.top + 1 - y : 0, shape, brush.t, brush.flag('round', PartRoof.round));
    return _standing(brush, start, (minX: plan.minX, minZ: plan.minZ, maxX: plan.maxX, maxZ: plan.maxZ, top: top));
  }

  /// Draws a roof over [plan] and gives its highest block.
  int _cover(_Brush brush, _Footing plan, int base, Json roof, double t, bool round, {bool forward = false}) {
    final String shape = '${roof['shape'] ?? PartRoof.shape}';
    final double pitch = math.max(.1, _v(roof['pitch'], PartRoof.pitch, t));
    final bool flat = shape == 'FLAT';
    final int over = flat ? 0 : _v(roof['overhang'], PartRoof.overhang, t).round().clamp(0, 8);
    final int flare = _v(roof['flare'], PartRoof.flare, t).round().clamp(0, 16);
    final _Footing eaves = (minX: plan.minX - over, minZ: plan.minZ - over, maxX: plan.maxX + over, maxZ: plan.maxZ + over, top: 0);
    final int width = eaves.maxX - eaves.minX + 1, depth = eaves.maxZ - eaves.minZ + 1;
    final bool sideways = switch (roof['ridge']) {
      'SIDEWAYS' => true,
      'FRONT_TO_BACK' => false,
      'LONG' || _ => width == depth ? !forward : width > depth,
    };
    final double half = math.min(width, depth) / 2;
    double slope(num blocks) => blocks < flare ? blocks * pitch / 2 : (blocks - flare / 2) * pitch;
    double rise(int x, int z) {
      final int dx = math.min(x - eaves.minX, eaves.maxX - x), dz = math.min(z - eaves.minZ, eaves.maxZ - z);
      final int inward = sideways ? dz : dx;
      final double out = _round(eaves, x, z);
      return switch (shape) {
        'FLAT' => 0,
        'HIP' => slope(math.min(dx, dz)),
        'SHED' => slope(sideways ? eaves.maxZ - z : eaves.maxX - x),
        'GAMBREL' => slope(math.min(inward, half * .4)) * 1.8 + math.max(0, inward - half * .4) * pitch / 2,
        'CONE' => slope(round ? math.max(0, 1 - out) * half : math.min(dx, dz)) * 1.5,
        'DOME' => math.sqrt(math.max(0, 1 - out * out)) * half * pitch,
        'GABLE' || _ => slope(inward),
      };
    }

    final bool gabled = !round && !flat && shape != 'HIP' && shape != 'CONE' && shape != 'DOME';
    // The slope passes over the walls where the eaves begin.
    final int low = flat || shape == 'DOME' ? base : base - slope(over).round();
    int highest = base;
    for (int x = eaves.minX; x <= eaves.maxX && !_full; x++) {
      for (int z = eaves.minZ; z <= eaves.maxZ; z++) {
        if (round && _round(eaves, x, z) > 1) continue;
        final int y = low + rise(x, z).round();
        final bool edge = x == eaves.minX || x == eaves.maxX || z == eaves.minZ || z == eaves.maxZ;
        final int thick = math.max(1, (pitch * (shape == 'GAMBREL' ? 1.8 : shape == 'CONE' ? 1.5 : 1)).ceil());
        for (int below = math.max(low, y - thick + 1); below <= y; below++) {
          brush.put(x, below, z, as: edge && !flat ? 'trim' : 'roof', along: 1);
        }
        highest = math.max(highest, y);
        final bool inside = x >= plan.minX && x <= plan.maxX && z >= plan.minZ && z <= plan.maxZ;
        if (gabled && inside && (x == plan.minX || x == plan.maxX || z == plan.minZ || z == plan.maxZ)) {
          for (int wall = base; wall < y - thick + 1; wall++) {
            brush.put(x, wall, z, as: 'gable');
          }
        }
        if (!flat) continue;
        final bool rim = round
            ? _round(eaves, x + 1, z) > 1 || _round(eaves, x - 1, z) > 1 || _round(eaves, x, z + 1) > 1 || _round(eaves, x, z - 1) > 1
            : edge;
        if (!rim) continue;
        final int parapet = _v(roof['parapet'], PartRoof.parapet, t).round();
        final int crown = base + parapet + (flagOr(roof['battlements'], PartRoof.battlements) && (x + z).isEven ? 1 : 0);
        for (int above = base + 1; above <= crown; above++) {
          brush.put(x, above, z, as: 'upper');
        }
        highest = math.max(highest, crown);
      }
    }
    return highest;
  }

  /// Walls, floors, openings and a roof. Rooms and what stands out of the walls are left out.
  _Axis _building(_Brush brush, _Vector start) {
    final Json roof = brush.drawn('roofs') ?? const <String, dynamic>{};
    final int over = roof['shape'] == 'FLAT' ? 0 : _v(roof['overhang'], PartRoof.overhang, brush.t).round().clamp(0, 4);
    final _Footing all = _centered(brush.blocks('width', PartBuilding.width), brush.blocks('depth', PartBuilding.depth), 1);
    final int edge = math.min(over, (math.min(all.maxX - all.minX, all.maxZ - all.minZ) - 2) ~/ 2).clamp(0, 4);
    final int left = all.minX + edge, right = all.maxX - edge, back = all.minZ + edge, front = all.maxZ - edge;
    final int width = right - left + 1, depth = front - back + 1;
    final List<dynamic> footprints = brush.shape['footprints'] as List<dynamic>? ?? const <dynamic>[];
    final Object? footprint = footprints.isEmpty ? null : footprints[_random.nextInt(footprints.length)];
    final int storeys = brush.blocks('storeys', PartBuilding.storeys);
    final int wings = math.max(1, brush.given('wingStoreys')?.round() ?? storeys - _random.nextInt(2));
    final int tall = math.max(2, brush.blocks('storeyHeight', PartBuilding.storeyHeight));
    final int raised = brush.read('raised', PartBuilding.raised).round().clamp(0, 16);
    final int third = math.max(3, width * 2 ~/ 5), deep = math.max(3, depth ~/ 2);
    _Wing wing(int minX, int minZ, int maxX, int maxZ, [int? high]) =>
        (minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, storeys: high ?? wings);
    final int middle = left + (width - third) ~/ 2;
    final List<_Wing> legs = <_Wing>[
      wing(left, back + deep - 1, left + third - 1, front),
      wing(right - third + 1, back + deep - 1, right, front),
    ];
    final List<_Wing> added = switch (footprint) {
      'L' => <_Wing>[legs.last],
      'T' => <_Wing>[wing(middle, back + deep - 1, middle + third - 1, front)],
      'U' => legs,
      'COURTYARD' => <_Wing>[...legs, wing(left, math.max(back + deep + 1, front - 2), right, front)],
      'RECTANGLE' || 'OCTAGON' || 'ROUND' || _ => const <_Wing>[],
    };
    final List<_Wing> plan = <_Wing>[
      wing(left, back, right, added.isEmpty ? front : back + deep - 1, storeys),
      ...added,
    ];
    final bool single = plan.length == 1;
    final bool angled = footprint == 'ROUND' || footprint == 'OCTAGON';
    final double taper = single ? brush.read('taper', PartBuilding.taper) : 0;
    final int crown = single ? brush.read('crown', PartBuilding.crown).round() : 0;
    final int jetty = brush.read('jetty', PartBuilding.jetty).round();
    final bool windows = brush.entries('windows').isNotEmpty;
    final Json? door = brush.drawn('doors');
    final int bay = brush.blocks('bay', PartBuilding.bay) + 1;
    final Object? frame = switch (brush.shape['frames']) {
      final List<dynamic> frames when frames.isNotEmpty => frames[_random.nextInt(frames.length)],
      _ => null,
    };
    int highest = 0;
    for (final _Wing wing in plan) {
      _Footing outline = (minX: wing.minX, minZ: wing.minZ, maxX: wing.maxX, maxZ: wing.maxZ, top: 0);
      bool inside(_Footing at, int x, int z) {
        if (x < at.minX || x > at.maxX || z < at.minZ || z > at.maxZ) return false;
        if (footprint == 'ROUND') return _round(at, x, z) <= 1;
        final int corner = (math.min(at.maxX - at.minX, at.maxZ - at.minZ) + 1) * 3 ~/ 10;
        return footprint != 'OCTAGON' ||
            math.min(x - at.minX, at.maxX - x) + math.min(z - at.minZ, at.maxZ - z) >= corner;
      }

      for (int storey = 0; storey < wing.storeys && !_full; storey++) {
        final int inset = (taper * storey).round() - (storey == wing.storeys - 1 && storey > 0 ? crown : 0);
        outline = (
          minX: wing.minX + inset,
          minZ: wing.minZ + inset,
          maxX: wing.maxX - inset,
          maxZ: wing.maxZ - inset + (storey > 0 ? jetty : 0),
          top: 0,
        );
        final int floor = raised + storey * tall;
        for (int x = outline.minX; x <= outline.maxX; x++) {
          for (int z = outline.minZ; z <= outline.maxZ; z++) {
            if (!inside(outline, x, z)) continue;
            final bool wall = !inside(outline, x + 1, z) || !inside(outline, x - 1, z) || !inside(outline, x, z + 1) || !inside(outline, x, z - 1);
            if (storey == 0) {
              for (int y = 0; y < raised; y++) {
                brush.put(x, y, z, as: 'foundation');
              }
            }
            brush.put(x, floor, z, as: wall ? (storey == 0 ? 'foundation' : 'trim') : 'floor');
            if (!wall) {
              for (int y = 1; y < tall; y++) {
                brush.clear(x, floor + y, z);
              }
              continue;
            }
            final bool alongX = z == outline.minZ || z == outline.maxZ;
            final int place = alongX ? x - outline.minX : z - outline.minZ, far = alongX ? outline.maxX - x : outline.maxZ - z;
            final bool post = frame != null && frame != 'NONE' && (place % bay == 0 || far == 0);
            final bool window = windows && place % bay == bay ~/ 2 && place > 0 && far > 0;
            for (int y = 1; y < tall; y++) {
              if (window && y > 1 && y < tall - (tall > 3 ? 1 : 0)) {
                brush.clear(x, floor + y, z);
                brush.put(x, floor + y, z, as: 'window');
              } else {
                brush.put(x, floor + y, z, as: post ? 'frame' : storey == 0 ? 'wall' : 'upper', along: y / tall);
              }
            }
          }
        }
      }
      final int eaves = raised + wing.storeys * tall;
      highest = math.max(highest, _cover(brush, outline, eaves, roof, brush.t, angled, forward: !identical(wing, plan.first)));
    }
    if (door != null) {
      final int wide = (door['width'] as int? ?? BuildingDoor.width).clamp(BuildingDoor.widthRange.min, BuildingDoor.widthRange.max).toInt();
      final _Wing at = footprint == 'T' ? plan.last : plan.first;
      final int from = (at.minX + at.maxX - wide + 1) ~/ 2;
      for (int x = from; x < from + wide; x++) {
        for (int y = 1; y < math.min(3, tall); y++) {
          brush.clear(x, raised + y, at.maxZ);
        }
      }
    }
    if (single && !angled && brush.rolls('turret', PartBuilding.turret)) {
      for (int y = 0; y <= raised + (storeys + 1) * tall; y++) {
        for (int x = -1; x <= 1; x++) {
          for (int z = -1; z <= 1; z++) {
            brush.put(right + x, y, back + z, as: 'upper');
          }
        }
      }
      highest = math.max(highest, raised + (storeys + 1) * tall);
    }
    return _standing(brush, start, (minX: left, minZ: back, maxX: right, maxZ: front, top: highest));
  }

  /// What the ground carries, by blocks that touch.
  Set<_BlockPoint> get _held {
    final Set<_BlockPoint> held = <_BlockPoint>{
      for (final _BlockPoint at in _blocks.keys) if (at.$2 <= _ground) at,
    };
    final List<_BlockPoint> open = held.toList();
    while (open.isNotEmpty) {
      final (int x, int y, int z) = open.removeLast();
      for (int step = 0; step < 27; step++) {
        final _BlockPoint beside = (x + step % 3 - 1, y + step ~/ 3 % 3 - 1, z + step ~/ 9 - 1);
        if (_blocks.containsKey(beside) && held.add(beside)) open.add(beside);
      }
    }
    return held;
  }

  /// Takes blocks away from the top down. Some of them lie around afterwards.
  void _wear(Json wear, double decay) {
    if (_blocks.isEmpty) return;
    final List<dynamic> keep = wear['keep'] as List<dynamic>? ?? const <dynamic>[];
    int high = _ground;
    for (final (int _, int y, int _) in _blocks.keys) {
      high = math.max(high, y);
    }
    final Set<_BlockPoint> held = _held;
    final double rubble = _v(wear['rubble'], ProceduralWear.rubble).clamp(0, 1).toDouble();
    final Map<_BlockPoint, ({String block, String role, String part})> fallen =
        <_BlockPoint, ({String block, String role, String part})>{};
    _blocks.removeWhere((_BlockPoint at, ({String block, String role, String part}) block) {
      if (keep.contains(block.role)) return false;
      final double share = (at.$2 - _ground) / math.max(1, high - _ground);
      final double standing = 1 - decay + (_patches((at.$1, 0, at.$3), 4) - .5) * 1.4 * math.min(decay, 1 - decay);
      if (share <= standing) return false;
      if (_random.nextDouble() < rubble / 4) {
        fallen[(at.$1 + _random.nextInt(5) - 2, _ground, at.$3 + _random.nextInt(5) - 2)] = block;
      }
      return true;
    });
    final Set<_BlockPoint> loose = held.difference(_held);
    _blocks.removeWhere((_BlockPoint at, ({String block, String role, String part}) _) => loose.contains(at));
    fallen.forEach((_BlockPoint at, ({String block, String role, String part}) block) => _blocks.putIfAbsent(at, () => block));
    _decorate(wear['overgrowth'], 'wear.overgrowth', decay: decay);
  }
}
