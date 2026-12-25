import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/host.dart' show MapBounds;
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  final math.Random random = math.Random(7);
  final NoiseGrid grid = NoiseGrid(Float32List.fromList(<double>[
    double.nan, double.infinity, double.negativeInfinity, 0, 1, -1, -.0, .5, 1 / 255, .5 / 63, 1.5 / 255,
    for (int i = 11; i < 64 * 64; i++) random.nextDouble() * 3 - 1.2,
  ]), 64);

  test('a flat field paints the palette colour of every sample', () {
    for (final NoiseColours colours in NoiseColours.values) {
      final Pixels image = grid.image(colours: colours);
      for (int i = 0; i < grid.data.length; i++) {
        expect(image.rgba[i], Pixels.opaque(colours.color(grid.data[i])), reason: '$colours ${grid.data[i]}');
      }
    }
  });

  test('statistics count every sample once', () {
    final NoiseStats stats = NoiseStats(grid, const MapBounds(0, 0, 64, 64));
    final List<double> valid = <double>[for (final double v in grid.data) if (v.isFinite) v];
    final List<int> bins = List<int>.filled(64, 0);
    for (final double v in valid) {
      bins[(v.clamp(0, 1) * 63).round()]++;
    }
    expect(stats.invalid, 3);
    expect(stats.histogram, bins);
    expect(stats.min, valid.reduce(math.min));
    expect(stats.max, valid.reduce(math.max));
    expect(stats.clipped, valid.where((double v) => v < 0 || v > 1).length);
    expect(stats.mean, closeTo(valid.reduce((double a, double b) => a + b) / valid.length, 1e-12));
  });
}
