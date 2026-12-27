import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_dressing.dart' show CaveRolls;
import 'package:iris_studio/cave_styles.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/plant_patches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const int _side = 512;

double _wave(double x, double z) => (.5 + .27 * math.sin(x * .043) + .21 * math.cos(z * .057 + x * .011)).clamp(0, 1).toDouble();

/// The noise where Iris reads it for its table.
Float32List _waves(double zoom) {
  final Float32List noise = Float32List(4096);
  for (int i = 0; i < noise.length; i++) {
    noise[i] = _wave(i % 64 * 211 * zoom, i ~/ 64 * 157 * zoom);
  }
  return noise..sort();
}

void main() {
  test('a patch has the shape that Iris gives it', () {
    // PatchShape of Iris: middle, edge and reach, at ranks .1 and .5, between .05 and .4 and between .3 and .95.
    for (final (double share, double fill, List<double> iris) in const <(double, double, List<double>)>[
      (0.05, 0.3, <double>[0.31, 0.010000000000000002, 0.26666666666666666, 0.1975, 0.010000000000000002, 0.08544642857142858, 0.01]),
      (0.1, 0.9, <double>[0.92, 0.020000000000000004, 0.17777777777777778, 0.41374999999999995, 0.020000000000000004, 0.13808035714285716, 0.02]),
      (0.35, 0.3, <double>[0.5, 0.19999999999999998, 1.0, 0.47, 0.35, 0.43250000000000005, 0.31250000000000006]),
      (0.85, 0.7, <double>[1.0, 0.7, 1.0, 0.97, 0.85, 0.9324999999999998, 0.8125]),
      (1.0, 0.3, <double>[1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]),
      (0.0, 0.3, <double>[0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
      (0.2, 0.01, <double>[0.20500000000000002, 0.195, 1.0, 0.20400000000000001, 0.2, 0.20275000000000004, 0.19875000000000004]),
    ]) {
      final PatchShape shape = PatchShape.of(share, fill);
      final List<double> found = <double>[
        shape.middle, shape.edge, shape.reach, shape.at(.1), shape.at(.5), shape.between(.05, .4), shape.between(.3, .95), //
      ];
      for (int i = 0; i < iris.length; i++) {
        expect(found[i], closeTo(iris[i], 1e-9), reason: '$share filled $fill, number $i');
      }
    }
  });

  test('a noise becomes as thick as in Iris', () {
    // DecoratorPatches of Iris on the same waves: the share at nine values, and how many of 1024 x 1024 blocks grow.
    for (final (double chance, double fill, double zoom, List<double> iris, int grown) in const <(double, double, double, List<double>, int)>[
      (0.4, 0.3, 0.4, <double>[0.49157715, 0.47524413, 0.45129395, 0.42437744, 0.38911134, 0.34197998, 0.2937134, 0.2322998, 0.19216308], 356692),
      (0.4, 0.3, 1.0, <double>[0.48623046, 0.47055665, 0.4491333, 0.41774902, 0.38651124, 0.33428955, 0.29001465, 0.2277954, 0.18666992], 353465),
      (0.25, 0.9, 0.6, <double>[0.93653, 0.7675565, 0.54024684, 0.2760581, 0.036865234, 0.036865234, 0.036865234, 0.036865234, 0.036865234], 180946),
      (0.7, 0.3, 0.6, <double>[0.9401001, 0.9216797, 0.89732665, 0.86846924, 0.83203125, 0.7834717, 0.7365967, 0.6773804, 0.64068604], 822210),
      (0.1, 0.3, 1.0, <double>[0.31013194, 0.25375584, 0.18161456, 0.07491614, 0.0108886715, 0.0108886715, 0.0108886715, 0.0108886715, 0.0108886715], 57701),
    ]) {
      final PlantPatches patches = PlantPatches(_waves(zoom), chance, fill);
      for (final (int i, double noise) in const <double>[.02, .1, .2, .3, .4, .5, .6, .8, .98].indexed) {
        expect(patches.share(noise), closeTo(iris[i], 1e-3), reason: '$chance filled $fill at $noise');
      }
      const CaveRolls rolls = CaveRolls(7);
      int plants = 0;
      for (int x = 0; x < 1024; x++) {
        for (int z = 0; z < 1024; z++) {
          if (rolls.at(x, 0, z, 3) < patches.share(_wave(x / zoom, z / zoom))) plants++;
        }
      }
      expect(plants / grown, closeTo(1, .01), reason: '$chance filled $fill grows $plants, in Iris $grown');
    }
  });

  final Pack pack = (Creation(Foundation.blank)
        ..key = 'meadow'
        ..name = 'Meadow')
      .build()
      .write('expressions/half.json', <String, dynamic>{'expression': 'x - floor(x)'});
  final CaveStyles styles = CaveStyles.seeded(pack, smoothNoise(), 1337);

  /// What grows in a square, and the part of it that stands in the middle of a filled block.
  ({double share, double enclosed}) grow(Json row, {bool wall = false}) {
    final PlantSpots spots = styles.plants(row, seed: 9, wall: wall);
    final List<bool> plants = <bool>[
      for (int i = 0; i < _side * _side; i++) wall ? spots.grows(i % _side, i ~/ _side, 5, 1) : spots.grows(i % _side, 0, i ~/ _side, 1),
    ];
    int all = 0, enclosed = 0;
    for (int i = 0; i < plants.length; i++) {
      if (!plants[i]) continue;
      all++;
      final int x = i % _side, z = i ~/ _side;
      if (x > 0 && z > 0 && x < _side - 1 && z < _side - 1 && plants[i - 1] && plants[i + 1] && plants[i - _side] && plants[i + _side]) enclosed++;
    }
    return (share: all / plants.length, enclosed: enclosed / all);
  }

  double below(num chance, {double zoom = 1}) {
    final CaveField noise = styles.pattern(<String, dynamic>{'style': 'SIMPLEX', 'zoom': zoom}, zoom: zoom, seed: 9)!;
    int hits = 0;
    for (int i = 0; i < _side * _side; i++) {
      if (noise(i % _side, 0, i ~/ _side, 0) <= chance) hits++;
    }
    return hits / (_side * _side);
  }

  test('a style gathers plants in patches without filling them', () {
    for (final (double chance, double zoom) in const <(double, double)>[(.4, .3), (.5, .5), (.65, .3)]) {
      final ({double share, double enclosed}) meadow =
          grow(<String, dynamic>{'chance': chance, 'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': zoom}});
      expect(meadow.share, closeTo(below(chance, zoom: zoom), .05), reason: '$chance');
    }
    final Json row = <String, dynamic>{'chance': .4, 'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': .3}};
    final double enclosed = grow(row).enclosed;
    expect(enclosed, lessThan(.05));
    expect(grow(<String, dynamic>{...row, 'patchFill': 1}).enclosed, greaterThan(math.max(.1, 3 * enclosed)));
  });

  test('walls have patches too', () {
    final ({double share, double enclosed}) wall =
        grow(<String, dynamic>{'chance': .4, 'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': .3}}, wall: true);
    expect(wall.share, inInclusiveRange(.1, .5));
    expect(wall.enclosed, lessThan(.15));
  });

  test('static plants and drawn ones keep their chance', () {
    final Json loose = <String, dynamic>{'chance': .3};
    expect(grow(loose).share, closeTo(.3, .01));
    expect(grow(<String, dynamic>{...loose, 'patchFill': 1}), grow(loose));
    final Json drawn = <String, dynamic>{'chance': .5, 'style': <String, dynamic>{'expression': 'half', 'zoom': 4}};
    expect(grow(<String, dynamic>{...drawn, 'patchFill': 1}), grow(<String, dynamic>{...drawn, 'patchFill': .01}));
    expect(IrisDecorator.patchFill, inInclusiveRange(IrisDecorator.patchFillRange.min, IrisDecorator.patchFillRange.max));
  });

  test('only a style that makes patches has patches to fill', () {
    for (final (Json style, bool patches) in const <(Json, bool)>[
      (IrisDecorator.style, false),
      (<String, dynamic>{'style': 'STATIC', 'zoom': 3}, false),
      (<String, dynamic>{'style': 'STATIC', 'cellularFrequency': .5}, true),
      (<String, dynamic>{'style': 'SIMPLEX'}, true),
      (<String, dynamic>{'style': 'SIMPLEX', 'expression': 'half'}, false),
      (<String, dynamic>{'style': 'SIMPLEX', 'imageMap': 'meadow'}, false),
    ]) {
      expect(formsPatches(style), patches, reason: '$style');
    }
  });
}
