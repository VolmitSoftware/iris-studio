part of 'recipes.dart';

/// The floor of a building or its roof, seen from above.
enum _PlanForm {
  square,
  octagon,
  round;

  static _PlanForm of(Object? footprint) => switch (footprint) {
    'OCTAGON' => octagon,
    'ROUND' => round,
    'RECTANGLE' || 'L' || 'T' || 'U' || 'COURTYARD' || _ => square,
  };

  /// How many blocks a column is inward of the edge of [plan], below 0 outside of it.
  double inward(_Footing plan, num x, num z) {
    final double across = math.min(x - plan.minX, plan.maxX - x).toDouble();
    final double ahead = math.min(z - plan.minZ, plan.maxZ - z).toDouble();
    final int least = math.min(plan.maxX - plan.minX, plan.maxZ - plan.minZ) + 1;
    return switch (this) {
      square => math.min(across, ahead),
      // The straight sides stay wide enough for a door.
      octagon => math.min(
          math.min(across, ahead),
          (across + ahead - math.min((least * .29).round(), (least - 3) ~/ 2)) * math.sqrt1_2,
        ),
      round => (1 - _GrownShapes._round(plan, x, z)) * least / 2,
    };
  }

  bool covers(_Footing plan, int x, int z) => inward(plan, x, z) >= 0;
}

/// A roof with its ranges rolled, the same for every wing of a building.
class _RoofLook {
  final Json roof;
  final String shape;
  final double pitch, spots, twist;
  final int over, flare, parapet, bend, tilt, bulge, sweep, sag, ribs, turrets;

  /// How often what leans is turned by a quarter from the east to the south.
  final int toward;
  final int? finial;
  final bool battlements, crest, lanterns, fallsBack;

  _RoofLook._(this.roof, this.shape, double Function(String name, num usual, num most) at, math.Random random, this.finial, int most)
    : pitch = math.max(PackLimits.MIN_ROOF_PITCH, at('pitch', PartRoof.pitch, PackLimits.MAX_ROOF_PITCH)),
      over = shape == 'FLAT' ? 0 : at('overhang', PartRoof.overhang, math.min(most, PackLimits.MAX_ROOF_OVERHANG)).round(),
      flare = at('flare', PartRoof.flare, PackLimits.MAX_BUILDING_SIZE).round(),
      parapet = at('parapet', PartRoof.parapet, PackLimits.MAX_STOREY_HEIGHT).round(),
      bend = at('bend', PartRoof.bend, PackLimits.MAX_ROOF_BEND).round(),
      tilt = at('tilt', PartRoof.tilt, PackLimits.MAX_ROOF_TILT).round(),
      bulge = at('bulge', PartRoof.bulge, math.min(most, PackLimits.MAX_ROOF_BULGE)).round(),
      sweep = at('sweep', PartRoof.sweep, PackLimits.MAX_ROOF_SWEEP).round(),
      sag = at('sag', PartRoof.sag, PackLimits.MAX_ROOF_SAG).round(),
      spots = at('spots', PartRoof.spots, 1),
      ribs = at('ribs', PartRoof.ribs, PackLimits.MAX_ROOF_RIBS).round(),
      twist = at('twist', PartRoof.twist, PackLimits.MAX_ROOF_TWIST),
      turrets = at('turrets', PartRoof.turrets, PackLimits.MAX_ROOF_TURRETS).round(),
      battlements = flagOr(roof['battlements'], PartRoof.battlements),
      crest = flagOr(roof['crest'], PartRoof.crest),
      lanterns = flagOr(roof['lanterns'], PartRoof.lanterns),
      toward = random.nextInt(4),
      fallsBack = random.nextBool();

  /// [most] is how many blocks there are for its overhang.
  factory _RoofLook(Growth growth, Json roof, double t, {int most = PackLimits.MAX_BUILDING_SIZE}) => _RoofLook._(
    roof,
    '${roof['shape'] ?? PartRoof.shape}',
    (String name, num usual, num most) => growth._v(roof[name], usual, t).clamp(name == 'twist' ? -most : 0, most).toDouble(),
    growth._random,
    growth._given(roof['finial'], t)?.round().clamp(0, PackLimits.MAX_FINIAL_HEIGHT),
    most,
  );

  bool get isRounded => shape == 'WITCH_HAT' || shape == 'ONION' || shape == 'MUSHROOM' || shape == 'CONE' && bend > 0;

  /// How many blocks it reaches past the walls.
  int get reach => switch (shape) {
    'ONION' => bulge,
    'MUSHROOM' => over + bulge,
    'GABLE' || 'HIP' || 'GAMBREL' || 'MANSARD' || 'SHED' || 'FLAT' || 'CONE' || 'DOME' || 'WITCH_HAT' || _ => over,
  };

  /// The ribs on a round roof around ([middleX], [middleZ]) that is [tall] blocks high.
  bool isStripe(double middleX, double middleZ, double tall, int x, int up, int z) {
    if (ribs == 0 || math.sqrt(math.pow(x - middleX, 2) + math.pow(z - middleZ, 2)) < 1.2) return false;
    final double around = math.atan2(z - middleZ, x - middleX) / (2 * math.pi);
    return (ribs * 2 * (around + twist * ((up + .5) / tall).clamp(0, 1))).floor() % 2 == 1;
  }
}

/// What a roof stands on. [open] is for a wing that runs into the roof behind it.
typedef _Under = ({_Footing plan, int base, _PlanForm form, bool forward, bool open});

/// The blocks of roofs that run into each other. Only their skin is drawn.
class _RoofVolume {
  static const int _open = 0, _beyond = 255;
  final _Footing area;
  final int low;
  final int _wide, _deep;
  final Uint8List _held;

  _RoofVolume(this.area, this.low, int high)
    : _wide = area.maxX - area.minX + 1,
      _deep = area.maxZ - area.minZ + 1,
      _held = Uint8List((area.maxX - area.minX + 1) * (area.maxZ - area.minZ + 1) * (high - low + 1));

  int get high => low + _held.length ~/ (_wide * _deep) - 1;

  int _place(int x, int y, int z) =>
      x < area.minX || x > area.maxX || z < area.minZ || z > area.maxZ || y < low || y > high
      ? -1
      : ((y - low) * _deep + z - area.minZ) * _wide + x - area.minX;

  int _at(int x, int y, int z) => switch (_place(x, y, z)) {
    -1 => _open,
    final int place => _held[place],
  };

  /// The roof that has the block, or null.
  int? ownerAt(int x, int y, int z) => switch (_at(x, y, z)) {
    _open || _beyond => null,
    final int owner => owner - 1,
  };

  void fill(int x, int y, int z, int owner) {
    final int place = _place(x, y, z);
    if (place >= 0 && (_held[place] == _open || _held[place] == _beyond)) _held[place] = owner + 1;
  }

  /// Marks a place past the end of a roof, which leaves that end open.
  void endAt(int x, int y, int z) {
    final int place = _place(x, y, z);
    if (place >= 0 && _held[place] == _open) _held[place] = _beyond;
  }

  bool isSkin(int x, int y, int z) =>
      ownerAt(x, y, z) != null &&
      (_at(x, y + 1, z) == _open || _sides.any(((int, int) side) => _at(x + side.$1, y, z + side.$2) == _open));

  bool isOpenBelow(int x, int y, int z) => _at(x, y - 1, z) == _open;

  int? topOf(int x, int z) {
    for (int y = high; y >= low; y--) {
      if (ownerAt(x, y, z) != null) return y;
    }
    return null;
  }
}

/// One roof over one wing.
abstract class _Covering {
  final _RoofLook look;
  final _Under under;
  _Covering(this.look, this.under);

  _Footing get plan => under.plan;
  int get base => under.base;

  /// Around its middle, seen from above.
  double get middleX => (plan.minX + plan.maxX) / 2;
  double get middleZ => (plan.minZ + plan.maxZ) / 2;

  ({int low, int high}) get rows;
  void fill(_RoofVolume volume, int owner);
  String roleAt(int x, int y, int z);

  /// Whether what is over the outside of the walls is closed from below.
  bool get isHollow => true;

  /// The columns at its top, and those of them where posts stand.
  (List<(int, int)>, List<(int, int)>) get ridge => (const <(int, int)>[], const <(int, int)>[]);
}

/// Slopes that may bend, tilt, sag and curl, a dome or a flat deck.
class _Slopes extends _Covering {
  static const double _lift = .26;
  static const int _steps = 8;
  final bool sideways, allAround;
  final _Footing eaves;

  /// How high the slope is for every eighth of a block inward.
  late final List<double> _rises;

  /// How far the edge hangs below the walls, and how high the ridge is over them.
  late final double _drop, _rise;
  late final double _leanX, _leanZ;

  _Slopes(super.look, super.under)
    : sideways = switch (look.roof['ridge']) {
        'SIDEWAYS' => true,
        'FRONT_TO_BACK' => false,
        'LONG' || _ => !under.forward && under.plan.maxX - under.plan.minX >= under.plan.maxZ - under.plan.minZ,
      } && !under.open,
      allAround = under.form != _PlanForm.square || look.shape == 'HIP' || look.shape == 'CONE' || look.shape == 'MANSARD',
      eaves = (
        minX: under.plan.minX - look.over,
        minZ: under.plan.minZ - (under.open ? 0 : look.over),
        maxX: under.plan.maxX + look.over,
        maxZ: under.plan.maxZ + look.over,
        top: 0,
      ) {
    final int width = eaves.maxX - eaves.minX + 1, depth = eaves.maxZ - eaves.minZ + 1;
    final int across = allAround ? math.min(width, depth) : sideways ? depth : width;
    final double span = look.shape == 'SHED' ? across.toDouble() : across / 2;
    _rises = look.shape == 'MANSARD' ? _steepSides(span) : _slope(span);
    _drop = _riseAt(look.over.toDouble());
    _rise = math.max(.5, _rises.last - _drop);
    final double lean = math.min(look.bend.toDouble(), (_rises.length - 1) / _steps - .5) * (look.toward < 2 ? 1 : -1);
    _leanX = sideways ? 0 : lean;
    _leanZ = sideways ? lean : 0;
  }

  bool get _isFlat => look.shape == 'FLAT';
  bool get _isDome => look.shape == 'DOME';

  List<double> _slope(double span) {
    final double pitch = look.pitch, hollow = look.flare > 0 ? look.flare.toDouble() : look.bend > 0 ? span : 0;
    final double knee = look.over + (span - look.over) * .34;
    final List<double> rises = <double>[0];
    double straight = 0;
    for (int step = 1; step <= (span * _steps).round(); step++) {
      final double inward = (step - .5) / _steps;
      final double steep = inward < look.over
          ? math.min(1, pitch)
          : look.shape != 'GAMBREL'
          ? pitch
          : inward < knee
          ? 2 * pitch
          : pitch / 2;
      straight += steep / _steps;
      final double hollowed = inward >= hollow
          ? steep
          : look.bend > 0
          ? steep * (.3 + .7 * inward / hollow)
          : math.min(.5, steep);
      rises.add(rises.last + hollowed / _steps);
    }
    final double up = look.bend > 0 ? straight / rises.last : 1;
    return <double>[for (final double rise in rises) rise * up];
  }

  /// The sides of a mansard roof, which sweep out at their foot.
  List<double> _steepSides(double span) {
    final double walls = span - look.over;
    final double inward = math.max(1, math.min(.24 * walls, walls - 1).roundToDouble());
    final double tall = math.max(3, .8 * look.pitch * walls).round() - _lift, hangs = math.min(1.6, .6 * look.over);
    return <double>[
      for (int step = 0; step <= ((look.over + inward) * _steps).round(); step++)
        switch (step / _steps - look.over) {
          final double past when past <= 0 => hangs * math.pow(1 + past / math.max(1, look.over), 1.4),
          final double past => hangs + tall * math.pow(past / inward, 1.4),
        },
    ];
  }

  double _riseAt(double inward) {
    final double step = (inward * _steps).clamp(0, _rises.length - 1).toDouble();
    final int below = step.floor();
    return below + 1 >= _rises.length ? _rises.last : _rises[below] + (_rises[below + 1] - _rises[below]) * (step - below);
  }

  /// How far inward the outline is at a height over the edge.
  double _inwardAt(double height) {
    if (height <= 0) return 0;
    int low = 0, high = _rises.length - 1;
    while (low < high) {
      final int middle = (low + high) ~/ 2;
      _rises[middle] < height ? low = middle + 1 : high = middle;
    }
    return low == 0 ? 0 : (low - 1 + (height - _rises[low - 1]) / math.max(1e-9, _rises[low] - _rises[low - 1])) / _steps;
  }

  /// How far a column is inside the edge once the lean at that height is taken back.
  double _inward(int x, int z, [double height = 0]) {
    final double leaning = height <= 0 ? 0 : math.pow(math.min(1, height / _rise), 1.15).toDouble();
    final double atX = x - _leanX * leaning, atZ = z - _leanZ * leaning;
    if (under.form != _PlanForm.square) return under.form.inward(eaves, atX, atZ) + .5;
    final double across = math.min(atX - eaves.minX, eaves.maxX - atX) + .5;
    final double ahead = math.min(under.open ? double.infinity : atZ - eaves.minZ, eaves.maxZ - atZ) + .5;
    if (look.shape == 'CONE') return math.min(math.min(across, ahead), math.max(.5, (across + ahead - 2) * math.sqrt1_2 + .5));
    if (allAround) return math.min(across, ahead);
    if (look.shape == 'SHED') return (sideways ? eaves.maxZ - z : eaves.maxX - x) + .5;
    return sideways ? ahead : across;
  }

  /// Whether the slope goes on there for want of an edge, past the gables.
  bool _isPastEnd(int x, int z) =>
      !allAround && (x < eaves.minX || x > eaves.maxX || z > eaves.maxZ || z < eaves.minZ && !under.open);

  /// The share of its height the ridge has over a column.
  double _riseAlong(int x, int z) {
    if (allAround && look.tilt == 0) return _rise;
    final int from = sideways ? eaves.minX : eaves.minZ, to = sideways ? eaves.maxX : eaves.maxZ;
    final double share = ((sideways ? x : z) + .5 - from).clamp(0, to - from + 1) / (to - from + 1);
    final double away = under.open ? share : 2 * share - 1;
    final double sag = look.shape == 'SHED' ? 0 : look.sag * (1 - away * away);
    return math.max(1.5, _rise + look.tilt * (look.fallsBack ? 1 - share : share) - sag);
  }

  double _curlAt(int x, int z) {
    if (look.sweep == 0 || under.form != _PlanForm.square) return 0;
    double curl(int length, double inward) {
      final double wide = math.min(length / 2, math.max(4, 2.6 * look.sweep));
      return math.pow(((wide - inward) / math.max(.5, wide - .5)).clamp(0, 1), 2).toDouble();
    }

    return look.sweep *
        curl(eaves.maxX - eaves.minX + 1, math.min(x - eaves.minX, eaves.maxX - x) + .5) *
        curl(eaves.maxZ - eaves.minZ + 1, math.min(under.open ? 999 : z - eaves.minZ, eaves.maxZ - z) + .5);
  }

  /// A dome on its deck. A long floor gets a row of them.
  double _domeAt(int x, int z) {
    if (under.form != _PlanForm.square) {
      return look.pitch * (math.min(eaves.maxX - eaves.minX, eaves.maxZ - eaves.minZ) + 1) / 2 *
          math.sqrt(math.max(0, 1 - math.pow(_GrownShapes._round(eaves, x, z), 2)));
    }
    final int width = plan.maxX - plan.minX + 1, depth = plan.maxZ - plan.minZ + 1;
    final int count = (math.max(width, depth) / math.min(width, depth)).round();
    final double length = math.max(width, depth) / count;
    final int along = width >= depth ? x - plan.minX : z - plan.minZ;
    final double from = along - (((along + .5) / length).floor() + .5) * length + .5;
    final double aside = width >= depth ? z - middleZ : x - middleX;
    final double long = length / 2 - 1, wide = math.min(width, depth) / 2 - 1, least = math.min(long, wide);
    // Small circles come out as crosses, so small domes keep more of their corners.
    final int corners = least < 3 ? 4 : 2;
    final double out = math.pow((from.abs() / long), corners) + math.pow(aside.abs() / wide, corners).toDouble();
    return out >= 1 ? .5 : 1 + look.pitch * least * math.sqrt(1 - math.pow(out, 2 / corners));
  }

  @override
  ({int low, int high}) get rows => (
    low: base - _drop.ceil() - 1,
    high: base + (_isFlat ? 1 : _isDome ? (look.pitch * (math.min(eaves.maxX - eaves.minX, eaves.maxZ - eaves.minZ) + 1) / 2).ceil() + 2 : (_rise + look.tilt + look.sweep).ceil() + 2),
  );

  @override
  void fill(_RoofVolume volume, int owner) {
    for (int x = eaves.minX - 1; x <= eaves.maxX + 1; x++) {
      for (int z = eaves.minZ - 1; z <= eaves.maxZ + 1; z++) {
        final bool covered = under.form.covers(plan, x, z);
        if (_isFlat || _isDome) {
          if (!(_isDome && under.form != _PlanForm.square ? _inward(x, z) >= .5 : covered)) continue;
          final int tall = _isFlat ? 1 : math.max(1, _domeAt(x, z).round());
          for (int y = 0; y < tall; y++) {
            volume.fill(x, base + y, z, owner);
          }
          continue;
        }
        final bool past = _isPastEnd(x, z);
        final double curl = _curlAt(x, z), scale = _rise / _riseAlong(x, z);
        for (int y = rows.low; y <= rows.high; y++) {
          final double up = y + .5 - _lift - curl - base, height = up <= 0 ? up : up * scale;
          if (height + _drop > _rises.last || height + _drop < -.5) continue;
          final bool closes = covered && y == base;
          if (!closes && _inward(x, z, height) < math.max(.001, _inwardAt(height + _drop))) continue;
          past ? volume.endAt(x, y, z) : volume.fill(x, y, z, owner);
        }
      }
    }
  }

  @override
  String roleAt(int x, int y, int z) {
    if (_isFlat) return 'trim';
    if (_isDome) return _domeAt(x, z) < 1 ? 'trim' : _striped(x, y, z);
    final bool ends = !allAround &&
        (sideways ? x == eaves.minX || x == eaves.maxX : z == eaves.maxZ || z == eaves.minZ && !under.open);
    if (ends && look.over > 0) return 'trim';
    final double up = y + .5 - _curlAt(x, z) - base;
    if (_inward(x, z) < 1.1 && up + _drop < 1.6) return 'trim';
    if (look.shape == 'MANSARD' && up > _rise - .8 && _inward(x, z, _rise) <= (_rises.length - 1) / _steps + 1) return 'trim';
    return look.shape == 'CONE' || under.form != _PlanForm.square ? _striped(x, y, z) : 'roof';
  }

  String _striped(int x, int y, int z) =>
      look.isStripe(middleX, middleZ, math.max(1, rows.high - base - 2), x, y - base, z) ? 'spot' : 'roof';

  @override
  (List<(int, int)>, List<(int, int)>) get ridge {
    if (_isFlat || look.shape == 'SHED') return super.ridge;
    if (_isDome || under.form != _PlanForm.square && look.shape != 'MANSARD') {
      final List<(int, int)> tip = <(int, int)>[(middleX.floor(), middleZ.floor())];
      return (tip, tip);
    }
    if (look.shape == 'MANSARD') {
      bool onTop(int x, int z) => _inward(x, z, _rise) > (_rises.length - 1) / _steps;
      final List<(int, int)> rim = <(int, int)>[
        for (int x = eaves.minX; x <= eaves.maxX; x++)
          for (int z = eaves.minZ; z <= eaves.maxZ; z++)
            if (onTop(x, z) && _sides.any(((int, int) side) => !onTop(x + side.$1, z + side.$2))) (x, z),
      ];
      return (
        rim,
        <(int, int)>[
          for (final (int x, int z) in rim)
            if ((!onTop(x - 1, z) || !onTop(x + 1, z)) && (!onTop(x, z - 1) || !onTop(x, z + 1))) (x, z),
        ],
      );
    }
    final int least = sideways ? plan.minZ : plan.minX, most = sideways ? plan.maxZ : plan.maxX;
    final int across = ((least + most + 1) / 2 + _leanX + _leanZ - .1).floor();
    final int inset = allAround ? (most - least) ~/ 2 + look.over : 0;
    final int from = (sideways ? eaves.minX : eaves.minZ) + (under.open ? 0 : inset), to = (sideways ? eaves.maxX : eaves.maxZ) - inset;
    final List<(int, int)> line = <(int, int)>[
      for (int along = math.min(from, to); along <= math.max(from, to); along++) sideways ? (along, across) : (across, along),
    ];
    return (
      line,
      allAround && line.length < 5 ? <(int, int)>[line[line.length ~/ 2]] : <(int, int)>[if (!under.open) line.first, line.last],
    );
  }
}

extension _GrownRoofs on Growth {
  _Host _roof(_Brush brush, _Footing? parent) {
    final (int x, int y, int z) = brush.from.at.key;
    int size(double? given) => (given ?? 1).round().clamp(1, PackLimits.MAX_BUILDING_SIZE);
    final double? width = brush.given('width'), depth = brush.given('depth');
    final _Footing own = brush.standing(size(width), size(depth), 1);
    // Without a size of its own it covers its parent, and then sits on it.
    final bool covers = parent != null && width == null && depth == null;
    final _Footing plan = covers
        ? brush.on(_GrownShapes._turnedFooting((
            minX: parent.minX - x,
            minZ: parent.minZ - z,
            maxX: parent.maxX - x,
            maxZ: parent.maxZ - z,
            top: 0,
          ), 4 - brush.quarters))
        : own;
    final int top = _cover(brush, _RoofLook(this, brush.shape, brush.from.t), <_Under>[
      (
        plan: plan,
        base: covers ? parent.top + 1 - y : 0,
        form: brush.flag('round', PartRoof.round) ? _PlanForm.round : _PlanForm.square,
        forward: false,
        open: false,
      ),
    ]);
    return _stand(brush, (minX: plan.minX, minZ: plan.minZ, maxX: plan.maxX, maxZ: plan.maxZ, top: top));
  }

  /// Draws one roof over all that is [under] it and gives its highest block.
  int _cover(_Brush brush, _RoofLook look, List<_Under> under, {bool Function(int x, int y, int z)? taken}) {
    final List<_Covering> parts = <_Covering>[
      for (final _Under one in under) look.isRounded ? _Spire(look, one) : _Slopes(look, one),
    ];
    if (parts.isEmpty) return 0;
    final int past = look.reach + 1 + (look.isRounded ? look.bend : 0);
    _Footing area = parts.first.plan;
    int low = parts.first.rows.low, high = parts.first.rows.high;
    for (final _Covering part in parts) {
      area = (
        minX: math.min(area.minX, part.plan.minX),
        minZ: math.min(area.minZ, part.plan.minZ),
        maxX: math.max(area.maxX, part.plan.maxX),
        maxZ: math.max(area.maxZ, part.plan.maxZ),
        top: 0,
      );
      low = math.min(low, part.rows.low);
      high = math.max(high, part.rows.high);
    }
    area = (minX: area.minX - past, minZ: area.minZ - past, maxX: area.maxX + past, maxZ: area.maxZ + past, top: 0);
    final _RoofVolume volume = _RoofVolume(area, low, high);
    for (final (int i, _Covering part) in parts.indexed) {
      part.fill(volume, i);
    }
    bool isTaken(int x, int y, int z) => taken != null && taken(x, y, z);
    bool isWalled(int x, int z) => under.any((_Under one) => one.form.covers(one.plan, x, z));
    int highest = parts.first.base;
    void put(int x, int y, int z, String role, [_Cut? cut]) {
      if (isTaken(x, y, z)) return;
      brush.put(x, y, z, as: role, along: 1, cut: cut);
      highest = math.max(highest, y);
    }

    final List<_BlockPoint> skin = <_BlockPoint>[
      for (int y = low; y <= high; y++)
        for (int z = area.minZ; z <= area.maxZ; z++)
          for (int x = area.minX; x <= area.maxX; x++)
            if (volume.ownerAt(x, y, z) case final int owner)
              if (volume.isSkin(x, y, z) || !parts[owner].isHollow && volume.isOpenBelow(x, y, z) && !isWalled(x, z)) (x, y, z),
    ];
    final Set<_BlockPoint> spotted = look.shape == 'MUSHROOM' ? _spotsOn(skin, look.spots, parts.first.base) : const <_BlockPoint>{};
    for (final _BlockPoint at in skin) {
      if (_full) return highest;
      final (int x, int y, int z) = at;
      final _Covering part = parts[volume.ownerAt(x, y, z)!];
      if (part is _Spire && part.isGill(volume, x, y, z)) {
        put(x, y, z, 'gill', part.isBetweenGills(x, z) ? const _Cut('SLAB', 0, upper: true) : null);
      } else {
        put(x, y, z, spotted.contains(at) ? 'spot' : part.roleAt(x, y, z));
      }
    }
    for (final _Covering part in parts) {
      if (part is _Spire) {
        highest = math.max(highest, part.finish(brush, isTaken));
        continue;
      }
      _closeGables(part, volume, put);
      if (look.shape == 'FLAT') _parapet(part, look, put);
      final (List<(int, int)> line, List<(int, int)> ends) = part.ridge;
      if (look.crest) {
        for (final (int x, int z) in line) {
          if (volume.topOf(x, z) case final int top) put(x, top + 1, z, 'finial', const _Cut('FENCE', 0));
        }
      }
      for (final (int x, int z) in ends) {
        final int? top = volume.topOf(x, z);
        if (top == null) continue;
        if (look.finial == null && !look.crest) {
          final bool single = look.pitch >= 1.5 && _sides.every(((int, int) side) => (volume.topOf(x + side.$1, z + side.$2) ?? low) < top);
          if (single || look.shape == 'DOME') put(x, top + 1, z, 'trim', const _Cut('WALL', 0));
          continue;
        }
        for (int up = 1; up <= (look.finial ?? 2); up++) {
          put(x, top + up, z, 'finial', const _Cut('WALL', 0));
        }
      }
      if (look.lanterns && look.over > 0 && part.under.form == _PlanForm.square) {
        _hangLanterns(part, volume, isWalled, put);
      }
    }
    return highest;
  }

  /// The walls under the ends of a roof go up to its slope.
  void _closeGables(_Covering part, _RoofVolume volume, void Function(int x, int y, int z, String role) put) {
    final _Footing plan = part.plan;
    for (int x = plan.minX; x <= plan.maxX; x++) {
      for (int z = plan.minZ; z <= plan.maxZ; z++) {
        if (!part.under.form.covers(plan, x, z)) continue;
        if (_sides.every(((int, int) side) => part.under.form.covers(plan, x + side.$1, z + side.$2))) continue;
        if (part.under.open && z == plan.minZ) continue;
        final int top = volume.topOf(x, z) ?? part.base;
        for (int y = part.base; y < top && !volume.isSkin(x, y, z); y++) {
          put(x, y, z, 'gable');
        }
      }
    }
  }

  void _parapet(_Covering part, _RoofLook look, void Function(int x, int y, int z, String role, [_Cut? cut]) put) {
    final _Footing plan = part.plan;
    bool covers(int x, int z) => part.under.form.covers(plan, x, z);
    for (int x = plan.minX; x <= plan.maxX; x++) {
      for (int z = plan.minZ; z <= plan.maxZ; z++) {
        if (!covers(x, z) || _sides.every(((int, int) side) => covers(x + side.$1, z + side.$2)) || look.parapet == 0) continue;
        final int top = part.base + look.parapet + 1;
        for (int y = part.base + 1; y < top; y++) {
          put(x, y, z, 'upper');
        }
        final bool corner = (x == plan.minX || x == plan.maxX) && (z == plan.minZ || z == plan.maxZ);
        final bool stands = look.battlements ? corner || (x + z).isEven : corner;
        put(x, top, z, stands ? 'upper' : 'trim', stands ? null : const _Cut('SLAB', 0));
        if (corner && !look.battlements) put(x, top + 1, z, 'trim', const _Cut('SLAB', 0));
      }
    }
  }

  void _hangLanterns(
    _Covering part,
    _RoofVolume volume,
    bool Function(int x, int z) isWalled,
    void Function(int x, int y, int z, String role, [_Cut? cut]) put,
  ) {
    final _Footing plan = part.plan;
    final int out = math.max(1, part.look.over - 1);
    for (final (int x, int z) in <(int, int)>[
      for (final int x in <int>[plan.minX - out, plan.maxX + out])
        for (final int z in <int>[if (!part.under.open) plan.minZ - out, plan.maxZ + out]) (x, z),
    ]) {
      if (isWalled(x, z)) continue;
      for (int y = volume.low; y <= volume.high; y++) {
        if (volume.ownerAt(x, y, z) == null) continue;
        put(x, y - 1, z, 'light', const _Cut.hanging());
        break;
      }
    }
  }

  /// Round spots on the skin of a cap, a block or more apart.
  Set<_BlockPoint> _spotsOn(List<_BlockPoint> skin, double share, int base) {
    final List<_BlockPoint> cap = <_BlockPoint>[for (final _BlockPoint at in skin) if (at.$2 > base) at];
    if (share >= 1) return cap.toSet();
    final Set<_BlockPoint> spotted = <_BlockPoint>{};
    final List<(_BlockPoint, double)> spots = <(_BlockPoint, double)>[];
    final List<double> sizes = <double>[1.1, 1.5, if (cap.length > 400) 2.1];
    for (final _BlockPoint at in List<_BlockPoint>.of(cap)..shuffle(_random)) {
      if (spotted.length >= share * cap.length) break;
      final double wide = sizes[_random.nextInt(sizes.length)];
      if (spots.any(((_BlockPoint, double) other) => _GrownShapes._apart(other.$1, at) < other.$2 + wide + 1.2)) continue;
      spots.add((at, wide));
      spotted.addAll(cap.where((_BlockPoint block) => _GrownShapes._apart(block, at) <= wide));
    }
    return spotted;
  }
}
