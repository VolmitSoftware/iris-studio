/// The blobs of ores that lie in a shape, built as Minecraft builds them.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

const Map<String, ShapeFeature> oreFeatures = <String, ShapeFeature>{'ore': _ore, 'scattered_ore': _scattered};

final Float32List _single = Float32List(1);

/// [value] with the precision that the game has here. One block in thousands goes by it.
double _float(double value) {
  _single[0] = value;
  return _single[0];
}

final double _pi = _float(math.pi);

/// The sine out of the table of the game, for angles from 0 on.
double _sine(double angle) => _float(math.sin((angle * 10430.378350470453 + 0.5).floor() / 10430.378350470453));

typedef _Ball = ({double x, double y, double z, double radius});

bool _ore(ShapeRun run, Json config, int x, int y, int z) {
  final int size = wholeOf(config['size']).clamp(0, 64);
  final double angle = _float(run.unit * _pi), spread = size / 8;
  final int far = spread.ceil(), most = ((size / 16 * 2 + 1) / 2).ceil(), wide = 2 * (far + most), left = x - far - most, back = z - far - most;
  final double dx = math.sin(angle) * spread, dz = math.cos(angle) * spread;
  final int from = y + run.random.nextInt(3) - 2, to = y + run.random.nextInt(3) - 2;
  bool isLand(int px, int pz) => run.world.height(px, pz, ShapeRules.counting('OCEAN_FLOOR_WG')) >= y - 2 - most;
  if (!<int>[for (int i = 0; i < wide * wide; i++) i].any((int i) => isLand(left + i % wide, back + i ~/ wide))) return false;
  final List<_Ball?> balls = <_Ball?>[
    for (int i = 0; i < size; i++)
      if (_float(i / size) case final double way)
        (
          x: x + dx + way * (x - dx - (x + dx)), y: from + way * (to - from), z: z + dz + way * (z - dz - (z + dz)),
          radius: ((_sine(_float(_pi * way)) + 1) * (run.fine * size / 16) + 1) / 2,
        ),
  ];
  _dropHidden(balls, math.sqrt(4 * dx * dx + (to - from) * (to - from) + 4 * dz * dz) / size);

  /// The lowest and the highest block of each column.
  final Map<(int, int), (int, int)> columns = <(int, int), (int, int)>{};
  for (final _Ball ball in balls.nonNulls) {
    int start(double at, int least) => math.max((at - ball.radius).floor(), least);
    int end(double at, int first, int least) => (at + ball.radius).floor().clamp(first, math.max(first, least + wide - 1));
    final int px = start(ball.x, left), pz = start(ball.z, back);
    for (int bx = px; bx <= end(ball.x, px, left); bx++) {
      for (int bz = pz; bz <= end(ball.z, pz, back); bz++) {
        final double rest = ball.radius * ball.radius - math.pow(bx + 0.5 - ball.x, 2) - math.pow(bz + 0.5 - ball.z, 2);
        if (rest <= 0) continue;
        final int low = (ball.y - 0.5 - math.sqrt(rest)).floor() + 1, high = (ball.y - 0.5 + math.sqrt(rest)).ceil() - 1;
        if (low > high) continue;
        final (int, int) now = columns[(bx, bz)] ?? (low, high);
        columns[(bx, bz)] = (math.min(now.$1, low), math.max(now.$2, high));
      }
    }
  }
  final List<(int, int)> order = columns.keys.toList()..sort(((int, int) a, (int, int) b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  bool any = false;
  for (final (int px, int pz) in order) {
    final (int low, int high) = columns[(px, pz)]!;
    for (int py = low; py <= high; py++) {
      any = _replace(run, config, px, py, pz) || any;
    }
  }
  return any;
}

/// Puts the first block here that may take the place of what is here.
bool _replace(ShapeRun run, Json config, int x, int y, int z) {
  final double discard = numberOf(config['discard_chance_on_air_exposure'], 0).toDouble();
  bool inAir() => directions.values.any((Spot way) => isAir(run.at(x + way.$1, y + way.$2, z + way.$3)));
  final String there = run.at(x, y, z);
  for (final Object? each in asList(config['targets'])) {
    final Json rule = asJson(each) ?? const <String, dynamic>{};
    if (!run.matches(rule['target'], there, y)) continue;
    final bool stays = discard <= 0 || discard < 1 && run.unit >= discard || !inAir();
    if (stays) run.put(x, y, z, stateText(rule['state']));
    return stays;
  }
  return false;
}

bool _scattered(ShapeRun run, Json config, int x, int y, int z) {
  final int count = run.random.nextInt(wholeOf(config['size']).clamp(0, 64) + 1);
  for (int i = 0; i < count; i++) {
    int aside() => (_float(run.unit - run.unit) * math.min(i, 7) + 0.5).floor();
    final int dx = aside(), dy = aside(), dz = aside();
    _replace(run, config, x + dx, y + dy, z + dz);
  }
  return true;
}

/// Takes the balls away that lie inside of others.
void _dropHidden(List<_Ball?> balls, double step) {
  final double most = balls.fold(0, (double most, _Ball? each) => math.max(most, each!.radius));
  for (int i = 0; i < balls.length - 1; i++) {
    for (int j = i + 1; j < balls.length && balls[i] != null; j++) {
      final _Ball? other = balls[j];
      if (other == null) continue;
      final double apart = (j - i) * step, more = balls[i]!.radius - other.radius;
      if (more * more > apart * apart) balls[more > 0 ? j : i] = null;
      if (apart > most) break;
    }
  }
}
