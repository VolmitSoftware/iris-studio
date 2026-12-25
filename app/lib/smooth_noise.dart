import 'dart:math' as math;
import 'dart:typed_data';

/// Smooth noise from -1 to 1 whose sign changes about every [spacing] blocks,
/// like the smooth fields of caves.
class SmoothNoise {
  static const int _cells = 32;
  final double spacing;
  final Float64List _values = Float64List(_cells * _cells * _cells);

  SmoothNoise(int seed, [this.spacing = 1]) {
    final math.Random random = math.Random(seed);
    for (int i = 0; i < _values.length; i++) {
      _values[i] = random.nextBool() ? 1 : -1;
    }
  }

  double at(double x, double y, double z) {
    final double u = x * 2 / spacing, v = y * 2 / spacing, w = z * 2 / spacing;
    final int a = u.floor(), b = v.floor(), c = w.floor();
    double ease(double t) => t * t * (3 - 2 * t);
    double mix(double from, double to, double share) => from + (to - from) * share;
    double value(int i, int j, int k) => _values[(((b + j) % _cells) * _cells + (c + k) % _cells) * _cells + (a + i) % _cells];
    final double s = ease(u - a), t = ease(v - b), r = ease(w - c);
    double row(int j, int k) => mix(value(0, j, k), value(1, j, k), s);
    return mix(mix(row(0, 0), row(1, 0), t), mix(row(0, 1), row(1, 1), t), r);
  }
}
