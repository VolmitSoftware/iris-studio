import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_tree_bake.dart';
import 'package:iris_studio/mod_tree_world.dart';
import 'package:iris_studio/mod_trees.dart';
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

final Pack pack = Pack('tin', <String, Uint8List>{'dimensions/tin.json': encodeDocument(<String, dynamic>{'name': 'Tin'})});
final ModJar jar = ModJar(id: 'tin', mods: const <ModContent>[], media: const <String, Uint8List>{}, data: const <String, Uint8List>{}, archive: Uint8List(0));

const List<Json> onLand = <Json>[
  <String, dynamic>{'type': 'minecraft:count', 'count': 10},
  <String, dynamic>{'type': 'minecraft:in_square'},
  <String, dynamic>{'type': 'minecraft:surface_water_depth_filter', 'max_water_depth': 0},
  <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'OCEAN_FLOOR'},
  <String, dynamic>{'type': 'minecraft:biome'},
];

Json simple(String id, [Map<String, String> values = const <String, String>{}]) => <String, dynamic>{
  'type': 'minecraft:simple',
  'state': <String, dynamic>{'id': id, if (values.isNotEmpty) 'properties': values},
};

const Map<String, String> leafValues = <String, String>{'distance': '7', 'persistent': 'false', 'waterlogged': 'false'};

Json treeJson({
  Json trunk = const <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 4, 'height_rand_a': 2, 'height_rand_b': 0},
  Json crown = const <String, dynamic>{'type': 'minecraft:blob_foliage_placer', 'radius': 2, 'offset': 0, 'height': 3},
  Object? wood,
  Object? leaves,
  List<Json> trims = const <Json>[],
}) => <String, dynamic>{
  'type': 'minecraft:tree',
  'trunk_provider': wood ?? simple('tin:tin_log', const <String, String>{'axis': 'y', 'polished': 'true'}),
  'foliage_provider': leaves ?? simple('tin:tin_leaves', leafValues),
  'below_trunk_provider': simple('minecraft:dirt'),
  'trunk_placer': trunk,
  'foliage_placer': crown,
  'minimum_size': const <String, dynamic>{'type': 'minecraft:two_layers_feature_size'},
  'decorators': trims,
};

const Json fancyTrunk = <String, dynamic>{'type': 'minecraft:fancy_trunk_placer', 'base_height': 3, 'height_rand_a': 11, 'height_rand_b': 0};
const Json fancyCrown = <String, dynamic>{'type': 'minecraft:fancy_foliage_placer', 'radius': 2, 'offset': 4, 'height': 4};
Json fancyTree([List<Json> trims = const <Json>[]]) => treeJson(trunk: fancyTrunk, crown: fancyCrown, trims: trims);

ModFeature featureOf(Json json, {String key = 'tin:hills/trees', List<Json> placement = onLand, List<String> biomes = const <String>['tin:hills']}) => ModFeature(
  key: key,
  type: '${json['type']}',
  config: <String, dynamic>{...json}..remove('type'),
  placement: placement,
  kind: ModFeatureKind.tree,
  biomes: biomes,
  blocks: const <String>[],
);

ModLand landOf(Iterable<ModFeature> features, {Map<String, List<String>> tags = const <String, List<String>>{}}) => ModLand(
  biomes: const <String, ModBiome>{},
  features: <String, ModFeature>{for (final ModFeature each in features) each.key: each},
  structures: const <String, ModStructure>{},
  blockTags: tags,
);

ModBuild build(Json json, {ModLand? land, List<Json> placement = onLand, List<String> biomes = const <String>['tin:hills'], double share = 1}) =>
    modTree(featureOf(json, placement: placement, biomes: biomes), land ?? landOf(const <ModFeature>[]), pack: pack, jar: jar, share: share);

Json placed(Object feature, [List<Json> placement = const <Json>[]]) => <String, dynamic>{'feature': feature, 'placement': placement};

/// How many of a tree a chunk gets on average.
double perChunk(Json entry) => (entry['density'] as int? ?? 1) * (entry['chance'] as num? ?? 1).toDouble();

List<String> placeOf(Json entry) => (entry['place'] as List<Object?>).cast<String>();

Map<(int, int, int), String> objectOf(ModBuild build, String key, {int depth = 1}) {
  final ObjectFile file = ObjectFile.read(build.files['objects/$key.iob']! as Uint8List);
  expect(file.width.isOdd && file.depth.isOdd, isTrue, reason: 'the trunk stands in the middle');
  return <(int, int, int), String>{
    for (int i = 0; i < file.cells.length; i += 4)
      (file.cells[i], file.cells[i + 1] + file.height ~/ 2 - depth, file.cells[i + 2]): file.palette[file.cells[i + 3]],
  };
}

Map<int, List<Set<(int, int, int)>>> _byHeight(List<Set<(int, int, int)>> trees) {
  final Map<int, List<Set<(int, int, int)>>> sorted = <int, List<Set<(int, int, int)>>>{};
  for (final Set<(int, int, int)> each in trees) {
    (sorted[each.map(((int, int, int) at) => at.$2).reduce(math.max)] ??= <Set<(int, int, int)>>[]).add(each);
  }
  return sorted;
}

/// In what part of [trees] each block is.
Map<(int, int, int), double> _often(List<Set<(int, int, int)>> trees) {
  final Map<(int, int, int), double> often = <(int, int, int), double>{};
  for (final (int, int, int) at in trees.expand((Set<(int, int, int)> each) => each)) {
    often[at] = (often[at] ?? 0) + 1 / trees.length;
  }
  return often;
}

void main() {
  test('a plain tree becomes a recipe that grows the same trees', () {
    final Json json = treeJson();
    final ModBuild made = build(json);
    expect(made.refusal, isNull);
    expect(made.list, 'objects');
    expect(made.files.keys, <String>['procedural/trees/tin/hills/trees.json']);
    expect(placeOf(made.entries.single), <String>['procedural/trees/tin/hills/trees']);
    expect(perChunk(made.entries.single), 10);
    final Recipe recipe = Recipe(made.files.values.single as Json);
    expect(recipe.issues, isEmpty);

    final TreeSource source = TreeSource(json, ground: 'minecraft:grass_block', tags: const <String, List<String>>{});
    const int samples = 300;
    final List<Set<(int, int, int)>> original = <Set<(int, int, int)>>[
      for (int i = 0; i < samples; i++) <(int, int, int)>{for (final Spot at in source.grow(77, i)!.blocks.keys) (at.x, at.y, at.z)},
    ];
    final List<Set<(int, int, int)>> grown = <Set<(int, int, int)>>[
      for (int i = 0; i < samples; i++)
        <(int, int, int)>{
          for (final Voxel each in Growth(pack, recipe, 77, i).model().voxels)
            if (each.block == 'tin:tin_log[axis=y,polished=true]' || each.block.startsWith('tin:tin_leaves')) (each.x, each.y, each.z),
        },
    ];
    expect(_byHeight(grown).keys.toSet(), _byHeight(original).keys.toSet());
    _byHeight(original).forEach((int high, List<Set<(int, int, int)>> trees) {
      final Map<(int, int, int), double> wanted = _often(trees), got = _often(_byHeight(grown)[high]!);
      expect(got.keys.toSet(), wanted.keys.toSet(), reason: 'outline of height $high');
      wanted.forEach(((int, int, int) at, double often) => expect(got[at], closeTo(often, .25), reason: 'height $high, $at'));
    });
  });

  test('a branched tree is baked with its logs, leaves and states', () {
    final ModBuild made = build(fancyTree());
    final List<String> keys = placeOf(made.entries.single);
    expect(keys.length, inInclusiveRange(8, 16));
    expect(keys.first, 'trees/tin/hills/trees_1');
    expect(made.files.keys, <String>[for (final String key in keys.toSet()) 'objects/$key.iob']);
    final Set<String> axes = <String>{};
    for (final String key in keys) {
      final Map<(int, int, int), String> blocks = objectOf(made, key);
      expect(blocks[(0, 0, 0)], 'tin:tin_log[axis=y,polished=true]');
      expect(blocks.keys.every(((int, int, int) at) => at.$2 >= 0), isTrue, reason: 'dirt under the trunk stays out');
      blocks.forEach(((int, int, int) at, String block) {
        if (block.startsWith('tin:tin_log')) axes.add(valuesOf(block)['axis']!);
        if (valuesOf(block)['distance'] != '1') return;
        final (int x, int y, int z) = at;
        expect(<(int, int, int)>[(x + 1, y, z), (x - 1, y, z), (x, y + 1, z), (x, y - 1, z), (x, y, z + 1), (x, y, z - 1)]
            .any(((int, int, int) next) => blocks[next]?.startsWith('tin:tin_log') ?? false), isTrue);
      });
    }
    expect(axes, <String>{'x', 'y', 'z'});
  });

  test('the same feature gives the same bytes, another key gives other trees', () {
    final ModBuild first = build(fancyTree()), second = build(fancyTree());
    expect(first.entries, second.entries);
    expect(first.files, second.files);
    final ModBuild other = modTree(featureOf(fancyTree(), key: 'tin:hills/more'), landOf(const <ModFeature>[]), pack: pack, jar: jar);
    expect(other.files.values.toList(), isNot(first.files.values.toList()));
  });

  test('selectors share their places', () {
    final Json oak = fancyTree(), birch = treeJson(wood: simple('tin:pale_log'));
    List<double> shares(Json json) => <double>[for (final Json entry in build(json).entries) perChunk(entry)];
    final ModBuild random = build(<String, dynamic>{
      'type': 'minecraft:random_selector',
      'features': <Json>[
        <String, dynamic>{'chance': .2, 'feature': placed(oak)},
        <String, dynamic>{'chance': .5, 'feature': placed(birch)},
      ],
      'default': placed(oak),
    });
    expect(<double>[for (final Json entry in random.entries) perChunk(entry)], <Matcher>[closeTo(2, .01), closeTo(4, .01), closeTo(4, .01)]);
    expect(random.files.keys.where((String each) => each.endsWith('_1.iob') || each.endsWith('.json')), <String>[
      'objects/trees/tin/hills/trees_1.iob', 'procedural/trees/tin/hills/trees_pale.json', 'objects/trees/tin/hills/trees_tin_1.iob',
    ]);
    expect(shares(<String, dynamic>{
      'type': 'minecraft:weighted_random_selector',
      'features': <Json>[
        <String, dynamic>{'weight': 3, 'data': placed(oak)},
        <String, dynamic>{'weight': 1, 'data': placed(const <String, dynamic>{'type': 'minecraft:no_op'})},
      ],
    }), <Matcher>[closeTo(7.5, .75)]);
    expect(shares(<String, dynamic>{
      'type': 'lithostitched:weighted_selector',
      'features': <Json>[placed(oak), placed(birch)],
    }), <Matcher>[closeTo(5, .01), closeTo(5, .01)]);
    expect(shares(<String, dynamic>{'type': 'minecraft:simple_random_selector', 'features': <Json>[placed(oak), placed(birch)]}), hasLength(2));
    expect(shares(<String, dynamic>{
      'type': 'minecraft:random_boolean_selector',
      'feature_true': placed(oak),
      'feature_false': placed(birch, const <Json>[<String, dynamic>{'type': 'minecraft:rarity_filter', 'chance': 5}]),
    }), <Matcher>[closeTo(5, .01), closeTo(1, .01)]);
    expect(perChunk(build(oak, share: .3).entries.single), closeTo(3, .01));
  });

  test('a tree of another file is looked up there', () {
    final Json json = <String, dynamic>{
      'type': 'minecraft:simple_random_selector',
      'features': <Object>['tin:pale_tree'],
    };
    final ModLand land = landOf(<ModFeature>[featureOf(treeJson(), key: 'tin:pale_tree', placement: const <Json>[], biomes: const <String>[])]);
    expect(build(json, land: land).files, hasLength(1));
    expect(build(json).refusal, 'It needs tin:pale_tree, which no file describes');
  });

  test('what a mod grows in its own code is refused by name, at once and while building', () {
    Json own(String type) => <String, dynamic>{'type': type};
    final Map<String, Json> wanted = <String, Json>{
      'tin:tree': own('tin:tree'),
      'tin:trunk': treeJson(trunk: own('tin:trunk')),
      'tin:crown': treeJson(crown: own('tin:crown')),
      'tin:roots': <String, dynamic>{...treeJson(), 'root_placer': own('tin:roots')},
      'tin:bells': treeJson(trims: <Json>[own('tin:bells')]),
      'tin:painted': treeJson(wood: own('tin:painted')),
      'tin:layers': treeJson(leaves: <String, dynamic>{'type': 'minecraft:rule_based', 'rules': const <Json>[], 'fallback': own('tin:layers')}),
      'a cave': own('minecraft:root_system'),
      'minecraft:iceberg': own('minecraft:iceberg'),
    };
    wanted.forEach((String name, Json json) {
      final Json all = <String, dynamic>{'type': 'minecraft:simple_random_selector', 'features': <Json>[placed(treeJson()), placed(json)]};
      final String? refusal = treeRefusal(featureOf(all), landOf(const <ModFeature>[]));
      expect(refusal, contains(name.replaceFirst('minecraft:', '')));
      expect(build(all).refusal, refusal);
      expect(build(all).files, isEmpty);
    });
    expect(treeRefusal(featureOf(treeJson()), landOf(const <ModFeature>[])), isNull);
  });

  test('leaves on the ground follow the land around the finished trees', () {
    final Json litter = <String, dynamic>{
      'type': 'minecraft:place_on_ground', 'tries': 96, 'radius': 4, 'height': 2,
      'block_state_provider': simple('minecraft:leaf_litter', const <String, String>{'facing': 'north', 'segment_amount': '2'}),
    };
    final ModBuild baked = build(fancyTree(<Json>[litter]));
    expect(placeOf(baked.entries.single), <String>['procedural/trees/tin/hills/trees']);
    final Json recipe = baked.files['procedural/trees/tin/hills/trees.json']! as Json;
    final Recipe read = Recipe(recipe);
    expect(read.issues, isEmpty);
    expect(recipe['rootRole'], 'wood');
    final Json ground = (recipe['decorations'] as List<Json>).single;
    expect(ground['at'], 'GROUND');
    // 96 tries over 81 columns and 5 heights.
    expect(ground['chance'], closeTo(.211, .002));
    expect(baked.files.keys.where((String each) => each.endsWith('.iob')).map((String each) => each.substring(8, each.length - 4)),
        (((recipe['parts'] as List<Json>).first['object'] as Json)['place'] as List<String>).toSet());
    final ModBuild plain = build(treeJson(trims: <Json>[litter]));
    expect((plain.files.values.single as Json)['decorations'], <Json>[ground]);
  });

  test('two patches of leaves lie as thick as in the game', () {
    Json litter(int tries, int radius) => <String, dynamic>{
      'type': 'minecraft:place_on_ground', 'tries': tries, 'radius': radius, 'height': 2, 'block_state_provider': simple('minecraft:leaf_litter'),
    };
    final Json json = treeJson(
      trunk: const <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 8, 'height_rand_a': 0, 'height_rand_b': 0},
      trims: <Json>[litter(96, 4), litter(150, 2)],
    );
    final Recipe recipe = Recipe(build(json).files.values.single as Json);
    final TreeSource source = TreeSource(json, ground: 'minecraft:grass_block', tags: const <String, List<String>>{});
    const int samples = 200;
    // How many leaves lie up to two blocks from the trunk, and further out.
    double near(Iterable<(int, int, int)> all) => all.where(((int, int, int) at) => at.$1.abs() <= 2 && at.$3.abs() <= 2).length / samples;
    final List<(int, int, int)> original = <(int, int, int)>[
      for (int i = 0; i < samples; i++)
        for (final MapEntry<Spot, String> each in source.grow(5, i)!.blocks.entries)
          if (each.value.startsWith('minecraft:leaf_litter')) (each.key.x, each.key.y, each.key.z),
    ];
    final List<(int, int, int)> grown = <(int, int, int)>[
      for (int i = 0; i < samples; i++)
        for (final Voxel each in Growth(pack, recipe, 5, i).model().voxels)
          if (each.block.startsWith('minecraft:leaf_litter')) (each.x, each.y, each.z),
    ];
    expect(near(grown), closeTo(near(original), 2.5));
    expect(grown.length / samples, closeTo(original.length / samples, 4));
  });

  test('vines hang as many as in the game', () {
    final Json json = treeJson(
      trunk: const <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 9, 'height_rand_a': 0, 'height_rand_b': 0},
      wood: simple('minecraft:oak_log'),
      trims: const <Json>[<String, dynamic>{'type': 'minecraft:trunk_vine'}, <String, dynamic>{'type': 'minecraft:leave_vine', 'probability': .25}],
    );
    final Recipe recipe = Recipe(build(json).files.values.single as Json);
    final TreeSource source = TreeSource(json, ground: 'minecraft:grass_block', tags: const <String, List<String>>{});
    int original = 0, grown = 0;
    for (int i = 0; i < 200; i++) {
      original += source.grow(5, i)!.blocks.values.where((String each) => each.startsWith('minecraft:vine')).length;
      grown += Growth(pack, recipe, 5, i).model().voxels.where((Voxel each) => each.block.startsWith('minecraft:vine')).length;
    }
    expect(grown / original, closeTo(1, .12));
  });

  test('a crown that is as wide as its trunk is tall is baked', () {
    final ModBuild made = build(treeJson(
      trunk: const <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 6, 'height_rand_a': 6, 'height_rand_b': 0},
      crown: const <String, dynamic>{
        'type': 'minecraft:spruce_foliage_placer',
        'radius': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': 2, 'max_inclusive': 3},
        'offset': 0,
        'trunk_height': 1,
      },
    ));
    expect(made.files.keys.every((String each) => each.endsWith('.iob')), isTrue);
  });

  test('ground that a tree changes lies flat, and stays as it is on slopes', () {
    final ModBuild made = build(<String, dynamic>{
      ...fancyTree(<Json>[<String, dynamic>{'type': 'minecraft:alter_ground', 'provider': simple('minecraft:podzol', const <String, String>{'snowy': 'false'})}]),
      'dirt_provider': simple('minecraft:dirt'),
    });
    expect(made.entries.map((Json each) => each['slopeCondition']), <Json>[
      <String, dynamic>{'maximumSlope': 1.0}, <String, dynamic>{'minimumSlope': 1.0, 'maximumSlope': 1024},
    ]);
    final Json flat = made.entries.first;
    expect(flat['translate'], <String, dynamic>{'y': -1});
    final Map<(int, int, int), String> blocks = objectOf(made, placeOf(flat).first, depth: 2);
    expect(blocks[(2, -1, 0)], 'minecraft:podzol[snowy=false]');
    // Circles that overlap reach one layer deeper, and the rest has soil under it.
    expect(blocks.keys.where(((int, int, int) at) => at.$2 == -1 && at != (0, -1, 0)).every(((int, int, int) at) => blocks.containsKey((at.$1, -2, at.$3))), isTrue);
    expect(objectOf(made, placeOf(made.entries.last).first).values.any((String each) => each.contains('podzol')), isFalse);
    expect(made.notes, <String>['On slopes it leaves the ground as it is']);
  });

  test('a rare nest gets trees and places of its own, with its bees', () {
    final ModBuild made = build(treeJson(trims: const <Json>[<String, dynamic>{'type': 'minecraft:beehive', 'probability': .02}]));
    expect(made.entries.map(perChunk), <Matcher>[equals(10), closeTo(.2, .001)]);
    bool nested(String key) => objectOf(made, key).values.any((String each) => each.startsWith('minecraft:bee_nest'));
    expect(placeOf(made.entries.first), <String>['procedural/trees/tin/hills/trees']);
    expect(placeOf(made.entries.last).every(nested), isTrue);
    final ObjectFile file = ObjectFile.read(made.files['objects/${placeOf(made.entries.last).first}.iob']! as Uint8List);
    expect(String.fromCharCodes(file.tiles.single.data), contains('minecraft:bee'));
  });

  test('blocks that hang on a tree in a sequence grow with it', () {
    final Json shelf = placed(<String, dynamic>{
      'type': 'minecraft:simple_block', 'to_place': simple('tin:bell'),
    }, const <Json>[
      <String, dynamic>{
        'type': 'minecraft:environment_scan', 'direction_of_search': 'up', 'max_steps': 32,
        'target_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:air'},
      },
      <String, dynamic>{'type': 'minecraft:count', 'count': 3},
      <String, dynamic>{'type': 'minecraft:offset', 'x': 0, 'y': 1, 'z': 0},
    ]);
    final ModBuild made = build(<String, dynamic>{'type': 'minecraft:sequence', 'features': <Json>[placed(treeJson()), shelf]});
    expect(made.refusal, isNull);
    expect(made.entries, hasLength(1));
    for (final String key in placeOf(made.entries.single)) {
      final Map<(int, int, int), String> blocks = objectOf(made, key);
      final (int, int, int) bell = blocks.entries.singleWhere((MapEntry<(int, int, int), String> each) => each.value == 'tin:bell').key;
      expect((bell.$1, bell.$3), (0, 0));
      expect(blocks.containsKey((0, bell.$2 - 1, 0)), isFalse);
      expect(blocks.containsKey((0, bell.$2 - 2, 0)), isTrue);
    }
  });

  test('a rare size stays rare', () {
    // One mushroom of twelve is twice as tall.
    final ModBuild made = build(<String, dynamic>{
      'type': 'minecraft:huge_brown_mushroom',
      'cap_provider': simple('minecraft:brown_mushroom_block'),
      'stem_provider': simple('minecraft:mushroom_stem'),
      'foliage_radius': 3,
    });
    final List<String> place = placeOf(made.entries.single);
    expect(made.files, hasLength(place.toSet().length));
    int high(String key) => objectOf(made, key).keys.map(((int, int, int) at) => at.$2).reduce(math.max);
    expect(place.where((String each) => high(each) <= 6).length / place.length, greaterThan(.8));
    expect(place.map(high).reduce(math.max), greaterThan(6));
  });

  test('mushrooms, fungi and chorus keep to their ground', () {
    List<Object?>? ground(Json json) => build(json).entries.first['groundWhitelist'] as List<Object?>?;
    expect(ground(<String, dynamic>{
      'type': 'minecraft:huge_red_mushroom',
      'cap_provider': simple('minecraft:red_mushroom_block'),
      'stem_provider': simple('minecraft:mushroom_stem'),
      'can_place_on': const <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'tin:moss'},
    }), <String>['tin:moss']);
    expect(ground(<String, dynamic>{
      'type': 'minecraft:huge_fungus',
      'hat_state': const <String, dynamic>{'id': 'minecraft:warped_wart_block'},
      'decor_state': const <String, dynamic>{'id': 'minecraft:shroomlight'},
      'stem_state': const <String, dynamic>{'id': 'minecraft:warped_stem', 'properties': <String, String>{'axis': 'y'}},
      'valid_base_block': const <String, dynamic>{'id': 'minecraft:warped_nylium'},
    }), <String>['minecraft:warped_nylium']);
    expect(ground(const <String, dynamic>{'type': 'minecraft:chorus_plant'}), <String>['minecraft:end_stone']);
  });

  test('a tree that no biome has stands on its own ground', () {
    final ModBuild made = build(fancyTree(), placement: const <Json>[], biomes: const <String>[]);
    expect(perChunk(made.entries.single), 1);
    expect(made.notes, <String>['Its mod only puts it into other features']);
    expect(build(fancyTree(), placement: const <Json>[]).refusal, 'Its height is not known');
  });

  test('files of 1.21.1 grow the same', () {
    Json old(String id, [Map<String, String> values = const <String, String>{}]) => <String, dynamic>{
      'type': 'minecraft:simple_state_provider',
      'state': <String, dynamic>{'Name': id, if (values.isNotEmpty) 'Properties': values},
    };
    final Json json = <String, dynamic>{
      ...fancyTree(),
      'trunk_provider': old('tin:tin_log', const <String, String>{'axis': 'y', 'polished': 'true'}),
      'foliage_provider': old('tin:tin_leaves', leafValues),
      'dirt_provider': old('minecraft:dirt'),
      'force_dirt': false,
      'ignore_vines': true,
    }..remove('below_trunk_provider');
    expect(build(json).files, build(fancyTree()).files);
    final Json nested = placed(<String, dynamic>{'type': 'minecraft:tree', 'config': <String, dynamic>{...json}..remove('type')});
    expect(build(<String, dynamic>{'type': 'minecraft:simple_random_selector', 'features': <Json>[nested]}).files, build(fancyTree()).files);
  });
}
