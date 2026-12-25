import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_builds.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_home.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_land.dart';
import 'package:iris_studio/mod_pack.dart';
import 'package:iris_studio/mod_placement.dart';
import 'package:iris_studio/mod_spots.dart';
import 'package:iris_studio/mod_types.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';

const List<Json> _onLand = <Json>[
  <String, dynamic>{'type': 'minecraft:count', 'count': 4},
  <String, dynamic>{'type': 'minecraft:in_square'},
  <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'MOTION_BLOCKING_NO_LEAVES'},
];
const List<Json> _anywhere = <Json>[
  <String, dynamic>{'type': 'minecraft:count', 'count': 200},
  <String, dynamic>{'type': 'minecraft:in_square'},
  <String, dynamic>{
    'type': 'minecraft:height_range',
    'height': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': <String, dynamic>{'absolute': 0}, 'max_inclusive': <String, dynamic>{'absolute': 99}},
  },
];
const List<Json> _caveFloor = <Json>[
  ..._anywhere,
  <String, dynamic>{
    'type': 'minecraft:environment_scan', 'direction_of_search': 'down', 'max_steps': 12,
    'target_condition': <String, dynamic>{'type': 'minecraft:solid'},
    'allowed_search_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:air'},
  },
  <String, dynamic>{'type': 'minecraft:random_offset', 'xz_spread': 0, 'y_spread': 1},
];

Json _placed(Object feature, [List<Json> placement = const <Json>[]]) => <String, dynamic>{'feature': feature, 'placement': placement};
Json _simple(String block) => <String, dynamic>{'type': 'minecraft:simple_block', 'to_place': <String, dynamic>{'id': block}};
Json _config(Json ore) => <String, dynamic>{'type': ore['type'], ...ore['config'] as Json};
Json _picks(List<(double, Object)> choices, Object other) => <String, dynamic>{
  'type': 'minecraft:random_selector',
  'features': <Json>[for (final (double chance, Object feature) in choices) <String, dynamic>{'chance': chance, 'feature': feature}],
  'default': other,
};
Json _patch(String ground, {double chance = 0.25, String surface = 'floor', Object? plant}) => <String, dynamic>{
  'type': 'minecraft:vegetation_patch',
  'surface': surface,
  'depth': 1,
  'vertical_range': 5,
  'extra_bottom_block_chance': 0,
  'extra_edge_column_chance': 0.3,
  'vegetation_chance': chance,
  'xz_radius': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': 4, 'max_inclusive': 7},
  'replaceable': '#minecraft:stone_ore_replaceables',
  'ground_state': <String, dynamic>{'id': ground},
  'vegetation_feature': _placed(plant ?? _simple('tin:sprout')),
};

const Json _wood = <String, dynamic>{
  'type': 'minecraft:tree',
  'minimum_size': <String, dynamic>{'type': 'minecraft:two_layers_feature_size', 'limit': 1, 'lower_size': 0, 'upper_size': 1},
  'trunk_provider': <String, dynamic>{'type': 'minecraft:simple', 'state': <String, dynamic>{'id': 'tin:tin_log'}},
  'foliage_provider': <String, dynamic>{'type': 'minecraft:simple', 'state': <String, dynamic>{'id': 'tin:tin_leaves'}},
  'trunk_placer': <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 4, 'height_rand_a': 2, 'height_rand_b': 0},
  'foliage_placer': <String, dynamic>{'type': 'minecraft:blob_foliage_placer', 'radius': 2, 'offset': 0, 'height': 3},
  'decorators': <Object>[],
  'below_trunk_provider': <String, dynamic>{'type': 'minecraft:simple', 'state': <String, dynamic>{'id': 'minecraft:dirt'}},
};

/// Everything here is `tin:<name>`, in the biome `tin:hills`, or `tin:pit` of the Nether when it starts with `pit_`.
final Map<String, Json> _features = <String, Json>{
  'grass': _placed(_simple('tin:grass'), _onLand),
  'mixed': _placed(
    _picks(<(double, Object)>[(0.5, _placed(_simple('tin:grass'))), (0.5, _placed(_wood))], _placed(_config(oreJson('tin:tin_ore')), _anywhere.sublist(2))),
    _onLand,
  ),
  'tree': _placed(_wood, _onLand),
  'dunes': _placed(const <String, dynamic>{
    'type': 'minecraft:ore', 'size': 50,
    'targets': <Json>[
      <String, dynamic>{
        'target': <String, dynamic>{'predicate_type': 'minecraft:block_match', 'block': 'minecraft:grass_block'},
        'state': <String, dynamic>{'id': 'minecraft:sand'},
      },
    ],
  }, _anywhere),
  'nested': _placed(_picks(<(double, Object)>[(0.5, _placed(_picks(<(double, Object)>[(0.5, _placed(_simple('tin:a')))], _placed(_simple('tin:b')))))], _placed(_simple('tin:c'))), _onLand),
  'coded': _placed(_picks(<(double, Object)>[(0.3, _placed(<String, dynamic>{'type': 'tin:fancy_rock'}))], _placed(_simple('tin:grass'))), _onLand),
  'mostly_coded': _placed(_picks(<(double, Object)>[(0.7, _placed(<String, dynamic>{'type': 'tin:fancy_rock'}))], _placed(_simple('tin:grass'))), _onLand),
  'wrapped': _placed(<String, dynamic>{'type': 'lithostitched:placed', 'feature': _simple('tin:grass'), 'placement': _onLand}),
  'weighted': _placed(<String, dynamic>{
    'type': 'lithostitched:weighted_selector',
    'features': <Json>[_placed(_simple('tin:a')), <String, dynamic>{'data': _placed(_simple('tin:b')), 'weight': 3}],
  }, _onLand),
  'disk': _placed(<String, dynamic>{
    'type': 'minecraft:disk',
    'radius': 3,
    'half_height': 1,
    'state_provider': <String, dynamic>{'type': 'minecraft:rule_based', 'fallback': <String, dynamic>{'id': 'minecraft:clay'}, 'rules': <Object>[]},
    'target': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': <String>['minecraft:dirt', 'minecraft:grass_block']},
  }, _onLand),
  'moss': _placed(_patch('minecraft:moss_block'), _caveFloor),
  'moss_blind': _placed(_patch('minecraft:moss_block'), _anywhere),
  'moss_above': _placed(_patch('minecraft:moss_block', surface: 'ceiling'), _anywhere),
  'moss_gated': _placed(_patch('minecraft:moss_block', surface: 'ceiling'), <Json>[
    ..._anywhere,
    <String, dynamic>{'type': 'minecraft:noise_based_count', 'noise_to_count_ratio': 50, 'noise_factor': 200, 'noise_offset': 0},
  ]),
  'ash_scan': _placed(_patch('tin:ash', chance: 0), <Json>[
    ..._anywhere,
    <String, dynamic>{
      'type': 'minecraft:environment_scan', 'direction_of_search': 'down', 'max_steps': 32,
      'target_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'offset': <int>[0, 0, 0], 'blocks': <String>['minecraft:stone']},
    },
  ]),
  'moss_trees': _placed(_patch('minecraft:moss_block', plant: _wood), _caveFloor),
  'grove': _placed(_patch('minecraft:moss_block', chance: 0.1, plant: _picks(<(double, Object)>[(0.2, _placed(_wood))], _placed(_simple('tin:sprout')))), _onLand),
  'stump': _placed(<String, dynamic>{..._patch('minecraft:moss_block', chance: 1, plant: _wood), 'xz_radius': 0, 'extra_edge_column_chance': 0}, _onLand),
  'basin': _placed(<String, dynamic>{
    ..._patch('minecraft:air', chance: 1),
    'xz_radius': 2,
    'depth': 3,
    'vegetation_feature': _placed(<String, dynamic>{
      ..._wood,
      'trunk_provider': <String, dynamic>{'id': 'minecraft:water', 'properties': <String, dynamic>{'level': '0'}},
      'foliage_provider': <String, dynamic>{'id': 'minecraft:air'},
      'trunk_placer': <String, dynamic>{'type': 'minecraft:straight_trunk_placer', 'base_height': 2, 'height_rand_a': 0, 'height_rand_b': 0},
      'foliage_placer': <String, dynamic>{
        'type': 'minecraft:random_spread_foliage_placer', 'radius': 0, 'offset': 0, 'foliage_height': 1, 'leaf_placement_attempts': 0,
      },
    }, const <Json>[
      <String, dynamic>{
        'type': 'minecraft:environment_scan', 'direction_of_search': 'down', 'max_steps': 4,
        'target_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': 'minecraft:stone', 'offset': <int>[0, -1, 0]},
      },
    ]),
  }, _onLand),
  'pool': _placed(_patch('minecraft:moss_block', chance: 1, plant: <String, dynamic>{
    ..._wood, 'trunk_provider': <String, dynamic>{'id': 'minecraft:water', 'properties': <String, dynamic>{'level': '0'}},
  }), _onLand),
  'lichen': _placed(<String, dynamic>{
    'type': 'minecraft:multiface_growth',
    'block': 'minecraft:glow_lichen',
    'search_range': 20,
    'chance_of_spreading': 0.5,
    'can_place_on_floor': false,
    'can_place_on_ceiling': true,
    'can_place_on_wall': true,
    'can_be_placed_on': <String>['minecraft:stone', '#minecraft:stone_ore_replaceables'],
  }, _anywhere),
  'crop': _placed(<String, dynamic>{
    'type': 'farmersdelight:wild_crop',
    'config': <String, dynamic>{
      'tries': 32,
      'xz_spread': 4,
      'y_spread': 2,
      'primary_feature': _placed(_simple('tin:wild_tin')),
      'secondary_feature': _placed(_simple('tin:grass')),
    },
  }, _onLand),
  'layers': _placed(<String, dynamic>{
    'type': 'create:layered_ore',
    'size': 20,
    'discard_chance_on_air_exposure': 0,
    'layer_patterns': <Object>[
      <Json>[
        for (final String block in <String>['scoria', 'tuff', 'basalt'])
          <String, dynamic>{
            'min_size': 2, 'max_size': 4, 'weight': 1,
            'targets': <Object>[
              <Json>[
                <String, dynamic>{
                  'target': <String, dynamic>{'predicate_type': 'minecraft:tag_match', 'tag': 'minecraft:stone_ore_replaceables'},
                  'state': <String, dynamic>{'Name': 'tin:$block'},
                },
              ],
            ],
          },
      ],
    ],
  }, _anywhere),
  'speckled': _placed(<String, dynamic>{
    'type': 'minecraft:ore',
    'size': 9,
    'targets': <Json>[
      <String, dynamic>{
        'target': <String, dynamic>{'predicate_type': 'minecraft:random_block_match', 'block': 'minecraft:stone', 'probability': 0.25},
        'state': <String, dynamic>{'Name': 'tin:tin_ore'},
      },
    ],
  }, _anywhere),
  'none': _placed(_simple('tin:grass'), <Json>[<String, dynamic>{'type': 'minecraft:count', 'count': 0}]),
  'swap': _placed(_simple('minecraft:red_sand'), <Json>[
    ..._onLand,
    <String, dynamic>{
      'type': 'minecraft:environment_scan', 'direction_of_search': 'down', 'max_steps': 4,
      'target_condition': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': <String>['minecraft:grass_block']},
    },
  ]),
  'pit_roots': _placed(_simple('tin:roots'), <Json>[
    ..._anywhere,
    <String, dynamic>{'type': 'minecraft:block_predicate_filter', 'predicate': <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'}},
  ]),
  'pit_bulbs': _placed(_simple('tin:bulb'), <Json>[
    <String, dynamic>{'type': 'minecraft:count', 'count': 64},
    <String, dynamic>{'type': 'minecraft:in_square'},
    <String, dynamic>{
      'type': 'minecraft:height_range',
      'height': <String, dynamic>{
        'type': 'minecraft:uniform',
        'min_inclusive': <String, dynamic>{'above_bottom': 0}, 'max_inclusive': <String, dynamic>{'below_top': 0},
      },
    },
    <String, dynamic>{'type': 'minecraft:block_predicate_filter', 'predicate': <String, dynamic>{'type': 'minecraft:matching_block_tag', 'tag': 'minecraft:air'}},
  ]),
  'pit_twigs': _placed(<String, dynamic>{
    'type': 'minecraft:block_column', 'direction': 'east',
    'layers': <Json>[<String, dynamic>{'height': 2, 'provider': <String, dynamic>{'id': 'tin:twig'}}],
  }, _anywhere),
  'pit_disk': _placed(_patch('tin:ash', chance: 0), _caveFloor),
  'pit_fungi': _placed(_wood, const <Json>[<String, dynamic>{'type': 'minecraft:count_on_every_layer', 'count': 3}]),
};

late final ModJar jar;
ModLand get _land => jar.mods.single.land;

Pack _pack({bool caves = true, String cave = 'tin:hills'}) {
  Json biome(String derivative) => <String, dynamic>{
    'name': derivative,
    'derivative': derivative,
    'layers': <Json>[
      <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}]},
    ],
  };
  final Map<String, Object> files = <String, Object>{
    'dimensions/home.json': <String, dynamic>{
      'name': 'Home', 'dimensionHeight': <String, dynamic>{'min': -64, 'max': 320}, 'regions': <String>['green'],
    },
    'regions/green.json': <String, dynamic>{
      'name': 'Green', 'landBiomes': <String>['hills', 'pit'], if (caves) 'caveBiomes': <String>['cave'],
    },
    'biomes/hills.json': biome('tin:hills'),
    'biomes/pit.json': biome('tin:pit'),
    'biomes/cave.json': biome(cave),
  };
  return Pack('home', <String, Uint8List>{for (final MapEntry<String, Object> each in files.entries) each.key: encodeDocument(each.value)});
}

ModBuild _build(String name, [Pack? pack]) => buildMod(ModPart.feature, 'tin:$name', jar, pack: pack ?? _pack());

void main() {
  setUpAll(() async {
    final List<String> hills = <String>[for (final String name in _features.keys) if (!name.startsWith('pit_')) 'tin:$name'];
    final List<String> pit = <String>[for (final String name in _features.keys) if (name.startsWith('pit_')) 'tin:$name'];
    jar = await readModJar(jarOf(<String, Object>{
      'fabric.mod.json': <String, dynamic>{'id': 'tin', 'name': 'Tin', 'version': '1'},
      'data/tin/worldgen/biome/hills.json': biomeJson(features: <List<String>>[for (int i = 0; i < 10; i++) const <String>[], hills]),
      'data/tin/worldgen/biome/pit.json': biomeJson(features: <List<String>>[for (int i = 0; i < 10; i++) const <String>[], pit]),
      'data/minecraft/tags/worldgen/biome/is_nether.json': <String, dynamic>{'values': <String>['tin:pit']},
      'data/minecraft/tags/block/stone_ore_replaceables.json': stoneTag,
      for (final MapEntry<String, Json> each in _features.entries) 'data/tin/worldgen/placed_feature/${each.key}.json': each.value,
    }));
  });

  test('somebody is named for every type of the game', () {
    final VanillaLand vanilla = VanillaLand.offline(repositoryBundle('..', 'land'));
    expect(vanilla.featureTypes.length, greaterThan(50));
    for (final String type in <String>[...vanilla.featureTypes, 'minecraft:random_patch', 'minecraft:flower', 'minecraft:kelp', 'minecraft:seagrass']) {
      final (ModMaker maker, String why) = makerOf(ModFeature(
          key: 'a:b', type: type, config: const <String, dynamic>{}, placement: const <Json>[],
          kind: ModFeatureKind.other, biomes: const <String>[], blocks: const <String>[],
        ),);
      expect(why, isNot(startsWith('Iris has nothing like')), reason: '$type $maker');
    }
  });

  group('a choice', () {
    test('goes apart into the lists that its parts need', () {
      final Pack pack = _pack(), next = ModPack(pack, jar.mods.single).take(ModPart.feature, 'tin:mixed', _build('mixed'));
      final ModPack uses = ModPack(next, jar.mods.single);
      expect(_build('mixed').notes, isEmpty);
      expect(uses.feature('tin:mixed'), ModUse.iris);
      expect(next.read('biomes/hills.json')['decorators'], <String>['snippet/decorator/tin/mixed']);
      expect(next.read('biomes/hills.json')['objects'], <String>['snippet/object-placer/tin/mixed']);
      expect(next.read(next.dimension)['deposits'], <String>['snippet/deposit/tin/mixed']);
      final Json grass = (jsonDecode(utf8.decode(next.files['snippet/decorator/tin/mixed.json']!)) as List<dynamic>).single as Json;
      expect(grass['chance'], closeTo(1 - math.exp(-4 * 0.5 / 256), 1e-5));
      // Half of the rest, so one tree in each chunk.
      final Json trees = (jsonDecode(utf8.decode(next.files['snippet/object-placer/tin/mixed.json']!)) as List<dynamic>).single as Json;
      expect((trees['chance'] ?? 1) * (trees['density'] ?? 1), closeTo(1, 1e-6));
      expect((trees['place'] as List<dynamic>).every((dynamic key) => next.files.containsKey('$key.json') || next.files.containsKey('objects/$key.iob')), isTrue);
      final Pack back = uses.setFeature('tin:mixed', ModUse.mod);
      expect(back.files.keys.toSet(), pack.files.keys.toSet());
    });

    test('keeps every byte of its objects', () {
      final ModBuild build = _build('disk');
      final Pack next = ModPack(_pack(), jar.mods.single).take(ModPart.feature, 'tin:disk', build);
      final Map<String, Uint8List> objects = <String, Uint8List>{
        for (final MapEntry<String, Object> each in build.files.entries) if (each.value case final Uint8List bytes) each.key: bytes,
      };
      expect(objects, isNotEmpty);
      expect(<String, Uint8List?>{for (final String file in objects.keys) file: next.files[file]}, objects);
    });

    test('inside of another one has the chance of both', () {
      final Map<String, double> chances = <String, double>{
        for (final Json each in _build('nested').entries) '${(each['palette'] as List<dynamic>).single['block']}': each['chance'] as double,
      };
      double of(double count) => 1 - math.exp(-count / 256);
      expect(chances['tin:a'], closeTo(of(1), 1e-5));
      expect(chances['tin:b'], closeTo(of(1), 1e-5));
      expect(chances['tin:c'], closeTo(of(2), 1e-5));
    });

    test('leaves out a small part that only the mod can build, and goes back when it is most of it', () {
      final ModBuild coded = _build('coded');
      expect(coded.refusal, isNull);
      expect(coded.notes, contains('Leaves out fancy rock'));
      expect(_build('mostly_coded').refusal, 'Only its mod knows how to build fancy rock');
    });

    test('of a library reads with and without weights', () {
      final List<Json> entries = _build('weighted').entries;
      expect(entries.map((Json each) => (each['palette'] as List<dynamic>).single['block']), <String>['tin:a', 'tin:b']);
      expect((entries[1]['chance'] as double) / (entries[0]['chance'] as double), closeTo(3, 0.05));
    });
  });

  test('a tree is grown', () => expect(_build('tree').refusal, isNull));

  test('a wrapper does not change what is inside', () {
    expect(jsonEncode(_build('wrapped').entries), jsonEncode(_build('grass').entries));
  });

  test('every part of a wild crop comes, and the crop stays in the middle', () {
    final ModBuild crop = _build('crop');
    expect(crop.entries.map((Json each) => (each['palette'] as List<dynamic>).single['block']), <String>['tin:wild_tin', 'tin:grass']);
    expect(crop.entries.first['chance'], crop.entries.last['chance']);
  });

  group('ground', () {
    test('of a disk is an object that follows the land', () {
      final ModBuild disk = _build('disk');
      expect(disk.refusal, isNull);
      expect(disk.list, 'objects');
      expect(disk.entries.map((Json each) => each['mode']).toSet(), <String>{'PAINT'});
    });

    test('in caves is a noise with its plants', () {
      final Json moss = _build('moss').entries.single;
      expect(moss['forceBlock'], <String, dynamic>{'block': 'minecraft:moss_block'});
      expect(moss['palette'], <Json>[
        <String, dynamic>{'block': 'minecraft:air', 'weight': 75},
        <String, dynamic>{'block': 'tin:sprout', 'weight': 25},
      ]);
      expect(moss['chance'], inExclusiveRange(0.0, 1.0));
      expect((moss['style'] as Json)['zoom'], closeTo(12 * 1.1 * 0.5 / 38.8, 0.03));
    });

    test('in caves with trees is an object', () {
      final ModPack uses = ModPack(_pack(), jar.mods.single);
      expect(uses.bakes(ModPart.feature, 'tin:moss'), isFalse);
      expect(uses.bakes(ModPart.feature, 'tin:moss_trees'), isTrue);
    });

    test('with trees on it gives the trees a place of their own', () {
      double often(Iterable<Json> entries) => entries.fold(0, (double sum, Json each) => sum + numberOf(each['chance'], 1) * numberOf(each['density'], 1));
      bool isTree(Json entry) => (entry['place'] as List<dynamic>).every((dynamic key) => '$key'.contains('trees/'));
      final ModBuild grove = _build('grove');
      expect(grove.refusal, isNull);
      expect(grove.notes.where((String note) => note.startsWith('Leaves out')), isEmpty);
      expect(grove.entries.where((Json each) => !isTree(each)), isNotEmpty);
      // Four patches 12 blocks wide with a tenth of 12 * 12 + 4 * 12 * 0.3 columns grown, a fifth of that trees.
      expect(often(grove.entries.where(isTree)), closeTo(4 * (12 * 12 + 4 * 12 * 0.3) * 0.1 * 0.2, 0.7));
      expect(often(_build('stump').entries.where(isTree)), closeTo(4, 1e-6));
      expect(_build('pool').entries.where(isTree), isEmpty);
    });

    test('that takes the place of grass can come under the trees', () {
      const String note = 'Trees can stand on it';
      expect(_build('dunes').notes, contains(note));
      expect(_build('mixed').notes, isNot(contains(note)));
    });

    test('with water in it stays level', () {
      final ModBuild basin = _build('basin');
      expect(basin.refusal, isNull);
      expect(basin.files.values.whereType<Uint8List>().expand(objectBlocks), contains(startsWith('minecraft:water')));
      expect(basin.entries.where((Json each) => each['mode'] == 'PAINT'), isEmpty);
    });

    test('at any height finds the floor or the ceiling by itself', () {
      // A tenth of the heights lies within its range of a floor, as many as the search from above finds.
      expect(_build('moss_blind').entries.single['chance'], closeTo(_build('moss').entries.single['chance'] as double, 1e-6));
      expect(_build('moss_above').entries.map((Json each) => each['caveAnchorMode']).toSet(), <String>{'CEILING'});
      // Fifty at the same spot are one patch, and the noise has them for half of the land, so for ten of twenty spots.
      final Json gated = _build('moss_gated').entries.single;
      expect(<Object?>[gated['chance'], gated['density']], <Object?>[null, 10]);
    });

    test('found by a block that is named with an offset of nothing takes its place', () {
      final ModPlacement place = ModPlacement.read(_features['ash_scan']!['placement'] as List<Json>, HeightLimits.of(_pack()));
      expect(<Object>[place.lift.least, place.lift.most, place.inside], <Object>[-1, -1, <String>{'minecraft:stone'}]);
    });

    test('takes the place of the block that it looks for', () {
      final ModBuild swap = _build('swap');
      expect(swap.refusal, isNull);
      expect(swap.list, 'objects');
      expect(swap.entries.every((Json each) => '${each['groundWhitelist']}' == '[minecraft:grass_block]' && each['mode'] == 'PAINT'), isTrue);
    });
  });

  test('growth clings to walls and ceilings', () {
    final List<Json> lichen = _build('lichen').entries;
    expect(lichen.map((Json each) => each['partOf']), <String>['WALL', 'CEILING']);
    // 200 tries with half as many again in 100 heights, eight blocks of search, five ways.
    expect(lichen.first['chance'], closeTo(1 - math.exp(-200 * 1.5 / 256 / 100 * 8 / 5), 1e-5));
    expect(lichen.first['whitelist'], <Json>[
      <String, dynamic>{'block': 'minecraft:granite'}, <String, dynamic>{'block': 'minecraft:stone'},
    ]);
    expect(lichen.last['palette'], <Json>[<String, dynamic>{'block': 'minecraft:glow_lichen', 'data': <String, String>{'up': 'true'}}]);
  });

  test('a vein has its layers, and is the same every time', () {
    final ModBuild layers = _build('layers'), again = _build('layers');
    expect(layers.files.length, 8);
    for (final MapEntry<String, Object> file in layers.files.entries) {
      expect(file.value, again.files[file.key]);
    }
    final List<Voxel> ball = FixedObject.read(layers.files['objects/tin/layers_1.iob']! as Uint8List).model.voxels;
    expect(ball.map((Voxel each) => each.block).toSet(), hasLength(greaterThan(1)));
    expect(ball.every((Voxel each) => each.x * each.x + each.y * each.y + each.z * each.z <= 100), isTrue);
    final Json entry = layers.entries.single;
    expect(entry['meld'], isTrue);
    expect(entry['mode'], 'FLOATING');
    expect((entry['translate'] as Json)['y'], 64 - 9);
  });

  test('a rule with a chance leaves the rest of the rock alone', () {
    final Json speckled = _build('speckled').entries.single;
    expect((speckled['palette'] as List<dynamic>).map((dynamic each) => each['block']), <String>['tin:tin_ore', 'minecraft:stone', 'minecraft:stone', 'minecraft:stone']);
  });

  test('a column to the side is an object or a reason', () {
    final ModBuild twigs = _build('pit_twigs');
    expect(twigs.refusal != null || twigs.list == 'objects', isTrue);
  });

  test('a feature that the mod switched off says so', () => expect(_build('none').refusal, 'It never appears'));

  test('the floors of the Nether are land where the pack has land', () {
    final Json roots = _build('pit_roots').entries.single;
    expect(roots['partOf'], isNull);
    expect(roots['chance'], closeTo(1 - math.exp(-200 / 100 / 256), 1e-5));
    // The pack is three times as high as the Nether, and each floor gets as many.
    expect(_build('pit_bulbs').entries.single['chance'], closeTo(1 - math.exp(-64 / 128 / 256), 1e-6));
    final ModBuild ash = _build('pit_disk');
    expect(ash.refusal, isNull);
    expect(ash.entries.where((Json each) => each.containsKey('carvingSupport')), isEmpty);
    final Pack next = ModPack(_pack(), jar.mods.single).take(ModPart.feature, 'tin:pit_disk', ash);
    expect(ModPack(next, jar.mods.single).feature('tin:pit_disk'), ModUse.iris);
    expect(FeatureBuilds(_land, PackHome(_pack()), VanillaLand.none).refusal(_land.features['tin:pit_disk']!), isNull);
  });

  test('the floors of the Nether are land and caves where the pack has both', () {
    final Pack pack = _pack(cave: 'tin:pit');
    for (final String name in <String>['pit_roots', 'pit_disk', 'pit_fungi']) {
      final ModBuild build = _build(name, pack);
      expect(build.refusal, isNull);
      if (build.list == 'objects') expect(build.entries.map((Json each) => each['carvingSupport']).toSet(), <String>{'ANYWHERE'}, reason: name);
      final Pack next = ModPack(pack, jar.mods.single).take(ModPart.feature, 'tin:$name', build);
      for (final String biome in <String>['pit', 'cave']) {
        expect(next.read('biomes/$biome.json')[build.list], <String>[
          'snippet/${build.list == 'objects' ? 'object-placer' : 'decorator'}/tin/$name',
        ], reason: '$name in $biome');
      }
      expect(next.files['biomes/hills.json'], pack.files['biomes/hills.json']);
    }
    expect(_build('pit_roots', pack).entries, _build('pit_roots').entries);
    // Another mod of the file can have some of the biomes.
    Floors floors(List<String> biomes) =>
        originOf(featureOf('tin:ash', const <String, dynamic>{}, const <Json>[], biomes), _land, PackHome(pack), VanillaLand.none).floors;
    expect(floors(<String>['far:rift', 'tin:pit']), Floors.both);
    expect(floors(<String>['far:rift']), Floors.caves);
    expect(floors(<String>['tin:hills', 'tin:pit']), Floors.caves);
  });
}
