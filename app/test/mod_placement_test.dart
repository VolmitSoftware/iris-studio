import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_placement.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

const HeightLimits world = HeightLimits(-64, 384, 63), deep = HeightLimits(-256, 768, 50);
const Json square = <String, dynamic>{'type': 'minecraft:in_square'}, biome = <String, dynamic>{'type': 'minecraft:biome'};
Json count(Object many) => <String, dynamic>{'type': 'minecraft:count', 'count': many};
Json map(String name) => <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': name};
Json rare(int chance) => <String, dynamic>{'type': 'minecraft:rarity_filter', 'chance': chance};
Json where(Json predicate) => <String, dynamic>{'type': 'minecraft:block_predicate_filter', 'predicate': predicate};
Json between(int low, int high, [String type = 'uniform']) => <String, dynamic>{
  'type': 'minecraft:height_range',
  'height': <String, dynamic>{
    'type': 'minecraft:$type',
    'min_inclusive': <String, dynamic>{'absolute': low},
    'max_inclusive': <String, dynamic>{'absolute': high},
  },
};
Json trapezoid(int far) => <String, dynamic>{'type': 'minecraft:trapezoid', 'max': far, 'min': -far, 'plateau': 0};
Json offset(int wide, int high) =>
    <String, dynamic>{'type': 'minecraft:offset', 'x': trapezoid(wide), 'y': trapezoid(high), 'z': trapezoid(wide)};
Json below(Object blocks) => <String, dynamic>{
  'type': 'minecraft:matching_blocks', 'blocks': blocks, 'offset': <int>[0, -1, 0],
};
const Json air = <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'};
Matcher near(double value) => closeTo(value, 0.000001);
Matcher refuses(String reason) => throwsA(isA<Refusal>().having((Refusal each) => each.reason, 'reason', contains(reason)));

Json at(List<int> offset, Object blocks) => <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': blocks, 'offset': offset};
Json many(String type, List<Json> parts) => <String, dynamic>{'type': 'minecraft:$type', 'predicates': parts};
Json not(Json inner) => <String, dynamic>{'type': 'minecraft:not', 'predicate': inner};
Json noise(double ratio, double offset, [int factor = 200]) =>
    <String, dynamic>{'type': 'minecraft:noise_based_count', 'noise_to_count_ratio': ratio, 'noise_factor': factor, 'noise_offset': offset};

void main() {
  ModPlacement read(List<Json> chain, {HeightLimits limits = world, double share = 1}) =>
      ModPlacement.read(chain, limits, share: share, blockTags: const <String, List<String>>{'mod:soil': <String>['mod:loam', 'mod:peat']});

  test('an ore keeps its count, its heights and its chance', () {
    final ModPlacement ore = read(<Json>[
      rare(3), count(<String, dynamic>{'type': 'uniform', 'min_inclusive': 2, 'max_inclusive': 4}), square, between(-24, 56, 'trapezoid'), biome,
    ]);
    expect(ore.spot, ModSpot.anywhere);
    expect(ore.deposit(world), <String, dynamic>{
      'minHeight': 40, 'maxHeight': 120, 'heightDistribution': 'TRIANGLE', 'surfaceClearance': 0, 'placementScope': 'FULL_HEIGHT',
      'minPerChunk': 2, 'maxPerChunk': 4, 'spawnChance': 0.333333,
    });
    expect(ore.deposit(deep)['minHeight'], 232);
    expect(ore.perChunk, near(1));
  });
  test('an uneven count goes into the chance', () {
    final Json seldom = <String, dynamic>{
      'type': 'minecraft:weighted_list',
      'distribution': <Json>[<String, dynamic>{'data': 0, 'weight': 19}, <String, dynamic>{'data': 1, 'weight': 1}],
    };
    final ModPlacement tree = read(<Json>[count(seldom), square, map('OCEAN_FLOOR')]);
    expect((tree.least, tree.most), (1, 1));
    expect(tree.chance, near(0.05));
    expect(tree.perChunk, near(0.05));
  });
  test('a chance after a count is for each of them', () {
    const Json layers = <String, dynamic>{'type': 'minecraft:count_on_every_layer', 'count': 120};
    final Json dune = read(<Json>[layers, rare(50), biome]).objects(const <String, dynamic>{}, world).single;
    expect(dune['density'], 3);
    expect(dune['chance'], near(0.8));
    final ModPlacement first = read(<Json>[rare(20), count(47), square, map('WORLD_SURFACE_WG')]);
    expect((first.least, first.chance), (47, 0.05));
    final ModPlacement patch = read(<Json>[count(10), square, map('WORLD_SURFACE_WG'), rare(5), count(96), offset(7, 0)]);
    expect((patch.least, patch.chance, patch.perChunk, patch.tries), (2 * 96, 1, 2 * 96, 96));
  });
  test('a patch counts before and after the ground', () {
    final ModPlacement flowers = read(<Json>[count(15), square, map('WORLD_SURFACE_WG'), biome, count(96), offset(7, 3), where(air)]);
    expect(flowers.perChunk, near(15 * 96));
    expect(flowers.standing, near(15 * 96 * 0.25));
    expect(flowers.column(), near(1 - math.exp(-(15 * 96 * 0.25) / 256)));
    expect((flowers.tries, flowers.reach), (96, 7));
    expect(flowers.notes, isEmpty);
  });
  test('leaves catch what falls from the top', () {
    final ModPlacement open = read(<Json>[count(4), square, map('MOTION_BLOCKING')]),
        shaded = read(<Json>[count(4), square, map('MOTION_BLOCKING_NO_LEAVES')]);
    expect(open.column(canopy: 0.5), near(1 - math.exp(-2 / 256)));
    expect(shaded.column(canopy: 0.5), near(1 - math.exp(-4 / 256)));
    expect(shaded.column(taken: 0.75), near(1 - math.exp(-1 / 256)));
  });
  test('the ground comes from predicates and tags', () {
    final ModPlacement plant = read(<Json>[
      square, map('MOTION_BLOCKING_NO_LEAVES'),
      where(<String, dynamic>{
        'type': 'all_of',
        'predicates': <Json>[
          below('mod:ash'),
          <String, dynamic>{'type': 'matching_block_tag', 'tag': 'mod:soil', 'offset': <int>[0, -1, 0]},
          <String, dynamic>{'type': 'not', 'predicate': below(<String>['minecraft:stone'])},
        ],
      }),
    ]);
    expect(plant.allowed, <String>['mod:ash', 'mod:loam', 'mod:peat']);
    expect(plant.notGround, <String>{'minecraft:stone'});
  });
  test('a sapling brings the ground of plants', () {
    Json lives(String plant) => where(<String, dynamic>{'type': 'would_survive', 'state': <String, dynamic>{'id': plant}});
    ModPlacement tree(String plant) => read(<Json>[count(10), square, map('OCEAN_FLOOR'), lives(plant)]);
    expect(tree('minecraft:oak_sapling').allowed, contains('minecraft:grass_block'));
    expect(tree('mod:palm_sapling').allowed, isEmpty, reason: 'Only the mod knows');
    expect(tree('minecraft:lily_pad').water, ModWater.surface);
  });
  test('water', () {
    const Json water = <String, dynamic>{'type': 'minecraft:matching_fluids', 'fluids': 'minecraft:water'};
    Json shallow(int deep) => <String, dynamic>{'type': 'minecraft:surface_water_depth_filter', 'max_water_depth': deep};
    ModWater of(List<Json> rest) => read(<Json>[square, ...rest]).water;
    expect(of(<Json>[map('OCEAN_FLOOR'), shallow(0)]), ModWater.dry);
    expect(of(<Json>[map('OCEAN_FLOOR'), shallow(3)]), ModWater.shallow);
    expect(of(<Json>[map('OCEAN_FLOOR_WG'), where(water)]), ModWater.under);
    expect(of(<Json>[map('WORLD_SURFACE_WG')]), ModWater.dry);
    final List<Json> both = read(<Json>[square, map('OCEAN_FLOOR')]).objects(<String, dynamic>{'place': <String>['mod/rock']}, world);
    expect(both.map((Json each) => each['underwater']), <bool?>[null, true]);
  });
  test('objects get a density and a chance', () {
    Json only(List<Json> chain, {HeightLimits limits = world, bool exact = false, double share = 1}) =>
        read(chain, limits: limits, share: share).objects(<String, dynamic>{'place': <String>['a']}, limits, exact: exact).single;
    final List<Json> tree = <Json>[count(10), square, map('MOTION_BLOCKING_NO_LEAVES')];
    expect(only(tree), <String, dynamic>{'place': <String>['a'], 'density': 10});
    expect(only(<Json>[rare(4), ...tree.skip(1)]), <String, dynamic>{'place': <String>['a'], 'chance': 0.25});
    expect(only(tree, share: 0.05)['chance'], 0.5);
    final Json split = only(tree, share: 0.25);
    expect((split['density'] as int) * (split['chance'] as num), closeTo(2.5, 0.00001));
    expect(only(<Json>[...tree, offset(7, 3)], exact: true), allOf(containsPair('density', 3), containsPair('chance', 0.833333), isNot(contains('translate'))));
  });
  test('what lies in the rock gets its height from the bottom of the pack', () {
    final ModPlacement geode = read(<Json>[rare(24), square, between(-58, 30), biome], limits: deep);
    expect(geode.objects(<String, dynamic>{}, deep), <Json>[
      <String, dynamic>{
        'chance': 0.041667, 'mode': 'FLOATING',
        'translate': <String, dynamic>{'y': 198, 'yRandom': 88},
      },
    ]);
  });
  test('a search from any height ends in caves', () {
    Json scan(String way) => <String, dynamic>{
      'type': 'minecraft:environment_scan',
      'direction_of_search': way,
      'max_steps': 12,
      'target_condition': <String, dynamic>{'type': 'minecraft:solid'},
      'allowed_search_condition': air,
    };
    Json up(int y) => <String, dynamic>{'type': 'minecraft:random_offset', 'xz_spread': 0, 'y_spread': y};
    final ModPlacement moss = read(<Json>[count(125), square, between(-64, 256), scan('down'), up(1)]);
    expect((moss.spot, moss.lift.least, moss.lift.most), (ModSpot.floor, 0, 0));
    expect(moss.standing, moss.perChunk);
    expect(moss.objects(<String, dynamic>{}, world).single, allOf(containsPair('carvingSupport', 'CARVING_ONLY'), containsPair('caveAnchorMode', 'FLOOR')));
    final ModPlacement vines = read(<Json>[count(60), square, between(-64, 256), scan('up'), up(-1)]);
    expect((vines.spot, vines.lift.least), (ModSpot.ceiling, 0));
  });
  test('at any height the conditions decide between floor and ceiling', () {
    Json solid(int y) => <String, dynamic>{'type': 'minecraft:solid', 'offset': <int>[0, y, 0]};
    final ModPlacement grass = read(<Json>[count(100), square, between(0, 99), where(air), where(solid(-1))]);
    expect(grass.spot, ModSpot.floor);
    expect(grass.standing, near(1));
    final ModPlacement roots = read(<Json>[count(100), square, between(0, 99), where(solid(1))]);
    expect(roots.spot, ModSpot.ceiling);
    expect(roots.standing, near(1));
    final Json notAir = <String, dynamic>{'type': 'minecraft:not', 'predicate': <String, dynamic>{...air, 'offset': <int>[0, -1, 0]}};
    expect(read(<Json>[count(100), square, between(0, 99), where(air), where(notAir)]).spot, ModSpot.floor);
    expect(read(<Json>[count(100), square, between(0, 99), where(solid(-1))]).spot, ModSpot.anywhere);
  });
  test('an even range of heights stays even when it is moved', () {
    const Json solid = <String, dynamic>{'type': 'minecraft:solid', 'offset': <int>[0, -1, 0]};
    final ModPlacement roots = read(<Json>[count(100), square, between(0, 99), offset(7, 3), where(air), where(solid)]);
    expect(roots.standing, near(1));
    expect((roots.spot, roots.lift.least, roots.lift.most), (ModSpot.floor, 0, 0));
    final ModPlacement sunk = read(<Json>[count(100), square, between(0, 99), offset(7, 3), where(air), where(solid),
      <String, dynamic>{'type': 'minecraft:offset', 'x': 0, 'y': -1, 'z': 0},
    ]);
    expect((sunk.lift.least, sunk.lift.most), (-1, -1));
  });
  test('a floor gets as many as in the dimension that the feature is made for', () {
    const Json solid = <String, dynamic>{'type': 'minecraft:solid', 'offset': <int>[0, -1, 0]};
    const Json all = <String, dynamic>{
      'type': 'minecraft:height_range', ModPlacement.levels: 128,
      'height': <String, dynamic>{
        'type': 'minecraft:uniform',
        'min_inclusive': <String, dynamic>{'above_bottom': 0}, 'max_inclusive': <String, dynamic>{'below_top': 0},
      },
    };
    expect(read(<Json>[count(64), square, all, where(air), where(solid)], limits: deep).standing, near(0.5));
    // Rock has as many ores in each block, first in more of the chunks, then more in each.
    final Json ore = read(<Json>[rare(2), count(4), square, all], limits: deep).deposit(deep);
    expect(<Object?>[ore['minPerChunk'], ore['maxPerChunk'], ore['spawnChance']], <Object?>[12, 12, null]);
  });
  test('what hangs asks for the block above it', () {
    final ModPlacement vine = read(<Json>[count(100), square, between(0, 99), where(air), where(at(<int>[0, 1, 0], 'minecraft:moss_block'))]);
    expect(vine.spot, ModSpot.ceiling);
    expect(vine.allowed, <String>['minecraft:moss_block']);
  });
  test('something deep in the ground keeps its depth', () {
    final ModPlacement deepOre = read(<Json>[
      count(5), square, between(-64, 128),
      <String, dynamic>{'type': 'minecraft:surface_relative_threshold_filter', 'heightmap': 'OCEAN_FLOOR_WG', 'max_inclusive': -13},
    ]);
    expect(deepOre.deposit(world)['surfaceClearance'], 13);
  });
  test('a choice of offsets counts each of them', () {
    Json step(int y) => <String, dynamic>{'type': 'minecraft:offset', 'x': 0, 'y': y, 'z': 0};
    final ModPlacement either = read(<Json>[
      square, map('WORLD_SURFACE'),
      <String, dynamic>{'type': 'minecraft:randomly_selected', 'placements': <Json>[step(0), step(-1), step(-1), step(0)]},
    ]);
    expect(either.standing, near(0.5));
    expect((either.lift.least, either.lift.most), (-1, 0));
  });
  test('rules of mods count where they are known', () {
    final ModPlacement crop = read(<Json>[
      rare(2), square, map('MOTION_BLOCKING_NO_LEAVES'),
      <String, dynamic>{'type': 'farmersdelight:biome_tag', 'tag': 'minecraft:is_overworld'},
      <String, dynamic>{'type': 'create:config_filter'},
      <String, dynamic>{'type': 'lithostitched:condition', 'condition': <String, dynamic>{}},
    ]);
    expect(crop.biomeTags, <String>{'minecraft:is_overworld'});
    expect(crop.notes.single, contains('lithostitched:condition'));
    expect(() => read(<Json>[square, <String, dynamic>{'type': 'mod:moonlight'}]), refuses('mod:moonlight'));
    expect(() => read(<Json>[count(1), square]), refuses('height'));
    expect(() => read(<Json>[count(0), square, map('WORLD_SURFACE')]), refuses('never'));
    expect(() => read(<Json>[square, map('WORLD_SURFACE')]).deposit(world), refuses('ground'));
  });

  test('a search through rock ends on the other side of a cave', () {
    ModSpot found(String way, Json target) => read(<Json>[square, between(0, 99), <String, dynamic>{
      'type': 'minecraft:environment_scan', 'direction_of_search': way, 'max_steps': 12, 'target_condition': target,
    }]).spot;
    const Json here = <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:air'};
    expect(found('up', here), ModSpot.floor);
    expect(found('down', here), ModSpot.ceiling);
    expect(found('up', many('all_of', <Json>[here, at(<int>[0, 1, 0], 'minecraft:stone')])), ModSpot.ceiling);
    expect(found('down', many('all_of', <Json>[here, below('minecraft:stone')])), ModSpot.floor);
    expect(found('up', const <String, dynamic>{'type': 'minecraft:solid'}), ModSpot.ceiling);
  });

  group('conditions that never hold on natural land', () {
    const List<Object> edge = <Object>['It looks for an edge or a wall'], made = <Object>['It grows on what other features place'];
    List<Object?> land(List<Json> steps, {bool rock = false}) => <Object?>[read(<Json>[square, map('WORLD_SURFACE_WG'), ...steps]).unnatural(rock: rock)];

    test('are found for blocks of other features', () {
      final Json log = at(<int>[1, 0, 0], <String>['minecraft:birch_log']);
      expect(land(<Json>[offset(0, 12), where(many('all_of', <Json>[<String, dynamic>{'type': 'minecraft:replaceable'}, log]))]), made);
      expect(land(<Json>[where(not(log))]), <Object?>[null]);
      expect(land(<Json>[<String, dynamic>{
        'type': 'minecraft:environment_scan', 'direction_of_search': 'up', 'max_steps': 2,
        'target_condition': many('all_of', <Json>[<String, dynamic>{'type': 'minecraft:replaceable'}, below(<String>['minecraft:birch_log'])]),
      }]), made);
      expect(land(<Json>[where(below(<String>['minecraft:birch_log', 'minecraft:grass_block']))]), <Object?>[null]);
    });

    test('are found for walls and cliffs', () {
      expect(land(<Json>[where(at(<int>[1, 0, 0], 'minecraft:stone'))]), edge);
      expect(land(<Json>[where(at(<int>[1, -1, 0], 'minecraft:stone'))]), <Object?>[null]);
      expect(land(<Json>[where(at(<int>[1, -1, 0], 'minecraft:air'))]), edge);
      expect(land(<Json>[where(not(at(<int>[1, 0, 0], <String>['minecraft:air', 'minecraft:snow'])))]), edge);
      expect(land(<Json>[where(many('any_of', <Json>[at(<int>[1, -1, 0], 'minecraft:water'), at(<int>[-1, -1, 0], 'minecraft:water')]))]), <Object?>[null]);
      // Beside the floor of a cave is a wall as easily as not.
      final ModPlacement cave = read(<Json>[
        square, between(0, 99),
        <String, dynamic>{
          'type': 'minecraft:environment_scan', 'direction_of_search': 'down', 'max_steps': 12,
          'target_condition': <String, dynamic>{'type': 'minecraft:solid'}, 'allowed_search_condition': air,
        },
        <String, dynamic>{'type': 'minecraft:random_offset', 'xz_spread': 0, 'y_spread': 1},
        where(at(<int>[1, 0, 0], 'minecraft:stone')),
      ]);
      expect(cave.unnatural(), isNull);
    });

    test('are found for ceilings that are only one block thick', () {
      Json hangs(List<Json> more) => <String, dynamic>{
        'type': 'minecraft:environment_scan', 'direction_of_search': 'up', 'max_steps': 32,
        'target_condition': many('all_of', <Json>[at(<int>[0, 1, 0], 'minecraft:nether_wart_block'), at(<int>[0, 0, 0], 'minecraft:air'), ...more]),
      };
      List<Object?> of(List<Json> more) => <Object?>[read(<Json>[count(50), square, between(0, 99), hangs(more)]).unnatural()];
      expect(of(<Json>[at(<int>[0, 2, 0], 'minecraft:air')]), edge);
      expect(of(const <Json>[]), <Object?>[null]);
      expect(of(<Json>[at(<int>[1, 0, 0], 'minecraft:air')]), <Object?>[null]);
    });

    test('are found inside of rock', () {
      List<Object?> rock(Json predicate) => <Object?>[read(<Json>[square, between(0, 99), where(predicate)]).unnatural(rock: true)];
      expect(rock(at(<int>[0, 0, 0], <String>['minecraft:deepslate_iron_ore', 'minecraft:deepslate_gold_ore'])), made);
      expect(rock(at(<int>[0, 0, 0], '#c:ores_in_ground/stone')), made);
      expect(rock(many('any_of', <Json>[at(<int>[0, 6, 0], 'minecraft:air'), at(<int>[-6, 0, 0], 'minecraft:air')])), edge);
      expect(rock(at(<int>[0, 0, 0], 'minecraft:stone')), <Object?>[null]);
    });
  });

  group('a count by noise', () {
    double mean(List<Json> steps) => read(<Json>[...steps, square, map('WORLD_SURFACE_WG')]).perChunk;

    test('knows how often the noise has each value', () {
      expect(mean(<Json>[noise(9, 0)]), closeTo(1.95, 0.05));
      expect(mean(<Json>[noise(8, -0.4)]), closeTo(0.47, 0.05));
      expect(mean(<Json>[<String, dynamic>{'type': 'minecraft:noise_threshold_count', 'noise_level': -0.584, 'below_noise': 100, 'above_noise': 0}]), closeTo(10, 0.5));
    });

    test('goes together with others of the same noise', () {
      // Both have one only between -0.5 and 0.
      expect(mean(<Json>[noise(1, 0.5), noise(-1, 0)]), closeTo(0.342, 0.02));
      expect(mean(<Json>[noise(1, 0.5), noise(-1, 0, 90)]), closeTo((1 * 0.342 + 1 * 0.342 + 2 * 0.158) * 0.5, 0.05));
    });
  });
}
