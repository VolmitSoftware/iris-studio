import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/expression.dart' show Sample;
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final Map<String, Uint8List> tiles = repositoryBundle('..', 'iris/noise');
  final List<String> names = Schemas(repositoryBundle('..', 'iris/editor')).values.noiseNames;

  test('the schema names every tile, in the order of the Iris enum', () {
    expect(names.toSet(), tiles.keys.toSet());
    expect(names, hasLength(tiles.length));
    expect(names.take(5), <String>['STATIC', 'STATIC_BILINEAR', 'STATIC_BICUBIC', 'STATIC_HERMITE', 'IRIS']);
  });

  test('the tiles are the noise of Iris around the origin', () {
    final Json golden =
        jsonDecode(File('../build/iris/golden/noise.json').readAsStringSync()) as Json;
    final Json values = golden['values'] as Json;
    expect(values.keys, names);
    final NoiseAtlas atlas = NoiseAtlas(tiles);
    int near = 0;
    for (final String style in names) {
      final Sample sample = atlas.source(style, 0);
      final List<Object?> wanted = (values[style] as List<Object?>).first as List<Object?>;
      expect(sample(0, 0), closeTo(wanted.first as num, 1 / 255), reason: style);
      // Between two pixels a hard edge moves by up to three blocks.
      if ((sample(12.5, -40.25) - (wanted[1] as num)).abs() < .06) near++;
    }
    expect(near, greaterThanOrEqualTo(174));
  });

  group('beyond the edge of its tile', () {
    final NoiseAtlas atlas = NoiseAtlas(tiles);
    const List<String> smooth = <String>['PERLIN', 'SIMPLEX', 'IRIS', 'IRIS_DOUBLE', 'QUADOCTAVE_FRACTAL_BILLOW_SIMPLEX', 'CUBIC'];

    test('no cloudy field is its own mirror image', () {
      for (final String style in smooth) {
        for (final int salt in <int>[0, 777, 912345]) {
          final Sample sample = atlas.source(style, salt);
          double nearest = double.infinity;
          for (double axis = -700; axis <= 700; axis += 3.2) {
            double along = 0, across = 0;
            for (int i = 1; i < 400; i++) {
              final double away = 4 + i * 37 % 120.0, side = i * 91 % 1000 - 500.0;
              along += (sample(axis + away, side) - sample(axis - away, side)).abs();
              across += (sample(side, axis + away) - sample(side, axis - away)).abs();
            }
            nearest = <double>[nearest, along / 400, across / 400].reduce(math.min);
          }
          expect(nearest, greaterThan(.04), reason: '$style $salt');
        }
      }
    });

    test('smooth noise has no seams', () {
      for (final String style in smooth) {
        final Uint8List tile = tiles[style]!;
        int steepest = 0;
        for (int i = 0; i < tile.length - 160; i++) {
          if (i % 160 != 159) steepest = math.max(steepest, (tile[i] - tile[i + 1]).abs());
          steepest = math.max(steepest, (tile[i] - tile[i + 160]).abs());
        }
        final Sample sample = atlas.source(style, 4711);
        for (int line = 0; line < 40; line++) {
          for (double at = -2000; at < 2000; at += 1.6) {
            expect((sample(at, line * 53) - sample(at + 1.6, line * 53)).abs(), lessThan(steepest / 255 * 1.5), reason: '$style $at');
          }
        }
      }
    });

    test('the pattern of every style runs on without a break', () {
      /// The mean step to the next pixel for the values of each eighth, and the step that only one in 2000 exceeds.
      (List<double>, int) steps(int Function(int x, int z) at, List<int> borders, int size) {
        final List<double> sum = List<double>.filled(8, 0), count = List<double>.filled(8, 0);
        final List<int> found = List<int>.filled(256, 0);
        int level(int value) => borders.where((int border) => value > border).length;
        for (int z = 0; z < size - 1; z++) {
          for (int x = 0; x < size - 1; x++) {
            final int here = at(x, z);
            for (final int next in <int>[at(x + 1, z), at(x, z + 1)]) {
              final int step = (next - here).abs();
              found[step]++;
              for (final int part in <int>[level(here), level(next)]) {
                sum[part] += step;
                count[part]++;
              }
            }
          }
        }
        int rare = size * size ~/ 1000, large = 255;
        while (large > 0 && (rare -= found[large]) > 0) {
          large--;
        }
        return (<double>[for (int i = 0; i < 8; i++) count[i] < size * size / 25 ? double.nan : sum[i] / count[i]], large);
      }

      const int wide = 479;
      for (final String style in names) {
        final Uint8List tile = tiles[style]!, sorted = Uint8List.fromList(tile)..sort();
        final List<int> borders = <int>[for (int i = 1; i < 8; i++) sorted[i * tile.length ~/ 8]];
        // Salt 0 puts the middle of the tile at the origin, so these places lie on its pixels.
        final Sample sample = atlas.source(style, 0);
        final Uint8List field = Uint8List.fromList(<int>[
          for (int z = 0; z < wide; z++)
            for (int x = 0; x < wide; x++) (sample((x - 240) * 3.2, (z - 240) * 3.2) * 255).round(),
        ]);
        final (List<double> usual, int steepest) = steps((int x, int z) => tile[z * 160 + x], borders, 160);
        final (List<double> found, int most) = steps((int x, int z) => field[z * wide + x], borders, wide);
        expect(most, lessThanOrEqualTo(steepest * 1.6 + 3), reason: style);
        for (int i = 0; i < 8; i++) {
          if (usual[i].isNaN || found[i].isNaN) continue;
          expect(found[i], closeTo(usual[i], .2 * usual[i] + .5), reason: '$style $i');
        }
      }
    });

    test('no straight joints come back at the same distance', () {
      for (final String style in smooth) {
        final Sample sample = atlas.source(style, 0);
        final List<double> steps = <double>[
          for (int x = 0; x < 1440; x++)
            Iterable<double>.generate(500, (int z) => (sample((x + 1) * 3.2, z * 13.1) - sample(x * 3.2, z * 13.1)).abs()).reduce((double a, double b) => a + b),
        ];
        final double mean = steps.reduce((double a, double b) => a + b) / steps.length;
        for (int period = 60; period <= 90; period++) {
          for (int phase = 0; phase < period; phase++) {
            double sum = 0;
            int count = 0;
            for (int x = phase; x < steps.length; x += period) {
              sum += steps[x];
              count++;
            }
            expect(sum / count, lessThan(1.4 * mean), reason: '$style $period $phase');
          }
        }
      }
    });

    test('every value stays as common as in the tile', () {
      double apart(Iterable<int> one, Iterable<int> other) {
        final List<int> first = List<int>.filled(256, 0), second = List<int>.filled(256, 0);
        int ones = 0, others = 0;
        for (final int value in one) {
          first[value]++;
          ones++;
        }
        for (final int value in other) {
          second[value]++;
          others++;
        }
        double distance = 0;
        int below = 0, reached = 0;
        for (int v = 0; v < 256; v++) {
          below += first[v];
          reached += second[v];
          distance = math.max(distance, (below / ones - reached / others).abs());
        }
        return distance;
      }

      for (final String style in names) {
        final Uint8List tile = tiles[style]!;
        final Sample sample = atlas.source(style, 90210);
        int between(double x, double z) {
          final int at = z.toInt() * 160 + x.toInt();
          final double u = x % 1, v = z % 1;
          return ((tile[at] * (1 - u) + tile[at + 1] * u) * (1 - v) + (tile[at + 160] * (1 - u) + tile[at + 161] * u) * v).round();
        }

        final List<int> whole = <int>[
          for (int i = 0; i < 40000; i++) between(i * 1.37 % 159, i * .0397 % 159),
        ];
        // A figure such as the Sierpinski triangle is not the same everywhere in its tile.
        final double uneven = <double>[
          for (final (int left, int top) in <(int, int)>[(40, 40), (0, 0), (80, 0), (0, 80), (80, 80)])
            apart(whole, <int>[
              for (int i = 0; i < 10000; i++) between(left + i * 1.37 % 79, top + i * .0397 % 79),
            ]),
        ].reduce(math.max);
        final double distance = apart(whole, <int>[
          for (int i = 0; i < 40000; i++) (sample(i % 200 * 31.37 - 3100, i ~/ 200 * 29.71 + 900) * 255).round(),
        ]);
        expect(distance, lessThan(.1 + uneven), reason: style);
      }
    });

    test('a part that was drawn holds the pixels it was read from', () {
      final Sample cold = NoiseAtlas(tiles).source('SIMPLEX', 31), warm = atlas.source('SIMPLEX', 31);
      for (int i = 0; i < 9000; i++) {
        warm(i % 100 * 2.5, i ~/ 100 * 2.5);
      }
      for (int i = 0; i < 300; i++) {
        expect(warm(i * .83, i * .61), cold(i * .83, i * .61));
      }
    });
  });

  test('a known style without its tile is a flat middle field until the tile arrives', () {
    final List<String> asked = <String>[];
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = asked.add;
    expect(atlas.revision, 0);
    final Sample flat = atlas.source('PERLIN', 7);
    for (final (double x, double z) in <(double, double)>[(0, 0), (-513.5, 90), (1e6, -1e6)]) {
      expect(flat(x, z), .5);
    }
    expect(flat(double.nan, 0).isNaN, isTrue);
    atlas.source('PERLIN', 8);
    expect(asked, <String>['PERLIN'], reason: 'one request per tile');
    expect(atlas.tiles.keys, isEmpty);

    atlas.add(<String, Uint8List>{'PERLIN': tiles['PERLIN']!});
    expect(atlas.revision, 1);
    expect(atlas.tiles.keys, <String>['PERLIN']);
    final Sample whole = NoiseAtlas(tiles).source('PERLIN', 7);
    final Sample late = atlas.source('PERLIN', 7);
    for (int i = -20; i < 20; i++) {
      expect(late(i * 13.7, i * -9.1), whole(i * 13.7, i * -9.1));
    }
    expect(late(40, 90), isNot(.5));
    expect(asked, <String>['PERLIN']);
  });

  test('drawing asks for a tile only once, also after it failed', () {
    final List<String> asked = <String>[];
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = asked.add;
    atlas.source('IRIS', 0);
    atlas.failed('IRIS');
    atlas.failed('PERLIN');
    for (int i = 0; i < 3; i++) {
      atlas.source('IRIS', 0);
      atlas.icon('PERLIN');
    }
    expect(asked, <String>['IRIS']);
  });

  test('a preview drawn after a failed request is drawn again too', () {
    final NoiseAtlas atlas = NoiseAtlas()..names = names;
    atlas.failed('PERLIN');
    atlas.add(<String, Uint8List>{'IRIS': tiles['IRIS']!});
    expect(atlas.revision, 0);
    atlas.add(<String, Uint8List>{'PERLIN': tiles['PERLIN']!});
    expect(atlas.revision, 1);
  });

  test('unknown styles still fail', () {
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = (String _) => fail('Unknown styles have no tile');
    expect(
      () => atlas.source('PERLN', 0),
      throwsA(isA<FormatException>().having((FormatException e) => e.message, 'message', 'No offline sample for PERLN.')),
    );
    expect(() => NoiseAtlas().source('PERLIN', 0), throwsFormatException);
    expect(() => NoiseAtlas(tiles).source('PERLN', 0), throwsFormatException);
  });

  test('the icon of a missing tile is flat and is drawn again once it arrives', () {
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = (String _) {};
    final im.Image blank = im.decodePng(atlas.icon('SIMPLEX').png())!;
    expect(blank.width, 160);
    expect(blank.every((im.Pixel p) => p.r == blank.getPixel(0, 0).r), isTrue);
    atlas.add(<String, Uint8List>{'SIMPLEX': tiles['SIMPLEX']!});
    expect(atlas.icon('SIMPLEX').rgba, NoiseAtlas(tiles).icon('SIMPLEX').rgba);
    expect(atlas.revision, 0, reason: 'no preview showed a flat field');
  });

  test('a pack needs the styles it names and those Iris uses without a name', () {
    final Pack pack = Pack('one', <String, Uint8List>{
      'dimensions/one.json': encodeDocument(<String, Object?>{
        'regionStyle': <String, Object?>{'style': 'CELLULAR_HEIGHT'},
        'note': 'SIMPLEX is only a word here',
      }),
      'snippet/style/soft.json': encodeDocument(<String, Object?>{'style': 'FRACTAL_FBM_SIMPLEX'}),
      'biomes/broken.json': Uint8List.fromList('{"style":"PERLIN"'.codeUnits),
      'objects/tree.iob': Uint8List.fromList('"STATIC"'.codeUnits),
      // Iris lists every style in the schemas it adds to a pack.
      '.iris/schema/biomes-schema.json': Uint8List.fromList('{"enum":["STATIC"]}'.codeUnits),
    });
    final NoiseAtlas atlas = NoiseAtlas()..names = names;
    const Set<String> expected = <String>{'FLAT', 'IRIS', 'CELLULAR_IRIS_DOUBLE', 'CELLULAR_HEIGHT', 'FRACTAL_FBM_SIMPLEX', 'PERLIN'};
    expect(atlas.stylesIn(pack), expected);
    expect(atlas.stylesIn(pack, <String, Object?>{'style': 'STATIC'}), <String>{...expected, 'STATIC'});
    atlas.names = const <String>['FLAT', 'IRIS', 'CELLULAR_IRIS_DOUBLE', 'PERLIN'];
    expect(atlas.stylesIn(pack), <String>{'FLAT', 'IRIS', 'CELLULAR_IRIS_DOUBLE', 'PERLIN'});
  });
}
