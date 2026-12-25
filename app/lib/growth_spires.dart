part of 'recipes.dart';

/// A small turret on the brim of a round roof, one block thick or, when [stout], three without the corners.
typedef _BrimTurret = ({int x, int z, int tall, bool stout});

/// A roof that swells, hangs over or ends in a bent tip: witch hats, onions, mushrooms and bent cones.
class _Spire extends _Covering {
  /// The radius from which a tip is drawn block by block, so that it never comes apart.
  static const double _thin = .8;
  static const double _rim = 1.6;
  static const double _squarest = 40;

  /// Half the shorter side of the walls, with and without the overhang.
  late final double _radius = math.min(_halfX, _halfZ), _edge = _radius + look.reach;
  late final double _halfX = (plan.maxX - plan.minX + 1) / 2, _halfZ = (plan.maxZ - plan.minZ + 1) / 2;

  /// The last blocks of the tip, each beside the one before.
  final List<_BlockPoint> _tip = <_BlockPoint>[];

  _Spire(super.look, super.under);

  @override
  bool get isHollow => false;

  int get _curl => _edge < 7 ? 1 : 2;

  double get _tall => switch (look.shape) {
    'WITCH_HAT' => 1 + math.max(3, 1.35 * look.pitch * _radius),
    'ONION' => 1 + _swell + _edge * (.6 + 1.2 * look.pitch),
    'MUSHROOM' => math.max(2, .65 * look.pitch * _edge),
    'CONE' || _ => look.pitch * _edge,
  };

  /// How high the widest part of an onion is over its foot.
  double get _swell => math.max(1.5, _edge * (.4 + .15 * look.pitch));

  @override
  ({int low, int high}) get rows => (
    low: base - (look.shape == 'MUSHROOM' ? _curl : 1),
    high: base + _tall.ceil() + 2,
  );

  @override
  void fill(_RoofVolume volume, int owner) {
    for (int x = plan.minX; x <= plan.maxX; x++) {
      for (int z = plan.minZ; z <= plan.maxZ; z++) {
        if (under.form.covers(plan, x, z)) volume.fill(x, base, z, owner);
      }
    }
    void layer(int y, double wide, double stretch, double power, [double shiftX = 0, double shiftZ = 0]) =>
        _layer(wide, stretch, power, shiftX, shiftZ, (int x, int z) => volume.fill(x, y, z, owner));
    switch (look.shape) {
      case 'WITCH_HAT':
        final double foot = math.min(_radius + .3, _edge / 1.4), hollow = 1.25 + .4 * math.min(1, look.bend / 4);
        final double square = _squareness(_edge, _radius + .6);
        layer(base, _edge - .4, 1, square);
        _fillSpire(volume, owner, base + 1, _tall - 1, .3, square, (double t) => foot * (1 - math.pow(t, 1 / hollow)));
      case 'ONION':
        final double foot = math.min(_radius, .8 * _edge), tall = _tall - 1;
        _fillSpire(volume, owner, base + 1, tall, .5, 2, (double t) {
          final double low = 1 - t * tall / _swell, up = math.min(1, (t * tall - _swell) / (.8 * (tall - _swell)));
          return low > 0
              ? foot + (_edge - foot) * math.sqrt(1 - low * low)
              : _edge * math.pow((1 + math.cos(math.pi * up)) / 2, 1.25);
        });
      case 'MUSHROOM':
        final double pointed = ((look.pitch - 1) / 2).clamp(0, 1).toDouble(), square = _squareness(_edge, _radius);
        for (int y = -_curl; y < _tall; y++) {
          final double at = y + .5, up = math.max(0, at) / _tall;
          if (up >= 1) break;
          final double wide = at < 0
              ? _edge - .5 * at * at / (_curl * _curl)
              : _edge * ((1 - pointed) * math.pow(1 - math.pow(up, 1.7), .6) + pointed * math.pow(1 - up, .65));
          final double power = math.max(2, square * (1 - 2 * up));
          _layer(wide, 1, power, 0, 0, (int x, int z) {
            if (at >= 0 || !_isInside(x.toDouble(), z.toDouble(), _edge - _rim, 1, power)) volume.fill(x, base + y, z, owner);
          });
        }
      case 'CONE':
      default:
        _fillSpire(volume, owner, base, _tall, .2, _squareness(_edge, _radius), (double t) => _edge * (1 - math.max(0, t - .2 / _tall)));
    }
  }

  /// [wide] is half its width at every height from 0 to 1, and [square] the power of its outline at the foot.
  void _fillSpire(
    _RoofVolume volume,
    int owner,
    int from,
    double tall,
    double bendsFrom,
    double square,
    double Function(double t) wide,
  ) {
    final int bend = look.bend;
    final double droop = math.min(.6 * bend, tall / 3), widest = math.max(_edge, wide(0));
    final double angle = look.toward * math.pi / 2;
    double stretch(double radius) => math.pow(math.min(1, radius / widest), 1.4).toDouble();
    double upright = bend == 0 ? 1 : bendsFrom;
    for (int y = 0; y + .5 < upright * tall; y++) {
      final double t = (y + .5) / tall, radius = wide(t);
      if (radius < _thin && t > .5) {
        upright = t;
        break;
      }
      _layer(radius, stretch(radius), math.max(2, square * (1 - t / .35)), 0, 0, (int x, int z) => volume.fill(x, from + y, z, owner));
    }
    final int steps = (4 * (tall * (1 - upright) + bend)).ceil();
    for (int step = 0; step <= steps && upright < 1; step++) {
      final double t = upright + (1 - upright) * step / steps, u = math.max(0, (t - bendsFrom) / (1 - bendsFrom));
      final double drooping = math.max(0, (u - .6) / .4), radius = math.max(.55, wide(t));
      final double x = middleX + math.cos(angle) * bend * u * u, z = middleZ + math.sin(angle) * bend * u * u;
      final double y = from + t * tall - droop * drooping * drooping;
      if (radius >= 1.7 && drooping == 0) {
        _layer(radius, stretch(radius), 2, x - middleX, z - middleZ, (int x, int z) => volume.fill(x, y.floor(), z, owner));
      } else if (radius >= _thin) {
        for (int atX = (x - radius).ceil(); atX <= x + radius; atX++) {
          for (int atZ = (z - radius).ceil(); atZ <= z + radius; atZ++) {
            for (int atY = (y - radius - .5).ceil(); atY <= y + radius - .5; atY++) {
              if (math.pow(atX - x, 2) + math.pow(atZ - z, 2) + math.pow(atY + .5 - y, 2) <= radius * radius) volume.fill(atX, atY, atZ, owner);
            }
          }
        }
      } else {
        _goTo((x.round(), y.floor(), z.round()));
      }
    }
    if (_tip.isEmpty) _tip.add((middleX.floor(), (from + tall).floor(), middleZ.floor()));
  }

  /// Going up it rises first, and going down it moves aside first, so that every block has one beside or under it.
  void _goTo(_BlockPoint to) {
    if (_tip.isEmpty) _tip.add(to);
    (int, int, int) at = _tip.last;
    int nearer(int from, int to) => from + (to - from).sign;
    final bool rises = to.$2 > at.$2;
    while (at != to) {
      at = rises && at.$2 != to.$2 || at.$1 == to.$1 && at.$3 == to.$3
          ? (at.$1, nearer(at.$2, to.$2), at.$3)
          : at.$1 != to.$1
          ? (nearer(at.$1, to.$1), at.$2, at.$3)
          : (at.$1, at.$2, nearer(at.$3, to.$3));
      _tip.add(at);
    }
  }

  void _layer(double wide, double stretch, double power, double shiftX, double shiftZ, void Function(int x, int z) put) {
    final double acrossX = wide + stretch * (_halfX - _radius), acrossZ = wide + stretch * (_halfZ - _radius);
    final double x = middleX + shiftX, z = middleZ + shiftZ;
    for (int atX = (x - acrossX).ceil(); atX <= x + acrossX; atX++) {
      for (int atZ = (z - acrossZ).ceil(); atZ <= z + acrossZ; atZ++) {
        if (_isInside(atX - shiftX, atZ - shiftZ, wide, stretch, power)) put(atX, atZ);
      }
    }
  }

  bool _isInside(double x, double z, double wide, double stretch, double power) {
    if (wide <= 0) return false;
    final double acrossX = (x - middleX).abs() / (wide + stretch * (_halfX - _radius));
    final double acrossZ = (z - middleZ).abs() / (wide + stretch * (_halfZ - _radius));
    return switch (under.form) {
      _PlanForm.octagon => math.max(math.max(acrossX, acrossZ), (acrossX + acrossZ) * math.sqrt1_2) <= 1,
      _PlanForm.square when power >= _squarest => math.max(acrossX, acrossZ) <= 1,
      _PlanForm.square => math.pow(acrossX, power) + math.pow(acrossZ, power) <= 1,
      _PlanForm.round => acrossX * acrossX + acrossZ * acrossZ <= 1,
    };
  }

  /// The least square outline of a width that still covers the corners of something square.
  static double _squareness(double edge, double covered) {
    final double share = (covered - .2) / edge;
    return share >= .99 ? _squarest : (math.log(.5) / math.log(share)).clamp(2, _squarest).toDouble();
  }

  @override
  String roleAt(int x, int y, int z) {
    final int up = y - base;
    if (look.shape == 'WITCH_HAT' && up > 0 && up <= (_radius < 7 ? 1 : 2) || look.shape == 'ONION' && up == 0) return 'trim';
    if (look.shape == 'MUSHROOM') return 'roof';
    return look.isStripe(middleX, middleZ, _tall, x, up, z) ? 'spot' : 'roof';
  }

  /// Whether a block is under the brim of a cap, where the gills are.
  bool isGill(_RoofVolume volume, int x, int y, int z) =>
      look.shape == 'MUSHROOM' && y == base && volume.isOpenBelow(x, y, z) && !volume.isSkin(x, y, z);

  bool isBetweenGills(int x, int z) {
    final int gills = 4 * math.max(2, (_edge * .8).round());
    return ((math.atan2(z - middleZ, x - middleX) / (2 * math.pi) + .5) * 2 * gills).round().isOdd;
  }

  /// Draws the tip, the posts on it and the turrets on the brim, and gives the highest block.
  int finish(_Brush brush, bool Function(int x, int y, int z) taken) {
    int highest = base;
    void put(int x, int y, int z, String role, [_Cut? cut]) {
      if (taken(x, y, z)) return;
      brush.put(x, y, z, as: role, along: 1, cut: cut);
      highest = math.max(highest, y);
    }

    if (_tip.isNotEmpty) {
      final bool drops = _tip.length > 1 && _tip.last.$2 < _tip[_tip.length - 2].$2;
      for (final (int i, _BlockPoint at) in _tip.indexed) {
        put(at.$1, at.$2, at.$3, 'roof', i == _tip.length - 1 && (look.finial ?? 0) == 0 ? const _Cut('WALL', 0) : null);
      }
      for (int up = 1; up <= (look.finial ?? 0); up++) {
        put(_tip.last.$1, _tip.last.$2 + (drops ? -up : up), _tip.last.$3, 'finial', const _Cut('WALL', 0));
      }
    }
    for (final _BrimTurret turret in _brimTurrets(look, under)) {
      highest = math.max(highest, _drawBrimTurret(turret, base + 1, put, look.finial ?? 0));
    }
    return highest;
  }
}

/// The turrets on the brim of a hat or cone, spread over the quarters between its sides.
List<_BrimTurret> _brimTurrets(_RoofLook look, _Under under) {
  final _Footing plan = under.plan;
  final double halfX = (plan.maxX - plan.minX + 1) / 2, halfZ = (plan.maxZ - plan.minZ + 1) / 2;
  final double radius = math.min(halfX, halfZ);
  final bool stout = radius > 5;
  final double away = radius + look.over - (stout ? 2.5 : 1.5), aside = away * math.sqrt1_2;
  if (away < 2.5 || look.shape != 'WITCH_HAT' && look.shape != 'CONE') return const <_BrimTurret>[];
  // A cone rises right from its edge, so a stem has to clear it first.
  final int buried = look.shape == 'CONE' ? (look.pitch * (radius + look.over - away)).round() - 1 : 0;
  return <_BrimTurret>[
    for (final int step in const <int>[0, 2, 1, 3].take(look.turrets))
      if ((look.toward + step) % 4 case final int quarter)
        (
          x: ((plan.minX + plan.maxX + 1) / 2 + (quarter == 0 || quarter == 3 ? -1 : 1) * (halfX - radius + aside)).floor(),
          z: ((plan.minZ + plan.maxZ + 1) / 2 + (quarter < 2 ? -1 : 1) * (halfZ - radius + aside)).floor(),
          tall: 1 + (radius / 3).round() + buried,
          stout: stout,
        ),
  ];
}

int _drawBrimTurret(
  _BrimTurret turret,
  int from,
  void Function(int x, int y, int z, String role, [_Cut? cut]) put,
  int finial,
) {
  final int cap = from + turret.tall, top = cap + (turret.stout ? 5 : 2);
  void around(int y, int reach, String role) {
    for (int x = -reach; x <= reach; x++) {
      for (int z = -reach; z <= reach; z++) {
        if (x.abs() + z.abs() <= math.max(1, 2 * reach - 1)) put(turret.x + x, y, turret.z + z, role);
      }
    }
  }

  for (int y = from; y < cap; y++) {
    around(y, turret.stout ? 1 : 0, 'upper');
  }
  if (turret.stout) {
    around(cap, 2, 'roof');
    around(cap + 1, 1, 'roof');
  }
  around(top - 2, 1, 'roof');
  put(turret.x, top - 1, turret.z, 'roof');
  put(turret.x, top, turret.z, finial > 0 ? 'finial' : 'roof', const _Cut('WALL', 0));
  return top;
}
