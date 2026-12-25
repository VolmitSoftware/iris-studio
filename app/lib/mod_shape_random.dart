/// Numbers for shapes that are the same on the desktop and in a browser.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'java_numbers.dart';
import 'mod_json.dart';

const int _mask = 0xffffffff;

int _shifted(int value, int by) => (value << by) & _mask;

/// The random numbers of the game, which are those of java.util.Random.
class ShapeRandom implements math.Random {
  static const int _half = 0x1000000, _high = 0x5de, _low = 0xece66d;

  /// Halves of 24 bits, since a browser has no whole numbers of 64.
  int _top, _bottom;
  double? _kept;
  ShapeRandom.of(int seed) : _top = (seed ~/ _half % _half) ^ _high, _bottom = (seed % _half) ^ _low;

  factory ShapeRandom(String seed) {
    int one = 0x811c9dc5, two = 0x9e3779b9;
    for (final int unit in seed.codeUnits) {
      one = _spread(one ^ unit);
      two = _spread(two + unit + 1);
    }
    return ShapeRandom.of(one * 0x10000 + two % 0x10000);
  }

  static int _spread(int hash) {
    hash = (hash + _shifted(hash, 10)) & _mask;
    hash ^= hash >>> 6;
    return (hash + _shifted(hash, 3)) & _mask;
  }

  void _turn() {
    final int bottom = _bottom * _low + 11;
    _top = (_top * _low + _bottom * _high + bottom ~/ _half) % _half;
    _bottom = bottom % _half;
  }

  int _next31() {
    _turn();
    return _top * 128 + _bottom ~/ 131072;
  }

  /// What the game calls nextFloat. Its real nextDouble is [nextFine].
  @override
  double nextDouble() {
    _turn();
    return _top / _half;
  }

  double nextFine() {
    _turn();
    final int first = _top * 4 + _bottom ~/ 0x400000;
    _turn();
    return (first * 0x8000000 + _top * 8 + _bottom ~/ 0x200000) / 0x20000000000000;
  }

  @override
  bool nextBool() => _next31() >= 0x40000000;

  @override
  int nextInt(int max) {
    if (max < 1) return 0;
    if (max & (max - 1) == 0) return _next31() ~/ (0x80000000 ~/ max);
    while (true) {
      final int bits = _next31(), value = bits % max;
      if (bits - value + max - 1 < 0x80000000) return value;
    }
  }

  /// A whole number from [least] to [most], both included.
  int between(int least, int most) => most <= least ? least : least + nextInt(most - least + 1);

  double nextGaussian() {
    if (_kept case final double kept) {
      _kept = null;
      return kept;
    }
    double x, y, square;
    do {
      x = 2 * nextFine() - 1;
      y = 2 * nextFine() - 1;
      square = x * x + y * y;
    } while (square >= 1 || square == 0);
    final double scale = math.sqrt(-2 * math.log(square) / square);
    _kept = y * scale;
    return x * scale;
  }

  void shuffle(List<Object?> list) {
    for (int i = list.length; i > 1; i--) {
      final int other = nextInt(i);
      final Object? value = list[i - 1];
      list[i - 1] = list[other];
      list[other] = value;
    }
  }
}

/// The game's java.util.Random, as far as noise needs it.
class _Legacy {
  static const Long _factor = Long(0x5, 0xdeece66d), _bits = Long(0xffff, _mask);
  Long _state;
  _Legacy(Long seed) : _state = (seed ^ _factor) & _bits;

  int _next(int bits) {
    _state = (_state * _factor + const Long(0, 11)) & _bits;
    return (_state >>> (48 - bits)).low;
  }

  Long nextLong() {
    final int high = _next(32), low = _next(32);
    // Java adds the lower half with its sign.
    return Long((high + (low >= 0x80000000 ? _mask : 0)) & _mask, low);
  }

  double nextDouble() => (_next(26) * 0x8000000 + _next(27)) / 0x20000000000000;

  int nextInt(int bound) {
    if (bound & (bound - 1) == 0) return (bound * _next(31)) ~/ 0x80000000;
    int sample, rest;
    do {
      sample = _next(31);
      rest = sample % bound;
    } while (sample - rest + bound - 1 >= 0x80000000);
    return rest;
  }
}

/// String.hashCode of Java as a long.
Long _hashOf(String text) {
  int hash = 0;
  for (final int unit in text.codeUnits) {
    hash = (hash * 31 + unit) & _mask;
  }
  return Long(hash >= 0x80000000 ? _mask : 0, hash);
}

class _Perlin {
  static const List<(int, int, int)> _slopes = <(int, int, int)>[
    (1, 1, 0), (-1, 1, 0), (1, -1, 0), (-1, -1, 0), (1, 0, 1), (-1, 0, 1), (1, 0, -1), (-1, 0, -1),
    (0, 1, 1), (0, -1, 1), (0, 1, -1), (0, -1, -1), (1, 1, 0), (0, -1, 1), (-1, 1, 0), (0, -1, -1),
  ];
  final List<int> _order = List<int>.generate(256, (int i) => i);
  late final double _x, _y, _z;
  _Perlin(_Legacy random) {
    _x = random.nextDouble() * 256;
    _y = random.nextDouble() * 256;
    _z = random.nextDouble() * 256;
    for (int i = 0; i < 256; i++) {
      final int other = i + random.nextInt(256 - i), value = _order[i];
      _order[i] = _order[other];
      _order[other] = value;
    }
  }

  int _at(int i) => _order[i & 255];

  static double _smooth(double t) => t * t * t * (t * (t * 6 - 15) + 10);

  double sample(double x, double y, double z) {
    final double px = x + _x, py = y + _y, pz = z + _z;
    final int cx = px.floor(), cy = py.floor(), cz = pz.floor();
    final double fx = px - cx, fy = py - cy, fz = pz - cz;
    double corner(int dx, int dy, int dz) {
      final (int, int, int) slope = _slopes[_at(_at(_at(cx + dx) + cy + dy) + cz + dz) & 15];
      return slope.$1 * (fx - dx) + slope.$2 * (fy - dy) + slope.$3 * (fz - dz);
    }

    double mix(double t, double a, double b) => a + t * (b - a);
    final double u = _smooth(fx), v = _smooth(fy), w = _smooth(fz);
    return mix(
      w,
      mix(v, mix(u, corner(0, 0, 0), corner(1, 0, 0)), mix(u, corner(0, 1, 0), corner(1, 1, 0))),
      mix(v, mix(u, corner(0, 0, 1), corner(1, 0, 1)), mix(u, corner(0, 1, 1), corner(1, 1, 1))),
    );
  }
}

typedef _Octave = ({int index, double frequency, double amplitude});

/// The noise that the game calls NormalNoise, with the settings of any of its versions.
class ShapeNoise {
  static const double _second = 1.0181268882175227, _deviation = 0.2702247831245211;
  final List<(_Perlin, double, double)> _layers = <(_Perlin, double, double)>[];

  ShapeNoise(Json settings, Object? seed) {
    final bool old = settings.containsKey('firstOctave');
    final List<double> parts = <double>[for (final Object? each in asList(settings[old ? 'amplitudes' : 'amplitude_modifiers'])) asNumber(each) ?? 1];
    final int first = (asNumber(settings[old ? 'firstOctave' : 'base_octave']) ?? 0).round();
    final int count = old ? parts.length : (asNumber(settings['octave_count']) ?? 1).round();
    final Object? normal = settings['normalize'];
    double part(int i) => i < parts.length ? parts[i] : 1;

    List<_Octave> octaves(double base, bool normalized) {
      double amplitude = normalized ? base * math.pow(2, count - 1) / (math.pow(2, count) - 1) : base;
      final List<_Octave> found = <_Octave>[];
      for (int i = 0; i < count; i++, amplitude /= 2) {
        if (part(i) != 0) found.add((index: first + i, frequency: math.pow(2, first + i).toDouble(), amplitude: amplitude * part(i)));
      }
      return found;
    }

    double factorOf(List<_Octave> of) {
      double sum = 0, square = 0;
      for (final _Octave each in of) {
        sum += each.amplitude.abs();
        square += _deviation * _deviation * each.amplitude * each.amplitude;
      }
      return square == 0 ? 0 : sum / 3 / math.sqrt(square * 2);
    }

    // What the versions before 26.4 multiplied with.
    double parity(double base) {
      final List<int> used = <int>[for (int i = 0; i < count; i++) if (part(i) != 0) i];
      return used.isEmpty ? 0 : base / 6 / (0.1 * (1 + 1 / (used.last - used.first + 1)));
    }

    double base = asNumber(settings['base_amplitude']) ?? 1;
    if (old) {
      final double now = factorOf(octaves(1, true));
      base = now == 0 ? 1 : parity(1) / now;
    }
    final List<_Octave> all = octaves(base, normal != false);
    final double factor = normal == 'legacy' ? parity(base) : factorOf(all);

    final _Legacy random = _Legacy(Long.of((asNumber(seed) ?? 0).toInt()));
    final Long one = random.nextLong(), two = random.nextLong();
    for (final _Octave octave in all) {
      final Long name = _hashOf('octave_${octave.index}');
      _layers
        ..add((_Perlin(_Legacy(name ^ one)), octave.frequency, factor * octave.amplitude))
        ..add((_Perlin(_Legacy(name ^ two)), octave.frequency * _second, factor * octave.amplitude));
    }
  }

  double sample(double x, double y, double z) {
    double sum = 0;
    for (final (_Perlin noise, double frequency, double factor) in _layers) {
      sum += factor * noise.sample(x * frequency, y * frequency, z * frequency);
    }
    return sum;
  }
}
