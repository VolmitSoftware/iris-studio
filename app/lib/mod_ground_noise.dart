/// The noise of Minecraft, as far as its rules for the ground need it: how often it takes which values, and how wide
/// its patches are.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_json.dart';

/// Random numbers that are the same in a browser and on the desktop.
class Rolls {
  static const int _modulus = 2147483647;
  int _state;
  Rolls(int seed) : _state = seed % (_modulus - 1) + 1;

  /// From 0 up to 1.
  double next() => ((_state = (_state * 48271).remainder(_modulus)) - 1) / (_modulus - 1);
  int below(int count) => (next() * count).floor();
}

/// One of the noises that a datapack names.
class GameNoise {
  static const int _samples = 8192;
  static const double _second = 1.0181268882175227, _deviation = 0.2702247831245211;

  /// The frequency and the strength of each octave.
  final List<({double frequency, double strength})> octaves;
  GameNoise._(this.octaves);

  /// Reads the present form and the one before 26.3. Null when there is none.
  static GameNoise? read(Json? json) {
    if (json == null) return null;
    final List<double> amplitudes = <double>[
      for (final Object? each in asList(json['amplitudes'] ?? json['amplitude_modifiers'])) asNumber(each) ?? 0,
    ];
    final bool older = json.containsKey('firstOctave');
    final double? first = asNumber(json['base_octave'] ?? json['firstOctave']);
    final int count = older ? amplitudes.length : (asNumber(json['octave_count']) ?? 1).round();
    if (first == null || first.abs() > 32 || count < 1 || count > 32) return null;
    double modifier(int i) => amplitudes.isEmpty ? 1 : i < amplitudes.length ? amplitudes[i] : 0;
    final Object? normal = json['normalize'];
    final double base = asNumber(json['base_amplitude']) ?? 1;
    double strength = normal == false ? base : base * math.pow(2, count - 1) / (math.pow(2, count) - 1);
    final List<({double frequency, double strength})> octaves = <({double frequency, double strength})>[];
    int lowest = count, highest = 0;
    for (int i = 0; i < count; i++, strength /= 2) {
      if (modifier(i) == 0) continue;
      lowest = math.min(lowest, i);
      highest = i;
      octaves.add((frequency: math.pow(2.0, first.round() + i).toDouble(), strength: strength * modifier(i)));
    }
    if (octaves.isEmpty) return GameNoise._(octaves);
    double sum = 0, variance = 0;
    for (final ({double frequency, double strength}) octave in octaves) {
      sum += octave.strength.abs();
      variance += math.pow(octave.strength * _deviation, 2);
    }
    final double factor = older || normal == 'legacy'
        ? base * .5 / 3 / (.1 * (1 + 1 / (highest - lowest + 1)))
        : sum / 3 / math.sqrt(2 * variance);
    return GameNoise._(<({double frequency, double strength})>[
      for (final ({double frequency, double strength}) octave in octaves) (frequency: octave.frequency, strength: octave.strength * factor),
    ]);
  }

  /// A noise of one octave whose [reach] is close to this many blocks.
  factory GameNoise.near(double reach) => <GameNoise>[
    for (int octave = 0; octave < 10; octave++) read(<String, dynamic>{'firstOctave': -octave, 'amplitudes': const <double>[1]})!,
  ].reduce((GameNoise a, GameNoise b) => (a.reach - reach).abs() <= (b.reach - reach).abs() ? a : b);

  /// The strength of the first octave, by which [_shape] is measured.
  double get _scale => octaves.isEmpty ? 1 : octaves.first.strength.abs();

  /// Values at places far from each other, from the lowest to the highest. How often a noise takes which value only
  /// depends on how its octaves compare, so most noises share a few of these lists.
  late final Float64List _shape = () {
    final List<double> parts = <double>[
      for (final ({double frequency, double strength}) octave in octaves) (octave.strength.abs() / _scale * 1e4).round() / 1e4,
    ];
    return _shapes[parts.join(' ')] ??= _measure(parts);
  }();
  static final Map<String, Float64List> _shapes = <String, Float64List>{};

  /// Values of a single octave, from which all noises draw theirs.
  static final Float64List _cells = () {
    final Rolls rolls = Rolls(5);
    final Float64List cells = Float64List(_samples * 4);
    for (int i = 0; i < cells.length; i++) {
      cells[i] = _cell(rolls);
    }
    return cells;
  }();

  static Float64List _measure(List<double> parts) {
    final Float64List found = Float64List(_samples);
    final Rolls rolls = Rolls(7);
    for (final double part in parts) {
      for (int i = 0; i < found.length * 2; i++) {
        found[i >> 1] += part * _cells[rolls.below(_cells.length)];
      }
    }
    return found..sort();
  }

  // Which way the slope at a corner points: x, y and z of 16 slopes.
  static const List<int> _slopes = <int>[
    1, 1, 0, -1, 1, 0, 1, -1, 0, -1, -1, 0, 1, 0, 1, -1, 0, 1, 1, 0, -1, -1, 0, -1, //
    0, 1, 1, 0, -1, 1, 0, 1, -1, 0, -1, -1, 1, 1, 0, 0, -1, 1, -1, 1, 0, 0, -1, -1,
  ];
  static double _fade(double t) => t * t * t * (t * (t * 6 - 15) + 10);

  /// The value somewhere in a cell whose corners are drawn anew.
  static double _cell(Rolls rolls) {
    final double x = rolls.next(), y = rolls.next(), z = rolls.next();
    final double u = _fade(x), v = _fade(y), w = _fade(z);
    double value = 0;
    for (int corner = 0; corner < 8; corner++) {
      final int east = corner & 1, up = corner >> 1 & 1, south = corner >> 2;
      final int slope = rolls.below(16) * 3;
      value += (east == 0 ? 1 - u : u) *
          (up == 0 ? 1 - v : v) *
          (south == 0 ? 1 - w : w) *
          (_slopes[slope] * (x - east) + _slopes[slope + 1] * (y - up) + _slopes[slope + 2] * (z - south));
    }
    return value;
  }

  /// The part of all places below [value].
  double share(double value) {
    if (value == double.infinity) return 1;
    final double least = value / _scale;
    int low = 0, high = _shape.length;
    while (low < high) {
      final int middle = (low + high) >> 1;
      _shape[middle] < least ? low = middle + 1 : high = middle;
    }
    return low / _shape.length;
  }

  /// How much alike two places of one octave are, by their distance in twentieths of its wavelength.
  static const List<double> _alike = <double>[
    1, .992, .967, .928, .875, .812, .737, .659, .574, .494, .411, .329, .256, .187, .135, .086, .046, .018, 0, //
  ];

  /// The value that [share] of all places lie below.
  double at(double share) => _scale * _shape[math.min((share * _shape.length).floor(), _shape.length - 1)];

  /// How much alike two places are that lie [distance] blocks apart, from 1 to about 0.
  double alike(double distance) {
    double sum = 0, all = 0;
    for (final ({double frequency, double strength}) octave in octaves) {
      final double weight = octave.strength * octave.strength;
      for (final double frequency in <double>[octave.frequency, octave.frequency * _second]) {
        final double at = distance * frequency * 20;
        all += weight;
        if (at >= _alike.length - 1) continue;
        final int i = at.floor();
        sum += weight * (_alike[i] + (_alike[i + 1] - _alike[i]) * (at - i));
      }
    }
    return all == 0 ? 1 : sum / all;
  }

  /// The distance in blocks at which two places are half as much alike as they can be.
  late final double reach = _reach();
  double _reach() {
    if (octaves.isEmpty) return 1;
    double low = 0, high = 1 / octaves.first.frequency;
    for (int i = 0; i < 24; i++) {
      final double middle = (low + high) / 2;
      alike(middle) > .5 ? low = middle : high = middle;
    }
    return low;
  }
}
