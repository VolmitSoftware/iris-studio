import 'dart:typed_data';
import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise_graph.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:test/test.dart';

import 'formula_sample.dart';


void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'field'
            ..name = 'Field')
          .build();
  const path = 'generators/terrain.json';
  test('field PNG preserves all palette stops and invalid sample markers', () {
    final data = Float32List.fromList([
      for (int i = 0; i < 128 * 128; i++) (i % 512) / 255 - 1,
    ]);
    for (final colours in NoiseColours.values) {
      for (final invalid in [false, true]) {
        data[0] = invalid ? double.nan : -1;
        final Uint8List png = NoiseGrid(data, 128).image(colours: colours).png();
        final image = im.decodePng(png)!;
        for (int i = 0; i < 512; i++) {
          final p = image.getPixel(i % 128, i ~/ 128);
          final rgb = p.r.toInt() << 16 | p.g.toInt() << 8 | p.b.toInt();
          expect(rgb, colours.color(data[i]));
        }
      }
    }
  });

  test('branch moves reindex nested destinations and preserve snippets', () {
    final graph = NoiseGraph(
      pack
          .write(path, {
            'composite': [
              {
                'custom': 42,
                'fracture': ['snippet/generator-layer/river'],
              },
              {
                'fracture': [
                  <String, dynamic>{'seed': 80},
                ],
              },
            ],
          })
          .read(path),
    );
    for (final target in <List<int>>[
      [],
      [0],
      [0, 0],
      [1, 9],
      [-1],
    ]) {
      expect(() => graph.connect([0], target), throwsFormatException);
    }
    expect(graph.canConnect([1], [0, 0]), isFalse);
    expect(graph.canConnect([0, 0], [0]), isFalse);
    final moved = graph.connect([0], [1, 0]);
    expect(moved, [0, 0, 0]);
    expect(graph.at(moved)['custom'], 42);
    expect(graph.at([...moved, 0]), 'snippet/generator-layer/river');
    expect(graph.connect([...moved, 0], []), [1]);
    expect(graph.at(moved).containsKey('fracture'), isFalse);
    expect(graph.at([1]), 'snippet/generator-layer/river');
    expect(graph.canConnect([0], [0, 0]), isFalse);
    expect(graph.connect(moved, [0]), [0, 1]);
    expect(graph.at([0, 0]).containsKey('fracture'), isFalse);
  });

  test(
    'selected statistics use only finite samples inside half-open bounds',
    () {
      final grid = NoiseGrid(
        Float32List.fromList([75, -1, .5, 80, double.nan, 2, 33, 21, 34]),
        3,
      );
      final stats = NoiseStats(grid, const MapBounds(1, 0, 3, 2));
      expect(stats.invalid, 1);
      expect(stats.count, 3);
      expect(stats.clipped, 2);
      expect(stats.mean, .5);
      expect([stats.min, stats.max], [-1, 2]);
      expect(stats.histogram.first, 1);
      expect(stats.histogram.last, 1);
      expect(stats.histogram.reduce((a, b) => a + b), 3);
      expect(NoiseStats(grid, const MapBounds(1, 1, 2, 2)).mean, isNaN);
      for (final box in const [
        MapBounds(1, 0, 1, 2),
        MapBounds(-1, 0, 1, 2),
        MapBounds(0, 0, 4, 3),
      ]) {
        expect(() => NoiseStats(grid, box), throwsFormatException);
      }
    },
  );

  test(
    'duplicates keep independent children and deletion drops empty fracture',
    () {
      final graph = NoiseGraph(pack.read(path));
      final child = graph.add(
        [0],
        {
          'seed': 49,
          'style': {'style': 'STATIC'},
        },
      );
      expect(graph.at(child)['seed'], 49);
      final copy = graph.move([0], 1, duplicate: true);
      expect(copy, [1]);
      graph.at([1, 0])['seed'] = 511;
      expect(graph.at([0, 0])['seed'], 49);
      graph.move([0, 0], 0, remove: true);
      expect(graph.at([0]).containsKey('fracture'), isFalse);
      expect(graph.nodes().toList(), [
        [0],
        [1],
        [1, 0],
      ]);
      graph.move([1], -1);
      expect(graph.at([0, 0])['seed'], 511);
    },
  );
  test(
    'Paralithic precedence, lazy branches, constants and 2D coordinates',
    () {
      double sample(String s) =>
          FormulaSample(s, {'radius': (_, _) => 20}).parse()(3, 4);
      expect(sample('2 ^ 3 ^ 2'), 64);
      expect(sample('-2 ** 2'), 4);
      expect(sample('if(0,1/0,|1 - 7|)'), 6);
      expect(sample('1 || 0 && 0'), 0);
      expect(sample('sin(pi/2)+sqrt(x*x+y*y) / radius'), 1.25);
      expect(sample('1e-3 * 1e3 + z'), 0);
      expect(sample('x <= y && y != 5'), 1);
      expect(
        sample(expressionTemplates['Rings']!),
        closeTo(.5 + math.sin(5 / 16) * .5, 1e-9),
      );
      expect(() => sample('1+'), throwsFormatException);
      expect(() => sample('f(2)'), throwsFormatException);
    },
  );
  test('non-finite and out-of-range samples are counted separately', () {
    final grid = NoiseGrid(Float32List.fromList([.2, 2, -.1, double.nan]), 2);
    expect(grid.invalid, 1);
    expect(grid.clipped, 2);
    expect(grid.histogram.reduce((a, b) => a + b), 3);
    expect(NoiseColours.terrain.color(double.nan), 0xff2daa);
    expect(NoiseColours.signed.color(-1), 0x173b66);
    expect(NoiseColours.terrain.color(1), 0xf4f1de);
  });
}
