/// Grows the trees, fallen trees, mushrooms, bamboo, chorus and fungi of Minecraft on flat ground.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_tree_crowns.dart';
import 'mod_tree_trims.dart';
import 'mod_tree_trunks.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';

/// The names of `below_trunk_provider` in older versions.
Object? soilOf(Json tree) => tree['below_trunk_provider'] ?? tree['dirt_provider'];

/// Grows [feature] at 0, 0, 0 of [world]. False when nothing came of it.
bool growTree(Json feature, TreeWorld world) => switch (typeOf(feature)) {
  'tree' => _tree(feature, world),
  'fallen_tree' => _fallen(feature, world),
  'huge_red_mushroom' => _mushroom(feature, world, red: true),
  'huge_brown_mushroom' => _mushroom(feature, world, red: false),
  'bamboo' => _bamboo(feature, world),
  'chorus_plant' => _chorus(world),
  'huge_fungus' => _fungus(feature, world),
  final String type => throw Refusal(unknownTree(type)),
};

String unknownTree(String type) => type.isEmpty
    ? 'Its description is missing'
    : type.contains(':')
    ? unknownPart('tree', type)
    : '$type is not a tree';

const Set<String> knownTrees = <String>{
  'tree', 'fallen_tree', 'huge_red_mushroom', 'huge_brown_mushroom', 'bamboo', 'chorus_plant', 'huge_fungus',
};

/// Whether [tree] turns the ground around its trunk into something else.
bool changesGround(Json tree) => typeOf(tree) == 'bamboo'
    ? numberOf(tree['probability'], 0) > 0
    : asList(tree['decorators']).any((Object? each) => typeOf(each) == 'alter_ground');

bool _tree(Json tree, TreeWorld world) {
  final Json trunkPlacer = asJson(tree['trunk_placer']) ?? const <String, dynamic>{};
  final Json crownPlacer = asJson(tree['foliage_placer']) ?? const <String, dynamic>{};
  final Json? rootPlacer = asJson(tree['root_placer']);
  final Set<Spot> logs = <Spot>{}, leaves = <Spot>{}, roots = <Spot>{}, trims = <Spot>{};
  final TreeTrunk trunk = TreeTrunk(world, trunkPlacer, wood: tree['trunk_provider'], below: soilOf(tree), logs: logs);
  final TreeCrown crown = TreeCrown(world, crownPlacer, foliage: tree['foliage_provider'], wood: tree['trunk_provider'], leaves: leaves);
  final int height = trunk.height(), high = crown.height(height), radius = crown.radius(height - high);
  final TreeRoots? under = rootPlacer == null ? null : TreeRoots(world, rootPlacer, roots);
  final Spot base = under?.trunk() ?? Spot.origin;
  if (under != null && !under.grow(base)) return false;
  for (final Crown each in trunk.grow(height, base)) {
    crown.grow(each, high, radius);
  }
  if (logs.isEmpty && leaves.isEmpty) return false;
  final List<Object?> decorators = asList(tree['decorators']);
  if (decorators.isNotEmpty) {
    final TreeTrims dressed = TreeTrims(world, logs: logs, leaves: leaves, roots: roots, placed: trims);
    for (final Object? each in decorators) {
      dressed.add(tree['dirt_provider'] == null ? asJson(each) ?? const <String, dynamic>{} : _onSoil(asJson(each) ?? const <String, dynamic>{}));
    }
  }
  _measure(world, logs, <Spot>{...logs, ...roots, ...trims});
  return true;
}

/// [trim] of a file that is older than `below_trunk_provider`. The game itself kept changed ground to soil then.
Json _onSoil(Json trim) => typeOf(trim) != 'alter_ground'
    ? trim
    : <String, dynamic>{
        ...trim,
        'provider': <String, dynamic>{
          'type': 'minecraft:rule_based',
          'rules': <Json>[
            <String, dynamic>{
              'if_true': const <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:beneath_tree_podzol_replaceable'},
              'then': trim['provider'],
            },
          ],
        },
      };

/// Writes into each leaf how far its log is. Leaves that are too far keep what they have.
void _measure(TreeWorld world, Set<Spot> logs, Set<Spot> done) {
  List<Spot> edge = logs.toList();
  for (int distance = 1; distance < 7 && edge.isNotEmpty; distance++) {
    final List<Spot> next = <Spot>[];
    for (final Spot from in edge) {
      for (final Way way in Way.values) {
        final Spot at = from.to(way);
        final String? state = world.blocks[at];
        if (state == null || done.contains(at) || !isTreeLeaf(state)) continue;
        done.add(at);
        world.blocks[at] = withValue(state, 'distance', '$distance');
        next.add(at);
      }
    }
    edge = next;
  }
}

bool _fallen(Json tree, TreeWorld world) {
  final Dice dice = world.dice;
  final Object? wood = tree['trunk_provider'];
  void trim(List<Spot> logs, String key) {
    final List<Object?> decorators = asList(tree[key]);
    if (decorators.isEmpty) return;
    final TreeTrims dressed = TreeTrims(world, logs: logs, placed: <Spot>{});
    for (final Object? each in decorators) {
      dressed.add(asJson(each) ?? const <String, dynamic>{});
    }
  }

  world.blocks[Spot.origin] = world.state(wood, Spot.origin);
  trim(<Spot>[Spot.origin], 'stump_decorators');
  final Way way = dice.pick(Way.around);
  final int length = rollOf(tree['log_length'], dice) - 2;
  final Spot from = Spot.origin.to(way, 2 + dice.nextInt(2));
  final List<Spot> logs = <Spot>[for (int i = 0; i < length; i++) from.to(way, i)];
  if (!logs.every(world.isFree)) return true;
  for (final Spot at in logs) {
    world.blocks[at] = lying(world.state(wood, at), way.axis);
  }
  trim(logs, 'log_decorators');
  return true;
}

/// Mushroom blocks say on which sides their skin is.
String _skinned(String state, Map<String, bool> sides) {
  final Map<String, String> values = valuesOf(state);
  final bool known = const <String>{'minecraft:red_mushroom_block', 'minecraft:brown_mushroom_block', 'minecraft:mushroom_stem'}.contains(idOf(state));
  sides.forEach((String side, bool skin) {
    if (known || values.containsKey(side)) values[side] = '$skin';
  });
  return stateText(idOf(state), values);
}

bool _mushroom(Json feature, TreeWorld world, {required bool red}) {
  final Dice dice = world.dice;
  final int radius = wholeOf(feature['foliage_radius'], 2);
  int height = dice.nextInt(3) + 4;
  if (dice.nextInt(12) == 0) height *= 2;
  void put(Spot at, String state) {
    if (world.isFree(at)) world.blocks[at] = state;
  }

  void cap(int y, int ring, bool Function(int x, int z) skips, Map<String, bool> Function(int x, int z) skin) {
    for (int x = -ring; x <= ring; x++) {
      for (int z = -ring; z <= ring; z++) {
        if (!skips(x, z)) put(Spot(x, y, z), _skinned(world.state(feature['cap_provider'], Spot.origin), skin(x, z)));
      }
    }
  }

  if (red) {
    final int middle = radius - 2;
    for (int y = height - 3; y <= height; y++) {
      final int ring = y < height ? radius : radius - 1;
      cap(y, ring, (int x, int z) => y < height && (x.abs() == ring) == (z.abs() == ring), (int x, int z) => <String, bool>{
        'up': y >= height - 1, 'west': x < -middle, 'east': x > middle, 'north': z < -middle, 'south': z > middle,
      });
    }
  } else {
    cap(height, radius, (int x, int z) => x.abs() == radius && z.abs() == radius, (int x, int z) {
      final bool sideX = x.abs() == radius, sideZ = z.abs() == radius;
      return <String, bool>{
        'west': x == -radius || sideZ && x == 1 - radius,
        'east': x == radius || sideZ && x == radius - 1,
        'north': z == -radius || sideX && z == 1 - radius,
        'south': z == radius || sideX && z == radius - 1,
      };
    });
  }
  for (int y = 0; y < height; y++) {
    put(Spot(0, y, 0), world.state(feature['stem_provider'], Spot.origin));
  }
  return true;
}

bool _bamboo(Json feature, TreeWorld world) {
  final Dice dice = world.dice;
  final int height = dice.nextInt(12) + 5;
  if (dice.nextFloat() < numberOf(feature['probability'])) {
    final int radius = dice.nextInt(4) + 1;
    for (int x = -radius; x <= radius; x++) {
      for (int z = -radius; z <= radius; z++) {
        if (x * x + z * z <= radius * radius) world.blocks[Spot(x, -1, z)] = 'minecraft:podzol[snowy=false]';
      }
    }
  }
  String stalk(String leaves, int stage) => 'minecraft:bamboo[age=1,leaves=$leaves,stage=$stage]';
  for (int y = 0; y < height; y++) {
    world.blocks[Spot(0, y, 0)] = stalk('none', 0);
  }
  world.blocks[Spot(0, height, 0)] = stalk('large', 1);
  world.blocks[Spot(0, height - 1, 0)] = stalk('large', 0);
  world.blocks[Spot(0, height - 2, 0)] = stalk('small', 0);
  return true;
}

bool _chorus(TreeWorld world) {
  final Dice dice = world.dice;
  bool chorus(Spot at) => world.at(at).startsWith('minecraft:chorus_');
  bool alone(Spot at, Way? but) => Way.around.every((Way way) => way == but || world.isAir(at.to(way)));
  void put(Spot at) => world.blocks[at] = stateText('minecraft:chorus_plant', <String, String>{
    for (final Way way in Way.values) way.name: '${chorus(at.to(way)) || way == Way.down && at.y == 0}',
  });

  void branch(Spot from, int depth) {
    final int height = dice.nextInt(4) + 1 + (depth == 0 ? 1 : 0);
    for (int i = 1; i <= height; i++) {
      final Spot at = from.by(0, i, 0);
      if (!alone(at, null)) return;
      put(at);
      put(at.by(0, -1, 0));
    }
    final Spot top = from.by(0, height, 0);
    bool forked = false;
    for (int left = depth < 4 ? dice.nextInt(4) + (depth == 0 ? 1 : 0) : 0; left > 0; left--) {
      final Way way = dice.pick(Way.around);
      final Spot at = top.to(way);
      if (at.x.abs() >= 8 || at.z.abs() >= 8 || !world.isAir(at) || !world.isAir(at.by(0, -1, 0)) || !alone(at, way.opposite)) continue;
      forked = true;
      put(at);
      put(top);
      branch(at, depth + 1);
    }
    if (!forked) world.blocks[top] = 'minecraft:chorus_flower[age=5]';
  }

  put(Spot.origin);
  branch(Spot.origin, 0);
  return true;
}

bool _fungus(Json feature, TreeWorld world) {
  final Dice dice = world.dice;
  final String stem = stateOf(feature['stem_state']), hat = stateOf(feature['hat_state']), decor = stateOf(feature['decor_state']);
  final bool vines = idOf(hat) == 'minecraft:nether_wart_block', planted = feature['planted'] == true;
  int height = 4 + dice.nextInt(10);
  if (dice.nextInt(12) == 0) height *= 2;
  final bool huge = !planted && dice.nextFloat() < 0.06;

  void weep(Spot at) {
    at = at.by(0, -1, 0);
    if (!world.isAir(at)) return;
    int length = 1 + dice.nextInt(5);
    if (dice.nextInt(7) == 0) length *= 2;
    for (int step = 0; step <= length; step++, at = at.by(0, -1, 0)) {
      if (!world.isAir(at)) continue;
      if (step == length || !world.isAir(at.by(0, -1, 0))) {
        world.blocks[at] = 'minecraft:weeping_vines[age=${23 + dice.nextInt(3)}]';
        return;
      }
      world.blocks[at] = 'minecraft:weeping_vines_plant';
    }
  }

  final int wide = huge ? 1 : 0;
  for (int x = -wide; x <= wide; x++) {
    for (int z = -wide; z <= wide; z++) {
      for (int y = 0; y < height; y++) {
        final Spot at = Spot(x, y, z);
        if (!world.isReplaceable(at)) continue;
        if (!huge || x == 0 || z == 0 || dice.nextFloat() < 0.1) world.blocks[at] = stem;
      }
    }
  }

  final int high = math.min(dice.nextInt(1 + height ~/ 3) + 5, height), low = height - high;
  void block(Spot at, double decorated, double filled, double vined) {
    if (dice.nextFloat() < decorated) {
      world.blocks[at] = decor;
    } else if (dice.nextFloat() < filled) {
      world.blocks[at] = hat;
      if (dice.nextFloat() < vined) weep(at);
    }
  }

  for (int y = low; y <= height; y++) {
    int radius = y < height - dice.nextInt(3) ? 2 : 1;
    if (high > 8 && y < low + 4) radius = 3;
    if (huge) radius++;
    for (int x = -radius; x <= radius; x++) {
      for (int z = -radius; z <= radius; z++) {
        final Spot at = Spot(x, y, z);
        if (!world.isReplaceable(at)) continue;
        final bool sideX = x.abs() == radius, sideZ = z.abs() == radius, inside = !sideX && !sideZ && y != height;
        if (y < low + 3) {
          if (inside) continue;
          if (idOf(world.at(at.by(0, -1, 0))) == idOf(hat)) {
            world.blocks[at] = hat;
          } else if (dice.nextFloat() < 0.15) {
            world.blocks[at] = hat;
            if (vines && dice.nextInt(11) == 0) weep(at);
          }
        } else if (inside) {
          block(at, 0.1, 0.2, vines ? 0.1 : 0);
        } else if (sideX && sideZ) {
          block(at, 0.01, 0.7, vines ? 0.083 : 0);
        } else {
          block(at, 0.0005, 0.98, vines ? 0.07 : 0);
        }
      }
    }
  }
  return true;
}
