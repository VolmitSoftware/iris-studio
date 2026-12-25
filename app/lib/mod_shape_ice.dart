/// Icebergs and spikes of ice, built as Minecraft builds them.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';

final Map<String, ShapeFeature> iceFeatures = <String, ShapeFeature>{
  'iceberg': (ShapeRun run, Json config, int x, int y, int z) => _Iceberg(run, stateText(config['state']), x, y, z).build(),
  'spike': _spike,
  'ice_spike': (ShapeRun run, Json config, int x, int y, int z) => _spike(run, _iceSpike, x, y, z),
};

const Json _iceSpike = <String, dynamic>{
  'state': 'minecraft:packed_ice',
  'can_place_on': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:snow_block'},
  'can_replace': <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:ice_spike_replaceable'},
};

class _Iceberg {
  static const Set<String> _ice = <String>{'minecraft:packed_ice', 'minecraft:snow_block', 'minecraft:blue_ice'};
  final ShapeRun run;
  final String state;
  final int x, y, z;
  late final bool long = run.fine > 0.7;
  final double angle;
  final int longest, narrow;
  final bool snowy;
  _Iceberg(this.run, this.state, this.x, this.y, this.z)
    : snowy = run.fine > 0.7,
      angle = run.fine * 2 * math.pi,
      longest = 11 - run.random.nextInt(5),
      narrow = 3 + run.random.nextInt(3);

  bool _isIce(String state) => _ice.contains(idOf(state));

  bool build() {
    final int Function(int max) roll = run.random.nextInt;
    int above = long ? roll(6) + 6 : roll(15) + 3;
    if (!long && run.fine > 0.9) above += roll(19) + 7;
    final int under = math.min(above + roll(11), 18), width = math.min(above + roll(7) - roll(5), 11);
    final int a = long ? longest : 11;
    for (int dx = -a; dx < a; dx++) {
      for (int dz = -a; dz < a; dz++) {
        for (int up = 0; up < above; up++) {
          final int radius = long ? ((1 - up * up / above) * width / 2).ceil() : _round(up, above, width);
          if (long || dx < radius) _place(above, dx, up, dz, radius, a);
        }
      }
    }
    _smooth(width, above);
    for (int dx = -a; dx < a; dx++) {
      for (int dz = -a; dz < a; dz++) {
        for (int up = -1; up > -under; up--) {
          final int wide = long ? (a * (1 - up * up / (under * 8))).ceil() : a, radius = _steep(-up, under, width);
          if (dx < radius) _place(under, dx, up, dz, radius, wide);
        }
      }
    }
    if (long ? run.fine > 0.1 : run.fine > 0.7) _cutOut(width, above);
    return true;
  }

  int _round(int up, int height, int width) {
    final double bend = 3.5 - run.unit;
    double scale = (1 - up * up / (height * bend)) * width;
    if (height > 15 + run.random.nextInt(5)) scale = (1 - (up < 3 + run.random.nextInt(6) ? up ~/ 2 : up) / (height * bend * 0.4)) * width;
    return (scale / 2).ceil();
  }

  int _steep(int down, int height, int width) => ((1 - down / (height * (1 + run.unit / 2))) * width / 2).ceil();

  double _ellipse(int dx, int dz, int ox, int oz, int a, int c, double angle) {
    final int px = dx - ox, pz = dz - oz;
    return math.pow((px * math.cos(angle) - pz * math.sin(angle)) / a, 2) + math.pow((px * math.sin(angle) + pz * math.cos(angle)) / c, 2) - 1.0;
  }

  void _place(int height, int dx, int up, int dz, int radius, int a) {
    final double far;
    if (long) {
      far = _ellipse(dx, dz, 0, 0, a, narrow - (up > 0 && height - up <= 3 ? 4 - (height - up) : 0), angle);
    } else {
      far = 10 * run.unit.clamp(0.2, 0.8) / radius + dx * dx + dz * dz - radius * radius;
    }
    if (!(far < 0)) return;
    if (far > (long ? -0.5 : -6 - run.random.nextInt(3)) && run.fine > 0.9) return;
    final String there = run.at(x + dx, y + up, z + dz);
    final bool water = fluidOf(there) == 'water';
    if (!isAir(there) && !water && idOf(there) != 'minecraft:snow_block' && idOf(there) != 'minecraft:ice') return;
    final bool even = !long || run.fine > 0.05;
    final bool snow = snowy && !water && height - up <= run.random.nextInt(math.max(1, height ~/ (long ? 3 : 2))) + height * 0.6 && even;
    run.put(x + dx, y + up, z + dz, snow ? 'minecraft:snow_block' : state);
  }

  void _smooth(int width, int height) {
    final int a = long ? longest : width ~/ 2;
    for (int px = x - a; px <= x + a; px++) {
      for (int pz = z - a; pz <= z + a; pz++) {
        for (int py = y; py <= y + height; py++) {
          if (!_isIce(run.at(px, py, pz))) continue;
          if (isAir(run.at(px, py - 1, pz))) {
            run.put(px, py, pz, air);
            run.put(px, py + 1, pz, air);
          } else if (sides.where((Spot side) => !_isIce(run.at(px + side.$1, py, pz + side.$3))).length >= 3) {
            run.put(px, py, pz, air);
          }
        }
      }
    }
  }

  void _cutOut(int width, int height) {
    final int Function(int max) roll = run.random.nextInt;
    final int signX = run.random.nextBool() ? -1 : 1, signZ = run.random.nextBool() ? -1 : 1;
    int offset() {
      final int near = roll(math.max(width ~/ 2 - 2, 1));
      return run.random.nextBool() ? width ~/ 2 + 1 - roll(math.max(width - width ~/ 2 - 1, 1)) : near;
    }

    int ox = offset(), oz = offset();
    if (long) ox = oz = roll(math.max(longest - 5, 1));
    final double across = long ? angle + math.pi / 2 : run.fine * 2 * math.pi;
    void cut(int radius, int up) {
      final int a = radius + 1 + longest ~/ 3, c = math.min(radius - 3, 3) + narrow ~/ 2 - 1;
      for (int dx = -a; dx < a; dx++) {
        for (int dz = -a; dz < a; dz++) {
          if (_ellipse(dx, dz, signX * ox, signZ * oz, a, c, across) < 0 && _isIce(run.at(x + dx, y + up, z + dz))) {
            run.put(x + dx, y + up, z + dz, up < 0 ? 'minecraft:water' : air);
          }
        }
      }
    }

    for (int up = 0; up < height - 3; up++) {
      cut(_round(up, height, width), up);
    }
    for (int up = -1; up > -height + roll(5); up--) {
      cut(_steep(-up, height, width), up);
    }
  }
}

bool _spike(ShapeRun run, Json config, int x, int y, int z) {
  final String state = stateText(config['state']);
  bool open(int x, int y, int z) => isAir(run.at(x, y, z)) || run.test(config['can_replace'], x, y, z);
  int drop = 0;
  while (isAir(run.at(x, y, z))) {
    y--;
    if (++drop > 64) return false;
  }
  if (!run.test(config['can_place_on'], x, y, z)) return false;
  y += run.random.nextInt(4);
  final int height = run.random.nextInt(4) + 7, width = height ~/ 4 + run.random.nextInt(2);
  if (width > 1 && run.random.nextInt(60) == 0) y += 10 + run.random.nextInt(30);
  for (int up = 0; up < height; up++) {
    final double scale = (1 - up / height) * width;
    final int wide = scale.ceil();
    for (int dx = -wide; dx <= wide; dx++) {
      for (int dz = -wide; dz <= wide; dz++) {
        final double px = dx.abs() - 0.25, pz = dz.abs() - 0.25;
        if ((dx != 0 || dz != 0) && px * px + pz * pz > scale * scale) continue;
        if ((dx.abs() == wide || dz.abs() == wide) && run.unit > 0.75) continue;
        if (open(x + dx, y + up, z + dz)) run.put(x + dx, y + up, z + dz, state);
        if (up != 0 && wide > 1 && open(x + dx, y - up, z + dz)) run.put(x + dx, y - up, z + dz, state);
      }
    }
  }
  final int foot = (width - 1).clamp(0, 1);
  for (int dx = -foot; dx <= foot; dx++) {
    for (int dz = -foot; dz <= foot; dz++) {
      int at = y - 1, left = dx.abs() == 1 && dz.abs() == 1 ? run.random.nextInt(5) : 50;
      while (at + run.world.scene.y > 50 && (open(x + dx, at, z + dz) || run.at(x + dx, at, z + dz) == state)) {
        run.put(x + dx, at, z + dz, state);
        at--;
        if (--left <= 0) {
          at -= run.random.nextInt(5) + 1;
          left = run.random.nextInt(5);
        }
      }
    }
  }
  return true;
}
