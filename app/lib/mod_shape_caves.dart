/// Dripstone, icicles, moss, sculk and magma, built as Minecraft builds them in caves and under water.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

final Map<String, ShapeFeature> caveFeatures = <String, ShapeFeature>{
  'speleothem': _single,
  'pointed_dripstone': (ShapeRun run, Json config, int x, int y, int z) => _single(run, _renamed(config), x, y, z),
  'speleothem_cluster': _cluster,
  'dripstone_cluster': (ShapeRun run, Json config, int x, int y, int z) => _cluster(run, _renamed(config), x, y, z),
  'large_speleothem': _large,
  'large_dripstone': (ShapeRun run, Json config, int x, int y, int z) => _large(run, _renamed(config), x, y, z),
  'lithostitched:large_dripstone': (ShapeRun run, Json config, int x, int y, int z) => _large(run, _renamed(config), x, y, z),
  'underwater_magma': _magma,
  'vegetation_patch': (ShapeRun run, Json config, int x, int y, int z) => _patch(run, config, x, y, z),
  'waterlogged_vegetation_patch': (ShapeRun run, Json config, int x, int y, int z) => _patch(run, config, x, y, z, water: true),
};

/// The settings from the time when only dripstone could grow, under their names of today.
Json _renamed(Json config) => <String, dynamic>{
  'base_block': 'minecraft:dripstone_block',
  'pointed_block': 'minecraft:pointed_dripstone',
  'replaceable_blocks': '#minecraft:dripstone_replaceable_blocks',
  for (final MapEntry<String, dynamic> each in config.entries)
    each.key
            .replaceAll('dripstone_block_layer', 'speleothem_block_layer')
            .replaceAll('dripstone_column', 'speleothem')
            .replaceAll('taller_dripstone', 'taller_speleothem'):
        each.value,
};

/// Dripstone, icicles and what mods make like them.
class _Drip {
  final ShapeRun run;
  final String base, point;
  final Object? replaceable;
  _Drip(this.run, Json config)
    : base = stateText(config['base_block']),
      point = stateText(config['pointed_block'] ?? 'minecraft:pointed_dripstone'),
      replaceable = config['replaceable_blocks'];

  static bool open(String state) => isAir(state) || fluidOf(state) == 'water';

  bool isBase(String state) => idOf(state) == idOf(base) || run.blocks.among(replaceable, state);

  bool lay(int x, int y, int z) {
    if (!run.blocks.among(replaceable, run.at(x, y, z))) return false;
    run.put(x, y, z, base);
    return true;
  }

  void grow(int x, int y, int z, int way, int height, {bool merged = false, bool attached = false}) {
    if (!isBase(run.at(x, y - way, z))) return;
    run.world.side = way;
    for (int left = height; left > 0; left--, y += way) {
      final String thickness = left == 1 ? (merged && run.world.only == 0 ? 'tip_merge' : 'tip') : left == 2 ? 'frustum' : left == height ? 'base' : 'middle';
      final bool wet = fluidOf(run.at(x, y, z)) == 'water';
      run.put(x, y, z, stateOf(idOf(point), <String, String>{
        ...valuesOf(point), 'thickness': thickness, 'vertical_direction': way > 0 ? 'up' : 'down', if (wet) 'waterlogged': 'true',
        if (attached && left == height) 'attached': 'true',
      }));
    }
    run.world.side = 0;
  }
}

bool _single(ShapeRun run, Json config, int x, int y, int z) {
  final _Drip drip = _Drip(run, config);
  final bool above = drip.isBase(run.at(x, y + 1, z)), below = drip.isBase(run.at(x, y - 1, z));
  if (!above && !below) return false;
  final int way = above && (!below || run.random.nextBool()) ? -1 : 1, root = y - way;
  drip.lay(x, root, z);
  bool chance(String key, double usual) => run.unit <= numberOf(config[key], usual);
  Spot random(Spot from) {
    final Spot step = directions.values.elementAt(run.random.nextInt(6));
    return (from.$1 + step.$1, from.$2 + step.$2, from.$3 + step.$3);
  }

  for (final Spot side in sides) {
    if (!chance('chance_of_directional_spread', 0.7)) continue;
    final Spot one = (x + side.$1, root, z + side.$3);
    drip.lay(one.$1, one.$2, one.$3);
    if (!chance('chance_of_spread_radius2', 0.5)) continue;
    final Spot two = random(one);
    drip.lay(two.$1, two.$2, two.$3);
    if (!chance('chance_of_spread_radius3', 0.5)) continue;
    final Spot three = random(two);
    drip.lay(three.$1, three.$2, three.$3);
  }
  final bool tall = run.unit < numberOf(config['chance_of_taller_generation'] ?? config['chance_of_taller_speleothem'], 0.2);
  drip.grow(x, y, z, way, tall && _Drip.open(run.at(x, y + way, z)) ? 2 : 1);
  return true;
}

/// The first block below and above an open place that is not open, or null when it is out of [range].
(int?, int?) _span(ShapeRun run, int x, int y, int z, int range, bool Function(String state) open, bool Function(String state) edge) {
  int? look(int way) {
    int at = y;
    for (int i = 1; i < range && open(run.at(x, at, z)); i++) {
      at += way;
    }
    return edge(run.at(x, at, z)) ? at : null;
  }

  return open(run.at(x, y, z)) ? (look(-1), look(1)) : (null, null);
}

double _mapped(double value, double least, double most, double from, double to) =>
    most == least ? to : from + (to - from) * ((value - least) / (most - least)).clamp(0, 1);

bool _cluster(ShapeRun run, Json config, int x, int y, int z) {
  if (!_Drip.open(run.at(x, y, z))) return false;
  final _Drip drip = _Drip(run, config);
  final Json options = asJson(config['placement_options']) ?? const <String, dynamic>{};
  final String mode = '${options['placement_mode'] ?? 'floor_and_ceiling'}';
  final bool wet = options['allow_water_placement'] != false, attached = options['base_block_transformer'] == 'set_attached';
  bool open(String state) => wet ? _Drip.open(state) : isAir(state);
  final int high = run.roll(config['height']);
  final double wetness = run.number(config['wetness']), density = run.number(config['density']);
  final int wide = run.roll(config['radius']), long = run.roll(config['radius']), range = wholeOf(config['floor_to_ceiling_search_range']);
  final int spread = wholeOf(config['height_deviation']), apart = wholeOf(config['max_stalagmite_stalactite_height_diff']);
  final double atEdge = numberOf(config['chance_of_speleothem_at_max_distance_from_center']);
  final double fromEdge = numberOf(config['max_distance_from_edge_affecting_chance_of_speleothem']);
  final double fromCenter = numberOf(config['max_distance_from_center_affecting_height_bias']);

  bool holdsWater(String state) => run.blocks.among('#minecraft:base_stone_overworld', state) || fluidOf(state) == 'water';
  bool pool(int px, int py, int pz) {
    final String there = run.at(px, py, pz);
    if (fluidOf(there) == 'water' || idOf(there) == idOf(drip.base) || idOf(there) == idOf(drip.point) || fluidOf(run.at(px, py + 1, pz)) == 'water') return false;
    return holdsWater(run.at(px, py - 1, pz)) && sides.every((Spot side) => holdsWater(run.at(px + side.$1, py, pz + side.$3)));
  }

  for (int dx = -wide; dx <= wide; dx++) {
    for (int dz = -long; dz <= long; dz++) {
      final double chance = _mapped(math.min(wide - dx.abs(), long - dz.abs()).toDouble(), 0, fromEdge, atEdge, 1);
      final int px = x + dx, pz = z + dz;
      final (int? under, int? over) = _span(run, px, y, pz, range, open, (String state) => !_Drip.open(state));
      final int? ceiling = mode == 'floor_only' ? null : over;
      int? floor = mode == 'ceiling_only' ? null : under;
      if (ceiling == null && floor == null) continue;
      if (run.unit < wetness && floor != null && pool(px, floor, pz)) {
        run.world.side = 1;
        run.put(px, floor, pz, 'minecraft:water');
        floor--;
      }
      int height(int most) {
        if (run.unit > density) return 0;
        final double mean = _mapped((dx.abs() + dz.abs()).toDouble(), 0, fromCenter, most / 2, 0);
        return (mean + run.random.nextGaussian() * spread).clamp(0, math.max(0, most)).toInt();
      }

      final int most = mode != 'floor_and_ceiling' && under != null && over != null ? math.min(high, over - under - 1) : high;
      int down = 0, up = 0;
      final bool hangs = run.fine < chance;
      if (ceiling != null && hangs && fluidOf(run.at(px, ceiling, pz)) != 'lava') {
        run.world.side = -1;
        for (int left = run.roll(config['speleothem_block_layer_thickness']), at = ceiling; left > 0 && drip.lay(px, at, pz); left--) {
          at++;
        }
        down = height(floor != null && mode == 'floor_and_ceiling' ? math.min(high, ceiling - floor) : most);
      }
      run.world.side = 0;
      final bool stands = run.fine < chance;
      if (floor != null && stands && fluidOf(run.at(px, floor, pz)) != 'lava') {
        run.world.side = 1;
        for (int left = run.roll(config['speleothem_block_layer_thickness']), at = floor; left > 0 && drip.lay(px, at, pz); left--) {
          at--;
        }
        run.world.side = 0;
        up = ceiling == null ? height(most) : math.max(0, down + run.within(-apart, apart));
      }
      if (ceiling != null && floor != null && ceiling - down <= floor + up) {
        final int tip = run.within(math.max(ceiling - down, floor + 1), math.min(floor + up, ceiling - 1) + 1);
        down = ceiling - tip;
        up = tip - 1 - floor;
      }
      int room(int from, int way, int wanted) {
        int free = 0;
        while (free < wanted && open(run.at(px, from + way * free, pz))) {
          free++;
        }
        return free;
      }

      if (ceiling != null) down = room(ceiling - 1, -1, down);
      if (floor != null) up = room(floor + 1, 1, up);
      final bool merged = run.random.nextBool() && down > 0 && up > 0 && ceiling != null && floor != null && down + up == ceiling - floor - 1;
      if (ceiling != null) drip.grow(px, ceiling - 1, pz, -1, down, merged: merged, attached: attached);
      if (floor != null) drip.grow(px, floor + 1, pz, 1, up, merged: merged, attached: attached);
    }
  }
  return true;
}

class _Cone {
  final ShapeRun run;
  final String base;
  final int x, z, way;
  int root, radius;
  final double blunt, scale;
  _Cone(this.run, this.base, this.x, this.root, this.z, this.way, this.radius, Object? bluntness, Object? heightScale)
    : blunt = run.number(bluntness),
      scale = run.number(heightScale);

  int height(double far) {
    const double cutoff = 0.384;
    final double r = math.max(far, blunt) / radius * cutoff;
    final double part = scale * (0.75 * math.pow(r, 4 / 3) - math.pow(r, 2 / 3) - math.log(r) / 3);
    return (math.max(part, 0) / cutoff * radius).toInt();
  }

  bool _open(String state) => _Drip.open(state) || fluidOf(state) == 'lava';

  bool _held((int, int) Function(int y) wind) {
    final (int wx, int wz) = wind(root);
    if (_open(run.at(x + wx, root, z + wz))) return false;
    for (double angle = 0; angle < math.pi * 2; angle += 6 / radius) {
      if (_open(run.at(x + wx + (math.cos(angle) * radius).toInt(), root, z + wz + (math.sin(angle) * radius).toInt()))) return false;
    }
    return true;
  }

  bool settle((int, int) Function(int y) wind) {
    for (; radius > 1; radius ~/= 2) {
      final int before = root;
      for (int left = math.min(10, height(0)); left > 0; left--, root -= way) {
        if (fluidOf(run.at(x, root, z)) == 'lava') return false;
        if (_held(wind)) return true;
      }
      root = before;
    }
    return false;
  }

  void build((int, int) Function(int y) wind) {
    run.world.side = way;
    for (int dx = -radius; dx <= radius; dx++) {
      for (int dz = -radius; dz <= radius; dz++) {
        final double far = math.sqrt(dx * dx + dz * dz);
        if (far > radius) continue;
        int high = height(far);
        if (high <= 0) continue;
        if (run.unit < 0.2) high = (high * (0.8 + run.unit * 0.2)).toInt();
        bool outside = false;
        for (int i = 0, y = root; i < high; i++, y += way) {
          final (int wx, int wz) = wind(y);
          final String there = run.at(x + dx + wx, y, z + dz + wz);
          if (_open(there)) {
            outside = true;
            run.put(x + dx + wx, y, z + dz + wz, base);
          } else if (outside && run.blocks.among('#minecraft:base_stone_overworld', there)) {
            break;
          }
        }
      }
    }
    run.world.side = 0;
  }
}

bool _large(ShapeRun run, Json config, int x, int y, int z) {
  if (!_Drip.open(run.at(x, y, z))) return false;
  final _Drip drip = _Drip(run, config);
  final (int? floor, int? ceiling) = _span(
    run, x, y, z, wholeOf(config['floor_to_ceiling_search_range'], 30), _Drip.open, (String state) => drip.isBase(state) || fluidOf(state) == 'lava',
  );
  if (floor == null || ceiling == null || ceiling - floor - 1 < 4) return false;
  final Spread wide = spreadOf(config['column_radius']);
  final int most = ((ceiling - floor - 1) * numberOf(config['max_column_radius_to_cave_height_ratio'])).toInt().clamp(wide.least, wide.most);
  final int radius = run.within(wide.least, most);
  final Object? scale = config['height_scale'];
  final _Cone hanging = _Cone(run, drip.base, x, ceiling - 1, z, -1, radius, config['stalactite_bluntness'], scale);
  final _Cone standing = _Cone(run, drip.base, x, floor + 1, z, 1, radius, config['stalagmite_bluntness'], scale);
  double windX = 0, windZ = 0;
  if (radius >= wholeOf(config['min_radius_for_wind']) && math.min(hanging.blunt, standing.blunt) >= numberOf(config['min_bluntness_for_wind'])) {
    final double speed = run.number(config['wind_speed']), angle = run.unit * math.pi;
    windX = math.cos(angle) * speed;
    windZ = math.sin(angle) * speed;
  }
  final int farthest = math.max(0, 16 - radius);
  (int, int) wind(int at) => (((y - at) * windX).floor().clamp(-farthest, farthest), ((y - at) * windZ).floor().clamp(-farthest, farthest));
  final bool top = hanging.settle(wind), bottom = standing.settle(wind);
  if (top) hanging.build(wind);
  if (bottom) standing.build(wind);
  return true;
}

bool _magma(ShapeRun run, Json config, int x, int y, int z) {
  bool water(String state) => fluidOf(state) == 'water';
  final (int? floor, int? _) = _span(run, x, y, z, wholeOf(config['floor_search_range']), water, (String state) => !water(state));
  if (floor == null) return false;
  final int far = wholeOf(config['placement_radius_around_floor']);
  final double chance = numberOf(config['placement_probability_per_valid_position']);
  bool any = false;
  for (int dz = -far; dz <= far; dz++) {
    for (int dy = -far; dy <= far; dy++) {
      for (int dx = -far; dx <= far; dx++) {
        final int px = x + dx, py = floor + dy, pz = z + dz;
        if (run.unit >= chance || _Drip.open(run.at(px, py, pz)) || !isFull(run.at(px, py - 1, pz))) continue;
        if (!sides.every((Spot side) => isFull(run.at(px + side.$1, py, pz + side.$3)))) continue;
        run.put(px, py, pz, 'minecraft:magma_block');
        any = true;
      }
    }
  }
  return any;
}

bool _patch(ShapeRun run, Json config, int x, int y, int z, {bool water = false}) {
  final int into = '${config['surface']}' == 'ceiling' ? 1 : -1, range = wholeOf(config['vertical_range']);
  final int wide = run.roll(config['xz_radius']) + 1, long = run.roll(config['xz_radius']) + 1;
  final double edge = numberOf(config['extra_edge_column_chance']), deeper = numberOf(config['extra_bottom_block_chance']);
  final List<Spot> ground = <Spot>[];
  for (int dx = -wide; dx <= wide; dx++) {
    for (int dz = -long; dz <= long; dz++) {
      final bool xEdge = dx.abs() == wide, zEdge = dz.abs() == long;
      if (xEdge && zEdge || (xEdge || zEdge) && (edge == 0 || run.unit > edge)) continue;
      final int px = x + dx, pz = z + dz;
      int at = y;
      for (int i = 0; i < range && isAir(run.at(px, at, pz)); i++) {
        at += into;
      }
      for (int i = 0; i < range && !isAir(run.at(px, at, pz)); i++) {
        at -= into;
      }
      if (!isAir(run.at(px, at, pz)) || !isSturdy(run.at(px, at + into, pz), into < 0 ? 'up' : 'down')) continue;
      final int depth = run.roll(config['depth']) + (deeper > 0 && run.unit < deeper ? 1 : 0);
      bool laid = true;
      for (int i = 0, down = at + into; i < depth; i++) {
        final String there = run.at(px, down, pz);
        final String? state = run.pick(config['ground_state'], px, down, pz);
        if (state == null || idOf(state) == idOf(there)) continue;
        if (!run.blocks.among(config['replaceable'], there)) {
          laid = i != 0;
          break;
        }
        run.put(px, down, pz, state);
        down += into;
      }
      if (laid) ground.add((px, at + into, pz));
    }
  }
  List<Spot> planted = ground;
  if (water) {
    bool open(Spot spot, Spot way) => !isSturdy(run.at(spot.$1 + way.$1, spot.$2 + way.$2, spot.$3 + way.$3), 'up');
    planted = <Spot>[for (final Spot spot in ground) if (![...sides, (0, -1, 0)].any((Spot way) => open(spot, way))) spot];
    for (final (int px, int py, int pz) in planted) {
      run.put(px, py, pz, 'minecraft:water');
    }
  }
  final double chance = numberOf(config['vegetation_chance']);
  for (final (int px, int py, int pz) in planted) {
    if (run.unit >= chance) continue;
    if (!water) {
      run.placed(config['vegetation_feature'], px, py - into, pz);
    } else if (run.placed(config['vegetation_feature'], px, py, pz)) {
      final String plant = run.at(px, py, pz);
      if (run.blocks.has(plant, 'waterlogged')) run.put(px, py, pz, withValue(plant, 'waterlogged', 'true'));
    }
  }
  return ground.isNotEmpty;
}
