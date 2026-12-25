part of 'recipes.dart';

/// Blocks a gallery reaches out from the wall.
const int _galleryWide = 3;

/// What stands out of the walls.
extension _GrownFacades on Growth {
  /// Bay windows over each other: posts and glass on three sides, carved stones below and a small roof.
  void _drawOriel(_Brush brush, _Body body, _Footing plot, int raised, int floors, String frame, (int, int) door) {
    final _Wing wing = body.wings.first;
    final List<(_Stretch, int, int)> places = <(_Stretch, int, int)>[
      for (final int storey in <int>[if (floors > 0) 0, if (floors > 1) 1])
        for (final _Stretch side in body.sidesOf(wing, storey * body.tall + _sill))
          for (final int wide in const <int>[5, 4, 3])
            if (side.length >= wide + 2 && _isBefore(side, plot))
              for (final int from in <int>{(side.length - wide) ~/ 2, 1, side.length - wide - 1})
                if (!_isBesideDoor(side, from, wide, storey, door)) (side, from, wide),
    ];
    if (places.isEmpty) return;
    final (_Stretch first, int from, int wide) = places[_random.nextInt(math.min(3, places.length))];
    final int lowest = _isBesideDoor(first, from, wide, 0, door) || _random.nextBool() && floors > 1 ? 1 : 0;
    for (int storey = lowest; storey < floors; storey++) {
      final _Stretch side = body.sidesOf(wing, storey * body.tall + _sill).firstWhere((_Stretch other) => other.out == first.out);
      if (side.length < wide + 2) return;
      (int, int) at(int place, int out) => (
        side.x + side.along.$1 * (from + place) + side.out.$1 * out,
        side.z + side.along.$2 * (from + place) + side.out.$2 * out,
      );
      void put(int place, int out, int y, String role) {
        final (int x, int z) = at(place, out);
        final bool fits = x >= plot.minX && x <= plot.maxX && z >= plot.minZ && z <= plot.maxZ;
        if (fits && !body.covers(x, y - raised, z)) brush.put(x, y, z, as: role);
      }

      final int floor = raised + storey * body.tall;
      for (int place = 0; place < wide; place++) {
        final bool post = place == 0 || place == wide - 1;
        for (int row = 0; row <= body.tall; row++) {
          put(place, 1, floor + row, row == 0 || row == body.tall || post ? frame : row == 1 ? (storey == 0 ? 'wall' : 'upper') : 'window');
          if (row == 0 || row == body.tall || post) continue;
          final (int x, int z) = at(place, 0);
          brush.clear(x, floor + row, z);
        }
        if (storey == 0) {
          for (int y = 0; y < floor; y++) {
            put(place, 1, y, 'foundation');
          }
        } else if (storey == lowest && !post) {
          put(place, 1, floor - 1, 'trim');
        }
        if (storey == floors - 1 || storey == lowest) {
          put(place, 1, floor + body.tall, 'roof');
          put(place, 2, floor + body.tall, 'roof');
        }
      }
    }
  }

  /// Whether the plot goes on past the wall.
  static bool _isBefore(_Stretch side, _Footing plot) => side.out.$1 == 0
      ? side.z + side.out.$2 >= plot.minZ && side.z + side.out.$2 <= plot.maxZ
      : side.x + side.out.$1 >= plot.minX && side.x + side.out.$1 <= plot.maxX;

  static bool _isBesideDoor(_Stretch side, int from, int wide, int storey, (int, int) door) =>
      storey == 0 && side.out.$2 == 1 && side.x + from <= door.$1 + door.$2 + 1 && side.x + from + wide >= door.$1 - 1;

  /// One floor above the ground, or two with another between them.
  List<int> _galleryFloors(int storeys) {
    final int first = 1 + _random.nextInt(storeys - 1);
    final List<int> others = <int>[for (int storey = 1; storey < storeys; storey++) if ((storey - first).abs() > 1) storey];
    return <int>[first, if (others.isNotEmpty && _random.nextBool()) others[_random.nextInt(others.length)]];
  }

  /// A round balcony with a railing, on a stone that narrows toward the wall.
  void _drawGallery(_Brush brush, _Body body, _Footing plot, int raised, int storey, int glass) {
    final int layer = storey * body.tall, floor = raised + layer;
    final _Footing tower = body.outline(body.wings.first, layer);
    final _Footing edge = (
      minX: tower.minX - _galleryWide,
      minZ: tower.minZ - _galleryWide,
      maxX: tower.maxX + _galleryWide,
      maxZ: tower.maxZ + _galleryWide,
      top: 0,
    );
    if (edge.minX < plot.minX || edge.minZ < plot.minZ || edge.maxX > plot.maxX || edge.maxZ > plot.maxZ) return;
    final int rows = (body.tall - 2 - glass + (glass > 2 ? 1 : 0)).clamp(1, _galleryWide);
    for (int x = edge.minX; x <= edge.maxX; x++) {
      for (int z = edge.minZ; z <= edge.maxZ; z++) {
        final double inward = body.form.inward(edge, x, z);
        if (inward < 0) continue;
        for (int down = 0; down <= rows; down++) {
          final double shrinks = down == 0 ? 0 : _galleryWide * (1 - math.sqrt(1 - math.pow((down + .5) / (rows + 1), 2)));
          if (inward >= shrinks && !body.covers(x, layer - down, z)) brush.put(x, floor - down, z, as: 'trim');
        }
        final bool rim = _sides.any(((int, int) side) => !body.form.covers(edge, x + side.$1, z + side.$2));
        if (rim) brush.put(x, floor + 1, z, as: 'finial', cut: const _Cut('FENCE', 0));
      }
    }
    final _Stretch side = body.sidesOf(body.wings.first, layer + 1).first;
    final int wide = side.length.isEven ? 2 : 1;
    _openWall(brush, (int place, int up) => (side.x + (side.length - wide) ~/ 2 + place, floor + 1 + up, side.z), _Opening(null, wide, 2), 0, 'trim', (int _, int up) {
      return ('door', _Cut('DOOR', 0, upper: up == 1));
    });
  }
}
