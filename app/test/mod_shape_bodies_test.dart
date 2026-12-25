import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_shape_blocks.dart';
import 'package:iris_studio/mod_shape_features.dart';
import 'package:iris_studio/mod_shape_random.dart';
import 'package:iris_studio/mod_shape_rules.dart';
import 'package:iris_studio/mod_shape_run.dart';
import 'package:iris_studio/mod_shape_scene.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

typedef Cells = Map<Spot, String>;

const HeightLimits limits = HeightLimits(-64, 384, 63);
const ModLand land = ModLand(
  biomes: <String, ModBiome>{}, features: <String, ModFeature>{}, structures: <String, ModStructure>{},
  blockTags: <String, List<String>>{'test:rocks': <String>['minecraft:stone', 'test:slate']},
);

ShapeRun runOf(ShapeScene scene, String seed, [Set<String>? notes]) =>
    ShapeRun(ShapeWorld(scene), ShapeBlocks(land, null), ShapeRandom(seed), limits, notes ?? <String>{}, <Json, ShapeNoise>{}, shapeFeatures);

/// Builds [feature] at the middle of [scene] and gives what changed.
Cells build(Json feature, {ShapeScene? scene, String seed = 'a', int y = 0, Set<String>? notes, bool fails = false}) {
  final ShapeRun run = runOf(scene ?? groundScene('minecraft:grass_block'), seed, notes);
  expect(run.feature(feature, 0, y, 0), !fails);
  return <Spot, String>{for (final (int x, int y, int z, String state) in run.world.cells) (x, y, z): state};
}

Json shape(String type, [Json config = const <String, dynamic>{}]) => <String, dynamic>{'type': 'minecraft:$type', ...config};
Json state(String name, [Json values = const <String, dynamic>{}]) => <String, dynamic>{'Name': name, if (values.isNotEmpty) 'Properties': values};
Json only(String name) => <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': state(name)};
Json uniform(int least, int most) => <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': least, 'max_inclusive': most};
const Json inAir = <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'};

int count(Cells cells, String id) => cells.values.where((String state) => idOf(state) == id).length;
Iterable<int> heights(Cells cells) => cells.keys.map((Spot spot) => spot.$2);
int low(Cells cells) => heights(cells).reduce(math.min);
int high(Cells cells) => heights(cells).reduce(math.max);

void main() {
  test('A boulder sits in the ground and holds only its block', () {
    for (final Json config in <Json>[
      shape('block_blob', <String, dynamic>{'state': state('test:slate'), 'can_place_on': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:grass_block'}}),
      shape('forest_rock', <String, dynamic>{'config': <String, dynamic>{'state': state('test:slate')}}),
    ]) {
      final Cells cells = build(config, y: 6);
      expect(cells.values.toSet(), <String>{'test:slate'});
      expect(cells.length, inInclusiveRange(1, 40));
      expect(low(cells), greaterThanOrEqualTo(-4));
      expect(high(cells), lessThanOrEqualTo(1));
    }
  });

  test('A boulder needs a ground that it may stand on', () {
    final Json only = shape('block_blob', <String, dynamic>{
      'state': state('test:slate'), 'can_place_on': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:sand'},
    });
    expect(build(only, fails: true), isEmpty);
    expect(build(only, scene: groundScene('minecraft:sand')), isNotEmpty);
  });

  test('A pile lies on the ground, two blocks high at most', () {
    final Cells cells = build(shape('block_pile', <String, dynamic>{'state_provider': only('minecraft:hay_block')}));
    expect(cells.values.toSet(), <String>{'minecraft:hay_block'});
    expect(low(cells), 0);
    expect(high(cells), lessThanOrEqualTo(1));
    for (final Spot spot in cells.keys.where((Spot spot) => spot.$2 == 1)) {
      expect(cells, contains((spot.$1, 0, spot.$3)));
    }
  });

  test('A delta holds its fluid in the top of the ground, with a rim', () {
    final Cells cells = build(
      shape('delta_feature', <String, dynamic>{
        'contents': state('minecraft:lava'), 'rim': state('minecraft:magma_block'), 'size': 5, 'rim_size': 1,
      }),
      scene: groundScene('minecraft:netherrack'),
      y: -1,
    );
    expect(heights(cells).toSet(), <int>{-1});
    expect(count(cells, 'minecraft:lava'), greaterThan(30));
    expect(count(cells, 'minecraft:magma_block'), greaterThan(3));
  });

  test('A lake has its fluid below the ground, air above it and a barrier around it', () {
    final Cells cells = build(shape('lake', <String, dynamic>{'fluid': only('minecraft:lava'), 'barrier': only('minecraft:stone')}));
    expect(count(cells, 'minecraft:lava'), greaterThan(10));
    for (final MapEntry<Spot, String> cell in cells.entries) {
      if (cell.value == 'minecraft:lava') expect(cell.key.$2, inInclusiveRange(-4, -1));
      if (cell.value == carved) expect(cell.key.$2, inInclusiveRange(0, 3));
      if (cell.value != 'minecraft:lava') continue;
      for (final Spot side in <Spot>[...sides, (0, -1, 0)]) {
        final Spot next = (cell.key.$1 + side.$1, cell.key.$2 + side.$2, cell.key.$3 + side.$3);
        expect(cells[next], anyOf('minecraft:lava', 'minecraft:stone'));
      }
    }
  });

  test('A geode has its layers in order and is hollow', () {
    final Cells cells = build(
      shape('geode', <String, dynamic>{
        'blocks': <String, dynamic>{
          'filling_provider': only('minecraft:air'),
          'inner_layer_provider': only('test:inner'),
          'alternate_inner_layer_provider': only('test:budding'),
          'middle_layer_provider': only('test:middle'),
          'outer_layer_provider': only('test:outer'),
          'inner_placements': <Json>[state('minecraft:amethyst_cluster')],
          'cannot_replace': '#minecraft:features_cannot_replace', 'invalid_blocks': '#minecraft:geode_invalid_blocks',
        },
        'layers': <String, dynamic>{}, 'crack': <String, dynamic>{'generate_crack_chance': 0},
        'use_alternate_layer0_chance': 0.2, 'outer_wall_distance': uniform(4, 6),
      }),
      scene: rockScene('minecraft:stone'),
    );
    double mean(String id) {
      final List<Spot> spots = <Spot>[for (final MapEntry<Spot, String> cell in cells.entries) if (idOf(cell.value) == id) cell.key];
      final Iterable<Spot> air = cells.entries.where((MapEntry<Spot, String> cell) => cell.value == carved).map((MapEntry<Spot, String> cell) => cell.key);
      double middle(int Function(Spot spot) part) => air.map(part).reduce((int a, int b) => a + b) / air.length;
      final double x = middle((Spot spot) => spot.$1), y = middle((Spot spot) => spot.$2), z = middle((Spot spot) => spot.$3);
      return spots.map((Spot spot) => math.sqrt(math.pow(spot.$1 - x, 2) + math.pow(spot.$2 - y, 2) + math.pow(spot.$3 - z, 2))).reduce((double a, double b) => a + b) / spots.length;
    }

    expect(count(cells, carved), greaterThan(50));
    expect(mean(carved), lessThan(mean('test:inner')));
    expect(mean('test:inner'), lessThan(mean('test:middle')));
    expect(mean('test:middle'), lessThan(mean('test:outer')));
    final Set<String> facings = <String>{for (final String state in cells.values) if (idOf(state) == 'minecraft:amethyst_cluster') ?valuesOf(state)['facing']};
    expect(facings.length, greaterThan(2));
  });

  test('An iceberg floats with most of it around the surface of the water', () {
    final Cells cells = build(shape('iceberg', <String, dynamic>{'state': state('minecraft:packed_ice')}), scene: seaScene());
    expect(count(cells, 'minecraft:packed_ice') + count(cells, 'minecraft:snow_block'), greaterThan(100));
    expect(low(cells), inInclusiveRange(-18, -1));
    expect(high(cells), inInclusiveRange(1, 40));
    expect(cells.values.where((String state) => fluidOf(state) != null), isEmpty);
  });

  test('An island in the End gets narrower to its bottom', () {
    final Cells cells = build(shape('end_island'), scene: skyScene);
    int wide(int y) => cells.keys.where((Spot spot) => spot.$2 == y).length;
    expect(high(cells), 0);
    expect(wide(0), greaterThan(60));
    expect(wide(low(cells)), lessThan(wide(0)));
  });

  test('Blobs replace only their target and fill a diamond', () {
    final Cells cells = build(
      shape('netherrack_replace_blobs', <String, dynamic>{'target': state('minecraft:netherrack'), 'state': state('minecraft:basalt', <String, dynamic>{'axis': 'y'}), 'radius': 3}),
      scene: rockScene('minecraft:netherrack'),
    );
    expect(cells.length, 63);
    expect(cells.values.toSet(), <String>{'minecraft:basalt[axis=y]'});
    expect(cells.keys.every((Spot spot) => spot.$1.abs() + spot.$2.abs() + spot.$3.abs() <= 3), isTrue);
  });

  test('A dungeon has a spawner in the middle, walls and chests at them', () {
    expect(build(shape('monster_room'), scene: rockScene('minecraft:stone'), fails: true), isEmpty);
    final Cells cells = build(shape('monster_room'), scene: besideScene('minecraft:stone'));
    expect(cells[(0, 0, 0)], 'minecraft:spawner');
    expect(count(cells, 'minecraft:mossy_cobblestone'), greaterThan(10));
    expect(count(cells, 'minecraft:cobblestone'), greaterThan(30));
    expect(count(cells, 'minecraft:chest'), inInclusiveRange(1, 2));
    expect(high(cells), 3);
  });

  test('The platform of the void is flat', () {
    final Cells start = build(shape('void_start_platform'), scene: skyScene);
    expect(start.length, 33 * 33);
    expect(start[(0, 0, 0)], 'minecraft:cobblestone');
  });

  test('A spike of ice stands in the snow and gets thinner', () {
    for (final Json config in <Json>[
      shape('ice_spike'),
      shape('spike', <String, dynamic>{
        'state': 'minecraft:packed_ice', 'can_place_on': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:snow_block'},
        'can_replace': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': <String>['minecraft:dirt', 'minecraft:snow_block', 'minecraft:ice']},
      }),
    ]) {
      final Cells cells = build(config, scene: groundScene('minecraft:snow_block'), y: 3);
      int wide(int y) => cells.keys.where((Spot spot) => spot.$2 == y).length;
      expect(cells.values.toSet(), <String>{'minecraft:packed_ice'});
      expect(high(cells), greaterThan(5));
      expect(low(cells), lessThan(0));
      expect(wide(high(cells)), lessThanOrEqualTo(wide(1)));
    }
  });

  test('Columns of basalt stand on the ground, the middle ones highest', () {
    final Cells cells = build(
      shape('basalt_columns', <String, dynamic>{'config': <String, dynamic>{'reach': 1, 'height': uniform(5, 8)}}), scene: groundScene('minecraft:netherrack'),
    );
    expect(cells.values.map(idOf).toSet(), <String>{'minecraft:basalt'});
    expect(high(cells), inInclusiveRange(3, 8));
    for (final Spot spot in cells.keys.where((Spot spot) => spot.$2 > 0)) {
      expect(cells, contains((spot.$1, spot.$2 - 1, spot.$3)));
    }
  });

  test('A pillar reaches from the ceiling of a cave to its floor', () {
    final Cells cells = build(shape('basalt_pillar'), scene: caveScene('minecraft:netherrack', 12), y: 11);
    for (int y = 0; y < 12; y++) {
      expect(cells[(0, y, 0)], startsWith('minecraft:basalt'));
    }
    expect(cells.keys.where((Spot spot) => spot.$2 == -1).length, greaterThan(20));
  });

  test('Glowstone hangs from the ceiling in one piece', () {
    final Cells cells = build(shape('glowstone_blob'), scene: caveScene('minecraft:netherrack', 24), y: 23);
    expect(cells.values.toSet(), <String>{'minecraft:glowstone'});
    expect(cells.length, greaterThan(5));
    final Set<Spot> left = cells.keys.toSet(), edge = <Spot>{(0, 23, 0)};
    while (edge.isNotEmpty) {
      final Spot spot = edge.first;
      edge.remove(spot);
      if (!left.remove(spot)) continue;
      for (final Spot side in directions.values) {
        edge.add((spot.$1 + side.$1, spot.$2 + side.$2, spot.$3 + side.$3));
      }
    }
    expect(left, isEmpty);
  });

  test('A block stands only where it can', () {
    final Json torch = shape('simple_block', <String, dynamic>{'to_place': only('minecraft:torch')});
    expect(build(torch), <Spot, String>{(0, 0, 0): 'minecraft:torch'});
    expect(build(torch, y: 3, fails: true), isEmpty);
    expect(build(shape('simple_block', <String, dynamic>{'to_place': only('test:slate')}), y: 3), <Spot, String>{(0, 3, 0): 'test:slate'});
  });

  test('A tall plant gets both halves', () {
    expect(build(shape('simple_block', <String, dynamic>{'to_place': only('minecraft:tall_grass')})), <Spot, String>{
      (0, 0, 0): 'minecraft:tall_grass[half=lower]', (0, 1, 0): 'minecraft:tall_grass[half=upper]',
    });
  });

  test('A column has its layers in order and stops at what is in its way', () {
    final Json column = shape('block_column', <String, dynamic>{
      'direction': 'up', 'allowed_placement': inAir, 'prioritize_tip': false,
      'layers': <Json>[
        <String, dynamic>{'height': 3, 'provider': only('test:slate')},
        <String, dynamic>{'height': 1, 'provider': only('test:tip')},
      ],
    });
    expect(build(column).values.toList(), <String>['test:slate', 'test:slate', 'test:slate', 'test:tip']);
    expect(build(column, scene: caveScene('minecraft:stone', 3)).length, 2);
  });

  test('A cluster of dripstone grows from both sides of a cave', () {
    final Json cluster = <String, dynamic>{
      'floor_to_ceiling_search_range': 24, 'height': uniform(3, 6), 'radius': uniform(4, 6), 'max_stalagmite_stalactite_height_diff': 1, 'height_deviation': 3,
      'density': 0.9, 'wetness': 0,
    };
    for (final Json config in <Json>[
      shape('dripstone_cluster', <String, dynamic>{
        ...cluster, 'dripstone_block_layer_thickness': uniform(2, 4), 'chance_of_dripstone_column_at_max_distance_from_center': 0.1,
        'max_distance_from_edge_affecting_chance_of_dripstone_column': 3, 'max_distance_from_center_affecting_height_bias': 8,
      }),
      shape('speleothem_cluster', <String, dynamic>{
        ...cluster, 'base_block': 'minecraft:dripstone_block', 'pointed_block': 'minecraft:pointed_dripstone', 'replaceable_blocks': '#minecraft:dripstone_replaceable_blocks',
        'speleothem_block_layer_thickness': uniform(2, 4), 'chance_of_speleothem_at_max_distance_from_center': 0.1,
        'max_distance_from_edge_affecting_chance_of_speleothem': 3, 'max_distance_from_center_affecting_height_bias': 8,
      }),
    ]) {
      final Cells cells = build(config, scene: caveScene('minecraft:stone', 20), y: 10);
      final Iterable<MapEntry<Spot, String>> points = cells.entries.where((MapEntry<Spot, String> cell) => idOf(cell.value) == 'minecraft:pointed_dripstone');
      expect(points.where((MapEntry<Spot, String> cell) => cell.key.$2 < 8).map((MapEntry<Spot, String> cell) => valuesOf(cell.value)['vertical_direction']).toSet(), <String>{'up'});
      expect(points.where((MapEntry<Spot, String> cell) => cell.key.$2 > 12).map((MapEntry<Spot, String> cell) => valuesOf(cell.value)['vertical_direction']).toSet(), <String>{'down'});
      expect(points.map((MapEntry<Spot, String> cell) => valuesOf(cell.value)['thickness']).toSet(), containsAll(<String>['tip', 'frustum']));
      expect(count(cells, 'minecraft:dripstone_block'), greaterThan(40));
      for (final Spot spot in cells.keys) {
        if (idOf(cells[spot]!) == 'minecraft:dripstone_block') expect(spot.$2 < 0 || spot.$2 >= 20, isTrue);
      }
    }
  });

  test('Large dripstone is a cone at the ceiling and one on the floor', () {
    final Cells cells = build(
      shape('large_dripstone', <String, dynamic>{
        'floor_to_ceiling_search_range': 30, 'column_radius': uniform(3, 8), 'height_scale': 1.0, 'max_column_radius_to_cave_height_ratio': 0.33,
        'stalactite_bluntness': 0.5, 'stalagmite_bluntness': 0.6, 'wind_speed': 0, 'min_radius_for_wind': 4, 'min_bluntness_for_wind': 0.6,
      }),
      scene: caveScene('minecraft:stone', 24), y: 12,
    );
    int wide(int y) => cells.keys.where((Spot spot) => spot.$2 == y).length;
    expect(cells.values.toSet(), <String>{'minecraft:dripstone_block'});
    expect(wide(0), greaterThan(wide(4)));
    expect(wide(23), greaterThan(wide(19)));
  });

  test('A single dripstone hangs or stands with a base', () {
    final Json config = shape('pointed_dripstone', <String, dynamic>{
      'chance_of_taller_dripstone': 1, 'chance_of_directional_spread': 0.7, 'chance_of_spread_radius2': 0.5, 'chance_of_spread_radius3': 0.5,
    });
    final Cells standing = build(config, scene: groundScene('minecraft:stone'));
    expect(standing[(0, 0, 0)], allOf(contains('thickness=frustum'), contains('vertical_direction=up')));
    expect(standing[(0, 1, 0)], contains('thickness=tip'));
    expect(standing[(0, -1, 0)], 'minecraft:dripstone_block');
    expect(build(config, scene: caveScene('minecraft:stone', 20), y: 19)[(0, 19, 0)], contains('vertical_direction=down'));
  });

  test('A blob grows only from one accepted neighbour', () {
    final Cells cells = build(
      shape('random_neighbor_spread', <String, dynamic>{
        'block': only('test:glow'), 'accepted_neighbors': 'test:glow', 'can_replace': inAir, 'attempts': 400, 'xz_offset': uniform(-4, 4), 'y_offset': uniform(-4, 0),
      }),
      scene: caveScene('minecraft:stone', 20), y: 19,
    );
    expect(cells.length, greaterThan(5));
    expect(low(cells), greaterThanOrEqualTo(15));
  });

  test('A crevasse is a long cut in the ground with its fill at the bottom', () {
    final Cells cells = build(
      shape('crevasse', <String, dynamic>{
        'max_width': 5, 'max_length': 30, 'min_footprint': 10, 'cursor_surface_search_range': 8, 'column_surface_search_range': 8, 'twistiness': 0.4, 'tapering': 0.6,
        'turn_factor': 0.5, 'carve_depth': 8, 'fill_depth': 5, 'surface_block': only('minecraft:air'), 'fill_block': only('minecraft:water'),
        'carvable_blocks': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': <String>['minecraft:grass_block', 'minecraft:dirt', 'minecraft:stone']},
        'acceptable_barrier': <String, dynamic>{'type': 'minecraft:solid'},
      }),
      y: -1,
    );
    expect(count(cells, carved), greaterThan(60));
    expect(count(cells, 'minecraft:water'), greaterThan(20));
    expect(low(cells), inInclusiveRange(-9, -5));
    final Iterable<int> x = cells.keys.map((Spot spot) => spot.$1), z = cells.keys.map((Spot spot) => spot.$3);
    expect(math.max(x.reduce(math.max) - x.reduce(math.min), z.reduce(math.max) - z.reduce(math.min)), greaterThan(14));
  });

  test('Magma lies in the ground under water', () {
    final Cells cells = build(
      shape('underwater_magma', <String, dynamic>{'floor_search_range': 5, 'placement_radius_around_floor': 1, 'placement_probability_per_valid_position': 1}),
      scene: waterScene('minecraft:sand'),
    );
    expect(cells.values.toSet(), <String>{'minecraft:magma_block'});
    expect(high(cells), -1);
  });

  test('A disk replaces the ground it is made for', () {
    final Cells cells = build(shape('disk', <String, dynamic>{
      'state_provider': only('minecraft:clay'), 'radius': 2, 'half_height': 1,
      'target': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': <String>['minecraft:dirt', 'minecraft:grass_block']},
    }));
    expect(cells.length, 13);
    expect(heights(cells).toSet(), <int>{-1});
  });

  test('A patch of moss covers the floor and carries its plants', () {
    final Cells cells = build(
      shape('vegetation_patch', <String, dynamic>{
        'replaceable': '#test:rocks', 'ground_state': only('minecraft:moss_block'), 'surface': 'floor', 'depth': 1, 'extra_bottom_block_chance': 0, 'vertical_range': 5,
        'vegetation_chance': 0.8, 'xz_radius': 4, 'extra_edge_column_chance': 0.3,
        'vegetation_feature': <String, dynamic>{'feature': shape('simple_block', <String, dynamic>{'to_place': only('minecraft:moss_carpet')}), 'placement': <Json>[]},
      }),
      scene: caveScene('minecraft:stone', 10), y: 3,
    );
    expect(count(cells, 'minecraft:moss_block'), greaterThan(60));
    expect(count(cells, 'minecraft:moss_carpet'), greaterThan(30));
  });

  test('Sculk grows over the floor of a cave', () {
    final Cells cells = build(
      shape('sculk_patch', <String, dynamic>{
        'charge_count': 10, 'amount_per_charge': 32, 'spread_attempts': 64, 'growth_rounds': 0, 'spread_rounds': 1, 'extra_rare_growths': 0, 'catalyst_chance': 0,
      }),
      scene: caveScene('minecraft:deepslate', 12),
    );
    expect(count(cells, 'minecraft:sculk'), greaterThan(20));
    for (final MapEntry<Spot, String> cell in cells.entries) {
      if (cell.value == 'minecraft:sculk') expect(cell.key.$2, lessThan(0));
    }
    expect(count(cells, 'minecraft:sculk_vein'), greaterThan(5));
  });

  test('The pillars of the End stand at their places', () {
    final Cells cells = build(
      shape('end_spike', <String, dynamic>{
        'crystal_invulnerable': false,
        'spikes': <Json>[<String, dynamic>{'centerX': 0, 'centerZ': 0, 'radius': 3, 'height': 80, 'guarded': true}],
      }),
      scene: skyScene,
    );
    expect(high(cells), greaterThan(80 - 70));
    expect(count(cells, 'minecraft:iron_bars'), greaterThan(40));
    expect(count(cells, 'minecraft:bedrock'), 1);
  });

  test('A desert well has water in the middle and a roof', () {
    final Cells cells = build(shape('desert_well'), scene: groundScene('minecraft:sand'));
    expect(cells[(0, -1, 0)], 'minecraft:water');
    expect(cells[(0, 3, 0)], 'minecraft:sandstone');
    expect(count(cells, 'minecraft:suspicious_sand'), inInclusiveRange(1, 2));
  });

  test('A replacement changes only what its rule names', () {
    final Json swap = shape('replace_single_block', <String, dynamic>{
      'targets': <Json>[
        <String, dynamic>{'target': <String, dynamic>{'predicate_type': 'minecraft:block_match', 'block': 'minecraft:stone'}, 'state': state('test:slate')},
      ],
    });
    expect(build(swap, scene: rockScene('minecraft:stone')), <Spot, String>{(0, 0, 0): 'test:slate'});
    expect(build(swap, scene: rockScene('minecraft:dirt')), isEmpty);
  });

  test('What is inside a list of shapes is built at its own offset', () {
    final Cells cells = build(shape('overlay', <String, dynamic>{
      'features': <Json>[
        <String, dynamic>{'feature': shape('simple_block', <String, dynamic>{'to_place': only('test:slate')}), 'placement': <Json>[]},
        <String, dynamic>{
          'feature': shape('simple_block', <String, dynamic>{'to_place': only('test:moss')}),
          'placement': <Json>[<String, dynamic>{'type': 'minecraft:offset', 'x': 1, 'y': 2, 'z': 0}],
        },
      ],
    }));
    expect(cells, <Spot, String>{(0, 0, 0): 'test:slate', (1, 2, 0): 'test:moss'});
  });

  test('A type without a builder is left out and named', () {
    final Set<String> notes = <String>{};
    expect(build(<String, dynamic>{'type': 'test:giant_head'}, notes: notes, fails: true), isEmpty);
    expect(notes, <String>{'Leaves out giant head'});
  });

  test('A noise counts as often as the noise of the game is that low, once for each place', () {
    // Under 0.589 lies 90 percent of the land. Two counts of the same noise agree.
    const Json below = <String, dynamic>{'type': 'minecraft:noise_threshold_count', 'noise_level': 0.589, 'below_noise': 1, 'above_noise': 0};
    const Json based = <String, dynamic>{'type': 'minecraft:noise_based_count', 'noise_factor': 200, 'noise_offset': -0.589, 'noise_to_count_ratio': 1};
    int built(List<Json> placement) => <int>[
      for (int i = 0; i < 1000; i++)
        if (runOf(groundScene('minecraft:grass_block'), 'noise $i').chain(placement, shape('simple_block', <String, dynamic>{'to_place': only('minecraft:stone')}), 0, 0, 0)) i,
    ].length;
    expect(built(<Json>[below]), inInclusiveRange(870, 930));
    expect(built(<Json>[based]), inInclusiveRange(70, 130));
    expect(built(<Json>[below, based]), 0);
  });
}
