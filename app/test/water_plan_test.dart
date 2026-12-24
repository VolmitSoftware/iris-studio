import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketch_noise.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_plan.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

import 'water_fixture.dart';

List<int> labels(WorldMap map) => map.labels.buffer.asUint16List().toList();

/// The rivers of [pack] as a program draws them that has drawn nothing before.
Future<List<int>> _elsewhere(Pack pack) {
  final Uint8List bytes = pack.zip();
  return Isolate.run(() async => labels(await estimateTerrainMap(
      Pack.unzip(bytes), 1337, const MapRequest('RIVER', size: 512, scale: 2, borders: false), () => true,
      noise: NoiseAtlas(repositoryBundle('..', 'iris/noise')))));
}

void main() {
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));

  /// Hills on small continents, with rivers of the templates called [styles].
  Pack coast([List<String> styles = const <String>[], Json hydrology = const <String, dynamic>{}]) {
    final Pack pack = (waterDraft()
          ..landShare = .55
          ..customCoast = true
          ..low = 8
          ..waterStyles.addAll(styles))
        .build();
    final Json dimension = pack.read(pack.dimension);
    return pack.write(pack.dimension, <String, dynamic>{
      ...dimension,
      'continentZoom': 1.5,
      'hydrology': <String, dynamic>{...dimension['hydrology'] as Json, ...hydrology},
    });
  }

  /// Mountains without a sea.
  Pack hills([List<String> styles = const <String>[], double density = 1]) => (waterDraft()
        ..low = 8
        ..high = 110
        ..scale = .5
        ..waterDensity = density
        ..waterStyles.addAll(styles))
      .build();

  Future<WorldMap> draw(Pack pack, String layer, {int x = 0, double scale = 2}) =>
      estimateTerrainMap(pack, 1337, MapRequest(layer, x: x, size: 512, scale: scale, borders: false), () => true, noise: noise);
  Future<Map<HydrologyFeature, double>> shares(Pack pack, {double scale = 2}) async {
    final WorldMap map = await draw(pack, 'RIVER', scale: scale);
    return <HydrologyFeature, double>{
      for (final HydrologyFeature feature in HydrologyFeatures.values)
        feature: map.shares.where((Share share) => share.subject.path == 'water/${feature.id}').fold<double>(0, (double sum, Share share) => sum + share.fraction),
    };
  }

  late final Future<Map<HydrologyFeature, double>> plain = shares(coast()), inland = shares(hills());

  test('a low density thins out the streams before the rivers', () async {
    final Map<HydrologyFeature, double> full = await inland, few = await shares(hills(const <String>[], .1));
    double left(HydrologyFeature feature) => few[feature]! / full[feature]!;
    expect(left(HydrologyFeatures.stream), inExclusiveRange(0, .5));
    expect(left(HydrologyFeatures.river), greaterThan(left(HydrologyFeatures.stream)));
    expect(left(HydrologyFeatures.pond), lessThan(.35));
    expect((await shares(hills(const <String>[], 0))).values, everyElement(0));
  });

  test('the templates change the water that they are named after', () async {
    final Map<HydrologyFeature, double> usual = await plain;
    final Map<HydrologyFeature, double> tidal = await shares(coast(<String>['Tidal caves']));
    expect(tidal[HydrologyFeatures.grotto], greaterThan(usual[HydrologyFeatures.grotto]! * 1.2));
    final Map<HydrologyFeature, double> sinking = await shares(coast(<String>['Sinking rivers']));
    expect(sinking[HydrologyFeatures.sinkingRiver], greaterThan(usual[HydrologyFeatures.sinkingRiver]! * 1.1));
    final Map<HydrologyFeature, double> mountain = await shares(hills(<String>['Mountain stream']));
    expect(mountain[HydrologyFeatures.stream], greaterThan((await inland)[HydrologyFeatures.stream]! * 1.3));
    final Map<HydrologyFeature, double> winding = await shares(hills(<String>['Winding river']));
    expect(winding[HydrologyFeatures.river], lessThan((await inland)[HydrologyFeatures.river]! * .9));
  });

  Future<TerrainGrid> grid(Pack pack, {int seed = 1337}) {
    final Json dimension = pack.read(pack.dimension);
    return sampleTerrainGrid(pack, seed, const MapRequest('RIVER', size: 512, scale: 4), WorldHeight.read(dimension, pack), dimension, () => true, noise: noise);
  }

  test('inlets keep clear of the rivers', () async {
    int inlets = 0;
    for (final int seed in const <int>[1337, 42]) {
      final WaterPlan plan = (await grid(coast(), seed: seed)).plan!;
      for (final WaterLine line in plan.lines.where((WaterLine line) => line.feature == HydrologyFeatures.seaInlet)) {
        inlets++;
        double nearest = double.infinity;
        for (final WaterReach reach in plan.courses.reaches) {
          for (int p = 0; p < reach.xs.length; p++) {
            for (int q = 0; q < line.xs.length; q++) {
              final double dx = reach.xs[p] - line.xs[q], dz = reach.zs[p] - line.zs[q];
              nearest = math.min(nearest, math.sqrt(dx * dx + dz * dz) - line.half[q]);
            }
          }
        }
        expect(nearest, greaterThan(1), reason: 'from ${line.xs.first}, ${line.zs.first} of seed $seed');
      }
    }
    expect(inlets, greaterThan(20));
  });

  test('a large river with the delta template splits into three arms on a shallow coast', () async {
    Future<List<WaterLine>> arms(List<String> styles, int seed) async {
      final Pack pack = (waterDraft()
            ..landShare = .85
            ..customCoast = true
            ..low = 2
            ..high = 6
            ..waterStyles.addAll(styles))
          .build();
      return <WaterLine>[
        for (final WaterLine line in (await grid(pack, seed: seed)).plan!.lines)
          if (line.feature == HydrologyFeatures.mouth) line,
      ];
    }

    expect(await arms(const <String>[], 1337), isEmpty);
    for (final int seed in const <int>[1337, 7]) {
      final List<WaterLine> found = await arms(const <String>['River delta'], seed);
      final Iterable<int> together = found.map((WaterLine arm) =>
          found.where((WaterLine other) => (other.xs.first - arm.xs.first).abs() + (other.zs.first - arm.zs.first).abs() < 100).length);
      expect(together, contains(3));
      expect(together, everyElement(lessThanOrEqualTo(3)));
    }
  });

  test('Lake country turns hollows into deep lakes', () async {
    Future<(int, int)> lakes(List<String> styles) async {
      final Pack pack = (waterDraft()
            ..landShare = 1
            ..low = 8
            ..scale = 2
            ..waterStyles.addAll(styles))
          .build();
      int cells = 0, depth = 0;
      for (final int seed in const <int>[1337, 42, 7]) {
        final Json dimension = pack.read(pack.dimension);
        final TerrainGrid grid = await sampleTerrainGrid(
            pack, seed, const MapRequest('RIVER', size: 512, scale: 4), WorldHeight.read(dimension, pack), dimension, () => true,
            noise: noise);
        for (int i = 0; i < grid.courses.length; i++) {
          if (grid.courses[i]?.feature != HydrologyFeatures.lake) continue;
          cells++;
          depth = math.max(depth, grid.water[i] - grid.heights[i]);
        }
      }
      return (cells, depth);
    }

    final (int usual, int shallow) = await lakes(const <String>[]);
    final (int more, int deep) = await lakes(const <String>['Lake country']);
    expect(more, greaterThan(usual + 100));
    expect(deep, greaterThan(shallow));
  });

  test('each kind of coastal water has its own switch', () async {
    Json off(String name) => <String, dynamic>{
          'underground': <String, dynamic>{
            name: <String, dynamic>{'enabled': false},
          },
        };
    for (final (String name, HydrologyFeature feature) in <(String, HydrologyFeature)>[
      ('seaInlets', HydrologyFeatures.seaInlet),
      ('grottos', HydrologyFeatures.grotto),
      ('sinkingRivers', HydrologyFeatures.sinkingRiver),
    ]) {
      expect((await plain)[feature], greaterThan(0));
      expect((await shares(coast(const <String>[], off(name))))[feature], 0, reason: name);
    }
  });

  test('a river without an estuary reaches the sea as a river', () async {
    final Map<HydrologyFeature, double> found = await shares(coast(const <String>[], <String, dynamic>{
      'tiers': <Json>[
        <String, dynamic>{
          'name': 'river',
          'minCatchment': 1500,
          'halfWidth': <num>[2, 4],
          'estuary': <String, dynamic>{'length': 0},
        },
      ],
    }));
    expect(found[HydrologyFeatures.river], greaterThan(0));
    expect(found[HydrologyFeatures.mouth], 0);
  });

  test('overlapping maps draw the same water', () async {
    final Pack pack = coast(<String>['Tidal caves', 'River delta']);
    final WorldMap west = await draw(pack, 'RIVER'), east = await draw(pack, 'RIVER', x: 512);
    int wet = 0, different = 0;
    // The edge of a map does not see the land beyond it.
    for (int z = 16; z < 496; z++) {
      for (int x = 272; x < 496; x++) {
        final String? a = west.at(x, z)?.path, b = east.at(x - 256, z)?.path;
        if (a != null) wet++;
        if (a != b) different++;
      }
    }
    expect(wet, greaterThan(2000));
    expect(different, 0);
  });

  test('a square has the same inlets and caves in every plan', () {
    final Pack pack = coast(<String>['Tidal caves', 'River delta']);
    final Json dimension = pack.read(pack.dimension);
    final WorldHeight bounds = WorldHeight.read(dimension, pack);
    Set<String> inside(int left, int top, double west, double north, double blocks) {
      final Map<String, Json> docs = <String, Json>{pack.dimension: dimension};
      final WaterCourses courses = WaterCourses(pack, 1337, dimension, docs, noise, west, north, blocks);
      final WaterPlan plan = WaterPlan.of(courses, pack, 1337, dimension, docs, bounds, noise, west, north, blocks)!;
      return <String>{
        for (final (HydrologyFeature feature, List<double> xs, List<double> zs) in <(HydrologyFeature, List<double>, List<double>)>[
          for (final WaterLine line in plan.lines) (line.feature, line.xs, line.zs),
          for (final WaterCave cave in plan.caves)
            for (final WaterArm arm in cave.arms) (cave.feature, arm.xs, arm.zs),
        ])
          if ((xs[xs.length ~/ 2] / 512).floor() == left && (zs[zs.length ~/ 2] / 512).floor() == top) '${feature.id} $xs $zs',
      };
    }

    int count = 0;
    for (int i = 0; i < 16; i++) {
      final int left = i % 4, top = i ~/ 4;
      final Set<String> alone = inside(left, top, left * 512, top * 512, 512);
      expect(inside(left, top, left ~/ 2 * 1024, top ~/ 2 * 1024, 1024), alone, reason: 'square $left, $top');
      count += alone.length;
    }
    expect(count, greaterThan(40));
  });

  test('the ground at the border of two regions fits together', () async {
    final Pack pack = (waterDraft()
          ..landShare = .55
          ..customCoast = true
          ..low = 1
          ..high = 6
          ..waterStyles.add('River delta'))
        .build();
    final Json dimension = pack.read(pack.dimension);
    Future<TerrainGrid> sampled(int seed, int x, int z) =>
        sampleTerrainGrid(pack, seed, MapRequest('RIVER', x: x, z: z, size: 512, scale: 1), WorldHeight.read(dimension, pack), dimension, () => true, noise: noise);
    int beside = 0, different = 0;
    for (final (int seed, bool across) in const <(int, bool)>[(33, false), (4, true), (7, false), (21, true)]) {
      final TerrainGrid first = await sampled(seed, across ? -256 : 256, across ? 256 : -256), second = await sampled(seed, 256, 256),
          both = await sampled(seed, across ? 0 : 256, across ? 256 : 0);
      for (int along = 80; along < 432; along++) {
        for (int step = -40; step < 40; step++) {
          int at(int place) => across ? along * 512 + place : place * 512 + along;
          final TerrainGrid region = step < 0 ? first : second;
          final int here = at(step & 511), there = at(step + 256);
          beside++;
          if (region.heights[here] != both.heights[there]) different++;
        }
      }
    }
    expect(different / beside, lessThan(.002));
  });

  test('the water of an inlet or an arm holds together', () {
    int lines = 0;
    for (final int seed in const <int>[33, 7]) {
      final Pack pack = coast(const <String>['River delta']);
      final Json dimension = pack.read(pack.dimension);
      final Map<String, Json> docs = <String, Json>{pack.dimension: dimension};
      final WaterCourses courses = WaterCourses(pack, seed, dimension, docs, noise, 0, 0, 2048);
      final WaterPlan plan = WaterPlan.of(courses, pack, seed, dimension, docs, WorldHeight.read(dimension, pack), noise, 0, 0, 2048)!;
      for (final WaterLine line in plan.lines) {
        final Set<int> wet = <int>{};
        final double west = line.xs.first.floorToDouble() - 512, north = line.zs.first.floorToDouble() - 512;
        line.cut(west, north, 1, 1024, (int i, _) => wet.add(i));
        final List<int> open = <int>[wet.first];
        wet.remove(open.first);
        while (open.isNotEmpty) {
          final int at = open.removeLast();
          for (final int next in <int>[at - 1, at + 1, at - 1024, at + 1024]) {
            if (wet.remove(next)) open.add(next);
          }
        }
        lines++;
        expect(wet, isEmpty, reason: 'from ${line.xs.first}, ${line.zs.first} of seed $seed');
      }
    }
    expect(lines, greaterThan(40));
  });

  test('settings beyond the limits of Iris still give a plan', () async {
    const Map<String, List<String>> ranges = <String, List<String>>{
      'seaInlets': <String>['length', 'mouthHalfWidth', 'headHalfWidth', 'depth'],
      'grottos': <String>['length', 'radius', 'headroom', 'mouthWidth'],
      'sinkingRivers': <String>['length', 'drop', 'radius', 'headroom', 'fallHeight', 'hallRadius'],
    };
    const Map<String, List<String>> numbers = <String, List<String>>{
      'seaInlets': <String>['spacing', 'taper', 'widthVariation', 'meanderWidth', 'bankBand', 'maximumBankHeight'],
      'grottos': <String>['spacing', 'roughness', 'arms'],
      'sinkingRivers': <String>['lowestY', 'roughness'],
    };
    for (final num value in const <num>[0, -5, 5000]) {
      final TerrainGrid land = await grid(coast(const <String>[], <String, dynamic>{
        'underground': <String, dynamic>{
          for (final String name in ranges.keys)
            name: <String, dynamic>{
              'chance': 1,
              for (final String key in ranges[name]!) key: <num>[value, value],
              for (final String key in numbers[name]!) key: value,
            },
        },
      }));
      expect(land.plan, isNotNull);
    }
    for (final String name in ranges.keys) {
      for (final String key in ranges[name]!) {
        for (final num value in const <num>[0, 5000]) {
          await grid(coast(const <String>[], <String, dynamic>{
            'underground': <String, dynamic>{
              name: <String, dynamic>{'chance': 1, key: <num>[value, value]},
            },
          }));
        }
      }
    }
  });

  test('land that was kept from an earlier map follows the pack', () async {
    final Pack before = coast(<String>['Tidal caves']);
    final String home = before.files.keys.firstWhere((String path) => path == plains);
    final Json biome = before.read(home);
    final Pack after = before.write(home, <String, dynamic>{
      ...biome,
      'generators': <Json>[
        for (final Json link in (biome['generators'] as List<dynamic>).cast<Json>()) <String, dynamic>{...link, 'max': 30},
      ],
    });
    final List<int> old = labels(await draw(before, 'RIVER')), warm = labels(await draw(after, 'RIVER'));
    final List<int> fresh = await _elsewhere(after);
    expect(warm, isNot(old));
    expect(warm, fresh);
    expect(labels(await draw(after, 'RIVER')), fresh);
  });

  test('mouths, inlets and grottos hold the fluid of the sea', () async {
    final Pack water = coast(<String>['Tidal caves']);
    final Pack pack = water.write(water.dimension, <String, dynamic>{
      ...water.read(water.dimension),
      'fluidPalette': <String, dynamic>{
        'palette': <Json>[<String, dynamic>{'block': 'minecraft:lava'}],
      },
    });
    final Map<String, Set<String>> found = <String, Set<String>>{};
    for (final int x in const <int>[-256, 256, 768, 1280]) {
      final WorldMap map = await draw(pack, 'RIVER', x: x, scale: 1);
      for (int i = 0; i < 512 * 512; i++) {
        if (map.at(i % 512, i ~/ 512)?.path case final String path) {
          if (map.waterMaterials?[i] case final String block) (found[path] ??= <String>{}).add(block);
        }
      }
    }
    for (final HydrologyFeature feature in const <HydrologyFeature>[HydrologyFeatures.mouth, HydrologyFeatures.seaInlet, HydrologyFeatures.grotto]) {
      expect(found['water/${feature.id}'], <String>{'minecraft:lava'}, reason: feature.id);
    }
    expect(found['water/stream'], <String>{'minecraft:water'});
    final RegionVolume volume = await estimateRegion((pack: pack, seed: 1337, x: -32, z: 0), () => true, noise: noise);
    final int sea = WorldHeight.read(pack.read(pack.dimension), pack).sea;
    final WorldMap map = await draw(pack, 'RIVER', x: -256, scale: 1);
    int pools = 0;
    for (int z = 261; z < 512; z += 4) {
      for (int x = 1; x < 512; x += 4) {
        if (map.at(x, z)?.path != 'water/grotto' || map.waterMaterials?[z * 512 + x] != null) continue;
        final String block = volume.block(x, z - 256, sea);
        expect(block, isNot('minecraft:water'));
        if (block == 'minecraft:lava') pools++;
      }
    }
    expect(pools, greaterThan(5));
  });

  test('a grotto is a cave with water under dry ground', () async {
    final Pack pack = coast(<String>['Tidal caves']);
    final int sea = WorldHeight.read(pack.read(pack.dimension), pack).sea;
    int found = 0, flooded = 0;
    for (int chunk = -32; chunk <= 0 && found < 40; chunk += 32) {
      final RegionVolume volume = await estimateRegion((pack: pack, seed: 1337, x: chunk, z: 0), () => true, noise: noise);
      final WorldMap map = await estimateTerrainMap(
          pack, 1337, MapRequest('RIVER', x: chunk * 16 + 256, z: 256, size: 512, scale: 1, borders: false), () => true, noise: noise);
      for (int z = 5; z < 512; z += 4) {
        for (int x = 5; x < 512; x += 4) {
          if (map.at(x, z)?.path != 'water/grotto' || map.waterMaterials?[z * 512 + x] != null) continue;
          found++;
          if (volume.block(x, z, sea) != 'minecraft:water') continue;
          int roof = sea;
          while (volume.block(x, z, roof) == 'minecraft:water' || volume.block(x, z, roof) == 'minecraft:air') {
            roof++;
          }
          if (volume.block(x, z, roof + 3) != 'minecraft:air') flooded++;
        }
      }
    }
    expect(found, greaterThan(20));
    expect(flooded, greaterThan(found * .5));
  });

  group('a channel', () {
    final SketchNoise bed = SketchNoise(7);
    WaterSketch rivers(Json tier) => WaterSketch(<String, dynamic>{
          'density': 1,
          'tiers': <Json>[
            <String, dynamic>{'name': 'river', 'minCatchment': 100, 'halfWidth': <num>[6, 6], 'widthVariation': 0, ...tier},
          ],
        });
    ChannelPlace at(double x) => ChannelPlace(bed, x, x * .7);
    WaterColumn? column(WaterSketch rivers, double distance, {double mouth = 0, double x = 0}) =>
        rivers.channel(const <String, dynamic>{}, distance, 0, 30000, mouth, 1, at(x));

    test('widens and opens into the sea at its mouth', () {
      final WaterSketch wide = rivers(<String, dynamic>{
        'estuary': <String, dynamic>{'length': 100, 'flare': 2},
      });
      expect(column(wide, 9), isNull);
      expect(column(wide, 9, mouth: 1)!.feature, HydrologyFeatures.mouth);
    });

    test('has the bed and the rocks of its tier', () {
      int depth(String shape, double distance) => column(
              rivers(<String, dynamic>{
                'depthRatio': 1,
                'bed': <String, dynamic>{'shape': shape, 'noise': 0},
              }),
              distance)!
          .depth;
      expect(depth('SHALLOW', 0), depth('NATURAL', 0));
      expect(depth('SHALLOW', 4), lessThan(depth('NATURAL', 4)));
      int rocks(num density) => Iterable<int>.generate(400)
          .where((int i) =>
              (column(
                          rivers(<String, dynamic>{
                            'edge': 'CONTOUR',
                            'rocks': <String, dynamic>{'enabled': true, 'density': density, 'size': 4},
                          }),
                          4,
                          x: i / 20)
                      ?.rock ??
                  0) >
              0)
          .length;
      expect(rocks(0), 0);
      expect(rocks(1), greaterThan(rocks(.3)));
      expect(rocks(.3), greaterThan(0));
    });

    test('gathers its drops into falls where it has cascades', () {
      (int, int, int) falls(int step, bool cascades) => rivers(<String, dynamic>{'stepHeight': step, 'cascades': cascades}).falls(0, 30000);
      expect(falls(1, false), (1, 1, 1));
      expect(falls(2, false), (1, 2, 1));
      expect(falls(1, true), (1, 1, 4));
    });
  });
}
