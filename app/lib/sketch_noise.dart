import 'dart:math' as math;
import 'dart:typed_data';

/// The blocks between two places where estimated water changes course.
const double waterCell = 340;

/// The smooth noise behind the estimated water and the stand-in borders.
class SketchNoise {
  static const int _salts = 88;
  final int seed;
  SketchNoise(this.seed);

  // Neighbouring pixels share a lattice cell. Keep its corners per salt.
  final Float64List _lattice = Float64List(_salts * 6)..fillRange(0, _salts * 6, double.nan);

  double point(double i, double j, int salt) {
    final double wave = math.sin(i * 12.9898 + j * 78.233 + (seed + salt) * .731) * 43758.5453;
    return wave - wave.floorToDouble();
  }

  double call(double x, double z, int salt) {
    final Float64List lattice = _lattice;
    final double i = x.floorToDouble(), j = z.floorToDouble();
    final int k = salt * 6;
    if (lattice[k] != i || lattice[k + 1] != j) {
      lattice[k] = i;
      lattice[k + 1] = j;
      lattice[k + 2] = point(i, j, salt);
      lattice[k + 3] = point(i + 1, j, salt);
      lattice[k + 4] = point(i, j + 1, salt);
      lattice[k + 5] = point(i + 1, j + 1, salt);
    }
    final double u = x - i, v = z - j;
    final double a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v);
    return (lattice[k + 2] * (1 - a) + lattice[k + 3] * a) * (1 - b) +
        (lattice[k + 4] * (1 - a) + lattice[k + 5] * a) * b;
  }

  /// The bent coordinates that courses and borders follow, and the roughness between 0 and 1 behind them.
  (double, double, double) bend(double x, double z) {
    final double detail = this(x * 6, z * 6, 5);
    return (x + .38 * this(x * 2, z * 2, 4) + .06 * detail, z + .31 * this(x * 2, z * 2, 7) + .08 * detail, detail);
  }
}
