part of 'recipes.dart';

/// A number from 0 to 1 that is the same for the same block and seed.
double _hash(int x, int y, int z, int seed) {
  final double v = math.sin(x * 12.9898 + y * 78.233 + z * 37.719 + seed * 4.1414) * 43758.5453;
  return v - v.floorToDouble();
}

double _fade(double t) => t * t * (3 - 2 * t);
double _blend(double a, double b, double t) => a + (b - a) * t;

/// Noise from 0 to 1 along a line.
double _line(double t, int seed) {
  final int cell = t.floor();
  return _blend(_hash(cell, 0, 0, seed), _hash(cell + 1, 0, 0, seed), _fade(t - cell));
}

/// Noise from 0 to 1 with patches [scale] blocks across.
double _patches(num x, num y, num z, double scale, int seed) {
  final double east = x / scale, up = y / scale, south = z / scale;
  final int x0 = east.floor(), y0 = up.floor(), z0 = south.floor();
  final double u = _fade(east - x0), v = _fade(up - y0), w = _fade(south - z0);
  double plane(int z) => _blend(
    _blend(_hash(x0, y0, z, seed), _hash(x0 + 1, y0, z, seed), u),
    _blend(_hash(x0, y0 + 1, z, seed), _hash(x0 + 1, y0 + 1, z, seed), u),
    v,
  );
  return ((_blend(plane(z0), plane(z0 + 1), w) - .5) * 1.8 + .5).clamp(0, 1);
}

/// Turned off the grid, so that patches do not line up with the blocks.
_Vector _askew(double x, double y, double z) =>
    _Vector(.36 * x + .48 * y - .8 * z, -.8 * x + .6 * y, .48 * x + .64 * y + .6 * z);

double _smooth(num x, num y, num z, double scale, int seed) {
  final _Vector at = _askew(x.toDouble(), y.toDouble(), z.toDouble());
  return _patches(at.x, at.y, at.z, math.max(1, scale), seed);
}

/// How far a surface has worn back, from below 0 where it bulges to 1 in a gully.
double _eroded(int x, int y, int z, double scale, int seed) {
  double sum = 0, weight = 1, total = 0, size = scale * 1.6;
  _Vector at = _Vector(x.toDouble(), y.toDouble(), z.toDouble());
  for (int octave = 0; octave < 3; octave++) {
    at = _askew(at.x, at.y, at.z);
    sum += weight * _patches(at.x, at.y, at.z, size, seed + octave * 131);
    total += weight;
    weight /= 2;
    size = math.max(3, size / 2);
  }
  return sum / total * 1.4 - .4;
}

/// Gives one number every time, so that a range stays where it fell.
class _Drawn implements math.Random {
  final double value;
  const _Drawn(this.value);
  @override
  double nextDouble() => value;
  @override
  bool nextBool() => value < .5;
  @override
  int nextInt(int max) => (value * max).floor();
}
