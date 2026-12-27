/// How blocks connect to the ones around them, by the rules that Minecraft follows when it places them.
library;

import 'iris_options.dart';
import 'mod_shape_blocks.dart';
import 'preview.dart' show Model, Voxel;

/// What only the game knows about its blocks.
class JoinLists {
  /// Whole blocks that nothing joins, what a wall keeps its post under and what raises its sides,
  /// the ground of a chorus plant, and the fences of one kind.
  final Set<String> refusing, posts, sides, soil, wooden;
  JoinLists({required List<String> refusing, required List<String> posts, required List<String> sides,
      required List<String> soil, required List<String> wooden})
    : refusing = refusing.toSet(),
      posts = posts.toSet(),
      sides = sides.toSet(),
      soil = soil.toSet(),
      wooden = wooden.toSet();
  static final JoinLists iris = JoinLists(refusing: joinRefusingBlocks, posts: wallPostBlocks, sides: wallSideBlocks,
      soil: chorusSoilBlocks, wooden: woodenFences);
}

enum _Kind { other, fence, pane, wall, gate, stairs, vine, flat, chorus, flower, wire, diode, tripwire, hook }

/// The id of the block that many steps east, up and south, or less than zero for none.
typedef BlocksAround = int Function(int x, int y, int z);

/// The blocks of a palette, with one more entry for each way in which some of them connect. A block
/// whose state already has a connection keeps it.
class BlockJoins {
  final JoinLists lists;
  final List<String> palette;

  /// The entry that each one was made from, which is itself for those of the first palette.
  final List<int> roots;

  /// Whether the block connects by the ones around it.
  final List<bool> loose = <bool>[];
  final List<_Kind> _kinds = <_Kind>[];
  // By kind: the connected sides, or a direction with more bits.
  final List<int> _states = <int>[];
  final List<int> _whole;
  final Map<int, int> _made = <int, int>{};

  /// North, east, south and west, then up and down.
  static const List<String> _sides = <String>['north', 'east', 'south', 'west', 'up', 'down'];
  static const List<int> _x = <int>[0, 1, 0, -1, 0, 0], _y = <int>[0, 0, 0, 0, 1, -1], _z = <int>[-1, 0, 1, 0, 0, 0];
  static const int _around = 15, _up = 4, _down = 5, _post = 1 << 8, _middle = 16;
  static const List<String> _shapes = <String>['straight', 'inner_left', 'inner_right', 'outer_left', 'outer_right'];

  BlockJoins(List<String> palette, [JoinLists? lists])
    : lists = lists ?? JoinLists.iris,
      palette = List<String>.of(palette),
      roots = List<int>.generate(palette.length, (int id) => id),
      _whole = List<int>.filled(palette.length, -1, growable: true) {
    for (final String state in palette) {
      final _Kind kind = _kindOf(idOf(state));
      final int own = kind == _Kind.other || kind == _Kind.flower ? 0 : _stateOf(kind, valuesOf(state));
      _kinds.add(kind);
      _states.add(own);
      loose.add(switch (kind) {
        _Kind.fence || _Kind.pane || _Kind.vine || _Kind.flat || _Kind.chorus || _Kind.tripwire || _Kind.wire => own == 0,
        _Kind.wall => own & ~_post == 0,
        _Kind.gate => own & 4 == 0,
        _Kind.stairs => own >> 3 == 0,
        _ => false,
      });
    }
  }

  static _Kind _kindOf(String id) {
    final String name = id.substring(id.indexOf(':') + 1);
    return switch (name) {
      'vine' => _Kind.vine,
      'glow_lichen' || 'sculk_vein' || 'resin_clump' => _Kind.flat,
      'chorus_plant' => _Kind.chorus,
      'chorus_flower' => _Kind.flower,
      'redstone_wire' => _Kind.wire,
      'repeater' || 'comparator' => _Kind.diode,
      'tripwire' => _Kind.tripwire,
      'tripwire_hook' => _Kind.hook,
      _ when name.endsWith('_fence') => _Kind.fence,
      _ when name.endsWith('_pane') || name.endsWith('_bars') => _Kind.pane,
      _ when name.endsWith('_wall') => _Kind.wall,
      _ when name.endsWith('_fence_gate') => _Kind.gate,
      _ when name.endsWith('_stairs') => _Kind.stairs,
      _ => _Kind.other,
    };
  }

  static int _stateOf(_Kind kind, Map<String, String> values) {
    int bits(bool Function(String? value) counts) {
      int out = 0;
      for (int side = 0; side < 6; side++) {
        if (counts(values[_sides[side]])) out |= 1 << side;
      }
      return out;
    }

    int facing() => switch (_sides.indexOf(values['facing'] ?? 'north')) { final int side when side >= 0 && side < 4 => side, _ => 0 };
    return switch (kind) {
      _Kind.wall =>
        bits((String? value) => value == 'low' || value == 'true') & _around |
            (bits((String? value) => value == 'tall') & _around) << 4 |
            (values['up'] == 'false' ? 0 : _post),
      _Kind.wire => bits((String? value) => value == 'side') & _around | (bits((String? value) => value == 'up') & _around) << 4,
      _Kind.gate => (facing() & 1) | (values['open'] == 'true' ? 2 : 0) | (values['in_wall'] == 'true' ? 4 : 0),
      _Kind.stairs =>
        facing() | (values['half'] == 'top' ? 4 : 0) | switch (_shapes.indexOf(values['shape'] ?? '')) { -1 => 0, final int shape => shape << 3 },
      _Kind.diode || _Kind.hook => facing(),
      _ => bits((String? value) => value == 'true'),
    };
  }

  bool _isLeaves(int id) => isLeaves(palette[id]);

  /// The sides that carry others.
  int _wholeSides(int id) {
    if (_whole[id] >= 0) return _whole[id];
    int out = 0;
    for (int side = 0; side < 6; side++) {
      if (isSturdy(palette[id], _sides[side])) out |= 1 << side;
    }
    return _whole[id] = out;
  }

  /// The entry for the block [id] between the ones [around] it. What is above it has to be connected already.
  int join(int id, BlocksAround around, int above) {
    final int state = switch (_kinds[id]) {
      _Kind.fence || _Kind.pane => _reach(id, around),
      _Kind.wall => _wall(id, around, above),
      _Kind.gate => _states[id] | (_walled(id, around) ? 4 : 0),
      _Kind.stairs => _states[id] | _shape(id, around, 0, 0, 0) << 3,
      _Kind.vine => _vine(id, around, above),
      _Kind.flat => _held(around, 6),
      _Kind.chorus => _chorus(around),
      _Kind.tripwire => _line(around),
      _Kind.wire => _wire(around),
      _ => _states[id],
    };
    if (state == _states[id]) return id;
    return _made[id << 10 | state] ??= _add(id, state);
  }

  int _add(int id, int state) {
    // A region has two bytes for each block.
    if (palette.length > 65535) return id;
    final _Kind kind = _kinds[id];
    String side(int at, String low, String high) => state >> at & 1 != 0 ? low : state >> at + 4 & 1 != 0 ? high : 'none';
    palette.add(stateOf(idOf(palette[id]), <String, String>{
      ...valuesOf(palette[id]),
      ...switch (kind) {
        _Kind.gate => const <String, String>{'in_wall': 'true'},
        _Kind.stairs => <String, String>{'shape': _shapes[state >> 3]},
        _Kind.wall => <String, String>{
          for (int at = 0; at < 4; at++) _sides[at]: side(at, 'low', 'tall'),
          'up': '${state & _post != 0}',
        },
        _Kind.wire => <String, String>{for (int at = 0; at < 4; at++) _sides[at]: side(at, 'side', 'up')},
        _ => <String, String>{
          for (int at = 0; at < (kind == _Kind.vine ? 5 : kind == _Kind.flat || kind == _Kind.chorus ? 6 : 4); at++)
            _sides[at]: '${state >> at & 1 != 0}',
        },
      },
    }));
    roots.add(id);
    loose.add(false);
    _kinds.add(kind);
    _states.add(state);
    _whole.add(-1);
    return palette.length - 1;
  }

  static int _at(BlocksAround around, int side) => around(_x[side], _y[side], _z[side]);

  /// Whether the block next door has a whole face here. Stairs that stand there bare turn first.
  bool _carries(BlocksAround around, int id, int side) {
    final int across = side < 4 ? side + 2 & 3 : 9 - side;
    if (_kinds[id] == _Kind.stairs && loose[id]) {
      final int shape = _shape(id, around, _x[side], _y[side], _z[side]);
      if (shape != 0) return _wholeSides(_made[id << 10 | _states[id] | shape << 3] ??= _add(id, _states[id] | shape << 3)) >> across & 1 != 0;
    }
    return _wholeSides(id) >> across & 1 != 0;
  }

  int _reach(int id, BlocksAround around) {
    final _Kind kind = _kinds[id];
    int out = 0;
    for (int side = 0; side < 4; side++) {
      final int next = _at(around, side);
      if (next < 0) continue;
      final bool meets = switch (_kinds[next]) {
        _Kind.fence => kind == _Kind.fence && _isWooden(id) == _isWooden(next),
        _Kind.pane => kind != _Kind.fence,
        _Kind.wall => kind != _Kind.fence,
        _Kind.gate => kind != _Kind.pane && _states[next] & 1 != side & 1,
        _ => !_isLeaves(next) && !lists.refusing.contains(idOf(palette[next])) && _carries(around, next, side),
      };
      if (meets) out |= 1 << side;
    }
    return out;
  }

  bool _isWooden(int id) {
    final String name = idOf(palette[id]);
    return !name.startsWith('minecraft:') || lists.wooden.contains(name);
  }

  /// Where the block above a wall reaches down on it: the four sides and the middle.
  int _cover(int above) {
    if (above < 0) return 0;
    final int state = _states[above];
    switch (_kinds[above]) {
      case _Kind.fence || _Kind.pane:
        return state | _middle;
      case _Kind.wall:
        final int sides = (state | state >> 4) & _around;
        return sides == 0 && state & _post == 0 ? 0 : sides | _middle;
      case _Kind.gate:
        return state & 2 != 0 ? 0 : state & 1 == 0 ? 10 | _middle : 5 | _middle;
      default:
        final String block = palette[above];
        // Thin snow stops nothing.
        if (idOf(block) == 'minecraft:snow' && (valuesOf(block)['layers'] ?? '1') == '1') return 0;
        return _isLeaves(above) || lists.sides.contains(idOf(block)) || _wholeSides(above) >> _down & 1 != 0 ? _around | _middle : 0;
    }
  }

  int _wall(int id, BlocksAround around, int above) {
    final int sides = _reach(id, around), cover = _cover(above), tall = sides & cover;
    final int state = sides & ~cover | tall << 4;
    final bool straight = sides == 5 || sides == 10 || sides == 15;
    final bool post = above >= 0 && _kinds[above] == _Kind.wall && _states[above] & _post != 0 ||
        !straight ||
        tall & 5 != 5 && tall & 10 != 10 && above >= 0 && (cover & _middle != 0 || lists.posts.contains(idOf(palette[above])));
    return post ? state | _post : state;
  }

  bool _walled(int id, BlocksAround around) {
    final int left = _states[id] & 1 ^ 1;
    for (int side = left; side < 4; side += 2) {
      final int next = _at(around, side);
      if (next >= 0 && _kinds[next] == _Kind.wall) return true;
    }
    return false;
  }

  /// The corner that stairs [x], [y] and [z] away make with the ones behind or in front of them.
  int _shape(int id, BlocksAround around, int x, int y, int z) {
    final int facing = _states[id] & 3, half = _states[id] & 4;
    int stairs(int side) {
      final int next = around(x + _x[side], y, z + _z[side]);
      return next >= 0 && _kinds[next] == _Kind.stairs && _states[next] & 4 == half ? _states[next] & 3 : -1;
    }

    final int behind = stairs(facing), left = facing + 3 & 3;
    if (behind >= 0 && behind & 1 != facing & 1 && stairs(behind + 2 & 3) != facing) return behind == left ? 3 : 4;
    final int front = stairs(facing + 2 & 3);
    if (front >= 0 && front & 1 != facing & 1 && stairs(front) != facing) return front == left ? 1 : 2;
    return 0;
  }

  /// The first [count] sides where something flat holds on.
  int _held(BlocksAround around, int count) {
    int out = 0;
    for (int side = 0; side < count; side++) {
      final int next = _at(around, side);
      if (next >= 0 && (_isLeaves(next) || _carries(around, next, side))) out |= 1 << side;
    }
    return out;
  }

  /// A vine that touches nothing hangs from the one above it, or from what is there.
  int _vine(int id, BlocksAround around, int above) {
    final int sides = _held(around, 5);
    if (sides & _around != 0) return sides & _around;
    return above >= 0 && _kinds[above] == _Kind.vine ? _states[above] & _around : sides;
  }

  int _chorus(BlocksAround around) {
    int out = 0;
    for (int side = 0; side < 6; side++) {
      final int next = _at(around, side);
      if (next < 0) continue;
      final _Kind kind = _kinds[next];
      if (kind == _Kind.chorus || kind == _Kind.flower || side == _down && lists.soil.contains(idOf(palette[next]))) out |= 1 << side;
    }
    return out;
  }

  int _line(BlocksAround around) {
    int out = 0;
    for (int side = 0; side < 4; side++) {
      final int next = _at(around, side);
      if (next >= 0 && (_kinds[next] == _Kind.tripwire || _kinds[next] == _Kind.hook && _states[next] == (side + 2 & 3))) out |= 1 << side;
    }
    return out;
  }

  bool _isWire(int id) => id >= 0 && _kinds[id] == _Kind.wire;
  bool _conducts(int id) => id >= 0 && _wholeSides(id) == 63;

  int _wire(BlocksAround around) {
    int side = 0, up = 0;
    final bool free = !_conducts(around(0, 1, 0));
    for (int at = 0; at < 4; at++) {
      final int next = _at(around, at);
      if (_isWire(next) || next >= 0 && _kinds[next] == _Kind.diode && _states[next] & 1 == at & 1) {
        side |= 1 << at;
      } else if (free && next >= 0 && _wholeSides(next) >> _up & 1 != 0 && _isWire(around(_x[at], 1, _z[at]))) {
        _carries(around, next, at) ? up |= 1 << at : side |= 1 << at;
      } else if (!_conducts(next) && _isWire(around(_x[at], -1, _z[at]))) {
        side |= 1 << at;
      }
    }
    // One end alone makes a line.
    final int all = side | up;
    if (all == 0) return 0;
    if (all & 10 == 0) side |= 5 & ~up;
    if (all & 5 == 0) side |= 10 & ~up;
    return side | up << 4;
  }
}

extension JoinedModel on Model {
  /// This object with its blocks as they show next to each other.
  Model get joined {
    final Map<String, int> ids = <String, int>{};
    for (final Voxel voxel in voxels) {
      ids.putIfAbsent(voxel.block, () => ids.length);
    }
    final BlockJoins joins = BlockJoins(ids.keys.toList());
    if (!joins.loose.contains(true)) return this;
    final Map<(int, int, int), int> cells = <(int, int, int), int>{
      for (final Voxel voxel in voxels) (voxel.x, voxel.y, voxel.z): ids[voxel.block]!,
    };
    final List<(int, int, int)> found = <(int, int, int)>[
      for (final MapEntry<(int, int, int), int> cell in cells.entries) if (joins.loose[cell.value]) cell.key,
    ]..sort(((int, int, int) a, (int, int, int) b) => b.$2 - a.$2);
    final Map<(int, int, int), int> made = <(int, int, int), int>{};
    for (final (int x, int y, int z) in found) {
      int around(int dx, int dy, int dz) => cells[(x + dx, y + dy, z + dz)] ?? -1;
      made[(x, y, z)] = joins.join(cells[(x, y, z)]!, around, made[(x, y + 1, z)] ?? around(0, 1, 0));
    }
    final Model out = Model()..tiles.addAll(tiles);
    for (final Voxel voxel in voxels) {
      final int? id = made[(voxel.x, voxel.y, voxel.z)];
      out.voxels.add(id == null ? voxel : (x: voxel.x, y: voxel.y, z: voxel.z, block: joins.palette[id]));
    }
    return out;
  }
}
