/// Columns, single blocks and what spreads from block to block, built as Minecraft builds them.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_bodies.dart' show fill;
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';
import 'nbt.dart' show Nbt;

final Map<String, ShapeFeature> columnFeatures = <String, ShapeFeature>{
  'simple_block': (ShapeRun run, Json config, int x, int y, int z) {
    final String? state = run.pick(config['to_place'], x, y, z);
    if (state == null || !run.survives(state, x, y, z)) return false;
    if (!run.blocks.isDouble(state)) {
      fill(run, x, y, z, state);
    } else {
      if (!isReplaceable(run.at(x, y + 1, z))) return false;
      run.put(x, y, z, withValue(state, 'half', 'lower'));
      run.put(x, y + 1, z, withValue(state, 'half', 'upper'));
    }
    return true;
  },
  'replace_single_block': (ShapeRun run, Json config, int x, int y, int z) {
    for (final Object? each in asList(config['replacements'] ?? config['targets'])) {
      final Json rule = asJson(each) ?? const <String, dynamic>{};
      if (!run.matches(rule['target'], run.at(x, y, z), y)) continue;
      fill(run, x, y, z, stateText(rule['state']));
      break;
    }
    return true;
  },
  'block_column': _column,
  'single_block_pillar': _pillar,
  'basalt_pillar': _basaltPillar,
  'stepped_column_cluster': _steps,
  'basalt_columns': (ShapeRun run, Json config, int x, int y, int z) {
    final bool many = run.unit < 0.9;
    return _steps(run, <String, dynamic>{
      ..._basaltSteps, 'height': config['height'], 'column_reach': config['reach'], 'cluster_reach': many ? 5 : 8, 'column_count': many ? 50 : 15,
    }, x, y, z);
  },
  'random_neighbor_spread': _spread,
  'glowstone_blob': (ShapeRun run, Json config, int x, int y, int z) =>
      const <String>{'minecraft:netherrack', 'minecraft:basalt', 'minecraft:blackstone'}.contains(idOf(run.at(x, y + 1, z))) &&
      isAir(run.at(x, y, z)) &&
      _spread(run, _glowstone, x, y, z),
  'projected_random_patchy_square': _square,
  'disk': _disk,
  'end_spike': _pillars,
  'desert_well': _well,
};

const Json _inAir = <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'};
const String _basalt = 'minecraft:basalt[axis=y]';
const Json _basaltSteps = <String, dynamic>{
  'block': _basalt,
  'can_replace': <String, dynamic>{
    'type': 'minecraft:any_of',
    'predicates': <Json>[_inAir, <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:lava'}],
  },
  'continue_through': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:basalt'},
  'cannot_place_on': '#minecraft:cannot_place_basalt_pillar_on',
};
const Json _glowstone = <String, dynamic>{
  'block': 'minecraft:glowstone',
  'accepted_neighbors': 'minecraft:glowstone',
  'attempts': 1500,
  'can_replace': _inAir,
  'xz_offset': <String, dynamic>{'type': 'minecraft:trapezoid', 'min': -7, 'max': 7, 'plateau': 0},
  'y_offset': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': -11, 'max_inclusive': 0},
};

bool _column(ShapeRun run, Json config, int x, int y, int z) {
  final List<Json> layers = <Json>[for (final Object? each in asList(config['layers'])) ?asJson(each)];
  final List<int> heights = <int>[for (final Json layer in layers) run.roll(layer['height'])];
  final int total = heights.fold(0, (int sum, int each) => sum + each);
  if (total == 0) return false;
  final (int dx, int dy, int dz) = directions['${config['direction']}'.toLowerCase()]!;
  int left = 0;
  for (int i = 0; i < total; i++) {
    if (run.test(config['allowed_placement'], x + dx * (i + 1), y + dy * (i + 1), z + dz * (i + 1))) continue;
    left = total - i;
    break;
  }
  final bool tip = config['prioritize_tip'] == true;
  for (int i = 0; i < heights.length && left > 0; i++) {
    final int at = tip ? i : heights.length - 1 - i, less = math.min(left, heights[at]);
    heights[at] -= less;
    left -= less;
  }
  int done = 0;
  for (int i = 0; i < layers.length; i++) {
    for (int k = 0; k < heights[i]; k++, done++) {
      run.place(layers[i]['provider'], x + dx * done, y + dy * done, z + dz * done);
    }
  }
  return true;
}

bool _pillar(ShapeRun run, Json config, int x, int y, int z) {
  final (int dx, int dy, int dz) = directions['${config['direction']}'.toLowerCase()]!;
  final double go = numberOf(config['chance_to_continue'], 1);
  int far = 0;
  for (; far < 384 && run.test(config['can_replace'], x + dx * far, y + dy * far, z + dz * far) && run.unit < go; far++) {
    run.place(config['block'], x + dx * far, y + dy * far, z + dz * far);
  }
  if (config['cap_feature'] != null) run.placed(config['cap_feature'], x + dx * (far - 1), y + dy * (far - 1), z + dz * (far - 1));
  return true;
}

bool _basaltPillar(ShapeRun run, Json config, int x, int y, int z) {
  if (!isAir(run.at(x, y, z)) || isAir(run.at(x, y + 1, z))) return false;
  final List<bool> open = <bool>[true, true, true, true];
  final int first = y;
  for (; isAir(run.at(x, y, z)) && first - y < 384; y--) {
    run.put(x, y, z, _basalt);
    for (int i = 0; i < 4; i++) {
      open[i] = open[i] && run.random.nextInt(10) != 0;
      if (open[i]) run.put(x + sides[i].$1, y, z + sides[i].$3, _basalt);
    }
  }
  for (final Spot side in sides) {
    if (run.random.nextBool()) run.put(x + side.$1, y + 1, z + side.$3, _basalt);
  }
  for (int dx = -3; dx < 4; dx++) {
    for (int dz = -3; dz < 4; dz++) {
      if (run.random.nextInt(10) >= 10 - dx.abs() * dz.abs()) continue;
      int at = y;
      for (int left = 3; left > 0 && isAir(run.at(x + dx, at - 1, z + dz)); left--) {
        at--;
      }
      if (!isAir(run.at(x + dx, at - 1, z + dz))) run.put(x + dx, at, z + dz, _basalt);
    }
  }
  return true;
}

bool _steps(ShapeRun run, Json config, int x, int y, int z) {
  bool open(int x, int y, int z) => run.test(config['can_replace'], x, y, z);
  bool refused(int x, int y, int z) => run.blocks.among(config['cannot_place_on'], run.at(x, y, z));
  bool stands(int x, int y, int z) => open(x, y, z) && !isAir(run.at(x, y - 1, z)) && !refused(x, y - 1, z);
  int? from(int x, int y, int z, int steps) {
    if (open(x, y, z)) {
      for (; steps > 0; steps--, y--) {
        if (stands(x, y, z)) return y;
      }
      return null;
    }
    for (; steps > 0; steps--, y++) {
      if (refused(x, y, z)) return null;
      if (isAir(run.at(x, y, z))) return y;
    }
    return null;
  }

  if (!stands(x, y, z)) return false;
  final int height = run.roll(config['height']), far = math.min(height, run.roll(config['cluster_reach'])), count = run.roll(config['column_count']);
  bool any = false;
  for (int i = 0; i < count; i++) {
    final int px = run.random.nextInt(far * 2 + 1) - far;
    // The game also draws the height, out of one.
    run.random.nextInt(1);
    final int pz = run.random.nextInt(far * 2 + 1) - far, high = height - px.abs() - pz.abs();
    if (high < 0) continue;
    final int reach = run.roll(config['column_reach']);
    for (int dz = -reach; dz <= reach; dz++) {
      for (int dx = -reach; dx <= reach; dx++) {
        final int cx = x + px + dx, cz = z + pz + dz, away = dx.abs() + dz.abs();
        // The game never looks for the ground of the column in the middle.
        final int? foot = from(cx, y, cz, away);
        if (foot == null) continue;
        int at = foot;
        for (int left = high - away ~/ 2; left >= 0; left--, at++) {
          if (open(cx, at, cz)) {
            run.place(config['block'], cx, at, cz);
            any = true;
          } else if (!run.test(config['continue_through'], cx, at, cz)) {
            break;
          }
        }
      }
    }
  }
  return any;
}

bool _spread(ShapeRun run, Json config, int x, int y, int z) {
  if (!run.place(config['block'], x, y, z)) return false;
  for (int left = run.roll(config['attempts']); left > 0; left--) {
    final int px = x + run.roll(config['xz_offset']), py = y + run.roll(config['y_offset']), pz = z + run.roll(config['xz_offset']);
    if (!run.test(config['can_replace'], px, py, pz)) continue;
    int near = 0;
    for (final Spot way in directions.values) {
      if (run.blocks.among(config['accepted_neighbors'], run.at(px + way.$1, py + way.$2, pz + way.$3))) near++;
    }
    if (near == 1) run.place(config['block'], px, py, pz);
  }
  return true;
}

bool _square(ShapeRun run, Json config, int x, int y, int z) {
  final int size = run.roll(config['size']), bound = size * size + 1, most = wholeOf(config['max_projection_height']);
  for (int dx = -size; dx <= size; dx++) {
    for (int dz = -size; dz <= size; dz++) {
      if (run.random.nextInt(bound) >= bound - dx.abs() * dz.abs()) continue;
      int at = y;
      for (int left = most; run.test(config['project_through'], x + dx, at - 1, z + dz);) {
        at--;
        if (--left <= 0) break;
      }
      run.place(config['block'], x + dx, at, z + dz);
    }
  }
  return true;
}

bool _disk(ShapeRun run, Json config, int x, int y, int z) {
  final int radius = run.roll(config['radius']), half = wholeOf(config['half_height']);
  bool any = false;
  for (int dz = -radius; dz <= radius; dz++) {
    for (int dx = -radius; dx <= radius; dx++) {
      if (dx * dx + dz * dz > radius * radius) continue;
      for (int dy = half; dy >= -half; dy--) {
        if (run.test(config['target'], x + dx, y + dy, z + dz) && run.place(config['state_provider'], x + dx, y + dy, z + dz)) any = true;
      }
    }
  }
  return any;
}

/// The pillars that [config] names. The ten of the game depend on the seed, which only it knows.
List<Json> pillarsOf(Json config) => <Json>[for (final Object? each in asList(config['spikes'])) ?asJson(each)];

bool _pillars(ShapeRun run, Json config, int x, int y, int z) {
  for (final Json pillar in pillarsOf(config)) {
    final int px = x + wholeOf(pillar['centerX'], 0), pz = z + wholeOf(pillar['centerZ'], 0), radius = wholeOf(pillar['radius'], 0);
    final int top = wholeOf(pillar['height'], 0) - run.world.scene.y;
    for (int dx = -radius; dx <= radius; dx++) {
      for (int dz = -radius; dz <= radius; dz++) {
        final bool inside = dx * dx + dz * dz <= radius * radius + 1;
        for (int at = inside ? top : 66 - run.world.scene.y; at <= top + 10; at++) {
          fill(run, px + dx, at, pz + dz, air);
        }
        if (!inside) continue;
        for (int at = math.max(-run.world.scene.y + run.limits.bottom, -256); at < top; at++) {
          run.put(px + dx, at, pz + dz, 'minecraft:obsidian');
        }
      }
    }
    if (pillar['guarded'] == true) {
      for (int i = 0; i < 100; i++) {
        final int dx = i % 5 - 2, dz = i ~/ 5 % 5 - 2, dy = i ~/ 25;
        final bool roof = dy == 3;
        if (dx.abs() != 2 && dz.abs() != 2 && !roof) continue;
        final bool onX = dx.abs() == 2 || roof, onZ = dz.abs() == 2 || roof;
        run.put(
          px + dx, top + dy, pz + dz,
          'minecraft:iron_bars[east=${onZ && dx != 2},north=${onX && dz != -2},south=${onX && dz != 2},west=${onZ && dx != -2}]',
        );
      }
    }
    run.put(px, top, pz, 'minecraft:bedrock');
    run.put(px, top + 1, pz, 'minecraft:fire');
    run.notes.add('Leaves out the crystals');
  }
  return pillarsOf(config).isNotEmpty;
}

bool _well(ShapeRun run, Json config, int x, int y, int z) {
  const String stone = 'minecraft:sandstone', slab = 'minecraft:sandstone_slab', water = 'minecraft:water', sand = 'minecraft:sand';
  y++;
  while (isAir(run.at(x, y, z)) && y > -64) {
    y--;
  }
  if (idOf(run.at(x, y, z)) != sand) return false;
  for (int i = 0; i < 75; i++) {
    run.put(x + i % 5 - 2, y - 2 + i ~/ 25, z + i ~/ 5 % 5 - 2, stone);
  }
  final List<Spot> cross = <Spot>[(0, 0, 0), ...sides];
  for (final (int dx, int _, int dz) in cross) {
    run.put(x + dx, y, z + dz, water);
    run.put(x + dx, y - 1, z + dz, sand);
  }
  for (int i = 0; i < 25; i++) {
    final int dx = i % 5 - 2, dz = i ~/ 5 - 2;
    if (dx.abs() == 2 || dz.abs() == 2) run.put(x + dx, y + 1, z + dz, dx == 0 || dz == 0 ? slab : stone);
    if (dx.abs() < 2 && dz.abs() < 2) run.put(x + dx, y + 4, z + dz, dx == 0 && dz == 0 ? stone : slab);
    if (dx.abs() != 1 || dz.abs() != 1) continue;
    for (int up = 1; up <= 3; up++) {
      run.put(x + dx, y + up, z + dz, stone);
    }
  }
  for (final int down in const <int>[1, 2]) {
    final (int dx, int _, int dz) = cross[run.random.nextInt(5)];
    run.world.putTile(x + dx, y - down, z + dz, 'minecraft:suspicious_sand', <String, Nbt>{'LootTable': Nbt.text('minecraft:archaeology/desert_well')});
  }
  return true;
}
