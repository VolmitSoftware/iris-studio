import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_placement.dart';
import 'package:iris_studio/mod_shapes.dart';
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

final Pack pack = Pack('test', <String, Uint8List>{'dimensions/test.json': utf8.encode('{"name":"Test","regions":[]}')});
late final ModJar jar;

const Json square = <String, dynamic>{'type': 'minecraft:in_square'};
const Json top = <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'WORLD_SURFACE_WG'};
const Json ice = <String, dynamic>{'Name': 'minecraft:packed_ice'};
Json heights(int least, int most) => <String, dynamic>{
  'type': 'minecraft:height_range',
  'height': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': <String, dynamic>{'absolute': least}, 'max_inclusive': <String, dynamic>{'absolute': most}},
};
Json one(String type, [Json more = const <String, dynamic>{}]) => <String, dynamic>{'type': type, ...more};
Json held(Json feature, [List<Json> placement = const <Json>[]]) => <String, dynamic>{'feature': feature, 'placement': placement};
final Json boulder = one('minecraft:forest_rock', <String, dynamic>{'state': const <String, dynamic>{'Name': 'minecraft:andesite'}});
final Json spike = one('minecraft:large_dripstone', <String, dynamic>{
  'column_radius': 3, 'height_scale': 1, 'max_column_radius_to_cave_height_ratio': 0.5, 'stalactite_bluntness': 0.5, 'stalagmite_bluntness': 0.5, 'wind_speed': 0,
  'min_radius_for_wind': 9, 'min_bluntness_for_wind': 9,
});

ModFeature feature(Json json, List<Json> placement, {String key = 'test:shape', List<String> biomes = const <String>['test:land']}) => ModFeature(
  key: key, type: '${json['type']}', config: <String, dynamic>{...json}..remove('type'), placement: placement, kind: ModFeatureKind.other, biomes: biomes, blocks: const <String>[],
);

ModBuild build(Json json, List<Json> placement, {String key = 'test:shape', double share = 1, ModLand land = ModLand.none}) {
  final ModBuild build = modShape(feature(json, placement, key: key), land, pack: pack, jar: jar, share: share);
  if (build.refusal == null) expect(build.list, 'objects');
  return build;
}

Map<String, ObjectFile> objects(ModBuild build) => <String, ObjectFile>{
  for (final MapEntry<String, Object> each in build.files.entries) each.key: ObjectFile.read(each.value as Uint8List),
};
Set<String> blocksOf(ModBuild build) => objects(build).values.expand((ObjectFile each) => each.palette).map((String state) => state.split('[').first).toSet();
List<Json> entriesOf(ModBuild build, String mode) => build.entries.where((Json each) => each['mode'] == mode).toList();

/// How many bodies all entries put into a chunk.
double often(ModBuild build) => build.entries.fold(0, (double sum, Json each) => sum + (each['chance'] as num? ?? 1) * (each['density'] as num? ?? 1));

Json _cluster(String replaceable, Object thickness, {int radius = 3}) => one('minecraft:dripstone_cluster', <String, dynamic>{
  'replaceable_blocks': replaceable, 'floor_to_ceiling_search_range': 12, 'height': 4, 'radius': radius, 'max_stalagmite_stalactite_height_diff': 1,
  'height_deviation': 3, 'speleothem_block_layer_thickness': thickness, 'density': 0.6, 'wetness': 0, 'chance_of_speleothem_at_max_distance_from_center': 0.5,
  'max_distance_from_edge_affecting_chance_of_speleothem': 3, 'max_distance_from_center_affecting_height_bias': 8, 'base_block': 'minecraft:dripstone_block',
  'pointed_block': 'minecraft:pointed_dripstone',
});

void main() {
  setUpAll(() async => jar = await readModJar(jarOf(<String, Object>{'fabric.mod.json': <String, dynamic>{'id': 'test', 'version': '1', 'schemaVersion': 1}})));

  test('a boulder gives the same objects each time and stands on the ground', () {
    final ModBuild first = build(boulder, <Json>[square, top]), again = build(boulder, <Json>[square, top]);
    expect(first.refusal, isNull);
    expect(first.files.keys, everyElement(startsWith('objects/test/shape_')));
    expect(first.files.length, inInclusiveRange(4, 12));
    expect(jsonEncode(first.entries), jsonEncode(again.entries));
    first.files.forEach((String name, Object file) => expect(again.files[name], file, reason: name));
    expect(blocksOf(first), <String>{'minecraft:andesite'});
    expect(first.entries.single['place'], everyElement(startsWith('test/shape_')));
  });

  test('another key gives other bodies under its own name', () {
    final ModBuild first = build(boulder, <Json>[square, top]), other = build(boulder, <Json>[square, top], key: 'test:pile/3');
    expect(other.files.keys, everyElement(startsWith('objects/test/pile/3_')));
    expect(other.files.values.map((Object each) => base64Encode(each as Uint8List)), isNot(first.files.values.map((Object each) => base64Encode(each as Uint8List))));
  });

  test('a shape from any height in a cave stands on its floor and hangs from its ceiling', () {
    final ModBuild made = build(spike, <Json>[square, heights(0, 100)]);
    expect(made.refusal, isNull);
    expect(entriesOf(made, 'CEILING_HANG'), hasLength(1));
    expect(entriesOf(made, 'ORGANIC_STILT'), isNotEmpty);
    expect(blocksOf(made), <String>{'minecraft:dripstone_block'});
  });

  test('on a cave floor each entry holds only variants that begin equally deep, as Iris stands them on their lowest block', () {
    const Json thickness = <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': 1, 'max_inclusive': 5};
    final ModBuild made = build(_cluster('#minecraft:dripstone_replaceable_blocks', thickness, radius: 1), <Json>[square, heights(0, 100)]);
    final List<Json> floors = entriesOf(made, 'ORGANIC_STILT');
    expect(floors.length, greaterThan(1));
    expect(floors.map((Json each) => (each['translate'] as Json)['y']).toSet(), hasLength(floors.length));
    double sum = 0;
    for (final Json entry in floors) {
      sum += (entry['chance'] as num? ?? 1) * (entry['density'] as num? ?? 1);
      for (final Object? name in entry['place'] as List<Object?>) {
        final ObjectFile file = objects(made)['objects/$name.iob']!;
        // The tip of the floor stands in the first free block, so the base reaches as deep as the entry moves it.
        final Iterable<int> solid = <int>[for (int i = 0; i < file.cells.length; i += 4) if (file.palette[file.cells[i + 3]] != 'minecraft:void_air') file.cells[i + 1]];
        final Iterable<int> tips = <int>[for (int i = 0; i < file.cells.length; i += 4) if (file.palette[file.cells[i + 3]].startsWith('minecraft:pointed_dripstone')) file.cells[i + 1]];
        if (tips.isNotEmpty) expect(solid.reduce(math.min) - tips.reduce(math.min), (entry['translate'] as Json)['y'], reason: '$name');
      }
    }
    final Json hanging = entriesOf(made, 'CEILING_HANG').single;
    expect(sum, closeTo((hanging['chance'] as num? ?? 1) * (hanging['density'] as num? ?? 1), 0.02));
  });

  test('what grows from the floor of a cave holds nothing of what hangs from its ceiling, also where both meet', () {
    const Json tall = <String, dynamic>{'height': 14, 'density': 1.0};
    final Json cluster = <String, dynamic>{..._cluster('#minecraft:dripstone_replaceable_blocks', 1), ...tall};
    final Json large = one('minecraft:large_dripstone', const <String, dynamic>{
      'floor_to_ceiling_search_range': 30, 'column_radius': 6, 'height_scale': 2.0, 'max_column_radius_to_cave_height_ratio': 0.5,
      'stalactite_bluntness': 0.3, 'stalagmite_bluntness': 0.3, 'wind_speed': 0, 'min_radius_for_wind': 40, 'min_bluntness_for_wind': 1.0,
    });
    for (final Json shape in <Json>[cluster, large]) {
      final ModBuild made = build(shape, <Json>[square, heights(0, 100)]);
      expect(entriesOf(made, 'ORGANIC_STILT'), isNotEmpty);
      expect(entriesOf(made, 'CEILING_HANG'), isNotEmpty);
      objects(made).forEach((String name, ObjectFile file) {
        final Map<(int, int), List<int>> columns = <(int, int), List<int>>{};
        for (int i = 0; i < file.cells.length; i += 4) {
          (columns[(file.cells[i], file.cells[i + 2])] ??= <int>[]).add(file.cells[i + 1]);
          expect(file.palette[file.cells[i + 3]], isNot(anyOf(contains('tip_merge'), contains('vertical_direction=down'))), reason: name);
        }
        for (final List<int> column in columns.values) {
          expect(column.reduce(math.max) - column.reduce(math.min), column.length - 1, reason: '$name has a gap');
        }
      });
    }
  });

  test('a cluster from the floor of a cave also hangs from its ceiling', () {
    const Json down = <String, dynamic>{
      'type': 'environment_scan', 'direction_of_search': 'down', 'max_steps': 12, 'target_condition': <String, dynamic>{'type': 'solid'},
    };
    final ModBuild made = build(_cluster('#minecraft:dripstone_replaceable_blocks', 2), <Json>[square, heights(0, 100), down, const <String, dynamic>{'type': 'offset', 'x': 0, 'y': 1, 'z': 0}]);
    expect(entriesOf(made, 'ORGANIC_STILT'), isNotEmpty);
    expect(entriesOf(made, 'CEILING_HANG'), isNotEmpty);
  });

  test('dripstone on the ground keeps its base', () {
    final ModBuild made = build(
      one('minecraft:pointed_dripstone', const <String, dynamic>{'chance_of_taller_dripstone': 0.2, 'chance_of_directional_spread': 0.7}), <Json>[square, top],
    );
    expect(blocksOf(made), <String>{'minecraft:dripstone_block', 'minecraft:pointed_dripstone'});
  });

  test('a pillar from any height hangs from the ceiling', () {
    final ModBuild made = build(one('minecraft:basalt_pillar'), <Json>[square, heights(0, 100)]);
    expect(made.refusal, isNull);
    expect(made.entries.map((Json each) => each['mode']).toSet(), <String>{'CEILING_HANG'});
  });

  test('magma from any height lies on the floor of caves with water', () {
    final ModBuild made = build(
      one('minecraft:underwater_magma', const <String, dynamic>{'floor_search_range': 5, 'placement_radius_around_floor': 1, 'placement_probability_per_valid_position': 0.5}),
      <Json>[square, heights(0, 100)],
    );
    expect(made.entries, isNotEmpty);
    for (final Json entry in made.entries) {
      expect(entry, allOf(containsPair('mode', 'ORGANIC_STILT'), containsPair('underwater', true), containsPair('caveAnchorMode', 'FLOOR')));
    }
    expect(made.notes, contains('It also appears where the original finds no place for it'));
  });

  test('magma on the bottom of the sea has one entry, although its height also counts on land', () {
    final ModBuild made = build(
      one('minecraft:underwater_magma', const <String, dynamic>{'floor_search_range': 5, 'placement_radius_around_floor': 1, 'placement_probability_per_valid_position': 0.5}),
      <Json>[square, const <String, dynamic>{'type': 'heightmap', 'heightmap': 'OCEAN_FLOOR_WG'}],
    );
    expect(made.entries.single['underwater'], isTrue);
  });

  test('blue ice lies in the sea, seldom, and says that it is an estimate', () {
    final ModBuild made = build(one('minecraft:blue_ice'), <Json>[square, heights(30, 61)]);
    expect(blocksOf(made), <String>{'minecraft:blue_ice'});
    expect(made.entries.single, allOf(containsPair('onwater', true), containsPair('chance', lessThan(0.05))));
    expect(made.notes, contains('How often it appears is an estimate'));
  });

  test('corals stand on the bottom of the sea, also inside a choice', () {
    final Json block = held(one('minecraft:simple_block', const <String, dynamic>{'to_place': 'minecraft:tube_coral_block'}), <Json>[
      const <String, dynamic>{'type': 'block_predicate_filter', 'predicate': <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:water'}},
    ]);
    final ModFeature choice = feature(one('minecraft:simple_random_selector', <String, dynamic>{
      'features': <Json>[held(one('minecraft:coral_tree', <String, dynamic>{'feature': block})), held(one('minecraft:coral_claw', <String, dynamic>{'feature': block}))],
    }), <Json>[square, const <String, dynamic>{'type': 'heightmap', 'heightmap': 'OCEAN_FLOOR_WG'}]);
    expect(shapeTakes(choice), isTrue);
    final ModBuild made = modShape(choice, ModLand.none, pack: pack, jar: jar);
    expect(made.refusal, isNull);
    expect(blocksOf(made), <String>{'minecraft:tube_coral_block'});
    expect(made.entries.single['underwater'], isTrue);
  });

  test('a shape that asks for water and a ground at any height stands on the floor of flooded caves', () {
    final Json block = held(one('minecraft:simple_block', const <String, dynamic>{'to_place': 'minecraft:tube_coral_block'}));
    final ModBuild made = build(one('minecraft:coral_claw', <String, dynamic>{'feature': block}), <Json>[
      square, heights(0, 100),
      const <String, dynamic>{
        'type': 'block_predicate_filter',
        'predicate': <String, dynamic>{
          'type': 'all_of',
          'predicates': <Json>[
            <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:water'},
            <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:stone', 'offset': <int>[0, -1, 0]},
          ],
        },
      },
    ]);
    expect(made.entries, isNotEmpty);
    expect(made.entries, everyElement(allOf(containsPair('mode', 'ORGANIC_STILT'), containsPair('underwater', true))));
  });

  test('a geode that needs rock stays in the rock, and one that does not is an island in the sky', () {
    Json geode(int threshold) => one('minecraft:geode', <String, dynamic>{
      'blocks': const <String, dynamic>{
        'filling_provider': 'minecraft:stone', 'inner_layer_provider': 'minecraft:stone', 'alternate_inner_layer_provider': 'minecraft:stone', 'middle_layer_provider': 'minecraft:dirt',
        'outer_layer_provider': 'minecraft:grass_block', 'inner_placements': <Object?>[], 'cannot_replace': 'minecraft:bedrock', 'invalid_blocks': 'minecraft:bedrock',
      },
      'layers': const <String, dynamic>{'filling': 1.7, 'inner_layer': 2.2, 'middle_layer': 3.2, 'outer_layer': 4.2},
      'crack': const <String, dynamic>{'generate_crack_chance': 0}, 'outer_wall_distance': 4, 'distribution_points': 3, 'point_offset': 1, 'noise_multiplier': 0.05,
      'invalid_blocks_threshold': threshold,
    });
    final Json rock = build(geode(1), <Json>[square, heights(0, 40)]).entries.single;
    expect(rock, allOf(containsPair('mode', 'FLOATING'), containsPair('meld', true)));
    final ModBuild island = build(geode(1000), <Json>[square, heights(220, 240)]);
    expect(island.entries.single, allOf(containsPair('mode', 'FLOATING'), isNot(contains('meld'))));
    expect(blocksOf(island), contains('minecraft:grass_block'));
  });

  test('a shape at the walls of caves is refused, instead of lying in the rock', () {
    const Json beside = <String, dynamic>{
      'type': 'block_predicate_filter', 'predicate': <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:stone', 'offset': <int>[1, 0, 0]},
    };
    final ModFeature wall = feature(one('minecraft:overlay', <String, dynamic>{'features': <Json>[held(boulder)]}), <Json>[square, heights(0, 100), beside]);
    expect(shapeRefusal(wall, ModLand.none), 'It looks for an edge or a wall');
  });

  Json over(Object? block, [List<int> offset = const <int>[0, -1, 0]]) => <String, dynamic>{
    'type': 'block_predicate_filter', 'predicate': <String, dynamic>{'type': 'matching_blocks', 'blocks': block, 'offset': offset},
  };

  test('a cluster on the ground that its placement names is built there and nowhere else', () {
    final Json sparse = <String, dynamic>{..._cluster('#minecraft:dripstone_replaceable_blocks', 1, radius: 1), 'density': 0.2};
    final ModBuild made = build(sparse, <Json>[square, top, over('minecraft:dripstone_block')]);
    expect(made.entries, isNotEmpty);
    expect(made.entries.map((Json each) => each['groundWhitelist']), everyElement(<String>['minecraft:dripstone_block']));
  });

  test('a choice that goes by its ground gives an entry for each ground', () {
    Json blob(String target, String block) => held(one('minecraft:netherrack_replace_blobs', <String, dynamic>{'target': target, 'state': block, 'radius': 5}));
    final ModBuild made = build(one('minecraft:simple_random_selector', <String, dynamic>{
      'features': <Json>[blob('minecraft:terracotta', 'test:white'), blob('minecraft:red_terracotta', 'test:black')],
    }), <Json>[square, top]);
    final Map<String, Set<String>> found = <String, Set<String>>{
      for (final Json entry in made.entries)
        '${entry['groundWhitelist']}': <String>{for (final Object? name in entry['place'] as List<Object?>) ...objects(made)['objects/$name.iob']!.palette},
    };
    expect(found, <String, Set<String>>{'[minecraft:terracotta]': <String>{'test:white'}, '[minecraft:red_terracotta]': <String>{'test:black'}});
  });

  test('a body inside the ground replaces only ground, and is not placed more often than it takes to cover it', () {
    final Json blob = one('minecraft:netherrack_replace_blobs', const <String, dynamic>{'target': 'minecraft:terracotta', 'state': 'test:white', 'radius': 8});
    final Json entry = build(blob, <Json>[const <String, dynamic>{'type': 'count', 'count': 2000}, square, top]).entries.single;
    expect(entry['meld'], isTrue);
    expect(entry['density'], inInclusiveRange(10, 60));
    final Json stone = <String, dynamic>{...blob, 'target': 'minecraft:stone'};
    expect(build(stone, <Json>[one('minecraft:count', const <String, dynamic>{'count': 500}), square, heights(30, 30)]).entries.single['density'], inInclusiveRange(10, 60));
    expect(build(stone, <Json>[one('minecraft:count', const <String, dynamic>{'count': 500}), square, heights(0, 99)]).entries.single['density'], 500);
    expect(build(boulder, <Json>[square, top]).entries.single, isNot(contains('meld')));
  });

  test('a filter that looks for an edge is refused, one that finds level land is not', () {
    expect(build(boulder, <Json>[square, top, over('minecraft:air', const <int>[2, -1, 0])]).refusal, 'It looks for an edge or a wall');
    expect(build(boulder, <Json>[square, top, over('minecraft:air', const <int>[2, 0, 0])]).refusal, isNull);
  });

  test('counts that move nothing only say how often a shape appears', () {
    final ModBuild made = build(boulder, <Json>[
      const <String, dynamic>{'type': 'count_on_every_layer', 'count': 1}, const <String, dynamic>{'type': 'count', 'count': 6},
      const <String, dynamic>{'type': 'rarity_filter', 'chance': 60},
    ]);
    expect(often(made), closeTo(0.1, 0.005));
    expect(made.entries.single['place'], hasLength(greaterThan(6)));
  });

  final Json crack = one('minecraft:crevasse', const <String, dynamic>{
    'max_width': 4, 'max_length': 16, 'min_footprint': 10, 'cursor_surface_search_range': 8, 'column_surface_search_range': 8, 'twistiness': 4.0, 'tapering': 0.6,
    'turn_factor': 0.05, 'carve_depth': 8, 'fill_depth': 3, 'surface_block': 'minecraft:air', 'fill_block': 'minecraft:lava',
    'carvable_blocks': <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:magma_block'},
    'acceptable_barrier': <String, dynamic>{'type': 'matching_blocks', 'blocks': 'minecraft:magma_block'},
  });

  test('a crevasse from any height is as frequent on each floor as in its own dimension', () {
    final double pack = often(build(crack, <Json>[square, heights(0, 255)]));
    final double nether = often(build(crack, <Json>[square, <String, dynamic>{...heights(0, 255), ModPlacement.levels: 128}]));
    expect(nether / pack, closeTo(2, 0.05));
  });

  test('a crevasse from any height opens in the floor of a cave', () {
    final ModBuild made = build(crack, <Json>[square, heights(0, 100)]);
    expect(made.entries, isNotEmpty);
    expect(made.entries, everyElement(allOf(containsPair('mode', 'ORGANIC_STILT'), containsPair('groundWhitelist', <String>['minecraft:magma_block']))));
  });

  test('a choice of lithostitched can hold a placed feature without a weight', () {
    final Json boulder = one('minecraft:forest_rock', const <String, dynamic>{'state': <String, dynamic>{'Name': 'test:rock'}});
    final ModBuild made = build(one('lithostitched:weighted_selector', <String, dynamic>{
      'features': <Json>[held(boulder, const <Json>[<String, dynamic>{'type': 'rarity_filter', 'chance': 4}])],
    }), <Json>[square, top]);
    expect(made.entries.single['chance'], closeTo(0.25, 0.01));
  });

  test('a cluster finds the rock it asks for', () {
    final Json cluster = _cluster('#minecraft:terracotta', 2);
    final ModLand land = ModLand(biomes: const <String, ModBiome>{}, features: const <String, ModFeature>{}, structures: const <String, ModStructure>{},
      blockTags: <String, List<String>>{'minecraft:terracotta': <String>[for (int i = 0; i < 40; i++) 'test:clay_$i', 'minecraft:terracotta']});
    final ModBuild made = build(cluster, <Json>[square, heights(0, 100)], land: land);
    expect(made.refusal, isNull);
    expect(blocksOf(made), contains('minecraft:pointed_dripstone'));
    expect(made.entries.map((Json each) => each['groundWhitelist']), everyElement(contains('minecraft:terracotta')));
  });

  test('a crevasse opens in the one block it may cut, however many blocks close it in', () {
    final Json crevasse = one('minecraft:crevasse', const <String, dynamic>{
      'acceptable_barrier': <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'test:barrier'},
      'carvable_blocks': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:magma_block'}, 'carve_depth': 7, 'column_surface_search_range': 8,
      'cursor_surface_search_range': 8, 'fill_block': <String, dynamic>{'id': 'minecraft:lava'}, 'fill_depth': 3, 'max_length': 16, 'max_width': 4, 'min_footprint': 10,
      'surface_block': <String, dynamic>{'id': 'minecraft:air'}, 'tapering': 0.6, 'turn_factor': 0.05, 'twistiness': 4.0,
    });
    final ModLand land = ModLand(biomes: const <String, ModBiome>{}, features: const <String, ModFeature>{}, structures: const <String, ModStructure>{},
      blockTags: <String, List<String>>{'test:barrier': <String>[for (int i = 0; i < 60; i++) 'test:wall_$i', 'minecraft:magma_block']});
    final ModBuild made = build(crevasse, <Json>[square, heights(0, 100), one('minecraft:environment_scan', const <String, dynamic>{
      'direction_of_search': 'down', 'max_steps': 8, 'target_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:magma_block'},
      'allowed_search_condition': <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'},
    })], land: land);
    expect(made.refusal, isNull);
    expect(blocksOf(made), containsAll(<String>['minecraft:lava', 'minecraft:void_air']));
  });

  test('a scan below the ground puts a body as deep as the game does', () {
    Json under(int y, String block) => <String, dynamic>{'type': 'minecraft:matching_blocks', 'offset': <int>[0, y, 0], 'blocks': <String>[block]};
    final ModBuild made = build(one('minecraft:end_platform'), const <Json>[]);
    expect(made.refusal, 'The game places it for itself');
    final ModBuild deep = build(one('minecraft:block_pile', <String, dynamic>{'state_provider': one('minecraft:simple_state_provider', const <String, dynamic>{'state': ice})}), <Json>[
      square, top, one('minecraft:environment_scan', <String, dynamic>{
        'direction_of_search': 'down', 'max_steps': 6,
        'target_condition': <String, dynamic>{'type': 'minecraft:all_of', 'predicates': <Json>[under(3, 'minecraft:grass_block'), under(2, 'minecraft:dirt')]},
      }), one('minecraft:offset', const <String, dynamic>{'x': 0, 'y': 4, 'z': 0}),
    ]);
    expect(deep.refusal, isNull);
    expect(deep.entries.single.containsKey('translate'), isTrue);
    expect((deep.entries.single['translate'] as Json)['y'], 1);
  });

  final Json pile = one('minecraft:block_pile', <String, dynamic>{'state_provider': one('minecraft:simple_state_provider', const <String, dynamic>{'state': ice})});
  Json scan(String way, Json target) => one('minecraft:environment_scan', <String, dynamic>{'direction_of_search': way, 'max_steps': 32, 'target_condition': target});

  test('a pile below trees is built without them, and says so', () {
    final ModBuild made = build(pile, <Json>[
      square, top, scan('up', const <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:oak_leaves', 'offset': <int>[0, 1, 0]}),
      scan('down', const <String, dynamic>{'type': 'minecraft:solid'}),
    ]);
    expect(made.refusal, isNull);
    expect(made.notes, contains('It also appears where the original finds no place for it'));
  });

  test('a shape for the edge of a cliff is refused', () {
    final ModBuild made = build(pile, <Json>[
      square, top, scan('down', const <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:air', 'offset': <int>[3, -1, 0]}),
    ]);
    expect(made.refusal, 'It looks for an edge or a wall');
  });

  Json patch(Object ground, Json plant, {List<Json> placement = const <Json>[], String replaceable = '#minecraft:dirt'}) => one('minecraft:vegetation_patch', <String, dynamic>{
    'surface': 'floor', 'depth': 2, 'vertical_range': 3, 'extra_bottom_block_chance': 0, 'extra_edge_column_chance': 0, 'vegetation_chance': 1, 'xz_radius': 3,
    'replaceable': replaceable, 'ground_state': ground, 'vegetation_feature': held(plant, placement),
  });
  const Json air = <String, dynamic>{'id': 'minecraft:air'};
  Json fall(int high, {Json state = const <String, dynamic>{'id': 'minecraft:water'}}) => one('minecraft:tree', <String, dynamic>{
    'trunk_provider': <String, dynamic>{'type': 'minecraft:simple', 'state': state},
    'trunk_placer': <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': high, 'height_rand_a': 0, 'height_rand_b': 0},
  });
  final Json post = one('minecraft:simple_block', const <String, dynamic>{'to_place': <String, dynamic>{'id': 'test:post'}});

  group('what builds nothing says why', () {
    test('a hole in the floor of a cave, which Iris cannot place', () {
      final ModBuild made = build(patch(air, one('minecraft:no_op'), replaceable: 'minecraft:stone'), <Json>[square, heights(0, 40), scan('down', one('minecraft:solid')), one('minecraft:offset', const <String, dynamic>{'y': 1})]);
      expect(made.refusal, 'It only digs, which Iris cannot do in caves');
      expect(made.files, isEmpty);
    });

    test('columns of water that run down once the game places them', () {
      expect(build(patch(air, fall(2)), <Json>[square, top]).refusal, 'Its water only flows when the game places it');
      const Json light = <String, dynamic>{'id': 'minecraft:light', 'properties': <String, dynamic>{'waterlogged': 'true'}};
      expect(build(patch(air, fall(1, state: light)), <Json>[square, top]).refusal, 'Its water only flows when the game places it');
    });

    test('a shape around something that only a mod can build', () {
      final Json coral = one('minecraft:coral_tree', <String, dynamic>{'feature': held(one('test:strange_block'))});
      expect(build(one('minecraft:simple_random_selector', <String, dynamic>{'features': <Json>[held(coral)]}), <Json>[square, top]).refusal, 'Only its mod knows how to build strange block');
    });

    test('a patch whose plants look for the edge of a cliff', () {
      final Json made = patch(const <String, dynamic>{'id': 'minecraft:grass_block'}, post, placement: <Json>[over('minecraft:air', const <int>[2, -1, 0])]);
      expect(build(made, <Json>[square, top]).refusal, 'It looks for an edge or a wall');
    });

    test('a disk around the water of a shore', () {
      final Json disk = one('minecraft:disk', <String, dynamic>{
        'half_height': 3, 'radius': 4, 'state_provider': const <String, dynamic>{'id': 'minecraft:podzol'},
        'target': one('minecraft:all_of', <String, dynamic>{'predicates': <Json>[
          one('minecraft:matching_blocks', const <String, dynamic>{'blocks': 'minecraft:grass_block'}),
          one('minecraft:matching_blocks', const <String, dynamic>{'blocks': 'minecraft:air', 'offset': <int>[0, 1, 0]}),
        ]}),
      });
      final Json wet = one('minecraft:block_predicate_filter', <String, dynamic>{'predicate': one('minecraft:matching_fluids', const <String, dynamic>{'fluids': 'minecraft:water'})});
      expect(build(disk, <Json>[square, heights(62, 62), wet]).refusal, 'It only changes the shore beside water');
    });

    test('what hangs from islands in the sky', () {
      final Json made = patch(const <String, dynamic>{'id': 'minecraft:dirt'}, post, replaceable: 'minecraft:stone')..['surface'] = 'ceiling';
      final Json shift = one('minecraft:offset', <String, dynamic>{'x': const <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': -6, 'max_inclusive': 6}, 'y': 0, 'z': 0});
      expect(build(made, <Json>[square, shift, heights(170, 170), scan('up', one('minecraft:solid'))]).refusal, 'It hangs from islands in the sky');
    });

    test('a description with the wrong kinds of values', () {
      for (final Object? wrong in <Object?>[null, 'x', -1, 1e9, const <Object?>[null], const <String, dynamic>{'type': 7}]) {
        for (final Json shape in <Json>[boulder, spike, patch(air, post), _cluster('minecraft:stone', 1), one('minecraft:lake', const <String, dynamic>{'fluid': air, 'barrier': air})]) {
          for (final String field in shape.keys.where((String each) => each != 'type')) {
            final Json broken = <String, dynamic>{...shape, field: wrong};
            expect(() => build(broken, <Json>[square, top]), returnsNormally, reason: '${shape['type']} $field $wrong');
            expect(() => shapeRefusal(feature(broken, <Json>[square, top]), ModLand.none), returnsNormally);
          }
        }
        expect(() => build(boulder, <Json>[square, <String, dynamic>{'type': 'height_range', 'height': wrong}]), returnsNormally);
      }
    });
  });

  test('a patch dug down to the rock and filled with water is a lake', () {
    final Json down = scan('down', const <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:stone', 'offset': <int>[0, -1, 0]});
    final ModBuild made = build(<String, dynamic>{...patch(air, fall(2), placement: <Json>[down]), 'depth': 3}, <Json>[square, top]);
    expect(made.refusal, isNull);
    for (final ObjectFile each in objects(made).values) {
      expect(each.palette, containsAll(<String>['minecraft:water', 'minecraft:void_air']));
    }
  });

  test('an ore in a patch lies in its target blocks only, and alone it is no body', () {
    final Json ore = one('minecraft:ore', const <String, dynamic>{
      'size': 20, 'discard_chance_on_air_exposure': 0, 'targets': <Json>[
        <String, dynamic>{'target': <String, dynamic>{'predicate_type': 'minecraft:block_match', 'block': 'minecraft:dirt'}, 'state': <String, dynamic>{'id': 'test:ore'}},
      ],
    });
    final ModBuild made = build(patch(const <String, dynamic>{'id': 'test:moss'}, ore, placement: <Json>[one('minecraft:offset', const <String, dynamic>{'y': -3})]), <Json>[square, top]);
    expect(blocksOf(made), <String>{'test:moss', 'test:ore'});
    expect(made.notes, isEmpty);
    expect(shapeTakes(feature(ore, <Json>[square, top])), isFalse);
  });

  test('a lake from any height is dug into the rock, although the middle of its heights is in the air', () {
    final Json lake = one('minecraft:lake', const <String, dynamic>{'fluid': <String, dynamic>{'id': 'test:blood'}, 'barrier': <String, dynamic>{'id': 'test:flesh'}});
    final Json entry = build(lake, <Json>[square, heights(-64, 319)]).entries.single;
    expect(entry, allOf(containsPair('mode', 'FLOATING'), containsPair('meld', true)));
  });

  test('a choice that says itself how high its parts are takes their height', () {
    final ModBuild made = build(one('minecraft:random_selector', <String, dynamic>{
      'features': const <Json>[],
      'default': held(one('minecraft:end_island'), <Json>[one('minecraft:rarity_filter', const <String, dynamic>{'chance': 14}), square, heights(55, 70)]),
    }), <Json>[square, heights(14, 200)]);
    expect(made.refusal, isNull);
    expect(made.entries.single['mode'], 'FLOATING');
    expect(made.entries.single['chance'], closeTo(1 / 14, 0.001));
    expect(((made.entries.single['translate'] as Json)['yRandom'] as num), 15);
  });

  test('a part without a height of its own keeps the one around the choice', () {
    final ModBuild made = build(one('minecraft:simple_random_selector', <String, dynamic>{'features': <Json>[
      held(one('minecraft:end_island')), held(one('minecraft:end_island'), <Json>[square, heights(55, 70)]),
    ]}), <Json>[square, heights(0, 200)]);
    expect(made.entries, hasLength(2));
    expect(made.entries.map((Json each) => each['chance']), everyElement(0.5));
    expect(made.entries.map((Json each) => (each['translate'] as Json)['yRandom']), unorderedEquals(<num>[15, 200]));
  });

  test('a choice of bodies gives one entry with all of them', () {
    final ModBuild made = build(one('minecraft:simple_random_selector', <String, dynamic>{'features': <Json>[
      held(boulder), held(one('minecraft:forest_rock', const <String, dynamic>{'state': ice})),
    ]}), <Json>[square, top]);
    expect(made.entries, hasLength(1));
    expect(blocksOf(made), <String>{'minecraft:andesite', 'minecraft:packed_ice'});
  });

  test('the chance of the choice around it counts', () {
    final ModBuild made = build(boulder, <Json>[one('minecraft:rarity_filter', const <String, dynamic>{'chance': 2}), square, top], share: 0.5);
    expect(made.entries.single['chance'], closeTo(0.25, 0.001));
  });

  test('air that the shape puts there carves, and other air means nothing', () {
    final ModBuild made = build(one('minecraft:lake', const <String, dynamic>{
      'fluid': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': <String, dynamic>{'Name': 'minecraft:water', 'Properties': <String, dynamic>{'level': '0'}}},
      'barrier': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': <String, dynamic>{'Name': 'minecraft:stone'}},
    }), <Json>[square, top]);
    expect(made.refusal, isNull);
    expect(blocksOf(made), containsAll(<String>['minecraft:water', 'minecraft:void_air']));
    expect(blocksOf(made), isNot(contains('minecraft:air')));
  });

  group('refusals', () {
    void refused(String name, Json json, List<Json> placement, String reason) => test(name, () {
      expect(build(json, placement).refusal, reason);
      expect(shapeRefusal(feature(json, placement), ModLand.none), reason);
    });
    refused('a type out of the code of a mod', one('test:magic_rock'), <Json>[square, top], 'Only its mod knows how to build magic rock');
    refused('a part without a place', boulder, const <Json>[], 'It has no place of its own');
    refused('blobs that only change a fluid', one('minecraft:netherrack_replace_blobs', const <String, dynamic>{
      'state': <String, dynamic>{'Name': 'minecraft:deepslate'}, 'target': <String, dynamic>{'Name': 'minecraft:lava', 'Properties': <String, dynamic>{'level': '0'}}, 'radius': 4,
    }), <Json>[square, heights(0, 30)], 'It changes blocks that are there already');
    refused('nothing', one('minecraft:no_op'), <Json>[square], 'It places nothing');
  });

  test('takes bodies, and choices only when all their parts are bodies', () {
    bool takes(Json json, [List<Json> placement = const <Json>[]]) => shapeTakes(feature(json, placement));
    final Json flower = one('minecraft:simple_block');
    expect(takes(boulder), isTrue);
    expect(takes(one('minecraft:simple_random_selector', <String, dynamic>{'features': <Json>[held(boulder), held(boulder)]})), isTrue);
    expect(takes(one('minecraft:simple_random_selector', <String, dynamic>{'features': <Json>[held(boulder), held(flower)]})), isFalse);
    expect(takes(flower), isFalse);
    expect(takes(flower, <Json>[one('minecraft:cuboid')]), isTrue);
    expect(takes(one('minecraft:tree')), isFalse);
    expect(takes(one('minecraft:no_op')), isFalse);
  });
}
