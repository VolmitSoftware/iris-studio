part of 'recipes.dart';

typedef _Wing = ({int minX, int minZ, int maxX, int maxZ, int storeys});

/// Where the walls are in one layer, against the ground floor.
typedef _Shift = ({int east, int south, int wider});

/// The layers of the walls for a share of what is asked, or with rooms that keep their size.
typedef _Curves = List<_Shift> Function(double share, {required bool atFloors});

/// A straight side of a wing in one layer, with the way it runs and the way it looks.
typedef _Stretch = ({int x, int z, int length, (int, int) along, (int, int) out});

/// The narrowest ground floor under walls that move.
const int _narrowest = 7;

/// The row of a floor its windows start in.
const int _sill = 2;

/// The widest round floor that gives none of its room to walls that move.
const int _roomyTower = 9;

/// The narrowest plot that leaves room for bay windows by itself.
const int _roomy = 15;

/// Layers the wall with the front door stands straight.
const int _doorRows = 3;

/// The rooms and walls of a building, layer by layer from the ground floor's own.
class _Body {
  static const int _inside = 1, _ends = 2;
  final List<_Wing> wings;
  final _PlanForm form;
  final int tall;
  final _Footing Function(_Wing wing, int layer) outline;
  late final _Footing area = _around();
  late final List<Uint8List> _layers = <Uint8List>[
    for (int layer = 0; layer < high; layer++) _layer(layer),
  ];
  _Body(this.wings, this.form, this.tall, this.outline);

  int get high => tall * wings.map((_Wing wing) => wing.storeys).reduce(math.max);
  int get _wide => area.maxX - area.minX + 1;

  _Footing _around() {
    _Footing area = outline(wings.first, 0);
    for (final _Wing wing in wings) {
      for (int layer = 0; layer < wing.storeys * tall; layer++) {
        final _Footing at = outline(wing, layer);
        area = (
          minX: math.min(area.minX, at.minX),
          minZ: math.min(area.minZ, at.minZ),
          maxX: math.max(area.maxX, at.maxX),
          maxZ: math.max(area.maxZ, at.maxZ),
          top: 0,
        );
      }
    }
    return area;
  }

  Uint8List _layer(int layer) {
    final Uint8List cells = Uint8List(_wide * (area.maxZ - area.minZ + 1));
    for (final _Wing wing in wings) {
      if (layer >= wing.storeys * tall) continue;
      final _Footing at = outline(wing, layer);
      for (int z = at.minZ; z <= at.maxZ; z++) {
        for (int x = at.minX; x <= at.maxX; x++) {
          if (!form.covers(at, x, z)) continue;
          cells[(z - area.minZ) * _wide + x - area.minX] |= _inside | (layer == wing.storeys * tall - 1 ? _ends : 0);
        }
      }
    }
    return cells;
  }

  int _at(int x, int layer, int z) =>
      layer < 0 || layer >= high || x < area.minX || x > area.maxX || z < area.minZ || z > area.maxZ
      ? 0
      : _layers[layer][(z - area.minZ) * _wide + x - area.minX];

  bool covers(int x, int layer, int z) => _at(x, layer, z) != 0;
  bool isEdge(int x, int layer, int z) => _sides.any(((int, int) side) => !covers(x + side.$1, layer, z + side.$2));

  /// Whether a wall stands there. Where the walls move, it closes the ledges between two layers.
  bool isWall(int x, int layer, int z) =>
      isEdge(x, layer, z) || layer > 0 && !covers(x, layer - 1, z) || _at(x, layer, z) & _ends == 0 && !covers(x, layer + 1, z);

  /// The sides of a wing, the front first. A round one has only the straight stretches.
  Iterable<_Stretch> sidesOf(_Wing wing, int layer) sync* {
    final _Footing at = outline(wing, layer);
    for (final (int x, int z) in const <(int, int)>[(0, 1), (1, 0), (-1, 0), (0, -1)]) {
      final bool alongX = x == 0;
      final int line = alongX ? (z > 0 ? at.maxZ : at.minZ) : (x > 0 ? at.maxX : at.minX);
      final List<int> places = <int>[
        for (int place = alongX ? at.minX : at.minZ; place <= (alongX ? at.maxX : at.maxZ); place++)
          if (alongX ? form.covers(at, place, line) : form.covers(at, line, place)) place,
      ];
      if (places.isEmpty) continue;
      yield (
        x: alongX ? places.first : line,
        z: alongX ? line : places.first,
        length: places.length,
        along: alongX ? (1, 0) : (0, 1),
        out: (x, z),
      );
    }
  }
}

extension _GrownBuildings on Growth {
  /// Walls, floors, openings, roofs and a chimney. Rooms, porches, balconies and dormers are left out.
  _Host _building(_Brush brush) {
    final double t = brush.from.t;
    final _Footing plot = brush.standing(brush.blocks('width', PartBuilding.width), brush.blocks('depth', PartBuilding.depth), 1);
    final int least = math.min(plot.maxX - plot.minX, plot.maxZ - plot.minZ) + 1;
    (_RoofLook, _RoofLook) roofs() {
      final main = _RoofLook(this, brush.drawn('roofs') ?? const <String, dynamic>{}, t, most: math.max(0, (least - 5) ~/ 2));
      final wing = switch (brush.drawn('wingRoofs')) {
        final Json roof => _RoofLook(this, roof, t, most: main.reach),
        _ => main,
      };
      return (main, wing);
    }
    final int roofSalt = brush.shape['roofSalt'] ?? PartBuilding.roofSalt;
    final (look, wingLook) = roofSalt == PartBuilding.roofSalt ? roofs() : _withSeed(_random.nextInt(1 << 30) ^ roofSalt, roofs);
    final List<dynamic> footprints = brush.shape['footprints'] as List<dynamic>? ?? const <dynamic>[];
    final Object? footprint = footprints.isEmpty ? null : footprints[_random.nextInt(footprints.length)];
    final int storeys = brush.blocks('storeys', PartBuilding.storeys).clamp(1, PackLimits.MAX_STOREYS);
    final int wingsHigh = math.max(1, brush.given('wingStoreys')?.round() ?? storeys - _random.nextInt(2));
    final int tall = brush.blocks('storeyHeight', PartBuilding.storeyHeight).clamp(PackLimits.MIN_STOREY_HEIGHT, PackLimits.MAX_STOREY_HEIGHT);
    final int raised = _at(brush, 'raised', PartBuilding.raised, PartBuilding.raisedRange.max);
    final int skirt = _at(brush, 'skirt', PartBuilding.skirt, PackLimits.MAX_SKIRT), foot = _at(brush, 'foot', PartBuilding.foot, PackLimits.MAX_FOOT);
    final bool bulges = skirt == 0 && _random.nextDouble() < brush.portion('oriels', PartBuilding.oriels);
    final _PlanForm form = _PlanForm.of(footprint);
    final List<int> galleries = <int>[
      if (skirt == 0 && storeys > 1 && form != _PlanForm.square && _random.nextDouble() < brush.portion('galleries', PartBuilding.galleries))
        ..._galleryFloors(storeys),
    ];
    final (Json, int)? smoking = _smoking(brush);
    final bool wide = bulges || smoking != null && smoking.$2 > 1;
    final int beside = math.max(wide ? math.min(2, (least - _roomy) ~/ 2) : 0, galleries.isEmpty ? 0 : math.min(_galleryWide, (least - _narrowest) ~/ 2));
    final Json glass = brush.drawn('windows') ?? const <String, dynamic>{};
    final List<Json> all = brush.entries('windows');
    final bool mixed = all.isNotEmpty && flagOr(brush.shape['mixedWindows'], PartBuilding.mixedWindows);
    final List<Json> windows = mixed ? all : <Json>[glass];
    final int highest = windows.map((Json kind) => _v(kind['height'], BuildingWindows.height, t).round()).reduce(math.max) + (mixed ? 1 : 0);
    final int rows = highest.clamp(1, math.max(1, tall - _sill - 1));
    final bool grows = footprint != 'U' && footprint != 'COURTYARD';
    final (List<_Shift> curve, _Footing ground) = _bend(
      plot,
      _curves(brush, storeys, tall, rows, grows: grows, square: form == _PlanForm.square),
      (int layer) => <int>[
        if (layer == 0) math.max(1, foot),
        if (layer > 0 && layer % tall == 0) skirt,
        if (layer == storeys * tall - 1) look.reach,
        beside,
      ].reduce(math.max),
      storeys,
      tall,
      isRound: form != _PlanForm.square,
    );
    final List<_Wing> wings = _wingsOf(footprint, ground, storeys, wingsHigh);
    final bool single = wings.length == 1, straight = curve.isEmpty;
    final double taper = single && straight ? brush.read('taper', PartBuilding.taper) : 0;
    final int crown = single && straight ? brush.read('crown', PartBuilding.crown).round() : 0;
    final int jetty = straight ? brush.read('jetty', PartBuilding.jetty).round() : 0;
    final _Body body = _Body(wings, form, tall, (_Wing wing, int layer) {
      final int storey = math.min(layer ~/ tall, wing.storeys - 1);
      final _Shift at = straight ? (east: 0, south: 0, wider: 0) : curve[math.min(layer, curve.length - 1)];
      final int inset = (taper * storey).round() - (storey == wing.storeys - 1 && storey > 0 ? crown : 0) - at.wider;
      return (
        minX: wing.minX + inset + at.east,
        minZ: wing.minZ + inset + at.south,
        maxX: wing.maxX - inset + at.east,
        maxZ: wing.maxZ - inset + at.south + (storey > 0 ? jetty : 0),
        top: 0,
      );
    });
    final Object? frame = switch (brush.shape['frames']) {
      final List<dynamic> frames when frames.isNotEmpty => frames[_random.nextInt(frames.length)],
      _ => null,
    };
    _drawBody(brush, body, raised, frame);
    final Json door = brush.drawn('doors') ?? const <String, dynamic>{};
    final _Wing entered = footprint == 'T' || footprint == 'COURTYARD' ? wings.last : wings.first;
    final String post = switch (frame) {
      'TIMBER' || 'CORNERS' => 'frame',
      'NONE' || 'COURSES' || 'QUOINS' || 'PILASTERS' || 'BUTTRESSES' || _ => 'trim',
    };
    final (int doorFrom, int doorWide) = _drawDoor(brush, body, entered, door, raised, post);
    final _Chimney? chimney = _chimneyOf(brush, smoking, body, plot, follows: !straight);
    _drawBays(brush, body, raised, windows, mixed, (doorFrom, doorWide), chimney);
    _drawSlantedWindows(brush, body, raised, windows, mixed, (doorFrom, doorWide), chimney);
    for (final int storey in galleries) {
      _drawGallery(brush, body, plot, raised, storey, rows);
    }
    bool isBeforeDoor(int x, int z) =>
        x >= doorFrom - 1 && x <= doorFrom + doorWide && z > body.outline(entered, 0).maxZ;
    if (foot > 0) _drawFoot(brush, body, foot, isBeforeDoor);
    for (int storey = 1; storey < storeys && skirt > 0; storey++) {
      _drawSkirt(brush, body, storey * tall, raised, skirt, look);
    }
    if (bulges) {
      // The eaves of these roofs hang down over the top floor.
      final bool hangs = form == _PlanForm.square && switch (look.shape) {
        'SHED' || 'CONE' || 'DOME' || 'WITCH_HAT' || 'ONION' || 'MUSHROOM' => true,
        'GABLE' || 'HIP' || 'GAMBREL' || 'MANSARD' || 'FLAT' || _ => false,
      };
      _drawOriel(brush, body, plot, raised, wings.first.storeys - (hangs ? 1 : 0), post, (doorFrom, doorWide));
    }
    int peak = _roofBody(brush, body, raised, look, wingLook);
    if (single && straight && body.form == _PlanForm.square && brush.rolls('turret', PartBuilding.turret)) {
      final int top = raised + (storeys + 1) * tall;
      final _Footing plan = (minX: ground.maxX - 1, minZ: ground.minZ - 1, maxX: ground.maxX + 1, maxZ: ground.minZ + 1, top: 0);
      for (int y = 0; y < top; y++) {
        for (int x = plan.minX; x <= plan.maxX; x++) {
          for (int z = plan.minZ; z <= plan.maxZ; z++) {
            brush.put(x, y, z, as: 'upper');
          }
        }
      }
      peak = math.max(peak, _cover(brush, wingLook, <_Under>[
        (plan: plan, base: top, form: _PlanForm.square, forward: false, open: false),
      ]));
    }
    if (chimney != null) peak = math.max(peak, _drawChimney(brush, chimney, raised, peak));
    return _stand(brush, (minX: ground.minX, minZ: ground.minZ, maxX: ground.maxX, maxZ: ground.maxZ, top: peak));
  }

  int _at(_Brush brush, String name, num usual, num most) => brush.read(name, usual).round().clamp(0, most).toInt();

  static List<_Wing> _wingsOf(Object? footprint, _Footing all, int storeys, int wingsHigh) {
    final int width = all.maxX - all.minX + 1, depth = all.maxZ - all.minZ + 1;
    final int third = math.max(3, width * 2 ~/ 5), deep = math.max(3, depth ~/ 2);
    _Wing wing(int minX, int maxX, [int? minZ]) =>
        (minX: minX, minZ: minZ ?? all.minZ + deep - 1, maxX: maxX, maxZ: all.maxZ, storeys: wingsHigh);
    final int middle = all.minX + (width - third) ~/ 2;
    final List<_Wing> legs = <_Wing>[wing(all.minX, all.minX + third - 1), wing(all.maxX - third + 1, all.maxX)];
    final List<_Wing> added = switch (footprint) {
      'L' => <_Wing>[legs.last],
      'T' => <_Wing>[wing(middle, middle + third - 1)],
      'U' => legs,
      'COURTYARD' => <_Wing>[...legs, wing(all.minX, all.maxX, math.max(all.minZ + deep + 1, all.maxZ - 2))],
      'RECTANGLE' || 'OCTAGON' || 'ROUND' || _ => const <_Wing>[],
    };
    return <_Wing>[
      (minX: all.minX, minZ: all.minZ, maxX: all.maxX, maxZ: added.isEmpty ? all.maxZ : all.minZ + deep - 1, storeys: storeys),
      ...added,
    ];
  }

  /// The walls of a building that leans, sways or swells, for a share of what is asked.
  _Curves _curves(_Brush brush, int storeys, int tall, int glass, {required bool grows, required bool square}) {
    final double lean = brush.read('lean', PartBuilding.lean).clamp(0, PackLimits.MAX_LEAN).toDouble();
    final double sway = brush.read('sway', PartBuilding.sway).clamp(0, PackLimits.MAX_SWAY).toDouble();
    final double swell = grows ? brush.read('swell', PartBuilding.swell).clamp(0, PackLimits.MAX_SWELL).toDouble() : 0;
    final (int toEast, int toSouth) = switch (brush.shape['leanSide']) {
      'EAST' => (1, 0),
      'SOUTH' => (0, 1),
      'NORTH' => (0, -1),
      'WEST' => (-1, 0),
      _ => (_random.nextBool() ? 1 : -1, 0),
    };
    // A walk about the middle, one push for each floor, never straight back.
    final List<(int, int)> pushes = <(int, int)>[(0, 0)];
    for (int storey = 1; storey <= storeys; storey++) {
      final (int x, int z) = pushes.last;
      final (int, int) before = pushes[math.max(0, pushes.length - 2)];
      final List<(int, int)> next = <(int, int)>[
        for (int toX = -1; toX <= 1; toX++)
          for (int toZ = -1; toZ <= 1; toZ++)
            if (math.max((toX - x).abs(), (toZ - z).abs()) == 1 && (storey == 1 || (toX, toZ) != before)) (toX, toZ),
      ];
      pushes.add(next[_random.nextInt(next.length)]);
    }
    if (lean + sway + swell == 0) return (double _, {required bool atFloors}) => const <_Shift>[];
    int step(double behind) => behind > .5 ? 1 : behind < -.5 ? -1 : 0;
    return (double share, {required bool atFloors}) {
      final List<_Shift> layers = <_Shift>[(east: 0, south: 0, wider: 0)];
      for (int layer = 1; layer < storeys * tall; layer++) {
        final _Shift at = layers.last;
        final int row = layer % tall;
        // The rows of a window stay in line.
        if (atFloors ? row > 1 : row > _sill && row < _sill + glass) {
          layers.add(at);
          continue;
        }
        final double ahead = atFloors ? (row == 1 ? tall / 2 : 0) : (row == _sill ? glass / 2 : 0);
        final double due = math.min(storeys * tall, layer + ahead).toDouble(), floors = due / tall;
        final double middles = math.max(0, floors - .5);
        final int lower = math.min(middles.floor(), storeys - 1), upper = math.min(lower + 1, storeys - 1);
        final double between = math.min(1, middles - lower);
        double pushed(int Function((int, int) push) of) => of(pushes[lower]) + (of(pushes[upper]) - of(pushes[lower])) * between;
        final double behindEast = share * (lean * floors * toEast + sway * pushed(((int, int) push) => push.$1)) - at.east;
        final double behindSouth = share * (lean * floors * toSouth + sway * pushed(((int, int) push) => push.$2)) - at.south;
        final double behindWider = share * swell * storeys * math.pow(due / (storeys * tall), 1.6) - at.wider;
        final int east = layer <= (square ? 1 : _doorRows) ? 0 : step(behindEast);
        final int south = layer <= _doorRows || east != 0 && !square ? 0 : step(behindSouth);
        final int wider = layer <= _doorRows ? 0 : step(behindWider);
        final bool grows = wider != 0 && (east == 0 && south == 0 || behindWider > math.max(behindEast.abs(), behindSouth.abs()));
        layers.add(grows
            ? (east: at.east, south: at.south, wider: at.wider + wider)
            : (east: at.east + east, south: at.south + south, wider: at.wider));
      }
      return layers;
    };
  }

  /// The strongest curve the plot has room for, and the ground floor that it leaves.
  static (List<_Shift>, _Footing) _bend(
    _Footing plot,
    _Curves curves,
    int Function(int layer) around,
    int storeys,
    int tall, {
    required bool isRound,
  }) {
    for (int tenths = 10; ; tenths--) {
      List<_Shift> curve = tenths == 0 ? const <_Shift>[] : curves(tenths / 10, atFloors: false);
      _Footing ground = _groundOf(plot, curve, around, storeys * tall);
      if (isRound && curve.isNotEmpty && _isCramped(curve, _least(ground), storeys, tall)) {
        curve = curves(tenths / 10, atFloors: true);
        ground = _groundOf(plot, curve, around, storeys * tall);
      }
      final int least = _least(ground);
      if (curve.isEmpty && least >= 3 || least >= _narrowest && 2 * curve.last.wider <= least) return (curve, ground);
      if (curve.isEmpty) return (curve, plot);
    }
  }

  static int _least(_Footing plan) => math.min(plan.maxX - plan.minX, plan.maxZ - plan.minZ) + 1;

  static _Footing _groundOf(_Footing plot, List<_Shift> curve, int Function(int layer) around, int high) {
    int east = 0, west = 0, south = 0, north = 0;
    for (int layer = 0; layer < high; layer++) {
      final _Shift at = curve.isEmpty ? (east: 0, south: 0, wider: 0) : curve[layer];
      final int past = around(layer) + at.wider;
      east = math.max(east, past + at.east);
      west = math.max(west, past - at.east);
      south = math.max(south, past + at.south);
      north = math.max(north, past - at.south);
    }
    return (minX: plot.minX + west, minZ: plot.minZ + north, maxX: plot.maxX - east, maxZ: plot.maxZ - south, top: 0);
  }

  /// Whether a round floor loses room to walls that move beside it.
  static bool _isCramped(List<_Shift> curve, int ground, int storeys, int tall) {
    for (int storey = 0; storey < storeys; storey++) {
      final Iterable<_Shift> rows = curve.getRange(storey * tall + 1, (storey + 1) * tall);
      int within(int Function(_Shift at) reach) => rows.map(reach).reduce(math.min);
      final int across = within((_Shift at) => at.wider + at.east) + within((_Shift at) => at.wider - at.east);
      final int deep = within((_Shift at) => at.wider + at.south) + within((_Shift at) => at.wider - at.south);
      if (ground + math.min(across, deep) < math.min(ground, _roomyTower)) return true;
    }
    return false;
  }

  void _drawBody(_Brush brush, _Body body, int raised, Object? frame) {
    final int bay = brush.blocks('bay', PartBuilding.bay);
    final _Footing area = body.area;
    final bool timber = switch (frame) {
      'TIMBER' => true,
      'NONE' || 'CORNERS' || 'COURSES' || 'QUOINS' || 'PILASTERS' || 'BUTTRESSES' || _ => false,
    };
    for (int layer = 0; layer < body.high && !_full; layer++) {
      final int row = layer % body.tall, y = raised + layer;
      final Map<(int, int), String> posts = row == 0 ? const <(int, int), String>{} : _postsAt(body, layer, frame, bay);
      for (int x = area.minX; x <= area.maxX; x++) {
        for (int z = area.minZ; z <= area.maxZ; z++) {
          if (!body.covers(x, layer, z)) continue;
          for (int below = 0; below < raised && layer == 0; below++) {
            brush.put(x, below, z, as: 'foundation');
          }
          final bool wall = body.isWall(x, layer, z);
          if (row == 0 && wall && layer > 0 && timber) {
            final bool alongX = !body.covers(x, layer, z - 1) || !body.covers(x, layer, z + 1);
            brush.put(x, y, z, as: 'frame', cut: _Cut(FurnitureBlock.form, alongX ? 1 : 0));
          } else if (row == 0) {
            brush.put(x, y, z, as: !wall ? 'floor' : layer == 0 ? 'foundation' : 'trim');
          } else if (wall) {
            brush.put(x, y, z, as: posts[(x, z)] ?? (layer < body.tall ? 'wall' : 'upper'), along: row / body.tall);
          } else {
            brush.room(x, y, z);
          }
        }
      }
    }
  }

  /// The columns of a layer that stand out of the walls.
  static Map<(int, int), String> _postsAt(_Body body, int layer, Object? frame, int bay) {
    final (String? corners, String? between) = switch (frame) {
      'TIMBER' => ('frame', 'frame'),
      'PILASTERS' || 'BUTTRESSES' => ('trim', 'trim'),
      'CORNERS' => ('frame', null),
      'QUOINS' => ('trim', null),
      'NONE' || 'COURSES' || _ => (null, null),
    };
    return <(int, int), String>{
      for (final _Wing wing in body.wings)
        if (corners != null && layer < wing.storeys * body.tall && body.form == _PlanForm.square)
          for (final _Stretch side in body.sidesOf(wing, layer))
            if (_baysOf(side.length, bay) case final List<int> posts)
              for (final int place in posts)
                if (place == 0 || place == side.length - 1 ? corners : between case final String role)
                  (side.x + side.along.$1 * place, side.z + side.along.$2 * place): role,
    };
  }

  /// Where the posts of a wall are, with about [bay] blocks between two of them.
  static List<int> _baysOf(int length, int bay) {
    final int count = math.max(1, ((length - 1) / (bay + 1)).round());
    return <int>[for (int i = 0; i <= count; i++) (i * (length - 1) / count).round()];
  }

  /// The walls spread out at the ground like roots.
  void _drawFoot(_Brush brush, _Body body, int foot, bool Function(int x, int z) skips) {
    final _Footing area = body.area;
    for (int x = area.minX - foot; x <= area.maxX + foot; x++) {
      for (int z = area.minZ - foot; z <= area.maxZ + foot; z++) {
        if (body.covers(x, 0, z) || skips(x, z)) continue;
        double away = foot + 1;
        for (int toX = -foot; toX <= foot; toX++) {
          for (int toZ = -foot; toZ <= foot; toZ++) {
            if (body.covers(x + toX, 0, z + toZ)) away = math.min(away, math.sqrt(toX * toX + toZ * toZ));
          }
        }
        final double tall = (foot + 1) * math.pow(1 - away / (foot + 1), 2).toDouble();
        for (int y = 0; y < tall - .1; y++) {
          brush.put(x, y, z, as: 'foundation', cut: tall - y < .7 ? const _Cut('SLAB', 0) : null);
        }
      }
    }
  }

  /// A small roof all around the walls at the floor in [layer], with corners that curl like those of the main one.
  void _drawSkirt(_Brush brush, _Body body, int layer, int raised, int skirt, _RoofLook look) {
    final _Footing area = body.area;
    int? steps(int x, int z) {
      if (body.covers(x, layer, z)) return null;
      for (int step = 1; step <= skirt; step++) {
        for (int toX = -step; toX <= step; toX++) {
          for (int toZ = -step; toZ <= step; toZ++) {
            if (body.covers(x + toX, layer, z + toZ)) return step;
          }
        }
      }
      return null;
    }

    final List<_Footing> plans = <_Footing>[
      for (final _Wing wing in body.wings) if (wing.storeys * body.tall > layer) body.outline(wing, layer),
    ];
    double curl(int x, int z) {
      double most = 0;
      for (final _Footing plan in plans) {
        if (look.sweep == 0 || body.form != _PlanForm.square) break;
        final int aside = math.max(plan.minX - x, x - plan.maxX), ahead = math.max(plan.minZ - z, z - plan.maxZ);
        if (math.min(aside, ahead) < 1 - 2 * look.sweep || math.max(aside, ahead) > skirt) continue;
        double share(int past) => math.pow(((past + 2 * look.sweep) / (skirt + 2 * look.sweep)).clamp(0, 1), 2).toDouble();
        most = math.max(most, math.min(look.sweep, skirt + 1) * share(aside) * share(ahead));
      }
      return most;
    }

    final int base = raised + layer + 2 - skirt;
    int level(int x, int z, int step) => base + (.75 * (skirt - step + .5) - .2 + curl(x, z)).round();
    for (int x = area.minX - skirt; x <= area.maxX + skirt; x++) {
      for (int z = area.minZ - skirt; z <= area.maxZ + skirt; z++) {
        final int? step = steps(x, z);
        if (step == null) continue;
        final int top = level(x, z, step);
        int low = top;
        for (final (int toX, int toZ) in _sides) {
          if (steps(x + toX, z + toZ) case final int beside) low = math.min(low, level(x + toX, z + toZ, beside) + 1);
        }
        for (int y = low; y <= top; y++) {
          if (!body.covers(x, y - raised, z)) brush.put(x, y, z, as: step == skirt ? 'trim' : 'roof');
        }
      }
    }
    if (!look.lanterns) return;
    final int out = math.max(1, skirt - 1);
    for (final _Footing plan in plans) {
      for (final int x in <int>[plan.minX - out, plan.maxX + out]) {
        for (final int z in <int>[plan.minZ - out, plan.maxZ + out]) {
          if (steps(x, z) case final int step) brush.put(x, level(x, z, step) - 1, z, as: 'light', cut: const _Cut.hanging());
        }
      }
    }
  }

  /// The roofs of the wings. Those that end at one height run into each other.
  int _roofBody(_Brush brush, _Body body, int raised, _RoofLook look, _RoofLook wingLook) {
    final _Wing main = body.wings.first;
    int highest = 0;
    for (final int storeys in body.wings.map((_Wing wing) => wing.storeys).toSet()) {
      final int layer = storeys * body.tall - 1;
      // A wing in front of the main one runs into its roof or against its wall.
      bool joins(_Wing wing) => !identical(wing, main) && storeys <= main.storeys && wing.minZ <= main.maxZ;
      final List<_Under> under = <_Under>[
        for (final _Wing wing in body.wings)
          if (wing.storeys == storeys)
            if (body.outline(wing, layer) case final _Footing plan)
              (
                plan: (
                  minX: plan.minX,
                  minZ: !joins(wing) ? plan.minZ : storeys == main.storeys ? (main.minZ + main.maxZ + 1) ~/ 2 : main.maxZ + 1,
                  maxX: plan.maxX,
                  maxZ: plan.maxZ,
                  top: 0,
                ),
                base: raised + storeys * body.tall,
                form: body.form,
                forward: joins(wing),
                open: joins(wing),
              ),
      ];
      highest = math.max(
        highest,
        _cover(brush, storeys == main.storeys ? look : wingLook, under, taken: (int x, int y, int z) => body.covers(x, y - raised, z)),
      );
    }
    return highest;
  }
}
