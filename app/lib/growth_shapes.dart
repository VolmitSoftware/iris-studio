part of 'recipes.dart';

/// What a shape draws with: the part it is for and where that part starts.
class _Brush {
  final Growth growth;
  final RecipePart node;
  final _Handed handed;
  final String key;
  final _Spot from;

  /// How often it is turned clockwise by a quarter, seen from above.
  final int quarters;

  /// Whether left and right are swapped before it is turned.
  final bool isMirrored;

  /// The sum of the first and the last column of its plan, which a mirrored one stays on.
  int across = 0;
  final double density, scale, falloff;
  final int seed;
  _Brush(this.growth, this.node, this.handed, this.key, this.from, this.quarters, {this.isMirrored = false})
    : density = growth._v(node.data['density'], ProceduralPart.density, from.t),
      scale = growth._v(node.data['scale'], ProceduralPart.scale, from.t),
      falloff = growth._v(node.data['falloff'], ProceduralPart.falloff, from.t),
      seed = growth._random.nextInt(_seeds);

  Json get part => node.data;
  late final Json shape = node.data[node.kind] is String ? growth._shapeOf(node) : node.shape;

  /// The azimuth that a shape without a facing of its own takes from its spot.
  late final double facing = given('facing') ?? from.outward ?? growth._random.nextDouble() * 360;

  /// The way it grows itself. Without an azimuth of its own it turns to [side].
  _Vector turned(double side) {
    final double? azimuth = given('azimuth'), pitch = given('pitch');
    return azimuth == null && pitch == null
        ? from.heading
        : _Vector.heading(pitch ?? from.heading.pitch, azimuth ?? side);
  }

  double read(String name, num fallback) => growth._v(shape[name], fallback, from.t);
  double portion(String name, num fallback) => read(name, fallback).clamp(0, 1).toDouble();

  /// A group of settings of the shape, and a number in it.
  Json held(String group) => shape[group] is Json ? shape[group] as Json : const <String, dynamic>{};
  double of(String group, String name, num fallback) => growth._v(held(group)[name], fallback, from.t);
  double? given(String name, [double? at]) => growth._given(shape[name], at ?? from.t);

  /// A setting that changes along the shape. A range in it is drawn once.
  _Curve curve(String name, Object usual) {
    final _Drawn drawn = _Drawn(growth._random.nextDouble());
    final Object set = shape[name] ?? usual;
    final num fallback = usual is num ? usual : 0;
    return (double t) => recipeValue(set, t, random: drawn, fallback: fallback, params: growth.params);
  }

  int blocks(String name, num fallback) => read(name, fallback).round().clamp(1, PackLimits.MAX_BUILDING_SIZE);
  bool flag(String name, bool fallback) => flagOr(shape[name], fallback);
  bool rolls(String name, num fallback) => growth._random.nextDouble() < read(name, fallback);
  List<Json> entries(String name) => <Json>[
    ...(shape[name] as List<dynamic>? ?? const <dynamic>[]).whereType<Json>(),
  ];
  Json? drawn(String name) {
    final List<Json> choices = entries(name).where((Json choice) => growth._holds(choice['when'])).toList();
    return choices.isEmpty ? null : choices[growth._random.nextInt(choices.length)];
  }

  _BlockPoint spot(int x, int y, int z) {
    final (int east, int south) = Growth._turned(isMirrored ? across - x : x, z, quarters);
    return _moved(from.at.key, (east, y, south));
  }

  void put(int x, int y, int z, {String? as, double along = 0, String? block, _Cut? cut}) {
    growth._samples++;
    final _Cut? shown = quarters == 0 && !isMirrored ? cut : cut?.turned(quarters, isMirrored: isMirrored);
    growth._place(this, spot(x, y, z), along, 0, as: as, block: block, cut: shown);
  }

  /// The plan of something that stands on the middle of its spot.
  _Footing standing(int width, int depth, int height) {
    final int minX = -(width ~/ 2), minZ = -(depth ~/ 2);
    return on((minX: minX, minZ: minZ, maxX: minX + width - 1, maxZ: minZ + depth - 1, top: height - 1));
  }

  _Footing on(_Footing plan) {
    across = plan.minX + plan.maxX;
    return plan;
  }

  void clear(int x, int y, int z) {
    final _BlockPoint at = spot(x, y, z);
    growth._cells.remove(at);
    growth._cleared.add(at);
  }

  void room(int x, int y, int z) {
    clear(x, y, z);
    growth._rooms.add(spot(x, y, z));
  }
}

extension _GrownShapes on Growth {
  /// Where each copy of a cluster grows.
  List<_Spot> _copies(_Brush brush) {
    final Json shape = brush.shape;
    final _Spot from = brush.from;
    final fitted = shape['layout'] == 'BAYS';
    final int count = fitted ? 0 : _nearest(_v(shape['count'], PartCluster.count)).clamp(0, PackLimits.MAX_PROCEDURAL_COPIES);
    final double? spacing = brush.given('spacing', 0), given = brush.given('radius', 0);
    final double radius = given ?? PartCluster.radius;
    final double facing = brush.given('facing', 0) ?? _random.nextDouble() * 360;

    /// [out] is how far from the middle the copy is, where 1 is the edge.
    _Spot copy(_Vector at, _Vector heading, double azimuth, double out, double length) => _Spot(
      at,
      heading.tilted(azimuth, _v(shape['tilt'], PartCluster.tilt, out)),
      outward: azimuth,
      t: out,
      length: math.max(1, length),
    );
    List<_Spot> around(double Function(int i) turn, double Function(int i) out) => <_Spot>[
      for (int i = 0; i < count; i++)
        if ((facing + turn(i), out(i)) case (final double azimuth, final double share))
          copy(from.at + _Vector.heading(0, azimuth).times(radius * share), from.heading, azimuth, radius <= 0 ? 0 : share, radius),
    ];

    /// From one end of the radius to the other, below 0 behind the middle.
    double lane(int i) => count < 2 ? 0 : 2 * i / (count - 1) - 1;

    List<_Spot> fittedRow() {
      final run = FormRules.run(radius, _v(shape['margin'], PartCluster.margin));
      final bays = FormRules.bays(run, spacing ?? FormRules.BAY_WIDTH, PackLimits.MAX_PROCEDURAL_COPIES);
      final pitch = FormRules.pitch(run, bays);
      final aside = _Vector.heading(0, facing + 90);
      return [
        for (int i = 0; i < bays; i++)
          if (aside.times((i - (bays - 1) / 2) * pitch) case final out)
            copy(from.at + out, from.heading, facing, out.length / (run / 2), run / 2),
      ];
    }

    List<_Spot> grid() {
      final int rows = _nearest(brush.given('rows', 0) ?? math.sqrt(count)).clamp(1, math.max(1, count));
      final int columns = math.max(1, (count / rows).ceil());
      final double apart = spacing ?? 2 * radius / math.max(1, math.max(rows, columns) - 1);
      final _Vector ahead = _Vector.heading(0, facing), aside = _Vector.heading(0, facing + 90);
      final double farthest = _Vector((rows - 1) / 2, 0, (columns - 1) / 2).length * apart;
      return <_Spot>[
        for (int i = 0; i < count; i++)
          if (aside.times((i % columns - (columns - 1) / 2) * apart) + ahead.times((i ~/ columns - (rows - 1) / 2) * apart)
              case final _Vector out)
            copy(from.at + out, from.heading, facing, farthest <= 0 ? 0 : out.length / farthest, farthest),
      ];
    }

    List<_Spot> surface() {
      final Object? on = shape['on'];
      final List<(_BlockPoint, _BlockPoint)> open = <(_BlockPoint, _BlockPoint)>[
        for (final MapEntry<_BlockPoint, _Cell> cell in _cells.entries)
          if ((on == null || on == '' || cell.value.role == on) &&
              (given == null ||
                  math.sqrt(math.pow(cell.key.$1 - from.at.x, 2) + math.pow(cell.key.$3 - from.at.z, 2)) <= given))
            for (final _BlockPoint side in _faces(shape['face']))
              if (!_cells.containsKey(_moved(cell.key, side))) (cell.key, side),
      ]..shuffle(_random);
      final List<(_BlockPoint, _BlockPoint)> taken = <(_BlockPoint, _BlockPoint)>[];
      for (final (_BlockPoint at, _BlockPoint side) in open) {
        if (taken.length >= count) break;
        if (taken.any(((_BlockPoint, _BlockPoint) other) => _apart(other.$1, at) < (spacing ?? 0))) continue;
        taken.add((at, side));
      }
      return <_Spot>[
        for (final (_BlockPoint at, _BlockPoint side) in taken)
          if (_Vector(side.$1.toDouble(), side.$2.toDouble(), side.$3.toDouble()) case final _Vector out)
            copy(
              _Vector(at.$1.toDouble(), at.$2.toDouble(), at.$3.toDouble()) + out,
              out,
              out.isUpright ? _random.nextDouble() * 360 : out.azimuth,
              _cells[at]!.along,
              radius,
            ),
      ];
    }

    return switch (shape['layout']) {
      'BAYS' => fittedRow(),
      'GRID' => grid(),
      'SURFACE' => surface(),
      'RING' => around((int i) => 360.0 * i / count, (_) => 1),
      'LINE' => around((int i) => lane(i) < 0 ? 180 : 0, (int i) => lane(i).abs()),
      'GOLDEN' => around((int i) => _golden * i, (int i) => math.sqrt((i + .5) / count)),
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

  /// The variants of another object, or its one model.
  List<Model> _loaded(String key, Map<String, double> inputs) => _objects[jsonEncode([key, inputs])] ??= () {
    final String base = key.split('#').first, file = '$base.json';
    try {
      if (base.startsWith('procedural/') && pack.files.containsKey(file)) {
        if (_owners.contains(base) || _owners.length >= PackLimits.MAX_PROCEDURAL_OBJECT_DEPTH) return const <Model>[];
        final Recipe other = Recipe(pack.read(file));
        for (final name in inputs.keys) {
          if (!other.params.any((p) => p['name'] == name)) throw ArgumentError('$key has no input $name');
        }
        final int? only = key.contains('#') ? int.tryParse(key.split('#').last) : null;
        return <Model>[
          // One of a few variants is enough to see the parts.
          for (final int variant in only == null ? Iterable<int>.generate(math.min(4, other.variants)) : <int>[only])
            Growth(pack, other, other.seed, variant, inputs: inputs, warpField: warpField, owners: <String>[..._owners, base]).model(),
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

  _Host? _embed(_Brush brush) {
    final double? facing = brush.given('facing') ?? brush.from.outward;
    final List<dynamic> place = brush.shape['place'] as List<dynamic>;
    final key = '${place[_random.nextInt(place.length)]}';
    final inputs = <String, double>{};
    for (final row in brush.entries('inputs')) {
      final name = row['name'];
      if (name is! String || row['value'] == null || inputs.containsKey(name)) throw ArgumentError('Invalid or duplicate input for $key');
      inputs[name] = _v(row['value'], InstanceInput.value);
    }
    final List<Model> models = _loaded(key, inputs);
    if (models.isEmpty) return null;
    final Model model = models[_random.nextInt(models.length)];
    if (model.voxels.isEmpty) return null;
    final int low = model.voxels.map((Voxel v) => v.y).reduce(math.min);
    // An azimuth counts against the clock, seen from above.
    final int turns = facing == null ? 0 : -(facing / 90 + .5).floor() % 4;
    final bool flipped = brush.shape['mirror'] == 'RANDOM' && _random.nextBool();
    int minX = 1 << 30, minZ = 1 << 30, maxX = -minX, maxZ = -minZ, top = 0;
    for (final Voxel v in model.voxels) {
      if (_full) break;
      final (int x, int z) = Growth._turned(flipped ? -v.x : v.x, v.z, turns);
      final String block = flipped ? flippedBlock(v.block) : v.block;
      brush.put(x, v.y - low, z, block: turnedBlock(block, turns));
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minZ = math.min(minZ, z);
      maxZ = math.max(maxZ, z);
      top = math.max(top, v.y - low);
    }
    return _stand(brush, (minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, top: top));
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

  _Host _single(_Brush brush) {
    int minX = 0, minZ = 0, maxX = 0, maxZ = 0, top = 0;
    void cover(int x, int y, int z) {
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minZ = math.min(minZ, z);
      maxZ = math.max(maxZ, z);
      top = math.max(top, y);
    }

    for (final Json block in (brush.part['blocks'] as List<dynamic>).whereType<Json>()) {
      int at(String name, int usual) => (block[name] as num? ?? usual).round();
      final int x = at('right', FurnitureBlock.right), y = at('up', FurnitureBlock.up), z = at('out', FurnitureBlock.out);
      cover(x, y, z);
      if (_putPiece(brush, block, x, y, z, at('turn', FurnitureBlock.turn) ~/ 90) case (final int footX, final int footZ)) {
        cover(footX, y, footZ);
      }
    }
    return _stand(brush, (minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ, top: top));
  }

  /// What grows from a part that stands on its spot.
  _Host _stand(_Brush brush, _Footing plan) {
    final (int left, int right) = brush.isMirrored ? (brush.across - plan.maxX, brush.across - plan.minX) : (plan.minX, plan.maxX);
    final _Footing own = _turnedFooting((minX: left, minZ: plan.minZ, maxX: right, maxZ: plan.maxZ, top: plan.top), brush.quarters);
    final (int x, int y, int z) = brush.from.at.key;
    final _Vector middle = _Vector(
      x + ((own.minX + own.maxX + 1) / 2).floorToDouble(),
      y.toDouble(),
      z + ((own.minZ + own.maxZ + 1) / 2).floorToDouble(),
    );
    final double height = own.top + 1;
    return _Host(
      (double t) => _Spot(middle + _up.times(_nearest(t * height).toDouble()), _up, t: t, length: height),
      height,
      (minX: x + own.minX, minZ: z + own.minZ, maxX: x + own.maxX, maxZ: z + own.maxZ, top: y + own.top),
    );
  }

  /// How far out a column is on a round plan, where 1 is the edge.
  static double _round(_Footing plan, num x, num z, [double inset = 0]) {
    final double dx = (x - (plan.minX + plan.maxX) / 2) / math.max(.5, (plan.maxX - plan.minX + 1) / 2 - inset);
    final double dz = (z - (plan.minZ + plan.maxZ) / 2) / math.max(.5, (plan.maxZ - plan.minZ + 1) / 2 - inset);
    return math.sqrt(dx * dx + dz * dz);
  }

  _Host _box(_Brush brush) {
    final _Footing box = brush.standing(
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
    return _stand(brush, (
      minX: box.minX + narrow,
      minZ: box.minZ + narrow,
      maxX: box.maxX - narrow,
      maxZ: box.maxZ - narrow,
      top: top,
    ));
  }

  _Host _wall(_Brush brush) {
    final _Footing wall = brush.standing(
      brush.blocks('length', PartWall.length),
      brush.blocks('thickness', PartWall.thickness),
      brush.blocks('height', PartWall.height),
    );
    final double broken = brush.read('broken', PartWall.broken);
    int crown(int x) => broken <= 0
        ? wall.top
        : (wall.top * (1 - broken * _patches(x + brush.from.at.key.$1, 7, brush.from.at.key.$3, 3, 0) * 1.4)).round().clamp(0, wall.top);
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
    _drawGaps(brush, wall, crown);
    if (brush.given('pillars') case final double pillars) {
      final int apart = math.max(1, pillars.round());
      final int tall = brush.flag('sloped', PartWall.sloped) ? wall.top * 2 ~/ 3 : wall.top;
      for (int x = wall.minX; x <= wall.maxX; x += apart + 1) {
        for (int y = 0; y <= math.min(tall, crown(x)); y++) {
          brush.put(x, y, wall.maxZ + 1, as: 'trim');
        }
      }
    }
    return _stand(brush, wall);
  }

  _Host _steps(_Brush brush) {
    final int height = brush.blocks('height', PartSteps.height), width = brush.blocks('width', PartSteps.width);
    if (brush.shape['shape'] == 'SPIRAL') {
      for (int y = 0; y < height; y++) {
        brush.put(0, y, 0);
        final double turn = y * 50 * math.pi / 180;
        for (int r = 1; r <= width; r++) {
          brush.put((math.sin(turn) * r).round(), y, (math.cos(turn) * r).round());
        }
      }
      return _stand(brush, (minX: -width, minZ: -width, maxX: width, maxZ: width, top: height - 1));
    }
    final int left = -(width ~/ 2), right = left + width - 1;
    final _Footing flight = brush.on((minX: left, minZ: 1 - height, maxX: right, maxZ: 0, top: height - 1));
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
    return _stand(brush, flight);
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
      final double standing = 1 - decay + (_patches(at.$1, 0, at.$3, 4, 0) - .5) * 1.4 * math.min(decay, 1 - decay);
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
