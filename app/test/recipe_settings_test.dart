import 'dart:convert';
import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

/// What Iris bakes from each recipe: its blocks, how far it reaches east, up and south, and its middle that way.
const Map<String, (String, List<num>)> _exact = <String, (String, List<num>)>{
  'a stem of one block': ('{"stem":{"length":1,"radius":2,"facing":0}}', <num>[13, 5, 1, 5, 0, 0, 0]),
  'a stem of five blocks': ('{"stem":{"length":5,"radius":2,"facing":0}}', <num>[65, 5, 5, 5, 0, 2, 0]),
  'a stem of seven and a half': ('{"stem":{"length":7.5,"radius":2,"facing":0}}', <num>[104, 5, 8, 5, 0, 3.5, 0]),
  'a thin stem': ('{"stem":{"length":12,"radius":0.5,"facing":0}}', <num>[12, 1, 12, 1, 0, 5.5, 0]),
  'a stem that tapers': ('{"stem":{"length":12,"radius":2,"facing":0,"taper":[[0,1],[1,0.2]]}}', <num>[68, 5, 12, 5, 0, 3.2, 0]),
  'a square stem': ('{"stem":{"length":12,"radius":2,"facing":0,"section":"SQUARE"}}', <num>[192, 4, 12, 4, 0.5, 5.5, -0.5]),
  'a square stem of an even width': ('{"stem":{"length":12,"radius":1,"facing":0,"section":"SQUARE"}}', <num>[48, 2, 12, 2, 0.5, 5.5, -0.5]),
  'a six-sided stem': ('{"stem":{"length":12,"radius":2,"facing":0,"section":"HEX"}}', <num>[204, 5, 12, 5, 0, 5.5, 0]),
  'a stem that coils wider': ('{"stem":{"length":20,"radius":0.5,"facing":0,"helixRadius":[[0,0],[1,4]],"helixTurns":2}}', <num>[43, 8, 20, 8, -0.4, 11.1, 0.1]),
  'a blob': ('{"blob":{"radius":5}}', <num>[571, 11, 11, 11, 0, 0, 0]),
  'a small blob': ('{"blob":{"radius":1.5}}', <num>[19, 3, 3, 3, 0, 0, 0]),
  'a blob of a set height': ('{"blob":{"radius":5,"height":10}}', <num>[1077, 11, 21, 11, 0, 0, 0]),
  'a blob with a flat foot': ('{"blob":{"radius":5,"depth":0}}', <num>[326, 11, 6, 11, 0, 1.8, 0]),
  'a wide blob': ('{"blob":{"radius":5,"stretchX":2}}', <num>[1157, 21, 11, 11, 0, 0, 0]),
  'a square blob': ('{"blob":{"radius":5,"section":"SQUARE"}}', <num>[755, 11, 11, 11, 0, 0, 0]),
  'a six-sided blob': ('{"blob":{"radius":5,"section":"HEX"}}', <num>[647, 11, 11, 11, 0, 0, 0]),
  'a hollow blob': ('{"blob":{"radius":5,"shell":1}}', <num>[238, 11, 11, 11, 0, 0, 0]),
  'a hollow blob with a thick shell': ('{"blob":{"radius":5,"shell":3}}', <num>[522, 11, 11, 11, 0, 0, 0]),
  'a shell of less than half a block': ('{"blob":{"radius":5,"shell":0.4}}', <num>[238, 11, 11, 11, 0, 0, 0]),
  'an open shell': ('{"blob":{"radius":5,"shell":1,"open":true}}', <num>[225, 11, 11, 11, 0, 0.3, 0]),
  'an open thick shell': ('{"blob":{"radius":5,"shell":2,"open":true}}', <num>[398, 11, 11, 11, 0, 0.2, 0]),
  'an open dome': ('{"blob":{"radius":5,"shell":1,"open":true,"depth":0}}', <num>[133, 11, 6, 11, 0, 2.2, 0]),
  'a closed dome': ('{"blob":{"radius":5,"shell":1,"depth":0}}', <num>[186, 11, 6, 11, 0, 1.6, 0]),
  'an open blob without a shell': ('{"blob":{"radius":5,"open":true}}', <num>[571, 11, 11, 11, 0, 0, 0]),
  'a blob with a profile': ('{"blob":{"radius":5,"profile":[[0,1],[1,0]]}}', <num>[287, 9, 11, 9, 0, -2.7, 0]),
  'a blob wider than its radius': ('{"blob":{"radius":5,"profile":[[0,0.2],[0.5,1.5],[1,0.2]]}}', <num>[727, 13, 11, 13, 0, 0, 0]),
  'a smooth field': ('{"field":{"radius":8,"height":12,"facing":0,"erosion":0}}', <num>[1732, 15, 12, 15, 0, 4.5, 0]),
  'a row that tilts more at its ends': ('{"cluster":{"count":5,"layout":"LINE","radius":6,"facing":0,"tilt":[[0,0],[1,90]],"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}', <num>[28, 1, 6, 23, 0, 1.2, 0]),
  'a stem as long as the radius of its cluster': ('{"cluster":{"count":4,"layout":"RING","radius":9,"facing":0,"part":{"stem":{"lengthScale":1,"radius":0.5}}}}', <num>[36, 19, 9, 19, 0, 4, 0]),
  'a stem twice as long as a box': ('{"box":{"width":3,"height":6,"depth":3},"children":[{"stem":{"lengthScale":2,"radius":0.5}}]}', <num>[66, 3, 18, 3, 0, 4.1, 0]),
  'branches with a place of their own': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"EVEN","pitch":0,"part":{"stem":{"length":6,"radius":0.5,"facing":0},"at":0.3}}}]}', <num>[34, 11, 14, 11, 0, 5, 0]),
  'copies with a place of their own': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"cluster":{"count":4,"layout":"RING","radius":5,"facing":0,"part":{"stem":{"length":6,"radius":0.5,"facing":0},"at":0.3}}}]}', <num>[38, 11, 14, 11, 0, 6.5, 0]),
  'a choice with a place of its own': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"choose":[{"part":{"stem":{"length":6,"radius":0.5,"facing":0},"at":0.3}}]}]}', <num>[14, 1, 14, 1, 0, 6.5, 0]),
  'children of a choice': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"choose":[{"part":{"children":[{"stem":{"length":6,"radius":0.5,"facing":0},"at":0.3}]}}]}]}', <num>[14, 1, 14, 1, 0, 6.5, 0]),
  'a stem on a box': ('{"box":{"width":5,"height":4,"depth":7},"children":[{"stem":{"length":9,"radius":0.5,"facing":0}}]}', <num>[149, 5, 13, 7, 0, 1.9, 0]),
  'a stem on a wide row of blocks': ('{"blocks":[{},{"up":2},{"right":4}],"children":[{"stem":{"length":9,"radius":0.5,"facing":0}}]}', <num>[12, 5, 12, 1, 1.8, 5.4, 0]),
};

/// The same for what takes some luck, on average.
const Map<String, (String, List<num>)> _usual = <String, (String, List<num>)>{
  'a stem that is as thin as its range': ('{"stem":{"length":12,"radius":2,"facing":0,"taper":[0.3,1]}}', <num>[68.2, 2.4, 12, 2.4, 0, 5.5, 0]),
  'a stem that sways': ('{"stem":{"length":30,"radius":0.5,"facing":0,"sway":3}}', <num>[57.5, 6.2, 30, 6.2, 0, 14.4, 0]),
  'a stem that waves': ('{"stem":{"length":30,"radius":0.5,"facing":0,"wave":3,"wavePeriods":3}}', <num>[57, 7, 30, 1, 0, 14.5, 0]),
  'a rough stem': ('{"stem":{"length":12,"radius":2,"facing":0,"roughness":1}}', <num>[179.3, 7, 12, 7, 0, 5.5, 0]),
  'a thin rough stem': ('{"stem":{"length":12,"radius":0.5,"facing":0,"roughness":1}}', <num>[19.7, 2.6, 12, 2.7, 0, 5.5, 0]),
  'a frayed stem': ('{"stem":{"length":12,"radius":2,"facing":0,"jitter":1}}', <num>[106.9, 5, 12, 5, 0, 5.5, 0]),
  'a rough blob': ('{"blob":{"radius":5,"roughness":1}}', <num>[648.4, 14.9, 11, 14.9, 0, 0, 0]),
  'a frayed blob': ('{"blob":{"radius":5,"jitter":1}}', <num>[503.5, 10.4, 11, 10.3, 0, 0, 0]),
  'a colony': ('{"colony":{"facing":0}}', <num>[76.9, 9.8, 11.9, 9.7, 0, 7.3, 0]),
  'a dome crown': ('{"colony":{"facing":0,"crown":"DOME"}}', <num>[80.1, 9.9, 11.6, 10, -0.1, 6.3, 0.1]),
  'a cone crown': ('{"colony":{"facing":0,"crown":"CONE"}}', <num>[56, 8.9, 10.5, 9, 0, 5.4, 0]),
  'a vase crown': ('{"colony":{"facing":0,"crown":"VASE"}}', <num>[64.7, 9, 12.3, 9.2, 0, 8.5, 0.1]),
  'an umbrella crown': ('{"colony":{"facing":0,"crown":"UMBRELLA"}}', <num>[50.4, 9.3, 12.3, 9.1, 0, 9.3, 0]),
  'a crown in tiers': ('{"colony":{"facing":0,"crown":"TIERS"}}', <num>[70.4, 10, 12.7, 9.9, 0, 7.2, 0]),
  'a crown with a profile': ('{"colony":{"facing":0,"profile":[[0,0.1],[1,1]]}}', <num>[60.3, 8.8, 12.9, 8.9, 0, 9, 0]),
  'a wide crown': ('{"colony":{"facing":0,"radius":12}}', <num>[165.6, 20.2, 11.8, 20.2, 0, 7.5, 0.1]),
  'a tall crown': ('{"colony":{"facing":0,"height":20}}', <num>[126.9, 9.8, 22.9, 10.1, 0, 12.8, 0]),
  'a hollow crown': ('{"colony":{"facing":0,"hollow":0.95}}', <num>[98.7, 10.9, 12.4, 10.9, 0, 7.3, 0]),
  'a flat crown': ('{"colony":{"facing":0,"flatten":1}}', <num>[30.9, 1.1, 11.7, 8.9, 0, 6.6, 0]),
  'a crown without a trunk': ('{"colony":{"facing":0,"trunk":0}}', <num>[73.1, 9.8, 7.8, 9.8, 0, 3.6, 0]),
  'a thick trunk': ('{"colony":{"facing":0,"trunkRadius":3}}', <num>[252.7, 9.8, 11.9, 9.7, 0, 4.5, 0]),
  'a trunk that keeps its width': ('{"colony":{"facing":0,"trunkRadius":3,"taper":8}}', <num>[640.2, 12.4, 13.1, 12.4, 0, 6.7, 0]),
  'a crown of few points': ('{"colony":{"facing":0,"points":5}}', <num>[21.6, 5.4, 10.2, 5.2, 0.2, 6, -0.1]),
  'a crown of many points': ('{"colony":{"facing":0,"points":300}}', <num>[116.8, 10.6, 12.1, 10.5, 0, 7.4, 0]),
  'a crown with wide spacing': ('{"colony":{"facing":0,"spacing":4}}', <num>[29.5, 5.9, 10.3, 6, 0, 6.4, 0]),
  'a crown with a short reach': ('{"colony":{"facing":0,"reach":2}}', <num>[30.2, 6.1, 11.4, 5.9, 0, 6.8, 0.2]),
  'a drooping crown': ('{"colony":{"facing":0,"droop":1.5}}', <num>[7, 2.1, 4, 2.1, 0, 1.9, 0]),
  'a gnarled crown': ('{"colony":{"facing":0,"gnarl":1}}', <num>[82.2, 9.8, 11.9, 9.7, 0, 7.1, 0]),
  'a field': ('{"field":{"radius":8,"height":12,"facing":0}}', <num>[1226.4, 15.1, 10.7, 15.2, 0.1, 3.7, -0.1]),
  'a low field': ('{"field":{"radius":8,"height":3,"facing":0}}', <num>[287.8, 15.1, 2.4, 14.7, 0.1, 0.5, 0]),
  'a hanging field': ('{"field":{"radius":8,"height":-12,"facing":0}}', <num>[1225.4, 15.1, 10.7, 15.2, 0.1, -3.7, -0.1]),
  'a field with a profile': ('{"field":{"radius":8,"height":12,"facing":0,"profile":[[0,1],[1,0]]}}', <num>[406.1, 12.6, 8.5, 12.6, 0.1, 1.9, 0]),
  'a worn field': ('{"field":{"radius":8,"height":12,"facing":0,"erosion":1}}', <num>[811.6, 15.8, 9.9, 15.7, 0.1, 3.4, -0.2]),
  'a field of fine noise': ('{"field":{"radius":8,"height":12,"facing":0,"scale":1}}', <num>[1352.1, 15.9, 11.6, 15.9, 0, 4.1, 0]),
  'a field with ledges': ('{"field":{"radius":8,"height":12,"facing":0,"ledges":1}}', <num>[800, 13.8, 10.5, 14, 0.1, 3.8, 0]),
  'a field with thick layers': ('{"field":{"radius":8,"height":12,"facing":0,"ledges":1,"layer":5}}', <num>[680.2, 11.9, 10.4, 12.6, 0.1, 4.6, -0.1]),
  'a field with tilted layers': ('{"field":{"radius":8,"height":12,"facing":0,"ledges":1,"dip":70}}', <num>[748.2, 13.4, 10.6, 13.1, 0, 3.6, -0.1]),
  'a field with holes': ('{"field":{"radius":8,"height":12,"facing":0,"holes":0.6}}', <num>[972.9, 15, 10.7, 15.1, 0.1, 3.5, 0]),
  'a field with large holes': ('{"field":{"radius":8,"height":12,"facing":0,"holes":0.6,"holeSize":6}}', <num>[761.5, 15, 10.6, 15, 0.2, 3.3, -0.1]),
  'a hollow field': ('{"field":{"radius":8,"height":12,"facing":0,"shell":1,"erosion":0}}', <num>[352, 15, 9, 15, 0, 3.2, 0]),
  'a field with terraces': ('{"field":{"radius":8,"height":12,"facing":0,"terraces":4,"erosion":0}}', <num>[1804, 15, 12, 15, 0, 4.7, 0]),
  'a field with facets': ('{"field":{"radius":8,"height":12,"facing":0,"facets":6}}', <num>[1237, 14.8, 11.3, 14.5, -0.1, 4.8, 0]),
  'a cracked field': ('{"field":{"radius":8,"height":12,"facing":0,"cracks":4}}', <num>[944.4, 15.1, 10.5, 15, -0.1, 3.2, 0]),
  'an undercut field': ('{"field":{"radius":8,"height":12,"facing":0,"undercut":1,"erosion":0}}', <num>[1331, 15, 12, 15, 0, 5.4, 0]),
  'a sparse blob': ('[{"density":0.2,"mode":"ADD","blob":{"radius":6}}]', <num>[195.8, 11.3, 13, 11.4, 0, 0, 0]),
  'a blob with a falloff': ('[{"density":1,"falloff":3,"mode":"ADD","blob":{"radius":6}}]', <num>[70.4, 9.5, 9.6, 9.4, 0, 0, 0]),
  'a blob in patches': ('[{"density":0.5,"pattern":"PATCHES","scale":2,"mode":"ADD","blob":{"radius":6}}]', <num>[481, 12, 13, 11.9, 0.1, 0, 0]),
  'a sparse stem': ('{"density":0.2,"stem":{"length":14,"radius":3}}', <num>[80.6, 6.9, 14, 7, 0, 6.6, 0]),
  'a sparse cut': ('[{"blob":{"radius":8}},{"density":0.2,"mode":"CARVE","blob":{"radius":6}}]', <num>[2064.1, 17, 17, 17, 0, 0, 0]),
  'a cut with a falloff': ('[{"blob":{"radius":8}},{"density":1,"falloff":3,"mode":"CARVE","blob":{"radius":6}}]', <num>[2188, 17, 17, 17, 0, 0, 0]),
  'branches of a stretch': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"EVEN","pitch":0,"along":{"from":0.5,"to":1},"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}]}', <num>[34, 11, 14, 11, 0, 8.4, 0]),
  'branches by chance': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"EVEN","pitch":0,"chance":[[0,0],[1,1]],"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}]}', <num>[58, 10.8, 14, 11, 0, 8.4, 0]),
  'branches on branches': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"EVEN","pitch":0,"depth":3,"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}]}', <num>[281.3, 23.6, 14, 21.5, -0.4, 6.7, -0.3]),
  'a fan as wide as the middle of its range': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"FAN","pitch":0,"fan":[10,50],"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}]}', <num>[34, 9, 14, 6, 0, 6.5, 1.6]),
  'a stem as long as a field': ('{"field":{"radius":4,"height":9},"children":[{"stem":{"lengthScale":1,"radius":0.5}}]}', <num>[246.7, 7.2, 16.1, 7.1, -0.1, 3.1, 0]),
  'branches of half their stem': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"branches":{"count":4,"azimuth":"EVEN","pitch":0,"part":{"stem":{"lengthScale":0.5,"radius":0.5}}}}]}', <num>[38, 13, 14, 13, 0, 6.5, 0]),
  'twigs half as long as their crown': ('{"colony":{"part":{"stem":{"lengthScale":0.5,"radius":0.5}}}}', <num>[180.7, 18.2, 16.1, 18.2, 0, 8.5, 0]),
  'branches in a cluster': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"cluster":{"count":4,"layout":"RING","radius":5,"facing":0,"part":{"branches":{"count":2,"azimuth":"EVEN","pitch":0,"part":{"stem":{"length":6,"radius":0.5,"facing":0}}}}}}]}', <num>[56, 11, 14, 21, 0, 11.4, 0]),
  'a child whose chance grows': ('{"stem":{"length":14,"radius":0.5,"facing":0},"children":[{"chance":[[0,0],[1,1]],"stem":{"length":6,"radius":0.5,"facing":0}}]}', <num>[19, 1, 19, 1, 0, 9, 0]),
  'a stem on a field': ('{"field":{"radius":6,"height":9,"lean":6,"facing":0},"children":[{"stem":{"length":6,"radius":0.5,"facing":0}}]}', <num>[517.6, 10.9, 13.1, 12.8, 0, 2.8, 2.8]),
};

void main() {
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  List<Voxel> grown(String parts, [int variant = 0]) {
    final Object? part = jsonDecode(parts);
    final Recipe recipe = Recipe(<String, dynamic>{
      'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
      'parts': part is List<dynamic> ? part : <Object?>[part],
    });
    expect(recipe.issues, isEmpty);
    return Growth(pack, recipe, 1337, variant).model().voxels;
  }

  test('a colony with too many branches shows the ones that fit', () {
    expect(grown('{"colony":{"points":2000,"radius":60,"height":80}}'), isNotEmpty);
  });

  List<double> measured(String parts, int variants) {
    final List<double> sum = List<double>.filled(7, 0);
    for (int variant = 0; variant < variants; variant++) {
      final List<Voxel> voxels = grown(parts, variant);
      sum[0] += voxels.length;
      for (final (int axis, int Function(Voxel) at)
          in <int Function(Voxel)>[(Voxel v) => v.x, (Voxel v) => v.y, (Voxel v) => v.z].indexed) {
        final List<int> found = voxels.map(at).toList();
        sum[1 + axis] += found.reduce(math.max) - found.reduce(math.min) + 1;
        sum[4 + axis] += found.reduce((int a, int b) => a + b) / found.length;
      }
    }
    return <double>[for (final double total in sum) total / variants];
  }

  _exact.forEach((String name, (String, List<num>) baked) {
    test('$name is what it is in Iris', () {
      final (String parts, List<num> iris) = baked;
      final List<double> found = measured(parts, 1);
      for (int i = 0; i < iris.length; i++) {
        expect(found[i], closeTo(iris[i], .06), reason: '$found');
      }
    });
  });

  _usual.forEach((String name, (String, List<num>) baked) {
    test('$name comes close to Iris', () {
      final (String parts, List<num> iris) = baked;
      final List<double> found = measured(parts, 32);
      expect(found.first, closeTo(iris.first, math.max(2, iris.first * .15)), reason: '$found');
      for (int i = 1; i < iris.length; i++) {
        expect(found[i], closeTo(iris[i], math.max(1.2, i < 4 ? iris[i] * .12 : 0)), reason: '$found');
      }
    });
  });

  test('a thin shell has no holes, and an open one lacks only its floor', () {
    Set<(int, int, int)> blob(String more) => <(int, int, int)>{
      for (final Voxel v in grown('{"blob": {"radius": 6, "shell": 1$more}}')) (v.x, v.y, v.z),
    };
    const List<(int, int, int)> steps = <(int, int, int)>[(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)];
    bool leaks(Set<(int, int, int)> shell) {
      final Set<(int, int, int)> seen = <(int, int, int)>{(0, 0, 0)};
      final List<(int, int, int)> open = seen.toList();
      while (open.isNotEmpty) {
        final (int x, int y, int z) = open.removeLast();
        if (math.max(x.abs(), math.max(y.abs(), z.abs())) > 8) return true;
        for (final (int dx, int dy, int dz) in steps) {
          final (int, int, int) next = (x + dx, y + dy, z + dz);
          if (!shell.contains(next) && seen.add(next)) open.add(next);
        }
      }
      return false;
    }

    final Set<(int, int, int)> closed = blob(''), open = blob(', "open": true');
    expect(leaks(closed), isFalse);
    expect(leaks(open), isTrue);
    expect(closed.difference(open), isNotEmpty);
    expect(closed.difference(open).every(((int, int, int) at) => at.$2 < 0), isTrue);
    expect(open.difference(closed), isEmpty);
  });
}
