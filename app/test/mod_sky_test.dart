import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_sky.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

const HeightLimits _limits = HeightLimits(-64, 384, 63);
Json _block(String name) => <String, dynamic>{'Name': 'minecraft:$name'};
Json _simple(String block) => <String, dynamic>{
  'to_place': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': _block(block)},
};

/// A ball of stone about seventeen blocks wide.
Json _ball(String core) => <String, dynamic>{
  'blocks': <String, dynamic>{
    for (final String layer in const <String>['inner_layer', 'alternate_inner_layer', 'middle_layer', 'outer_layer'])
      '${layer}_provider': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': _block('stone')},
    'filling_provider': <String, dynamic>{'type': 'minecraft:simple_state_provider', 'state': _block(core)},
    'inner_placements': <Json>[_block('stone')],
    'cannot_replace': '#minecraft:features_cannot_replace',
    'invalid_blocks': '#minecraft:features_cannot_replace',
  },
  'layers': <String, dynamic>{'filling': 3, 'inner_layer': 5, 'middle_layer': 7, 'outer_layer': 9},
  'crack': <String, dynamic>{'generate_crack_chance': 0},
  'distribution_points': 3,
  'invalid_blocks_threshold': 255,
  'use_potential_placements_chance': 0,
};

ModFeature _feature(String key, String type, Json config, List<Json> placement) => ModFeature(
  key: 'sky:$key',
  type: 'minecraft:$type',
  config: config,
  placement: placement,
  kind: ModFeatureKind.other,
  biomes: const <String>['sky:isles'],
  blocks: const <String>[],
);

Json _count(int count) => <String, dynamic>{'type': 'minecraft:count', 'count': count};
const Json _square = <String, dynamic>{'type': 'minecraft:in_square'};
Json _height(int y) => <String, dynamic>{
  'type': 'minecraft:height_range',
  'height': <String, dynamic>{'absolute': y},
};
Json _map(String name) => <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': name};
Json _is(String block, int y) => <String, dynamic>{
  'type': 'minecraft:matching_blocks',
  'blocks': <String>['minecraft:$block'],
  'offset': <int>[0, y, 0],
};

ModFeature _balls(int count, {int y = 200, int rarity = 1, String core = 'stone'}) => _feature('balls', 'geode', _ball(core), <Json>[
  if (rarity > 1) <String, dynamic>{'type': 'minecraft:rarity_filter', 'chance': rarity},
  _count(count),
  _square,
  _height(y),
]);
ModFeature _cover(String key, Json config) => _feature(key, 'simple_block', config, <Json>[
  _count(200),
  _count(20),
  _square,
  _map('MOTION_BLOCKING_NO_LEAVES'),
  <String, dynamic>{
    'type': 'minecraft:environment_scan',
    'direction_of_search': 'down',
    'max_steps': 2,
    'target_condition': <String, dynamic>{
      'type': 'minecraft:all_of',
      'predicates': <Json>[_is('stone', 0), _is('air', 1)],
    },
  },
]);
final ModFeature _grass = _cover('grass', _simple('grass_block'));

/// Four blocks in small patches.
final ModFeature _patches = _cover('patches', <String, dynamic>{
  'to_place': <String, dynamic>{
    'type': 'minecraft:noise_provider',
    'seed': 5,
    'scale': 1,
    'noise': <String, dynamic>{'firstOctave': -3, 'amplitudes': <double>[1]},
    'states': <Json>[_block('sand'), _block('moss_block'), _block('grass_block'), _block('podzol')],
  },
});
final ModFeature _flower = _feature('flower', 'simple_block', _simple('poppy'), <Json>[_count(8), _square, _map('WORLD_SURFACE')]);
final ModFeature _weed = _feature('weed', 'simple_block', _simple('seagrass'), <Json>[_count(8), _square, _map('OCEAN_FLOOR_WG')]);
final ModFeature _coal = _feature('coal', 'simple_block', _simple('coal_ore'), <Json>[_count(8), _square, _height(20)]);

ModSky? _sky(List<ModFeature> features, {double temperature = .8}) {
  final ModBiome biome = ModBiome(
    key: 'sky:isles',
    temperature: temperature,
    downfall: .4,
    precipitation: true,
    tags: const <String>{},
    features: <List<String>>[<String>[for (final ModFeature each in features) each.key]],
    definition: const <String, dynamic>{},
  );
  return skyOf(
    biome,
    ModLand(
      biomes: <String, ModBiome>{biome.key: biome},
      features: <String, ModFeature>{for (final ModFeature each in features) each.key: each},
      structures: const <String, ModStructure>{},
      blockTags: const <String, List<String>>{},
    ),
    _limits,
    folder: 'sky/isles',
  );
}

List<String> _blocksIn(Json layer) => <String>[for (final Object? block in layer['palette'] as List<Object?>) (block! as Json)['block'] as String];

void main() {
  test('land that features build in the sky becomes a floating child without gaps', () {
    final ModSky sky = _sky(<ModFeature>[_balls(12), _grass, _flower, _weed, _coal])!;
    expect(sky.share, greaterThan(.97));
    expect(sky.island['footprintThreshold'], 0);
    final int base = sky.island['minHeightAboveSurface'] as int, high = sky.island['maxTopHeight'] as int, deep = sky.island['bottomDepthMax'] as int;
    expect(base, inInclusiveRange(200, 215));
    expect(base + high, inInclusiveRange(205, 225));
    expect(base - deep, inInclusiveRange(185, 205));
    expect(_blocksIn(sky.layers.first), <String>['minecraft:grass_block']);
    expect(_blocksIn(sky.layers.last), <String>['minecraft:stone']);
    expect(<Object>[sky.cover, sky.notes], everyElement(isEmpty));
  });

  test('patches of several blocks on top become a formula that comes along', () {
    final ModSky sky = _sky(<ModFeature>[_balls(12), _patches])!;
    final Json top = sky.layers.first;
    expect(_blocksIn(top), unorderedEquals(<String>['minecraft:sand', 'minecraft:moss_block', 'minecraft:grass_block', 'minecraft:podzol']));
    expect(sky.files.keys, <String>['expressions/${(top['style']! as Json)['expression']}.json']);
  });

  test('an underside of other blocks is painted from below', () {
    final ModFeature ice = _feature('ice', 'simple_block', _simple('packed_ice'), <Json>[
      _count(200),
      _count(20),
      _square,
      _height(170),
      <String, dynamic>{
        'type': 'minecraft:environment_scan',
        'direction_of_search': 'up',
        'max_steps': 32,
        'target_condition': <String, dynamic>{'type': 'minecraft:solid'},
        'allowed_search_condition': _is('air', 0),
      },
    ]);
    final ModSky sky = _sky(<ModFeature>[_balls(12), ice])!;
    expect(sky.island['bottomPaletteMode'], 'CUSTOM');
    final List<Json> under = (sky.island['bottomPalette']! as List<Object?>).cast<Json>();
    expect(_blocksIn(under.first), <String>['minecraft:packed_ice']);
    expect(_blocksIn(under.last), <String>['minecraft:stone']);
    expect(_sky(<ModFeature>[_balls(12)])!.island, isNot(contains('bottomPalette')));
  });

  test('the gaps between islands stay', () {
    final ModSky sky = _sky(<ModFeature>[_balls(1)])!;
    expect(sky.share, inInclusiveRange(.3, .9));
    expect(sky.island['footprintThreshold'], inExclusiveRange(0, 1));
    expect(sky.island['footprintStyle'], contains('zoom'));
  });

  test('hollow islands are filled, and a note says so', () {
    expect(_sky(<ModFeature>[_balls(1, core: 'cave_air')])!.notes.single, contains('hollow'));
  });

  test('snow lies on the land of a cold biome', () {
    expect(_sky(<ModFeature>[_balls(12)], temperature: -.5)!.cover.single, containsPair('chance', 1));
  });

  test('single rocks, rocks near the sea and plain biomes have no land in the sky', () {
    expect(_sky(<ModFeature>[_balls(1, rarity: 20)]), isNull);
    expect(_sky(<ModFeature>[_balls(12, y: 80)]), isNull);
    expect(_sky(<ModFeature>[_grass, _flower, _weed, _coal]), isNull);
  });

  test('a feature is part of the land, stands on it, or belongs to the sea below', () {
    SkyRole role(ModFeature feature) => skyRoleOf(feature, ModLand.none, _limits);
    expect(<SkyRole>[role(_balls(12)), role(_grass)], everyElement(SkyRole.builds));
    expect(role(_flower), SkyRole.stands);
    expect(<SkyRole>[role(_weed), role(_coal)], everyElement(SkyRole.below));
  });
}
