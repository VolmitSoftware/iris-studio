import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_ground_bands.dart';
import 'package:iris_studio/mod_ground_noise.dart';
import 'package:iris_studio/mod_ground_spread.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';

void main() {
  test('both forms of a noise have the same values', () {
    final GameNoise older = GameNoise.read(surfaceNoise)!;
    final GameNoise present = GameNoise.read(const <String, dynamic>{'base_octave': -6, 'octave_count': 3, 'base_amplitude': 0.9381732587751008})!;
    for (int i = 0; i < older.octaves.length; i++) {
      expect(present.octaves[i].frequency, older.octaves[i].frequency);
      expect(present.octaves[i].strength, closeTo(older.octaves[i].strength, 1e-9));
    }
  });

  test('a noise spreads evenly around zero', () {
    final GameNoise noise = GameNoise.read(surfaceNoise)!;
    expect(noise.share(double.negativeInfinity), 0);
    expect(noise.share(double.infinity), 1);
    expect(noise.share(0), closeTo(.5, .02));
    final double variance = <double>[for (int i = 0; i < 1000; i++) math.pow(noise.at((i + .5) / 1000), 2).toDouble()].reduce((double a, double b) => a + b) / 1000;
    final double told = noise.octaves.fold(0.0, (double sum, ({double frequency, double strength}) octave) => sum + 2 * math.pow(octave.strength * .27, 2));
    expect(math.sqrt(variance), closeTo(math.sqrt(told), .01));
  });

  test('a stronger noise has the same shape', () {
    final GameNoise weak = GameNoise.read(const <String, dynamic>{'base_octave': -4, 'octave_count': 2})!;
    final GameNoise strong = GameNoise.read(const <String, dynamic>{'base_octave': -7, 'octave_count': 2, 'normalize': false, 'base_amplitude': 3})!;
    final double times = strong.octaves.first.strength / weak.octaves.first.strength;
    expect(strong.at(.9), closeTo(weak.at(.9) * times, 1e-9));
    expect(strong.share(weak.at(.9) * times), closeTo(weak.share(weak.at(.9)), .001));
  });

  test('slow noises have wide patches', () {
    Json noise(int octave) => <String, dynamic>{'firstOctave': octave, 'amplitudes': <double>[1]};
    final double narrow = GameNoise.read(noise(-4))!.reach, wide = GameNoise.read(noise(-6))!.reach;
    expect(narrow, closeTo(7.1, .2));
    expect(wide / narrow, closeTo(4, .01));
  });

  test('damaged noises are none', () {
    expect(GameNoise.read(null), isNull);
    expect(GameNoise.read(const <String, dynamic>{'firstOctave': 'x'}), isNull);
    expect(GameNoise.read(const <String, dynamic>{'base_octave': 900}), isNull);
    expect(GameNoise.read(const <String, dynamic>{'firstOctave': -3, 'amplitudes': <double>[0]})!.share(1), 1);
  });

  test('the values of the style of Iris grow with their share', () {
    for (int octaves = 1; octaves <= IrisSpread.mostOctaves; octaves++) {
      double before = -1;
      for (double share = 0; share <= 1; share += .01) {
        final double value = IrisSpread.value(share, octaves);
        expect(value, greaterThan(before));
        before = value;
      }
      expect(IrisSpread.value(.5, octaves), closeTo(.5, .01));
    }
  });

  test('the bands are the same every time and mostly terracotta', () {
    final List<String> bands = terracottaBands();
    expect(terracottaBands(), bands);
    expect(bands.toSet(), hasLength(greaterThan(5)));
    expect(bands.where((String band) => band == 'minecraft:terracotta').length, greaterThan(bands.length ~/ 4));
    expect(<String>[
      for (final Json band in bandPalette())
        for (int i = (band['weight'] ?? 1) as int; i > 0; i--) '${band['block']}',
    ], bands);
  });
}
