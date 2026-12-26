import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/land_docs.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_plan.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';
import 'water_fixture.dart';

void main() {
  final PackNoise noise = smoothNoise();
  const int n = 512;
  Pack hills(Json hydrology, {int high = 110}) {
    final Pack pack = (waterDraft()
          ..low = 8
          ..high = high
          ..scale = .5)
        .build();
    final Json dimension = pack.read(pack.dimension);
    return pack.write(pack.dimension, <String, dynamic>{
      ...dimension,
      'hydrology': <String, dynamic>{...dimension['hydrology'] as Json, ...hydrology},
    });
  }

  Future<TerrainGrid> land(Pack pack, {int seed = 1337, int x = 256}) {
    final Json dimension = pack.read(pack.dimension);
    return sampleTerrainGrid(pack, seed, MapRequest('RIVER', x: x, z: 256, size: n, scale: 1), WorldHeight.read(dimension, pack), dimension, () => true,
        noise: noise);
  }

  const Json off = <String, dynamic>{'enabled': false};
  const Json surface = <String, dynamic>{
    'underground': <String, dynamic>{'seaInlets': off, 'grottos': off, 'sinkingRivers': off},
  };
  Iterable<(int, int)> neighbours() sync* {
    for (int i = 0; i < n * n; i++) {
      if (i % n < n - 1) yield (i, i + 1);
      if (i < n * n - n) yield (i, i + n);
    }
  }

  test('a pond has one surface over its bed and ground around it', () async {
    int ponds = 0;
    for (final int seed in const <int>[1337, 42, 7]) {
      final TerrainGrid grid = await land(hills(surface), seed: seed);
      for (final (int a, int b) in neighbours()) {
        final bool pond = isBasin(grid.courses[a]?.feature), other = isBasin(grid.courses[b]?.feature);
        if (!pond && !other) continue;
        ponds++;
        if (pond) expect(grid.heights[a], lessThan(grid.water[a]));
        if (pond && other) {
          expect(grid.water[a], grid.water[b], reason: 'at ${a % n}, ${a ~/ n} of seed $seed');
        } else if (grid.courses[pond ? b : a] == null) {
          expect(grid.heights[pond ? b : a], greaterThanOrEqualTo(grid.water[pond ? a : b]), reason: 'at ${a % n}, ${a ~/ n} of seed $seed');
        }
      }
    }
    expect(ponds, greaterThan(2000));
  });

  test('the shore of a filled hollow is no straight line', () async {
    final Pack pack = (Creation(Foundation.overworld)
          ..key = 'example'
          ..name = 'Example'
          ..rivers = true)
        .build();
    int longest = 0, basins = 0;
    for (final int seed in const <int>[24, 7, 1337]) {
      final TerrainGrid grid = await land(pack, seed: seed);
      bool shore(int a, int b) => isBasin(grid.courses[a]?.feature) && grid.courses[b] == null;
      for (int k = 1; k < n - 1; k++) {
        int across = 0, down = 0, back = 0, up = 0;
        for (int i = 0; i < n; i++) {
          if (isBasin(grid.courses[k * n + i]?.feature)) basins++;
          across = shore(k * n + i, (k + 1) * n + i) ? across + 1 : 0;
          back = shore(k * n + i, (k - 1) * n + i) ? back + 1 : 0;
          down = shore(i * n + k, i * n + k + 1) ? down + 1 : 0;
          up = shore(i * n + k, i * n + k - 1) ? up + 1 : 0;
          longest = <int>[longest, across, back, down, up].reduce(math.max);
        }
      }
    }
    expect(basins, greaterThan(500));
    expect(longest, lessThan(24));
  });

  test('no wall crosses the land where the water drops', () async {
    final Pack pack = (Creation(Foundation.overworld)
          ..key = 'example'
          ..name = 'Example'
          ..rivers = true)
        .build();
    final Pack dry = pack.write(pack.dimension, <String, dynamic>{...pack.read(pack.dimension), 'hydrology': off});
    int walls = 0;
    for (final int seed in const <int>[28, 1337]) {
      final Int32List natural = (await land(dry, seed: seed)).heights;
      final TerrainGrid grid = await land(pack, seed: seed);
      bool wet(int i) {
        for (int dz = -4; dz <= 4; dz++) {
          for (int dx = -4; dx <= 4; dx++) {
            final int x = i % n + dx, z = i ~/ n + dz;
            if (x < 0 || z < 0 || x >= n || z >= n || grid.courses[z * n + x] != null) return true;
          }
        }
        return false;
      }

      for (final (int a, int b) in neighbours()) {
        if ((grid.heights[a] - grid.heights[b]).abs() > 3 && (natural[a] - natural[b]).abs() < 3 && !wet(a)) walls++;
      }
    }
    expect(walls, lessThan(60));
  });

  test('no pond is dug into a slope', () async {
    const Json seeded = <String, dynamic>{
      ...surface,
      'ponds': <String, dynamic>{
        'natural': off,
        'seeded': <String, dynamic>{'density': 12},
      },
    };
    final Int32List ground = (await land(hills(off, high: 30))).heights;
    final TerrainGrid grid = await land(hills(seeded, high: 30));
    int ponds = 0;
    for (int i = 0; i < n * n; i++) {
      final int x = i % n, z = i ~/ n;
      if (!isBasin(grid.courses[i]?.feature) || x < 8 || z < 8 || x >= n - 8 || z >= n - 8) continue;
      ponds++;
      final double dx = (ground[i + 8] - ground[i - 8]) / 16, dz = (ground[i + 8 * n] - ground[i - 8 * n]) / 16;
      expect(math.sqrt(dx * dx + dz * dz), lessThan(.45), reason: 'at $x, $z');
    }
    expect(ponds, greaterThan(300));
  });

  test('rivers and ponds stay out of land from another dimension', () async {
    Pack pack = hills(surface);
    pack = pack
        .write('regions/borrowed.json', <String, dynamic>{'name': 'Borrowed', 'land': <String, dynamic>{'dimension': 'minecraft:overworld'}})
        .write(pack.dimension, <String, dynamic>{
      ...pack.read(pack.dimension),
      'regions': <dynamic>[...pack.read(pack.dimension)['regions'] as List<dynamic>, 'borrowed'],
    });
    await noise.borrow(pack, (String file) async => landFile(<String>['minecraft:plains', 'minecraft:taiga']));
    int inland = 0, wet = 0;
    for (final int x in const <int>[256, 768, 1280]) {
      final TerrainGrid grid = await land(pack, x: x);
      final int borrowed = grid.subjects.values.firstWhere((MapSubject subject) => subject.path == 'regions/borrowed.json').id;
      for (int i = 0; i < n * n; i++) {
        final bool water = grid.courses[i] != null;
        if (grid.regions[i] != borrowed) {
          if (water) wet++;
          continue;
        }
        inland++;
        expect(water, isFalse, reason: 'at ${x - 256 + i % n}, ${i ~/ n}');
      }
    }
    expect(inland, greaterThan(100000));
    expect(wet, greaterThan(10000));
    final WaterCourses courses = await WaterCourses.of(LandDocs.open(noise, pack, 1337), 1337, 0, 0, 1536, () => true);
    // At the border a bend can swing a few blocks over it, which the columns above leave dry.
    bool inside(WaterReach reach) =>
        <int>[for (int p = 0; p < reach.xs.length; p++) courses.land.at(reach.xs[p], reach.zs[p])].every(courses.land.borrowed);
    expect(courses.reaches.where((WaterReach reach) => !reach.joins && inside(reach)), isEmpty);
    expect(courses.pools.where((WaterPool pool) => courses.land.borrowed(courses.land.at(pool.x, pool.z))), isEmpty);
  });

  test('the water of a river never rises on its way down', () async {
    final Pack pack = hills(surface);
    final WaterCourses courses = await WaterCourses.of(LandDocs.open(noise, pack, 1337), 1337, 0, 0, 512, () => true);
    expect(courses.reaches.length, greaterThan(100));
    int falls = 0;
    for (final WaterReach reach in courses.reaches) {
      int level = reach.above?.levels.last ?? 1 << 20;
      for (final int next in reach.levels) {
        if (next < level && level < 1 << 20) falls++;
        expect(next, lessThanOrEqualTo(level));
        level = next;
      }
    }
    expect(falls, greaterThan(20));
  });

  test('a river with a dry edge has water where another one joins it', () async {
    final Pack pack = (waterDraft()
          ..low = 8
          ..high = 110
          ..scale = .5
          ..waterStyles.add('Winding river'))
        .build();
    int middles = 0, dry = 0;
    for (final int seed in const <int>[1337, 42, 58]) {
      final WaterCourses courses = await WaterCourses.of(LandDocs.open(noise, pack, seed), seed, 0, 0, 1024, () => true);
      final WaterRaster raster = courses.raster(0, 0, 1, 1024);
      for (final WaterReach reach in courses.reaches) {
        for (int p = 1; p < reach.xs.length - 1; p++) {
          final int x = reach.xs[p].round(), z = reach.zs[p].round();
          if (x < 0 || z < 0 || x >= 1024 || z >= 1024) continue;
          middles++;
          if (raster.column(z * 1024 + x, const <String, dynamic>{}) == null) dry++;
        }
      }
    }
    expect(middles, greaterThan(300));
    expect(dry, lessThan(middles / 500));
  });

  test('no rock lies in the water where two rivers join', () async {
    final Pack pack = hills(<String, dynamic>{
      ...surface,
      'tiers': <Json>[
        <String, dynamic>{'name': 'stream', 'minCatchment': 1500, 'halfWidth': <num>[2, 4], 'edge': 'CONTOUR', 'rocks': <String, dynamic>{'enabled': true, 'density': 1, 'size': 4}},
        <String, dynamic>{'name': 'river', 'minCatchment': 12000, 'halfWidth': <num>[6, 12], 'edge': 'CONTOUR', 'rocks': <String, dynamic>{'enabled': true, 'density': 1, 'size': 4}},
      ],
    });
    final WaterCourses courses = await WaterCourses.of(LandDocs.open(noise, pack, 1337), 1337, 0, 0, 1024, () => true);
    final WaterRaster raster = courses.raster(0, 0, 1, 1024);
    int joins = 0, rocks = 0, blocked = 0;
    for (final WaterReach reach in courses.reaches) {
      for (int p = 0; p < reach.xs.length; p++) {
        for (int k = 0; k < 8; k++) {
          final int x = (reach.xs[p] + 4 * math.cos(k * math.pi / 4)).round(), z = (reach.zs[p] + 4 * math.sin(k * math.pi / 4)).round();
          if (x < 0 || z < 0 || x >= 1024 || z >= 1024) continue;
          final int rock = raster.column(z * 1024 + x, const <String, dynamic>{})?.rock ?? 0;
          if (reach.joins) joins++;
          if (rock > 0) reach.joins ? blocked++ : rocks++;
        }
      }
    }
    expect(joins, greaterThan(300));
    expect(rocks, greaterThan(100));
    expect(blocked, 0);
  });

  /// Lowlands with a coast.
  Pack lowlands(Json hydrology, {double share = .55, int low = 2, int high = 12}) {
    final Pack pack = (waterDraft()
          ..landShare = share
          ..customCoast = share < 1
          ..low = low
          ..high = high)
        .build();
    final Json dimension = pack.read(pack.dimension);
    return pack.write(pack.dimension, <String, dynamic>{
      ...dimension,
      'hydrology': <String, dynamic>{...dimension['hydrology'] as Json, ...surface, ...hydrology},
    });
  }

  Future<WaterCourses> courses(Pack pack, {int seed = 1337}) => WaterCourses.of(LandDocs.open(noise, pack, seed), seed, 0, 0, 1024, () => true);

  Json stream(Json change) => <String, dynamic>{
        'tiers': <Json>[
          <String, dynamic>{'name': 'stream', 'minCatchment': 1500, 'halfWidth': <num>[2, 4], ...change},
        ],
      };

  double blocks(WaterReach reach) {
    double length = 0;
    for (int p = 1; p < reach.xs.length; p++) {
      length += math.sqrt(math.pow(reach.xs[p] - reach.xs[p - 1], 2) + math.pow(reach.zs[p] - reach.zs[p - 1], 2));
    }
    return length;
  }

  test('a river shorter than its tier allows is left out', () async {
    int short(WaterCourses courses) {
      final Set<(double, double)> joins = <(double, double)>{
        for (final WaterReach reach in courses.reaches)
          if (reach.joins) (reach.xs.last, reach.zs.last),
      };
      int count = 0;
      for (final WaterReach mouth in courses.reaches.where((WaterReach reach) => reach.mouth)) {
        double length = 0;
        bool alone = true;
        for (WaterReach? at = mouth; at != null; at = at.above) {
          length += blocks(at);
          alone &= !joins.contains((at.xs[2], at.zs[2]));
        }
        if (alone && length < 80) count++;
      }
      return count;
    }

    expect(short(await courses(lowlands(stream(const <String, dynamic>{})))), greaterThan(5));
    expect(short(await courses(lowlands(stream(const <String, dynamic>{'source': <String, dynamic>{'minLength': 160}})))), 0);
  });

  test('low land keeps its rivers', () async {
    Future<int> rivers(int low, int high) async {
      int count = 0;
      for (final int seed in const <int>[1337, 42, 7, 24]) {
        count += (await courses(lowlands(const <String, dynamic>{}, low: low, high: high), seed: seed)).reaches.length;
      }
      return count;
    }

    expect(await rivers(1, 6), greaterThan(.5 * await rivers(3, 32)));
  });

  test('hollows hold water at the far end of a world', () async {
    final Pack pack = hills(const <String, dynamic>{...surface, 'ponds': <String, dynamic>{'seeded': off}});
    for (final double z in const <double>[-29999000, 9000000, 29999000]) {
      final WaterRaster raster = (await WaterCourses.of(LandDocs.open(noise, pack, 1337), 1337, 0, z, 1024, () => true)).raster(0, z, 1, 1024);
      final Iterable<WaterColumn?> columns = <WaterColumn?>[for (int i = 0; i < 1024 * 1024; i++) raster.column(i, const <String, dynamic>{})];
      expect(columns.where((WaterColumn? column) => isBasin(column?.feature)).length, greaterThan(500), reason: 'at Z $z');
    }
  });

  test('the pond of a hollow ends on level land', () async {
    for (final double depth in const <double>[.5, 1]) {
      final Pack level = lowlands(<String, dynamic>{
        'ponds': <String, dynamic>{
          'natural': <String, dynamic>{'minDepth': depth},
        },
      }, share: 1, low: 40, high: 40);
      for (final int seed in const <int>[1, 2]) {
        final WaterCourses plan = await WaterCourses.of(LandDocs.open(noise, level, seed), seed, -8000, -8000, 16000, () => true);
        expect(plan.pools.fold<int>(0, (int most, WaterPool pool) => math.max(most, pool.shape.length)), lessThan(2000));
      }
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('level ground sprouts no streams', () async {
    expect((await courses(lowlands(stream(const <String, dynamic>{}), share: 1, low: 20, high: 20))).reaches, isEmpty);
    final int all = (await courses(lowlands(<String, dynamic>{...stream(const <String, dynamic>{}), 'drainage': <String, dynamic>{'headRelief': 0}}))).reaches.length,
        steep = (await courses(lowlands(<String, dynamic>{...stream(const <String, dynamic>{}), 'drainage': <String, dynamic>{'headRelief': 6}}))).reaches.length;
    expect(steep, lessThan(all * .6));
  });

  test('a stream begins narrow and grows', () async {
    int wet(WaterRaster raster, double x, double z) {
      int count = 0;
      for (int dz = -4; dz <= 4; dz++) {
        for (int dx = -4; dx <= 4; dx++) {
          if (raster.column((z.round() + dz) * 1024 + x.round() + dx, const <String, dynamic>{}) != null) count++;
        }
      }
      return count;
    }

    final WaterCourses plan = await courses(hills(<String, dynamic>{...surface, 'ponds': off, ...stream(const <String, dynamic>{})}));
    final WaterRaster raster = plan.raster(0, 0, 1, 1024);
    int first = 0, later = 0, sources = 0;
    for (final WaterReach reach in plan.reaches) {
      if (reach.above == null || reach.above!.above != null || reach.xs.length < 5) continue;
      final WaterReach source = reach.above!;
      if (<double>[...source.xs, ...source.zs, ...reach.xs, ...reach.zs].any((double at) => at < 8 || at > 1016)) continue;
      sources++;
      first += wet(raster, source.xs.first, source.zs.first);
      later += wet(raster, reach.xs.last, reach.zs.last);
    }
    expect(sources, greaterThan(20));
    expect(first, lessThan(.5 * later));
  });

  test('a stream on level ground bends', () async {
    int stretches = 0, straight = 0;
    final Pack level = lowlands(<String, dynamic>{
      ...stream(const <String, dynamic>{'halfWidth': <num>[1, 3]}),
      'drainage': <String, dynamic>{'headRelief': 0},
    }, share: 1, low: 20, high: 20);
    for (final WaterReach end in (await courses(level)).reaches) {
      if (end.xs.length < 5) continue;
      final List<(double, double)> points = <(double, double)>[
        for (final WaterReach? at in <WaterReach?>[end, end.above, end.above?.above, end.above?.above?.above])
          for (int p = 4; p > 0; p--)
            if (at != null) (at.xs[p], at.zs[p]),
      ];
      if (points.length < 16) continue;
      final double dx = points.last.$1 - points.first.$1, dz = points.last.$2 - points.first.$2, span = math.sqrt(dx * dx + dz * dz);
      stretches++;
      if (points.every(((double, double) at) => ((at.$1 - points.first.$1) * dz - (at.$2 - points.first.$2) * dx).abs() < 5 * span)) straight++;
    }
    expect(stretches, greaterThan(100));
    expect(straight / stretches, lessThan(.1));
  });

  test('rivers run through the valleys', () async {
    final Int32List ground = (await land(hills(off))).heights;
    final TerrainGrid grid = await land(hills(surface));
    int wet = 0, above = 0;
    double sunk = 0;
    for (int i = 0; i < n * n; i++) {
      final int x = i % n, z = i ~/ n;
      if (grid.courses[i] == null || isBasin(grid.courses[i]?.feature) || x < 24 || z < 24 || x >= n - 24 || z >= n - 24) continue;
      wet++;
      sunk += (ground[i + 24] + ground[i - 24] + ground[i + 24 * n] + ground[i - 24 * n]) / 4 - ground[i];
      if (grid.water[i] > ground[i] + 3) above++;
    }
    expect(wet, greaterThan(1000));
    expect(sunk / wet, greaterThan(1));
    expect(above / wet, lessThan(.05));
  });

  test('the hollows that a pack allows are filled', () async {
    Json natural(Json change) => <String, dynamic>{
          ...surface,
          'lakes': off,
          'ponds': <String, dynamic>{'seeded': off, 'natural': change},
        };
    Future<int> ponds(Json change) async {
      int count = 0;
      for (final int x in const <int>[256, 768, 1280]) {
        count += (await land(hills(natural(change)), x: x)).courses.where((WaterColumn? c) => c?.feature == HydrologyFeatures.pond).length;
      }
      return count;
    }

    final int all = await ponds(const <String, dynamic>{});
    expect(all, greaterThan(500));
    expect(await ponds(const <String, dynamic>{'minDepth': 30}), lessThan(all / 4));
    expect(await ponds(const <String, dynamic>{'keep': 0}), 0);
    expect(await ponds(off), 0);
  });
}
