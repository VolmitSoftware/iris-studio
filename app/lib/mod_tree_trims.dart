/// What grows at the trees of Minecraft: roots, vines, cocoa, nests, mushrooms and moss.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';

const Set<String> knownRoots = <String>{'mangrove_root_placer'};
const Set<String> knownTrims = <String>{
  'trunk_vine', 'leave_vine', 'cocoa', 'beehive', 'alter_ground', 'attached_to_leaves', 'attached_to_logs', 'creaking_heart', 'pale_moss',
  'place_on_ground', 'shelf_mushroom',
};

String unknownRoots(String type) => unknownPart('roots', type);
String unknownTrim(String type) => unknownPart('decoration', type);

class TreeRoots {
  final TreeWorld world;
  final Json placer;
  final Set<Spot> roots;
  TreeRoots(this.world, this.placer, this.roots);

  Dice get _dice => world.dice;
  late final Json _shape = asJson(placer['mangrove_root_placement']) ?? const <String, dynamic>{};
  late final int _length = wholeOf(_shape['max_root_length']), _width = wholeOf(_shape['max_root_width']);
  late final double _skew = numberOf(_shape['random_skew_chance']);

  Spot trunk() {
    if (!knownRoots.contains(typeOf(placer))) throw Refusal(unknownRoots(typeOf(placer)));
    return Spot(0, rollOf(placer['trunk_offset_y'], _dice), 0);
  }

  bool _free(Spot at) => world.isFree(at) || world.holds(_shape['can_grow_through'], at);

  /// False when they do not get to the ground, and then there is no tree.
  bool grow(Spot trunk) {
    for (int y = 0; y < trunk.y; y++) {
      if (!_free(Spot(0, y, 0))) return false;
    }
    final List<Spot> all = <Spot>[trunk.by(0, -1, 0)];
    for (final Way way in Way.around) {
      final List<Spot> own = <Spot>[];
      if (!_reach(trunk.to(way), way, trunk, own, 0)) return false;
      all
        ..addAll(own)
        ..add(trunk.to(way));
    }
    all.forEach(_place);
    return true;
  }

  bool _reach(Spot from, Way way, Spot trunk, List<Spot> found, int depth) {
    if (depth == _length || found.length > _length) return false;
    for (final Spot at in _next(from, way, trunk)) {
      if (!_free(at)) continue;
      found.add(at);
      if (!_reach(at, way, trunk, found, depth + 1)) return false;
    }
    return true;
  }

  List<Spot> _next(Spot at, Way way, Spot trunk) {
    final Spot below = at.by(0, -1, 0), beside = at.to(way);
    final int width = at.distance(trunk);
    if (width > _width) return <Spot>[below];
    if (width > _width - 3) return _dice.nextFloat() < _skew ? <Spot>[below, beside.by(0, -1, 0)] : <Spot>[below];
    if (_dice.nextFloat() < _skew) return <Spot>[below];
    return <Spot>[_dice.nextBool() ? beside : below];
  }

  void _put(Spot at, Object? provider) {
    final String state = world.state(provider, at);
    roots.add(at);
    world.blocks[at] = state.contains('waterlogged=') ? withValue(state, 'waterlogged', '${world.at(at) == 'minecraft:water'}') : state;
  }

  void _place(Spot at) {
    if (world.holds(_shape['muddy_roots_in'], at)) return _put(at, _shape['muddy_roots_provider']);
    if (!_free(at)) return;
    _put(at, placer['root_provider']);
    final Json? above = asJson(placer['above_root_placement']);
    if (above == null) return;
    final Spot top = at.by(0, 1, 0);
    if (_dice.nextFloat() < numberOf(above['above_root_placement_chance']) && world.isAir(top)) _put(top, above['above_root_provider']);
  }
}

/// Decorates a tree. Its blocks come sorted by height.
class TreeTrims {
  final TreeWorld world;
  final List<Spot> logs, leaves, roots;

  /// What was added, in the order in which it came.
  final Set<Spot> placed;
  TreeTrims(this.world, {required Iterable<Spot> logs, required this.placed, Iterable<Spot> leaves = const <Spot>[], Iterable<Spot> roots = const <Spot>[]})
    : logs = _sorted(logs),
      leaves = _sorted(leaves),
      roots = _sorted(roots);

  static List<Spot> _sorted(Iterable<Spot> spots) {
    final Map<int, List<Spot>> layers = <int, List<Spot>>{};
    for (final Spot at in spots) {
      (layers[at.y] ??= <Spot>[]).add(at);
    }
    return <Spot>[for (final int y in layers.keys.toList()..sort()) ...layers[y]!];
  }

  Dice get _dice => world.dice;

  void _put(Spot at, String state) {
    placed.add(at);
    world.blocks[at] = state;
  }

  void add(Json trim) {
    switch (typeOf(trim)) {
      case 'trunk_vine':
        for (final Spot log in logs) {
          for (final Way way in _vined) {
            if (_dice.nextInt(3) > 0 && world.isAir(log.to(way))) _vine(log.to(way), way);
          }
        }
      case 'leave_vine':
        final double chance = numberOf(trim['probability'], 0.25);
        for (final Spot leaf in leaves) {
          for (final Way way in _vined) {
            if (_dice.nextFloat() < chance && world.isAir(leaf.to(way))) _hangVine(leaf.to(way), way);
          }
        }
      case 'cocoa':
        _cocoa(numberOf(trim['probability']));
      case 'beehive':
        _nest(numberOf(trim['probability']));
      case 'alter_ground':
        _alter(trim['provider']);
      case 'attached_to_leaves':
        _atLeaves(trim);
      case 'attached_to_logs':
        final double chance = numberOf(trim['probability']);
        final List<Way> ways = _ways(trim);
        for (final Spot log in _dice.shuffled(logs)) {
          final Spot at = log.to(_dice.pick(ways));
          if (_dice.nextFloat() <= chance && world.isAir(at)) _put(at, world.state(trim['block_provider'], at));
        }
      case 'creaking_heart':
        _heart(numberOf(trim['probability']));
      case 'pale_moss':
        _moss(trim);
      case 'place_on_ground':
        _litter(trim);
      case 'shelf_mushroom':
        _shelves(numberOf(trim['probability']));
      case final String type:
        throw Refusal(unknownTrim(type));
    }
  }

  static const List<Way> _vined = <Way>[Way.west, Way.east, Way.north, Way.south];
  static List<Way> _ways(Json trim) => <Way>[for (final Object? name in asList(trim['directions'])) ?Way.of(name)];

  void _vine(Spot at, Way from) {
    _put(at, stateText('minecraft:vine', <String, String>{
      for (final String side in const <String>['east', 'north', 'south', 'up', 'west']) side: '${side == from.opposite.name}',
    }));
  }

  void _hangVine(Spot at, Way from) {
    _vine(at, from);
    for (int left = 4; left > 0; left--) {
      at = at.by(0, -1, 0);
      if (!world.isAir(at)) return;
      _vine(at, from);
    }
  }

  void _cocoa(double chance) {
    if (_dice.nextFloat() >= chance || logs.isEmpty) return;
    for (final Spot log in logs.where((Spot each) => each.y - logs.first.y <= 2).toList()) {
      for (final Way way in Way.around) {
        if (_dice.nextFloat() > 0.25) continue;
        final Spot at = log.to(way.opposite);
        if (world.isAir(at)) _put(at, 'minecraft:cocoa[age=${_dice.nextInt(3)},facing=${way.name}]');
      }
    }
  }

  void _nest(double chance) {
    if (logs.isEmpty || _dice.nextFloat() >= chance) return;
    final int y = leaves.isNotEmpty
        ? math.max(leaves.first.y - 1, logs.first.y + 1)
        : math.min(logs.first.y + 1 + _dice.nextInt(3), logs.last.y);
    final List<Spot> spots = <Spot>[
      for (final Spot log in logs)
        if (log.y == y)
          for (final Way way in Way.around)
            if (way != Way.north) log.to(way),
    ];
    if (spots.isEmpty) return;
    for (final Spot at in _dice.shuffled(spots)) {
      if (world.isAir(at) && world.isAir(at.to(Way.south))) return _put(at, 'minecraft:bee_nest[facing=south,honey_level=0]');
    }
  }

  /// The blocks that stand on the ground.
  List<Spot> get _feet {
    final List<Spot> lowest = roots.isEmpty
        ? logs
        : logs.isNotEmpty && roots.first.y == logs.first.y
        ? <Spot>[...logs, ...roots]
        : roots;
    return lowest.where((Spot each) => each.y == lowest.first.y).toList();
  }

  void _alter(Object? provider) {
    void circle(Spot middle) {
      for (int x = -2; x <= 2; x++) {
        for (int z = -2; z <= 2; z++) {
          if (x.abs() == 2 && z.abs() == 2) continue;
          for (int y = 2; y >= -3; y--) {
            final Spot at = middle.by(x, y, z);
            final String? state = world.some(provider, at);
            if (state != null) {
              _put(at, state);
              break;
            }
            if (!world.isAir(at) && y < 0) break;
          }
        }
      }
    }

    for (final Spot foot in _feet) {
      circle(foot.by(-1, 0, -1));
      circle(foot.by(2, 0, -1));
      circle(foot.by(-1, 0, 2));
      circle(foot.by(2, 0, 2));
      for (int i = 0; i < 5; i++) {
        final int spot = _dice.nextInt(64), x = spot % 8, z = spot ~/ 8;
        if (x == 0 || x == 7 || z == 0 || z == 7) circle(foot.by(x - 3, 0, z - 3));
      }
    }
  }

  void _atLeaves(Json trim) {
    final double chance = numberOf(trim['probability']);
    final int across = wholeOf(trim['exclusion_radius_xz'], 0), up = wholeOf(trim['exclusion_radius_y'], 0);
    final int empty = wholeOf(trim['required_empty_blocks'], 1);
    final List<Way> ways = _ways(trim);
    final Set<Spot> taken = <Spot>{};
    for (final Spot leaf in _dice.shuffled(leaves)) {
      final Way way = _dice.pick(ways);
      final Spot at = leaf.to(way);
      if (taken.contains(at) || _dice.nextFloat() >= chance) continue;
      if (Iterable<int>.generate(empty, (int i) => i + 1).any((int step) => !world.isAir(leaf.to(way, step)))) continue;
      for (int x = -across; x <= across; x++) {
        for (int y = -up; y <= up; y++) {
          for (int z = -across; z <= across; z++) {
            taken.add(at.by(x, y, z));
          }
        }
      }
      _put(at, world.state(trim['block_provider'], at));
    }
  }

  void _heart(double chance) {
    if (logs.isEmpty || _dice.nextFloat() >= chance) return;
    for (final Spot log in _dice.shuffled(logs)) {
      if (Way.values.every((Way way) => world.isLog(log.to(way)))) {
        return _put(log, 'minecraft:creaking_heart[axis=y,creaking_heart_state=dormant,natural=true]');
      }
    }
  }

  /// Without the patch on the ground.
  void _moss(Json trim) {
    _dice.shuffled(logs);
    if (logs.isEmpty) return;
    _dice.nextFloat();
    void hang(List<Spot> from, double chance) {
      for (final Spot each in from) {
        if (_dice.nextFloat() >= chance) continue;
        Spot at = each.by(0, -1, 0);
        if (!world.isAir(at)) continue;
        while (world.isAir(at.by(0, -1, 0)) && _dice.nextFloat() >= 0.5) {
          _put(at, 'minecraft:pale_hanging_moss[tip=false]');
          at = at.by(0, -1, 0);
        }
        _put(at, 'minecraft:pale_hanging_moss[tip=true]');
      }
    }

    hang(logs, numberOf(trim['trunk_probability']));
    hang(leaves, numberOf(trim['leaves_probability']));
  }

  void _litter(Json trim) {
    final List<Spot> feet = _feet;
    if (feet.isEmpty) return;
    final int radius = wholeOf(trim['radius'], 2), height = wholeOf(trim['height'], 1);
    int least(int Function(Spot) of) => feet.map(of).reduce(math.min);
    int most(int Function(Spot) of) => feet.map(of).reduce(math.max);
    final int lowX = least((Spot at) => at.x) - radius, highX = most((Spot at) => at.x) + radius;
    final int lowZ = least((Spot at) => at.z) - radius, highZ = most((Spot at) => at.z) + radius;
    for (int left = wholeOf(trim['tries'], 128); left > 0; left--) {
      final int x = lowX + _dice.nextInt(highX - lowX + 1);
      final int y = feet.first.y - height + _dice.nextInt(height * 2 + 1);
      final Spot below = Spot(x, y, lowZ + _dice.nextInt(highZ - lowZ + 1)), at = below.by(0, 1, 0);
      if (!world.isAir(at) && !world.at(at).startsWith('minecraft:vine')) continue;
      if (world.isSolid(below) && world.top(at.x, at.z) <= at.y) _put(at, world.state(trim['block_state_provider'], at));
    }
  }

  void _shelves(double chance) {
    if (_dice.nextFloat() >= chance || logs.isEmpty) return;
    bool shelf(Spot at) => world.at(at).startsWith('minecraft:shelf_mushroom');
    void put(Spot at, Way way) => _put(at, 'minecraft:shelf_mushroom[age=${_dice.nextInt(2)},facing=${way.name}]');
    if (logs.first.y == logs.last.y) {
      final List<Way> ways = logs.first.x != logs.last.x ? const <Way>[Way.north, Way.south] : const <Way>[Way.east, Way.west];
      bool near(Spot at) => Way.around.any((Way way) => shelf(at.to(way)));
      for (final Spot log in logs) {
        for (final Way way in ways) {
          if (_dice.nextFloat() > 0.25) continue;
          final Spot at = log.to(way);
          if (world.isReplaceable(at) && !near(at) && !near(log)) put(at, way);
        }
      }
      return;
    }
    final Way first = _dice.pick(Way.around);
    for (final Spot log in logs) {
      final int up = log.y - logs.first.y;
      if (up < 1 || up > 4) continue;
      for (final Way way in <Way>[first, first.clockwise]) {
        if (_dice.nextFloat() > 0.25) continue;
        final Spot at = log.to(way);
        if (!world.isReplaceable(at) || shelf(at.by(0, -1, 0))) continue;
        put(at, way);
        break;
      }
    }
  }
}
