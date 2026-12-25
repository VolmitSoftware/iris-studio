/// The crowns of Minecraft: which leaves grow around the end of a trunk or branch.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_tree_trunks.dart' show Crown;
import 'mod_tree_world.dart';
import 'mod_values.dart';

const Set<String> knownCrowns = <String>{
  'blob', 'spruce', 'pine', 'acacia', 'bush', 'fancy', 'jungle', 'mega_jungle', 'mega_pine', 'dark_oak', 'random_spread', 'cherry', 'poplar',
};

String crownName(Object? placer) => typeOf(placer).replaceFirst(RegExp(r'_foliage_placer$'), '');

String unknownCrown(String type) => unknownPart('leaves', type);

/// Whether a leaf is left out, [x] and [z] blocks beside the trunk.
typedef _Skips = bool Function(int x, int y, int z, int radius);

class TreeCrown {
  final TreeWorld world;
  final Json placer;
  final Object? foliage, wood;

  /// The leaves in the order in which they came.
  final Set<Spot> leaves;
  TreeCrown(this.world, this.placer, {required this.foliage, required this.wood, required this.leaves});

  Dice get _dice => world.dice;
  late final String _name = crownName(placer);

  int _roll(String key) => rollOf(placer[key], _dice);

  /// How high the crown is on a tree of this [height].
  int height(int height) => switch (_name) {
    'blob' || 'bush' || 'fancy' || 'jungle' || 'mega_jungle' => wholeOf(placer['height']),
    'pine' || 'cherry' || 'poplar' => _roll('height'),
    'mega_pine' => _roll('crown_height'),
    'spruce' => math.max(4, height - _roll('trunk_height')),
    'random_spread' => _roll('foliage_height'),
    'dark_oak' => 4,
    'acacia' => 0,
    _ => throw Refusal(unknownCrown(_name)),
  };

  int radius(int trunk) => _roll('radius') + (_name == 'pine' ? _dice.nextInt(math.max(trunk + 1, 1)) : 0);

  void grow(Crown crown, int height, int radius) {
    final int offset = _roll('offset'), wide = radius + crown.more;
    final Spot at = crown.at;
    void row(int radius, int y, _Skips skips, {Spot? from}) => _row(from ?? at, radius, y, crown.wide, skips);
    switch (_name) {
      case 'blob':
        for (int y = offset; y >= offset - height; y--) {
          row(math.max(wide - 1 - y ~/ 2, 0), y, (int x, int y, int z, int radius) => _corner(x, z, radius) && (_dice.nextInt(2) == 0 || y == 0));
        }
      case 'bush':
        for (int y = offset; y >= offset - height; y--) {
          row(wide - 1 - y, y, (int x, int y, int z, int radius) => _corner(x, z, radius) && _dice.nextInt(2) == 0);
        }
      case 'fancy':
        for (int y = offset; y >= offset - height; y--) {
          row(
            radius + (y != offset && y != offset - height ? 1 : 0),
            y,
            (int x, int y, int z, int radius) => (x + .5) * (x + .5) + (z + .5) * (z + .5) > radius * radius,
          );
        }
      case 'acacia':
        final Spot top = at.by(0, offset, 0);
        bool skips(int x, int y, int z, int radius) => y == 0 ? (x > 1 || z > 1) && x != 0 && z != 0 : _corner(x, z, radius) && radius > 0;
        row(wide, -1 - height, skips, from: top);
        row(radius - 1, -height, skips, from: top);
        row(wide - 1, 0, skips, from: top);
      case 'dark_oak':
        _darkOak(at.by(0, offset, 0), radius, crown.wide);
      case 'jungle' || 'mega_jungle':
        final int high = crown.wide ? height : 1 + _dice.nextInt(2);
        for (int y = offset; y >= offset - high; y--) {
          row(wide + 1 - y, y, _round);
        }
      case 'mega_pine':
        int before = 0;
        for (int y = offset - height; y <= offset; y++) {
          final int smooth = wide + (height == 0 ? 0 : narrow(narrow(-y / height) * 3.5).floor());
          // Every other ring is wider, counted from the bottom of the world.
          final bool wider = y < 0 && smooth == before && (at.y + y + world.odd).isEven;
          row(wider ? smooth + 1 : smooth, y, _round);
          before = smooth;
        }
      case 'pine':
        int ring = 0;
        for (int y = offset; y >= offset - height; y--) {
          row(ring, y, _square);
          if (ring >= 1 && y == offset - height + 1) {
            ring--;
          } else if (ring < wide) {
            ring++;
          }
        }
      case 'spruce':
        int ring = _dice.nextInt(2), most = 1, least = 0;
        for (int y = offset; y >= -height; y--) {
          row(ring, y, _square);
          if (ring >= most) {
            ring = least;
            least = 1;
            most = math.min(most + 1, wide);
          } else {
            ring++;
          }
        }
      case 'random_spread':
        for (int left = wholeOf(placer['leaf_placement_attempts']); left > 0; left--) {
          int spread(int size) => _dice.nextInt(size) - _dice.nextInt(size);
          final int x = spread(radius), y = spread(height);
          _leaf(at.by(x, y, spread(radius)));
        }
      case 'cherry':
        _cherry(at.by(0, offset, 0), wide - 1, height, crown.wide);
      case 'poplar':
        _poplar(at.by(0, offset, 0), wide - 1, height, crown.wide);
      default:
        throw Refusal(unknownCrown(_name));
    }
  }

  static bool _corner(int x, int z, int radius) => x == radius && z == radius;
  static bool _square(int x, int y, int z, int radius) => _corner(x, z, radius) && radius > 0;
  static bool _round(int x, int y, int z, int radius) => x + z >= 7 || x * x + z * z > radius * radius;

  /// One layer of leaves around the trunk, or around the four logs of a [wide] one.
  void _row(Spot at, int radius, int y, bool wide, _Skips skips) {
    final int more = wide ? 1 : 0;
    int beside(int to) => wide ? math.min(to.abs(), (to - 1).abs()) : to.abs();
    for (int x = -radius; x <= radius + more; x++) {
      for (int z = -radius; z <= radius + more; z++) {
        if (!skips(beside(x), y, beside(z), radius)) _leaf(at.by(x, y, z));
      }
    }
  }

  bool _leaf(Spot at) {
    if (!world.isFree(at) || world.at(at).contains('persistent=true')) return false;
    final String state = world.state(foliage, at);
    leaves.add(at);
    world.blocks[at] = state.contains('waterlogged=') ? withValue(state, 'waterlogged', '${world.at(at) == 'minecraft:water'}') : state;
    return true;
  }

  void _darkOak(Spot at, int radius, bool wide) {
    bool skips(int x, int y, int z, int radius) =>
        y == -1 && !wide ? _corner(x, z, radius) : y == 1 && x + z > radius * 2 - 2;
    if (!wide) {
      _row(at, radius + 2, -1, false, skips);
      _row(at, radius + 1, 0, false, skips);
      return;
    }
    _row(at, radius + 2, -1, true, skips);
    // The widest layer has no corners, three blocks each.
    final int ring = radius + 3;
    for (int x = -ring; x <= ring + 1; x++) {
      for (int z = -ring; z <= ring + 1; z++) {
        if ((x != -ring && x < ring) || (z != -ring && z < ring)) _leaf(at.by(x, 0, z));
      }
    }
    _row(at, radius + 2, 1, true, skips);
    if (_dice.nextBool()) _row(at, radius, 2, true, skips);
  }

  void _cherry(Spot at, int radius, int height, bool wide) {
    final double sides = numberOf(placer['wide_bottom_layer_hole_chance']), corners = numberOf(placer['corner_hole_chance']);
    bool skips(int x, int y, int z, int radius) {
      if (y == -1 && (x == radius || z == radius) && _dice.nextFloat() < sides) return true;
      final bool corner = _corner(x, z, radius);
      return radius > 2 ? corner || x + z > radius * 2 - 2 && _dice.nextFloat() < corners : corner && _dice.nextFloat() < corners;
    }

    _row(at, radius - 2, height - 3, wide, skips);
    _row(at, radius - 1, height - 4, wide, skips);
    for (int y = height - 5; y >= 0; y--) {
      _row(at, radius, y, wide, skips);
    }
    _fringed(at, radius, -1, wide, skips);
    _fringed(at, radius - 1, -2, wide, skips);
  }

  /// A layer with leaves that hang from its edge.
  void _fringed(Spot at, int radius, int y, bool wide, _Skips skips) {
    _row(at, radius, y, wide, skips);
    final double chance = numberOf(placer['hanging_leaves_chance']), again = numberOf(placer['hanging_leaves_extension_chance']);
    final int more = wide ? 1 : 0;
    final Spot log = at.by(0, -1, 0);
    bool hang(Spot at, double chance) => at.distance(log) < 7 && _dice.nextFloat() <= chance && _leaf(at);
    for (final Way along in Way.around) {
      final Way edge = along.clockwise;
      Spot below = at.by(0, y - 1, 0).to(edge, edge.x + edge.z > 0 ? radius + more : radius).to(along, -radius);
      for (int step = -radius; step < radius + more; step++) {
        if (leaves.contains(below.by(0, 1, 0)) && hang(below, chance)) hang(below.by(0, -1, 0), again);
        below = below.to(along);
      }
    }
  }

  void _poplar(Spot at, int radius, int height, bool wide) {
    final double holes = numberOf(placer['side_hole_chance']);
    final bool flipped = _dice.nextBool();
    final int more = wide ? 1 : 0;
    bool partial(int y) => y == height - 1 || y == height - 2;
    // Two opposite corners are cut off further than the others.
    int cut(int x, int z, int radius, int y) =>
        (flipped ? x * z > 0 : x * z < 0) ? radius - 1 : partial(y) ? radius + 1 : radius;
    bool inside(int x, int z, int radius, int y, int holes) => x.abs() + z.abs() <= radius * 2 - cut(x, z, radius, y) - holes;
    void layer(int radius, int y) {
      for (int x = -radius; x <= radius + more; x++) {
        for (int z = -radius; z <= radius + more; z++) {
          if (partial(y) && (x.abs() == radius || z.abs() == radius)) continue;
          if (inside(x, z, radius, y, _dice.nextFloat() <= holes ? 1 : 0)) _leaf(at.by(x, y, z));
        }
      }
    }

    layer(radius - 2, height - 1);
    layer(radius - 1, height - 2);
    layer(radius - 1, height - 3);
    for (int y = height - 4; y >= 1; y--) {
      layer(radius, y);
    }
    final int y = height - 4;
    for (int x = -radius; x <= radius + more; x++) {
      for (int z = -radius; z <= radius + more; z++) {
        if (!inside(x, z, radius, y, 2) || !(z == 0 && radius - x.abs() >= 4 || x == 0 && radius - z.abs() >= 4)) continue;
        final Spot log = at.by(x, y, z);
        if (world.at(log) != world.state(foliage, log)) continue;
        leaves.add(log);
        world.blocks[log] = lying(world.state(wood, log), z == 0 ? 'x' : 'z');
      }
    }
    layer(radius - 1, 0);
    layer((radius - 2).clamp(1, 2), -1);
  }
}
