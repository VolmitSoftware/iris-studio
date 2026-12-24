import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

const Json _stone = <String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'};

Json _stem(num length, [Json shape = const <String, dynamic>{}, Object? child]) => <String, dynamic>{
  'stem': <String, dynamic>{'length': length, 'radius': .4, ...shape},
  if (child != null) 'children': <Object>[child],
};
Json _flat(int azimuth, Object child) => _stem(6, <String, dynamic>{'pitch': 0, 'azimuth': azimuth}, child);
Json _branches(Json shape) => <String, dynamic>{
  'branches': <String, dynamic>{'pitch': 0, 'part': _stem(8), ...shape},
};
Json _cluster(Json shape, [Json? part]) => <String, dynamic>{
  'cluster': <String, dynamic>{'radius': 6, 'part': part ?? _stem(6), ...shape},
};
Json _colony(Json shape) => <String, dynamic>{'colony': shape};
Json _field(Json shape) => <String, dynamic>{
  'field': <String, dynamic>{'radius': 3, 'height': 5, ...shape},
};
Json _mark([int? facing]) => <String, dynamic>{
  'object': <String, dynamic>{'place': <String>['procedural/mark'], 'facing': ?facing},
};

/// The middle of what Iris bakes from each recipe, in blocks east, up and south of its spot.
final Map<String, (Json, double, double, double)> _baked = <String, (Json, double, double, double)>{
  'a stem to the south': (_stem(8, <String, dynamic>{'pitch': 0, 'azimuth': 0}), 0, 0, 3.5),
  'a stem to the east': (_stem(8, <String, dynamic>{'pitch': 0, 'azimuth': 90}), 3.5, 0, 0),
  'a stem past the north': (_stem(8, <String, dynamic>{'pitch': 0, 'azimuth': 200}), -1.2, 0, -3.3),
  'a stem that leans east': (_stem(10, <String, dynamic>{'lean': 40, 'facing': 90}), 3.8, 4.6, 0),
  'a stem that leans away from its facing': (_stem(10, <String, dynamic>{'lean': -40, 'facing': 0}), 0, 4.6, -3.8),
  'a stem that bends east': (_stem(10, <String, dynamic>{'bend': 60, 'facing': 90}), 1.4, 4.1, 0),
  'a stem to the south that bends east': (_stem(10, <String, dynamic>{'pitch': 0, 'azimuth': 0, 'bend': 60, 'facing': 90}), 1.4, 0, 4.1),
  'a rising stem that leans aside': (_stem(10, <String, dynamic>{'pitch': 45, 'azimuth': 0, 'lean': 40, 'facing': 90}), 4.1, 3.4, 3.4),
  'a stem that turns to its facing': (_stem(10, <String, dynamic>{'pitch': 30, 'facing': 90}), 3.8, 2.1, 0),
  'a quarter of a coil': (_stem(12, <String, dynamic>{'helixRadius': 4, 'helixTurns': .25, 'facing': 0}), 2.4, 5.2, 2.7),
  'a quarter of a lying coil': (_stem(12, <String, dynamic>{'pitch': 0, 'azimuth': 0, 'facing': 90, 'helixRadius': 4, 'helixTurns': .25}), 2.7, 2.4, 5.2),
  'a stem on a lying stem': (_flat(0, _stem(6)), 0, 0, 5),
  'a stem on a bent stem': (_stem(8, <String, dynamic>{'bend': 90, 'facing': 90}, _stem(6)), 3.6, 3.4, 0),
  'a stem on a ball on a lying stem': (_flat(0, <String, dynamic>{'blob': <String, dynamic>{'radius': 1}, 'children': <Object>[_stem(6)]}), 0, 1.3, 4.1),
  'a stem in a group on a lying stem': (_flat(90, <String, dynamic>{'at': .5, 'children': <Object>[_stem(6, <String, dynamic>{'pitch': 30})]}), 3.8, 0.7, 0),
  'a chosen stem on a lying stem': (_flat(90, <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _stem(6)}]}), 5, 0, 0),
  'the first of the even branches': (_stem(4, const <String, dynamic>{}, _branches(<String, dynamic>{'count': 1, 'azimuth': 'EVEN'})), 0, 1.2, 2.5),
  'three branches of a whorl of four': (_stem(4, const <String, dynamic>{}, _branches(<String, dynamic>{'count': 3, 'azimuth': 'WHORL'})), 1.1, 1.1, 0),
  'a branch with an azimuth offset': (_stem(4, const <String, dynamic>{}, _branches(<String, dynamic>{'count': 1, 'azimuth': 'EVEN', 'azimuthOffset': 90})), 2.5, 1.2, 0),
  'a fan on a lying stem': (_flat(0, _branches(<String, dynamic>{'count': 2, 'azimuth': 'FAN', 'fan': 60})), 0.2, 0, 5),
  'a fan on a trunk that faces east': (_stem(4, <String, dynamic>{'facing': 90}, _branches(<String, dynamic>{'count': 2, 'azimuth': 'FAN', 'fan': 60})), 2.7, 1, 0.3),
  'a branch relative to a lying stem': (_flat(90, _branches(<String, dynamic>{'count': 1, 'azimuth': 'EVEN', 'relative': true, 'pitch': 20})), 4.6, 0.8, 0),
  'one of a ring': (_cluster(<String, dynamic>{'layout': 'RING', 'count': 1, 'facing': 90}), 6, 2.5, 0),
  'one of a ring that tilts outward': (_cluster(<String, dynamic>{'layout': 'RING', 'count': 1, 'facing': 90, 'tilt': 60}), 8.1, 1.3, 0),
  'one of a ring that leans outward': (_cluster(<String, dynamic>{'layout': 'RING', 'count': 1, 'facing': 90}, _stem(6, <String, dynamic>{'lean': 40})), 8, 2.5, 0),
  'one of a ring on a lying stem': (_flat(0, _cluster(<String, dynamic>{'layout': 'RING', 'count': 1, 'facing': 90})), 3, 0, 5),
  'a row of three that lean outward': (_cluster(<String, dynamic>{'layout': 'LINE', 'count': 3, 'facing': 0}, _stem(12, <String, dynamic>{'lean': 40})), 0, 5.5, 1.5),
  'five in a grid that faces east': (_cluster(<String, dynamic>{'layout': 'GRID', 'count': 5, 'rows': 2, 'spacing': 6, 'facing': 90}), -0.6, 2.5, 1.2),
  'a crown swept south': (_colony(<String, dynamic>{'sweep': 10, 'facing': 0}), -0.2, 7, 8.8),
  'a crown swept east': (_colony(<String, dynamic>{'sweep': 10, 'facing': 90}), 9, 7, 0),
  'a colony that grows east': (_colony(<String, dynamic>{'pitch': 20, 'azimuth': 90}), 7, 2.4, 0),
  'a colony that grows to its facing': (_colony(<String, dynamic>{'pitch': 20, 'facing': 90}), 6.8, 2.3, 0.1),
  'a colony on a lying stem': (_flat(0, _colony(const <String, dynamic>{})), -0.1, 0.1, 11.4),
  'a field that leans east': (_field(<String, dynamic>{'lean': 10, 'facing': 90, 'height': 10}), 4.3, 2.8, 0.1),
  'an object as it is drawn': (_mark(), 0.2, 0, 1.8),
  'an object that faces south': (_mark(0), 0.2, 0, 1.8),
  'an object that faces east': (_mark(90), 1.8, 0, -0.2),
  'an object that faces north': (_mark(180), -0.2, 0, -1.8),
  'an object that faces west': (_mark(270), -1.8, 0, 0.2),
  'an object just short of a quarter turn': (_mark(-45), 0.2, 0, 1.8),
  'an object on a stem that faces east': (_stem(5, <String, dynamic>{'facing': 90}, _mark()), 1, 2.9, -0.1),
  'an object on a lying stem': (_flat(90, _mark()), 4.4, 0, -0.1),
  'one object of a ring': (_cluster(<String, dynamic>{'layout': 'RING', 'count': 1, 'facing': 90}, _mark()), 7.8, 0, -0.2),
};

void main() {
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build()
      .write('procedural/mark.json', <String, dynamic>{
        'variants': 1,
        'materials': <Json>[_stone],
        // A row toward the south that ends in a corner to the east.
        'parts': <Json>[
          <String, dynamic>{
            'blocks': <Json>[
              for (int i = 0; i < 4; i++) <String, dynamic>{'out': i},
              <String, dynamic>{'out': 3, 'right': 1},
            ],
          },
        ],
      });
  List<Voxel> grown(Object parts) {
    final Recipe recipe = Recipe(Schemas.copy(<String, dynamic>{
      'materials': <Json>[_stone],
      'parts': parts is List ? parts : <Object>[parts],
    }) as Json);
    expect(recipe.issues, isEmpty);
    return Growth(pack, recipe, 1337, 0).model().voxels;
  }

  _baked.forEach((String name, (Json, double, double, double) baked) {
    final (Json part, double east, double up, double south) = baked;
    test('$name goes the way it does in Iris', () {
      final List<Voxel> voxels = grown(part);
      double middle(int Function(Voxel voxel) axis) => voxels.map(axis).reduce((int a, int b) => a + b) / voxels.length;
      final (double, double, double) found = (middle((Voxel v) => v.x), middle((Voxel v) => v.y), middle((Voxel v) => v.z));
      expect(
        math.sqrt(math.pow(found.$1 - east, 2) + math.pow(found.$2 - up, 2) + math.pow(found.$3 - south, 2)),
        lessThan(1.6),
        reason: '$found',
      );
    });
  });

  int span(List<Voxel> voxels, int Function(Voxel voxel) axis) =>
      voxels.map(axis).reduce(math.max) - voxels.map(axis).reduce(math.min);

  test('a stretched field and a flat crown lie along their facing', () {
    for (final (int facing, bool east) in const <(int, bool)>[(0, false), (90, true)]) {
      for (final Json part in <Json>[
        _field(<String, dynamic>{'stretch': 3, 'facing': facing}),
        _colony(<String, dynamic>{'flatten': 1, 'facing': facing}),
      ]) {
        final List<Voxel> voxels = grown(part);
        final int width = span(voxels, (Voxel v) => v.x), depth = span(voxels, (Voxel v) => v.z);
        expect(east ? width : depth, greaterThan(2 * (east ? depth : width)), reason: '$facing $part');
      }
    }
  });

  test('a thick stem is as thick lying down as standing', () {
    for (final (int pitch, int azimuth) in const <(int, int)>[(0, 0), (0, 90), (45, 90), (35, 45), (90, 0)]) {
      final List<Voxel> voxels = grown(_stem(16, <String, dynamic>{'radius': 3, 'pitch': pitch, 'azimuth': azimuth}));
      expect(voxels.length, inInclusiveRange(400, 520), reason: '$pitch $azimuth');
      final Set<(int, int, int)> filled = <(int, int, int)>{for (final Voxel v in voxels) (v.x, v.y, v.z)};
      for (final (int x, int y, int z) in filled) {
        expect(filled.contains((x, y + 2, z)) && !filled.contains((x, y + 1, z)), isFalse, reason: 'gap at $x $y $z, $pitch $azimuth');
      }
    }
  });

  test('a lying stem cuts a tunnel through a rock that faces across it', () {
    final Json rock = <String, dynamic>{
      'field': <String, dynamic>{'radius': 6, 'height': 14, 'stretch': 2, 'facing': 90},
    };
    final Json tunnel = <String, dynamic>{
      'mode': 'CARVE',
      'offset': <String, dynamic>{'y': 3, 'z': -10},
      ..._stem(20, <String, dynamic>{'radius': 3, 'pitch': 0, 'azimuth': 0}),
    };
    final Set<(int, int, int)> arch = <(int, int, int)>{for (final Voxel v in grown(<Json>[rock, tunnel])) (v.x, v.y, v.z)};
    for (int z = -10; z <= 10; z++) {
      for (int y = 1; y <= 5; y++) {
        expect(arch, isNot(contains((0, y, z))));
      }
    }
    expect(arch, containsAll(<(int, int, int)>[(0, 8, 0), (6, 3, 0), (-6, 3, 0)]));
  });

  test('a grid fills its rows from the back, across its facing', () {
    Set<(int, int)> spots(int facing) => <(int, int)>{
      for (final Voxel v in grown(_cluster(<String, dynamic>{'layout': 'GRID', 'count': 5, 'rows': 2, 'spacing': 4, 'facing': facing})))
        (v.x, v.z),
    };
    expect(spots(0), <(int, int)>{(-4, -2), (0, -2), (4, -2), (-4, 2), (0, 2)});
    expect(spots(90), <(int, int)>{(-2, 4), (-2, 0), (-2, -4), (2, 4), (2, 0)});
  });

  test('copies on the sides of a block point away from it', () {
    final List<Voxel> star = grown(<Json>[
      <String, dynamic>{'box': <String, dynamic>{'width': 1, 'height': 1, 'depth': 1}},
      _cluster(<String, dynamic>{'layout': 'SURFACE', 'face': 'SIDE', 'count': 4}, _mark()),
    ]);
    // Iris turns the corner of the mark with it: the one to the south has its corner in the east.
    expect(star.map((Voxel v) => (v.x, v.z)).toSet(), containsAll(<(int, int)>[(1, 4), (4, -1), (-1, -4), (-4, 1)]));
  });
}
