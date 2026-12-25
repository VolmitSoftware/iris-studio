part of 'recipes.dart';

/// What fills one block of the box around an opening. Stairs have their tall side to the outside.
enum _Block { open, wall, upper, lower }

/// The outline of a window or a doorway, held to what its size allows.
class _Opening {
  /// How many times the corners of a circle fit into its width.
  static const double _corners = 2.5;
  final Object? _shape;
  final int wide, tall;
  _Opening(Object? shape, this.wide, this.tall) : _shape = _fitting(shape, wide, tall);

  static Object? _fitting(Object? shape, int wide, int tall) => switch (shape) {
    'POINTED' when wide > 2 && tall >= (wide - 1) ~/ 2 + 2 => 'POINTED',
    'ROUND' when wide > 2 && tall > 2 => 'ROUND',
    'ARCHED' || 'POINTED' || 'ROUND' when wide > 1 && tall > 1 => 'ARCHED',
    'SQUARE' || _ => 'SQUARE',
  };

  _Block at(int place, int up) {
    final int side = math.min(place, wide - 1 - place), down = tall - 1 - up;
    switch (_shape) {
      case 'ARCHED':
        return side == 0 && down == 0 ? _Block.upper : _Block.open;
      case 'POINTED':
        final int fromMiddle = (wide - 1) ~/ 2 - side;
        if (fromMiddle < down || fromMiddle == 0 && wide.isOdd) return _Block.open;
        return fromMiddle == down ? _Block.upper : _Block.wall;
      case 'ROUND':
        final int corner = math.max(1, math.min(wide, tall) ~/ _corners) - 1, fromCorner = side + math.min(up, down);
        if (fromCorner != corner) return fromCorner > corner ? _Block.open : _Block.wall;
        return up < down ? _Block.lower : _Block.upper;
      case 'SQUARE' || _:
        return _Block.open;
    }
  }

  bool covers(int place, int up) =>
      place >= 0 && place < wide && up >= 0 && up < tall && at(place, up) != _Block.wall;

  bool isBeside(int place, int up) => covers(place - 1, up) || covers(place + 1, up) || covers(place, up + 1);
}

/// Doors and windows of a building.
extension _GrownOpenings on Growth {
  /// The door in the middle of the front, and gives where it starts and how wide it is with its ring.
  (int, int) _drawDoor(_Brush brush, _Body body, _Wing wing, Json door, int raised, String frame) {
    final _Footing front = body.outline(wing, 1);
    final int wide = (door['width'] as int? ?? BuildingDoor.width).clamp(BuildingDoor.widthRange.min, BuildingDoor.widthRange.max).toInt();
    final Object? wanted = door['shape'];
    final bool shaped = switch (wanted) {
      'ROUND' || 'POINTED' => true,
      'SQUARE' || 'ARCHED' || _ => false,
    };
    final int ring = shaped && wide < 3 && body.sidesOf(wing, 1).first.length >= wide + 2 ? 1 : 0;
    final Object? shape = shaped && wide < 3 && ring == 0 ? null : wanted;
    final int tip = math.min(body.outline(wing, 4) == front ? 4 : 3, body.tall - 1);
    final int tall = switch (shape) {
      'ROUND' => math.min(3, body.tall - 1),
      'POINTED' => tip,
      'ARCHED' when wide == 2 => body.tall > 4 ? 3 : 2,
      'ARCHED' || 'SQUARE' || _ => wide > 2 ? (body.tall - 2).clamp(2, 4) : 2,
    };
    final _Opening opening = _Opening(shape, wide + 2 * ring, tall);
    final int from = (front.minX + front.maxX - wide + 1) ~/ 2 - ring;
    final bool stands = !flagOr(door['open'], BuildingDoor.open) && wide < 3;
    _BlockPoint at(int place, int up) => (from + place, raised + 1 + up, front.maxZ);
    if (flagOr(door['surround'], BuildingDoor.surround)) {
      _BlockPoint before(int place, int up) => (from + place, raised + 1 + up, front.maxZ + 1);
      _edge(brush, body, raised, before, opening, 'foundation', sides: true, stands: true);
    }
    if (shaped && shape != null) _edge(brush, body, raised, at, opening, frame, sides: true);
    _openWall(brush, at, opening, 0, ring == 1 ? frame : 'trim', (int place, int up) {
      if (!stands) return null;
      final bool leaf = place >= ring && place < ring + wide && up < 2;
      return ('door', leaf ? _Cut('DOOR', 0, upper: up == 1) : null);
    });
    return (from, opening.wide);
  }

  /// The openings of a free wall, which stays as high as [crown] in each column.
  void _drawGaps(_Brush brush, _Footing wall, int Function(int x) crown) {
    final double t = brush.from.t;
    final int length = wall.maxX - wall.minX + 1;
    for (final Json gap in brush.entries('openings')) {
      final int wide = _v(gap['width'], WallGaps.width, t).round().clamp(1, PackLimits.MAX_BUILDING_SIZE);
      final int sill = _v(gap['sill'], WallGaps.sill, t).round().clamp(0, PackLimits.MAX_BUILDING_SIZE);
      final int tall = math.min(_v(gap['height'], WallGaps.height, t).round().clamp(1, PackLimits.MAX_BUILDING_SIZE), wall.top - sill);
      final int count = _v(gap['count'], WallGaps.count, t).round().clamp(0, (length - 1) ~/ (wide + 1));
      if (tall < 1) continue;
      final _Opening opening = _Opening(gap['shape'], wide, tall);
      final bool filled = flagOr(gap['filled'], WallGaps.filled);
      for (int i = 0; i < count; i++) {
        final int start = wall.minX + ((2 * i + 1) * length / (2 * count) - (wide - 1) / 2).floor();
        for (int z = wall.minZ; z <= wall.maxZ; z++) {
          _openWall(brush, (int place, int up) => (start + place, sill + up, z), opening, 0, null,
              (int _, int _) => filled && z == (wall.minZ + wall.maxZ) ~/ 2 ? ('window', null) : null,
              isWall: (int x, int y) => y <= crown(x));
        }
      }
    }
  }

  /// Cuts an opening into a wall. [fill] gives what stands in it, and [isWall] tells where a broken wall is left.
  void _openWall(
    _Brush brush,
    _BlockPoint Function(int place, int up) at,
    _Opening opening,
    int quarters,
    String? around,
    (String, _Cut?)? Function(int place, int up) fill, {
    bool Function(int x, int y)? isWall,
  }) {
    for (int place = 0; place < opening.wide; place++) {
      for (int up = 0; up < opening.tall; up++) {
        final (int x, int y, int z) = at(place, up);
        if (isWall != null && !isWall(x, y)) continue;
        final _Block cell = opening.at(place, up);
        if (cell == _Block.open) {
          brush.clear(x, y, z);
          if (fill(place, up) case (final String role, final _Cut? cut)) brush.put(x, y, z, as: role, cut: cut);
        } else if (cell != _Block.wall) {
          final int turned = quarters + (2 * place < opening.wide - 1 ? 3 : 1);
          brush.put(x, y, z, as: around, cut: _Cut('STAIRS', turned, upper: cell == _Block.upper));
        }
      }
    }
  }

  /// The blocks of a wall right over an opening, and beside and below it when asked for.
  /// With [stands] they are in front of the wall.
  void _edge(
    _Brush brush,
    _Body body,
    int raised,
    _BlockPoint Function(int place, int up) at,
    _Opening opening,
    String role, {
    required bool sides,
    bool below = false,
    bool stands = false,
  }) {
    for (int place = -1; place <= opening.wide; place++) {
      for (int up = below ? -1 : 0; up <= opening.tall; up++) {
        final (int x, int y, int z) = at(place, up);
        final bool drawn = opening.covers(place, up - 1) || sides && opening.isBeside(place, up);
        final bool fits = stands ? !body.covers(x, y - raised, z) : body.isWall(x, y - raised, z);
        if (drawn && fits && !opening.covers(place, up)) brush.put(x, y, z, as: role);
      }
    }
  }

  /// A window in every bay, all of one kind or each of its own.
  void _drawBays(_Brush brush, _Body body, int raised, List<Json> kinds, bool mixed, (int, int) door, _Chimney? chimney) {
    final double t = brush.from.t;
    final int bay = brush.blocks('bay', PartBuilding.bay);
    for (final _Wing wing in body.wings) {
      for (int storey = 0; storey < wing.storeys; storey++) {
        final int layer = storey * body.tall + _sill;
        for (final _Stretch side in body.sidesOf(wing, layer)) {
          final List<int> posts = body.form == _PlanForm.square ? _GrownBuildings._baysOf(side.length, bay) : <int>[0, side.length - 1];
          for (int i = 0; i + 1 < posts.length; i++) {
            final Json kind = kinds[mixed ? _random.nextInt(kinds.length) : 0];
            final int wanted = _v(kind['width'], BuildingWindows.width, t).round().clamp(1, BuildingWindows.widthRange.max).toInt();
            final int room = posts[i + 1] - posts[i] - 1, width = math.min(wanted, room);
            if (width < 1 || _random.nextDouble() >= _v(kind['chance'], BuildingWindows.chance, t)) continue;
            final int rows = _v(kind['height'], BuildingWindows.height, t).round().clamp(1, math.max(1, body.tall - _sill - 1));
            final int from = posts[i] + 1 + (room - width) ~/ 2;
            (int, int) column(int place) => (side.x + side.along.$1 * (from + place), side.z + side.along.$2 * (from + place));
            final bool hidden = Iterable<int>.generate(width).any((int place) {
              final (int x, int z) = column(place);
              return body.covers(x + side.out.$1, layer, z + side.out.$2) ||
                  chimney != null && chimney.isBeside(x, z, layer) ||
                  storey == 0 && side.out.$2 == 1 && x >= door.$1 - 1 && x <= door.$1 + door.$2;
            });
            if (hidden) continue;
            final int first = mixed ? _rowOf(body, wing, storey, rows) : _sill;
            _BlockPoint at(int place, int up) {
              final (int x, int z) = column(place);
              return (x, raised + storey * body.tall + first + up, z);
            }

            final _Opening opening = _Opening(kind['shape'], width, rows);
            final bool surrounds = flagOr(kind['surrounds'], BuildingWindows.surrounds) && room > width;
            if (surrounds || flagOr(kind['lintels'], BuildingWindows.lintels)) {
              _edge(brush, body, raised, at, opening, 'trim', sides: surrounds, below: surrounds && body.tall - rows > 2);
            }
            _openWall(brush, at, opening, side.along.$1 == 1 ? 0 : 1, 'trim', (int _, int _) => ('window', null));
          }
        }
      }
    }
  }

  /// A column of glass halfway between two straight sides of a round building, floor by floor.
  void _drawSlantedWindows(_Brush brush, _Body body, int raised, List<Json> kinds, bool mixed, (int, int) door, _Chimney? chimney) {
    final double share = brush.portion('slantedWindows', PartBuilding.slantedWindows);
    if (share == 0 || body.form == _PlanForm.square) return;
    for (final _Wing wing in body.wings) {
      for (int storey = 0; storey < wing.storeys; storey++) {
        final int layer = storey * body.tall + _sill;
        for (final (int east, int south) in const <(int, int)>[(1, 1), (-1, 1), (1, -1), (-1, -1)]) {
          if (_random.nextDouble() >= share) continue;
          final Json kind = kinds[mixed ? _random.nextInt(kinds.length) : 0];
          final int rows = _v(kind['height'], BuildingWindows.height, brush.from.t).round().clamp(1, math.max(1, body.tall - _sill - 1));
          final (int, int)? place = _slantOf(body, wing, layer, east, south);
          if (place == null) continue;
          final (int x, int z) = place;
          if (chimney != null && chimney.isBeside(x, z, layer)) continue;
          if (storey == 0 && south == 1 && x >= door.$1 - 1 && x <= door.$1 + door.$2) continue;
          for (int up = 0; up < rows; up++) {
            brush.put(x, raised + layer + up, z, as: 'window', cut: const _Cut('WHOLE', 0));
          }
        }
      }
    }
  }

  /// The place in the wall closest to halfway between the sides to the [east] and [south].
  (int, int)? _slantOf(_Body body, _Wing wing, int layer, int east, int south) {
    final _Footing at = body.outline(wing, layer);
    (int, int)? best;
    int closest = at.maxX - at.minX;
    for (int z = at.minZ; z <= at.maxZ; z++) {
      for (int x = at.minX; x <= at.maxX; x++) {
        final int alongX = (2 * x - at.minX - at.maxX) * east, alongZ = (2 * z - at.minZ - at.maxZ) * south;
        final int off = (alongX - alongZ).abs();
        if (alongX <= 0 || alongZ <= 0 || off >= closest || !body.isEdge(x, layer, z) || !body.covers(x, layer, z)) continue;
        closest = off;
        best = (x, z);
      }
    }
    return best;
  }

  /// The row a window starts in when every one has its own, where the wall stands still beside it.
  int _rowOf(_Body body, _Wing wing, int storey, int rows) {
    final _Footing wall = body.outline(wing, storey * body.tall + _sill);
    final List<int> places = <int>[
      for (final int row in const <int>[_sill, _sill, _sill - 1, _sill + 1])
        if (row + rows <= body.tall)
          if (Iterable<int>.generate(rows).every((int up) => body.outline(wing, storey * body.tall + row + up) == wall)) row,
    ];
    return places.isEmpty ? _sill : places[_random.nextInt(places.length)];
  }
}
