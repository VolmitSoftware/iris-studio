/// Corals, whose branches are made of a feature of their own.
library;

import 'atlas.dart' show Json;
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';

final Map<String, ShapeFeature> coralFeatures = <String, ShapeFeature>{'coral_tree': _tree, 'coral_claw': _claw};

const Spot _up = (0, 1, 0);

/// A place that walks along a branch and builds a piece at every step.
class _Branch {
  final ShapeRun run;
  final Object? piece;
  int x, y, z;
  _Branch(this.run, this.piece, this.x, this.y, this.z);

  bool grow() => run.placed(piece, x, y, z);

  void move(Spot way, [int steps = 1]) {
    x += way.$1 * steps;
    y += way.$2 * steps;
    z += way.$3 * steps;
  }
}

bool _tree(ShapeRun run, Json config, int x, int y, int z) {
  final _Branch trunk = _Branch(run, config['feature'], x, y, z);
  for (int left = run.random.nextInt(3) + 1; left > 0; left--) {
    if (!trunk.grow()) return true;
    trunk.move(_up);
  }
  final int branches = run.random.nextInt(3) + 2;
  final List<Spot> ways = List<Spot>.of(sides);
  run.random.shuffle(ways);
  for (final Spot way in ways.take(branches)) {
    final _Branch branch = _Branch(run, trunk.piece, trunk.x, trunk.y, trunk.z)..move(way);
    final int high = run.random.nextInt(5) + 2;
    for (int i = 0, straight = 0; i < high && branch.grow(); i++) {
      straight++;
      branch.move(_up);
      if (i == 0 || straight >= 2 && run.unit < 0.25) {
        branch.move(way);
        straight = 0;
      }
    }
  }
  return true;
}

bool _claw(ShapeRun run, Json config, int x, int y, int z) {
  final Object? piece = config['feature'];
  if (!run.placed(piece, x, y, z)) return false;
  final int front = run.random.nextInt(4), branches = run.random.nextInt(2) + 2;
  final Spot claw = sides[front];
  final List<Spot> ways = <Spot>[claw, sides[(front + 1) % 4], sides[(front + 3) % 4]];
  run.random.shuffle(ways);
  for (final Spot way in ways.take(branches)) {
    final _Branch branch = _Branch(run, piece, x, y, z);
    final int aside = run.random.nextInt(2) + 1;
    branch.move(way);
    final Spot onward;
    final int inward;
    if (way == claw) {
      onward = claw;
      inward = run.random.nextInt(3) + 2;
    } else {
      branch.move(_up);
      onward = run.random.nextInt(2) == 0 ? way : _up;
      inward = run.random.nextInt(3) + 3;
    }
    for (int i = 0; i < aside && branch.grow(); i++) {
      branch.move(onward);
    }
    branch
      ..move(onward, -1)
      ..move(_up);
    for (int i = 0; i < inward; i++) {
      branch.move(claw);
      if (!branch.grow()) break;
      if (run.unit < 0.25) branch.move(_up);
    }
  }
  return true;
}
