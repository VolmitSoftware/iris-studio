/// Boulders, piles, lakes, blobs and other bodies, built as Minecraft builds them.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_random.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';
import 'nbt.dart' show Nbt;

final Map<String, ShapeFeature> bodyFeatures = <String, ShapeFeature>{
  'block_blob': _boulder,
  'forest_rock': _boulder,
  'block_pile': _pile,
  'blue_ice': _blueIce,
  'delta_feature': _delta,
  'end_island': _island,
  'lake': _lake,
  'netherrack_replace_blobs': _blob,
  'monster_room': _dungeon,
  'geode': _geode,
  'void_start_platform': (ShapeRun run, Json config, int x, int y, int z) {
    for (int i = 0; i < 33 * 33; i++) {
      run.put(x + i % 33 - 16, y, z + i ~/ 33 - 16, i == 16 * 34 ? 'minecraft:cobblestone' : 'minecraft:stone');
    }
    return true;
  },
};

const Json solidGround = <String, dynamic>{
  'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:forest_rock_can_place_on',
};

/// Leaves air where rock was, also in a cave.
void fill(ShapeRun run, int x, int y, int z, String state) => isAir(state) ? run.world.carve(x, y, z) : run.put(x, y, z, state);

bool _boulder(ShapeRun run, Json config, int x, int y, int z) {
  final Object? ground = config['can_place_on'] ?? solidGround;
  final String state = stateText(config['state']);
  int drop = 0;
  while (!run.test(ground, x, y - 1, z)) {
    y--;
    if (++drop > 64) return false;
  }
  for (int i = 0; i < 3; i++) {
    final int wide = run.random.nextInt(2), high = run.random.nextInt(2), long = run.random.nextInt(2);
    final double far = (wide + high + long) * 0.333 + 0.5;
    for (int dx = -wide; dx <= wide; dx++) {
      for (int dy = -high; dy <= high; dy++) {
        for (int dz = -long; dz <= long; dz++) {
          if (dx * dx + dy * dy + dz * dz <= far * far) run.put(x + dx, y + dy, z + dz, state);
        }
      }
    }
    x += run.random.nextInt(2) - 1;
    y -= run.random.nextInt(2);
    z += run.random.nextInt(2) - 1;
  }
  return true;
}

bool _pile(ShapeRun run, Json config, int x, int y, int z) {
  final int wide = 2 + run.random.nextInt(2), long = 2 + run.random.nextInt(2);
  for (int dz = -long; dz <= long; dz++) {
    for (int dy = 0; dy <= 1; dy++) {
      for (int dx = -wide; dx <= wide; dx++) {
        if (dx * dx + dz * dz > run.unit * 10 - run.unit * 6 && run.unit >= 0.031) continue;
        final String below = run.at(x + dx, y + dy - 1, z + dz);
        if (!isAir(run.at(x + dx, y + dy, z + dz)) || !isSturdy(below, 'up')) continue;
        run.place(config['state_provider'], x + dx, y + dy, z + dz);
      }
    }
  }
  return true;
}

bool _blueIce(ShapeRun run, Json config, int x, int y, int z) {
  const String blue = 'minecraft:blue_ice', packed = 'minecraft:packed_ice';
  if (fluidOf(run.at(x, y, z)) != 'water' && fluidOf(run.at(x, y - 1, z)) != 'water') return false;
  bool beside(int x, int y, int z, String id, {bool below = true}) => directions.values.any(
    (Spot way) => (below || way.$2 >= 0) && idOf(run.at(x + way.$1, y + way.$2, z + way.$3)) == id,
  );
  if (!beside(x, y, z, packed, below: false)) return false;
  run.put(x, y, z, blue);
  for (int i = 0; i < 200; i++) {
    final int dy = run.random.nextInt(5) - run.random.nextInt(6), far = 3 + (dy < 2 ? dy ~/ 2 : 0);
    if (far < 1) continue;
    final int px = x + run.random.nextInt(far) - run.random.nextInt(far), pz = z + run.random.nextInt(far) - run.random.nextInt(far);
    final String there = run.at(px, y + dy, pz);
    final bool free = isAir(there) || fluidOf(there) == 'water' || idOf(there) == packed || idOf(there) == 'minecraft:ice';
    if (free && beside(px, y + dy, pz, blue)) run.put(px, y + dy, pz, blue);
  }
  return true;
}

/// The places around the middle in the order of the game, with the nearest first.
Iterable<Spot> _nearest(int wide, int high, int long) sync* {
  for (int far = 0; far <= math.max(wide, math.max(high, long)); far++) {
    for (int dx = -math.min(wide, far); dx <= math.min(wide, far); dx++) {
      final int up = math.min(high, far - dx.abs());
      for (int dy = -up; dy <= up; dy++) {
        final int dz = far - dx.abs() - dy.abs();
        if (dz > long) continue;
        yield (dx, dy, dz);
        if (dz != 0) yield (dx, dy, -dz);
      }
    }
  }
}

const Set<String> _kept = <String>{
  'minecraft:bedrock', 'minecraft:nether_bricks', 'minecraft:nether_brick_fence', 'minecraft:nether_brick_stairs', 'minecraft:nether_wart', 'minecraft:chest',
  'minecraft:spawner',
};

bool _delta(ShapeRun run, Json config, int x, int y, int z) {
  final String contents = stateText(config['contents']), rim = stateText(config['rim']);
  bool clear(int x, int y, int z) {
    final String id = idOf(run.at(x, y, z));
    return id != idOf(contents) &&
        !_kept.contains(id) &&
        directions.values.every((Spot way) => isAir(run.at(x + way.$1, y + way.$2, z + way.$3)) == (way.$2 == 1));
  }

  // The game begins above the ground and fills the terraces that are one block higher.
  if (isAir(run.at(x, y, z))) y--;
  final bool some = run.fine < 0.9;
  final int rimX = some ? run.roll(config['rim_size']) : 0, rimZ = some ? run.roll(config['rim_size']) : 0;
  bool any = false;
  for (final (int dx, int _, int dz) in _nearest(run.roll(config['size']), 0, run.roll(config['size']))) {
    if (!clear(x + dx, y, z + dz)) continue;
    if (rimX != 0 && rimZ != 0) {
      any = true;
      run.put(x + dx, y, z + dz, rim);
    }
    if (clear(x + dx + rimX, y, z + dz + rimZ)) {
      any = true;
      run.put(x + dx + rimX, y, z + dz + rimZ, contents);
    }
  }
  return any;
}

bool _island(ShapeRun run, Json config, int x, int y, int z) {
  double size = run.random.nextInt(3) + 4;
  for (int dy = 0; size > 0.5; dy--) {
    for (int dx = (-size).floor(); dx <= size.ceil(); dx++) {
      for (int dz = (-size).floor(); dz <= size.ceil(); dz++) {
        if (dx * dx + dz * dz <= (size + 1) * (size + 1)) run.put(x + dx, y + dy, z + dz, 'minecraft:end_stone');
      }
    }
    size -= run.random.nextInt(2) + 0.5;
  }
  return true;
}

bool _lake(ShapeRun run, Json config, int x, int y, int z) {
  x -= 8;
  y -= 4;
  z -= 8;
  final Set<Spot> hole = <Spot>{};
  for (int i = run.random.nextInt(4) + 4; i > 0; i--) {
    final double xr = run.fine * 6 + 3, yr = run.fine * 4 + 2, zr = run.fine * 6 + 3;
    final double xp = run.fine * (16 - xr - 2) + 1 + xr / 2, yp = run.fine * (8 - yr - 4) + 2 + yr / 2, zp = run.fine * (16 - zr - 2) + 1 + zr / 2;
    for (int dx = 1; dx < 15; dx++) {
      for (int dz = 1; dz < 15; dz++) {
        for (int dy = 1; dy < 7; dy++) {
          final double xd = (dx - xp) / (xr / 2), yd = (dy - yp) / (yr / 2), zd = (dz - zp) / (zr / 2);
          if (xd * xd + yd * yd + zd * zd < 1) hole.add((dx, dy, dz));
        }
      }
    }
  }
  final List<Spot> wall = <Spot>[
    for (int dx = 0; dx < 16; dx++)
      for (int dz = 0; dz < 16; dz++)
        for (int dy = 0; dy < 8; dy++)
          if (!hole.contains((dx, dy, dz)) && directions.values.any((Spot way) => hole.contains((dx + way.$1, dy + way.$2, dz + way.$3)))) (dx, dy, dz),
  ];
  final String fluid = run.pick(config['fluid'], x, y, z) ?? air;
  for (final (int dx, int dy, int dz) in wall) {
    final String there = run.at(x + dx, y + dy, z + dz);
    if (dy >= 4 && isFluid(there) || dy < 4 && !isSolid(there) && idOf(there) != idOf(fluid)) return false;
    if (!run.test(config['can_place_feature'], x + dx, y + dy, z + dz)) return false;
  }
  for (final (int dx, int dy, int dz) in hole) {
    if (run.test(config['can_replace_with_air_or_fluid'], x + dx, y + dy, z + dz)) fill(run, x + dx, y + dy, z + dz, dy >= 4 ? air : fluid);
  }
  final String barrier = run.pick(config['barrier'], x, y, z) ?? air;
  if (isAir(barrier)) return true;
  for (final (int dx, int dy, int dz) in wall) {
    if (dy >= 4 && run.random.nextInt(2) == 0) continue;
    if (isSolid(run.at(x + dx, y + dy, z + dz)) && run.test(config['can_replace_with_barrier'], x + dx, y + dy, z + dz)) {
      run.put(x + dx, y + dy, z + dz, barrier);
    }
  }
  return true;
}

bool _blob(ShapeRun run, Json config, int x, int y, int z) {
  final String target = idOf(stateText(config['target'])), state = stateText(config['state']);
  int drop = 0;
  while (idOf(run.at(x, y, z)) != target) {
    y--;
    if (++drop > 128) return false;
  }
  bool any = false;
  for (final (int dx, int dy, int dz) in _nearest(run.roll(config['radius']), run.roll(config['radius']), run.roll(config['radius']))) {
    if (idOf(run.at(x + dx, y + dy, z + dz)) != target) continue;
    fill(run, x + dx, y + dy, z + dz, state);
    any = true;
  }
  return any;
}

bool _dungeon(ShapeRun run, Json config, int x, int y, int z) {
  final int wide = run.random.nextInt(2) + 2, long = run.random.nextInt(2) + 2;
  int holes = 0;
  for (int dx = -wide - 1; dx <= wide + 1; dx++) {
    for (int dz = -long - 1; dz <= long + 1; dz++) {
      if (!isSolid(run.at(x + dx, y - 1, z + dz)) || !isSolid(run.at(x + dx, y + 4, z + dz))) return false;
      if ((dx.abs() > wide || dz.abs() > long) && isAir(run.at(x + dx, y, z + dz)) && isAir(run.at(x + dx, y + 1, z + dz))) holes++;
    }
  }
  if (holes < 1 || holes > 5) return false;
  for (int dx = -wide - 1; dx <= wide + 1; dx++) {
    for (int dy = 3; dy >= -1; dy--) {
      for (int dz = -long - 1; dz <= long + 1; dz++) {
        final bool wall = dx.abs() > wide || dz.abs() > long || dy < 0;
        if (!wall || !isSolid(run.at(x + dx, y + dy - 1, z + dz))) {
          fill(run, x + dx, y + dy, z + dz, air);
        } else if (isSolid(run.at(x + dx, y + dy, z + dz))) {
          final bool mossy = dy < 0 && run.random.nextInt(4) != 0;
          run.put(x + dx, y + dy, z + dz, mossy ? 'minecraft:mossy_cobblestone' : 'minecraft:cobblestone');
        } else {
          // The way in, which the cave left open.
          run.world.carve(x + dx, y + dy, z + dz);
        }
      }
    }
  }
  for (int chest = 0; chest < 2; chest++) {
    for (int i = 0; i < 3; i++) {
      final int px = x + run.random.nextInt(wide * 2 + 1) - wide, pz = z + run.random.nextInt(long * 2 + 1) - long;
      if (!isAir(run.at(px, y, pz))) continue;
      final List<String> walls = <String>[
        for (final String way in const <String>['north', 'south', 'west', 'east'])
          if (isSolid(run.at(px + directions[way]!.$1, y, pz + directions[way]!.$3))) way,
      ];
      if (walls.length != 1) continue;
      // Beside another chest it keeps the direction of a new one.
      final Spot next = directions[walls.single]!;
      final String facing = idOf(run.at(px + next.$1, y, pz + next.$3)) == 'minecraft:chest' ? 'north' : opposite(walls.single);
      run.world.putTile(px, y, pz, 'minecraft:chest[facing=$facing]', <String, Nbt>{'LootTable': Nbt.text('minecraft:chests/simple_dungeon')});
      break;
    }
  }
  final String mob = const <String>['skeleton', 'zombie', 'zombie', 'spider'][run.random.nextInt(4)];
  run.world.putTile(x, y, z, 'minecraft:spawner', <String, Nbt>{
    'SpawnData': Nbt.compound(<String, Nbt>{'entity': Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:$mob')})}),
  });
  return true;
}

final Json _geodeNoise = <String, dynamic>{
  'firstOctave': -4, 'amplitudes': <double>[1],
};

bool _geode(ShapeRun run, Json config, int x, int y, int z) {
  final Json blocks = asJson(config['blocks'])!;
  final Json layers = asJson(config['layers']) ?? const <String, dynamic>{}, crack = asJson(config['crack']) ?? const <String, dynamic>{};
  final Object wall = config['outer_wall_distance'] ?? const <String, dynamic>{'type': 'uniform', 'min_inclusive': 4, 'max_inclusive': 5};
  final int count = run.roll(config['distribution_points'] ?? const <String, dynamic>{'type': 'uniform', 'min_inclusive': 3, 'max_inclusive': 4});
  final ShapeNoise noise = run.noise(_geodeNoise, 0);
  final double more = count / math.max(1, spreadOf(wall).most);
  double edge(num distance) => 1 / math.sqrt(distance);
  final double filling = edge(numberOf(layers['filling'], 1.7)), inner = edge(numberOf(layers['inner_layer'], 2.2) + more);
  final double middle = edge(numberOf(layers['middle_layer'], 3.2) + more), outer = edge(numberOf(layers['outer_layer'], 4.2) + more);
  final double crackSize = edge(numberOf(crack['base_crack_size'], 2) + run.fine / 2 + (count > 3 ? more : 0));
  final double crackOffset = numberOf(crack['crack_point_offset'], 2);
  final bool cracked = run.unit < numberOf(crack['generate_crack_chance'], 1);
  final List<(Spot, int)> points = <(Spot, int)>[
    for (int i = 0; i < count; i++)
      ((x + run.roll(wall), y + run.roll(wall), z + run.roll(wall)),
          run.roll(config['point_offset'] ?? const <String, dynamic>{'type': 'uniform', 'min_inclusive': 1, 'max_inclusive': 2})),
  ];
  int invalid = 0;
  for (final ((int px, int py, int pz), int _) in points) {
    final String there = run.at(px, py, pz);
    if (isAir(there) || run.blocks.among(blocks['invalid_blocks'], there)) invalid++;
  }
  if (invalid > wholeOf(config['invalid_blocks_threshold'], 1)) return false;
  final int side = cracked ? run.random.nextInt(4) : 0, far = count * 2 + 1;
  final List<Spot> cracks = <Spot>[
    if (cracked)
      for (final int up in const <int>[7, 5, 1]) (x + (side == 0 || side == 2 ? far : 0), y + up, z + (side == 1 || side == 2 ? far : 0)),
  ];
  double near(Spot from, Spot to, num offset) =>
      1 / math.sqrt(math.pow(from.$1 - to.$1, 2) + math.pow(from.$2 - to.$2, 2) + math.pow(from.$3 - to.$3, 2) + offset);
  final Object? kept = blocks['cannot_replace'];
  void put(int x, int y, int z, Object? provider) {
    if (run.blocks.among(kept, run.at(x, y, z))) return;
    final String? state = run.pick(provider, x, y, z);
    if (state != null) fill(run, x, y, z, state);
  }

  final double alternate = numberOf(config['use_alternate_layer0_chance'], 0), growing = numberOf(config['use_potential_placements_chance'], 0.35);
  final bool onlyAlternate = config['placements_require_layer0_alternate'] != false;
  final double rough = numberOf(config['noise_multiplier'], 0.05);
  final int least = wholeOf(config['min_gen_offset'], -16), most = wholeOf(config['max_gen_offset'], 16);
  final List<Spot> buds = <Spot>[];
  for (int dz = least; dz <= most; dz++) {
    for (int dy = least; dy <= most; dy++) {
      for (int dx = least; dx <= most; dx++) {
        final Spot here = (x + dx, y + dy, z + dz);
        final double bend = noise.sample((run.world.scene.x + here.$1).toDouble(), (run.world.scene.y + here.$2).toDouble(), (run.world.scene.z + here.$3).toDouble()) * rough;
        final double shell = points.fold(0, (double sum, (Spot, int) point) => sum + near(here, point.$1, point.$2) + bend);
        if (shell < outer) continue;
        if (shell >= filling) {
          put(here.$1, here.$2, here.$3, blocks['filling_provider']);
        } else if (cracked && cracks.fold(0.0, (double sum, Spot point) => sum + near(here, point, crackOffset) + bend) >= crackSize) {
          put(here.$1, here.$2, here.$3, air);
        } else if (shell >= inner) {
          final bool other = run.unit < alternate;
          put(here.$1, here.$2, here.$3, blocks[other ? 'alternate_inner_layer_provider' : 'inner_layer_provider']);
          if ((!onlyAlternate || other) && run.unit < growing) buds.add(here);
        } else {
          put(here.$1, here.$2, here.$3, blocks[shell >= middle ? 'middle_layer_provider' : 'outer_layer_provider']);
        }
      }
    }
  }
  final List<Object?> placements = asList(blocks['inner_placements']);
  if (placements.isEmpty) return true;
  for (final (int bx, int by, int bz) in buds) {
    String state = stateText(placements[run.random.nextInt(placements.length)]);
    for (final MapEntry<String, Spot> way in directions.entries) {
      if (run.blocks.has(state, 'facing')) state = withValue(state, 'facing', way.key);
      final Spot at = (bx + way.value.$1, by + way.value.$2, bz + way.value.$3);
      final String there = run.at(at.$1, at.$2, at.$3);
      if (!isAir(there) && fluidOf(there) != 'water') continue;
      if (fluidOf(there) == 'water' && run.blocks.has(state, 'waterlogged')) state = withValue(state, 'waterlogged', 'true');
      if (!run.blocks.among(kept, there)) run.put(at.$1, at.$2, at.$3, state);
      break;
    }
  }
  return true;
}
