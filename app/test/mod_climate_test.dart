import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/land_files.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_climate_share.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';

Json _box(String biome, Map<String, Object> parameters) => <String, dynamic>{
  'biome': biome,
  'parameters': <String, dynamic>{
    for (final String each in <String>['temperature', 'humidity', 'continentalness', 'erosion', 'weirdness']) each: <double>[-2, 2],
    'depth': 0,
    'offset': 0,
    ...parameters,
  },
};
Json _noise(String key) => <String, dynamic>{'type': 'minecraft:noise', 'noise': key, 'xz_scale': .25, 'y_scale': 0};

/// Falls from 1.5 at the bottom of the world to -1.5 at its top, moved by [offset].
Json _depth(Object offset) => <String, dynamic>{
  'type': 'minecraft:add',
  'left': <String, dynamic>{'type': 'minecraft:gradient', 'axis': 'y', 'from_coordinate': -64, 'to_coordinate': 320, 'from_value': 1.5, 'to_value': -1.5},
  'right': offset,
};

Map<String, Object> _pack(List<Json> boxes, {Object offset = -.4, Map<String, Object> router = const <String, Object>{}, Map<String, Object> more = const <String, Object>{}}) {
  final Map<String, Object> files = groundPack(blockRule('minecraft:stone'), source: <String, dynamic>{'type': 'minecraft:multi_noise', 'biomes': boxes});
  (files['data/minecraft/worldgen/noise_settings/overworld.json']! as Json)['noise_router'] = <String, dynamic>{
    'temperature': _noise('a:patch'),
    'vegetation': _noise('a:other'),
    'continents': 0,
    'erosion': 0,
    'depth': _depth(offset),
    'ridges': 0,
    ...router,
  };
  return <String, Object>{...files, ...more};
}

Map<String, ModClimate> _climates(Map<String, Object> files) => climatesOf(landFiles(files));

void main() {
  final List<Json> halves = <Json>[
    _box('a:cold', <String, Object>{'temperature': <double>[-2, 0]}),
    _box('a:warm', <String, Object>{'temperature': <double>[0, 2]}),
  ];

  test('two halves of a noise share the land and lie beside each other', () {
    final Map<String, ModClimate> all = _climates(_pack(halves));
    expect(all.keys, unorderedEquals(<String>['a:cold', 'a:warm']));
    expect(all['a:cold']!.share, closeTo(.5, .03));
    expect(all['a:cold']!.share + all['a:warm']!.share, closeTo(1, .001));
    expect(all['a:cold']!.beside, <String>['a:warm']);
    expect(all['a:cold']!.usual, all['a:warm']!.share);
    expect(all['a:cold']!.place, GroundPlace.land);
  });

  test('functions of their own are asked again for the neighbour', () {
    final Map<String, ModClimate> all = _climates(_pack(
      halves,
      router: <String, Object>{'depth': 0, 'temperature': 'a:warmth'},
      more: <String, Object>{'data/a/worldgen/density_function/warmth.json': _noise('a:patch')},
    ));
    expect(all['a:cold']!.beside, <String>['a:warm']);
  });

  test('a rare climate takes little land', () {
    final ModClimate rare = _climates(_pack(<Json>[
      _box('a:usual', const <String, Object>{'offset': .1}),
      _box('a:rare', <String, Object>{'temperature': <double>[.3, 2]}),
    ]))['a:rare']!;
    expect(rare.share, inInclusiveRange(.03, .3));
    expect(rarityOf(rare, <int>[2, 2, 3]), greaterThan(4));
  });

  test('the nearest box wins, also with an offset', () {
    final Map<String, ModClimate> all = _climates(_pack(<Json>[
      _box('a:near', <String, Object>{'temperature': 0, 'humidity': 0}),
      _box('a:far', <String, Object>{'temperature': 0, 'humidity': 0, 'offset': .9}),
    ]));
    expect(all.keys, <String>['a:near']);
  });

  test('many boxes give what a search through all of them gives', () {
    final List<Json> boxes = <Json>[
      for (int t = 0; t < 12; t++)
        for (int h = 0; h < 12; h++)
          _box('a:b${(t * 5 + h * 3) % 7}', <String, Object>{'temperature': <double>[t / 6 - 1, t / 6 - .85], 'humidity': <double>[h / 6 - 1, h / 6 - .85]}),
    ];
    final Map<String, ModClimate> tree = _climates(_pack(boxes));
    final Map<String, ModClimate> turned = _climates(_pack(boxes.reversed.toList()));
    for (final MapEntry<String, ModClimate>(:String key, :ModClimate value) in tree.entries) {
      expect(turned[key]!.share, closeTo(value.share, .01), reason: key);
    }
  });

  test('ground below the sea is a sea when fish live there', () {
    Json animals(Object kind) => <String, dynamic>{
      'spawners': <String, dynamic>{'water_ambient': kind},
    };
    final Map<String, Object> biomes = <String, Object>{
      'data/a/worldgen/biome/cold.json': animals(<Object>[<String, dynamic>{'type': 'minecraft:cod'}]),
      'data/a/worldgen/biome/warm.json': animals(const <Object>[]),
    };
    // The ground lies at 128 + 128 * offset.
    final Map<String, ModClimate> deep = _climates(_pack(halves, offset: -.8, more: biomes));
    expect(deep['a:cold']!.place, GroundPlace.sea);
    expect(deep['a:warm']!.place, GroundPlace.land);
    // Shallow water is a swamp, unless the name says something else.
    expect(_climates(_pack(halves, offset: -.55, more: biomes))['a:cold']!.place, GroundPlace.land);
    final Map<String, ModClimate> shallow = _climates(_pack(<Json>[_box('a:cold_river', const <String, Object>{})], offset: -.55, more: <String, Object>{
      'data/a/worldgen/biome/cold_river.json': biomes['data/a/worldgen/biome/cold.json']!,
    }));
    expect(shallow['a:cold_river']!.place, GroundPlace.river);
    expect(_climates(_pack(halves, more: biomes))['a:cold']!.place, GroundPlace.land);
  });

  test('an island has the sea beside it and is as rare as that says', () {
    final ModClimate island = _climates(_pack(<Json>[
      _box('a:sea', const <String, Object>{'offset': .1}),
      _box('a:island', <String, Object>{'temperature': <double>[.4, 2]}),
    ], more: <String, Object>{
      'data/minecraft/tags/worldgen/biome/is_ocean.json': <String, dynamic>{'values': <String>['a:sea']},
    }))['a:island']!;
    expect(island.place, GroundPlace.land);
    expect(island.beside, <String>['a:sea']);
    expect(island.usual, closeTo(1 - island.share, .001));
  });

  test('biomes that only lie deep are caves with shares of their own', () {
    final Map<String, ModClimate> all = _climates(_pack(<Json>[
      ...halves,
      _box('a:hollow', <String, Object>{'depth': <double>[.2, .9]}),
      _box('a:deep', <String, Object>{'depth': 1.1}),
    ]));
    expect(all['a:hollow']!.place, GroundPlace.cave);
    expect(all['a:hollow']!.beside, <String>['a:deep']);
    expect(all['a:hollow']!.share, greaterThan(all['a:deep']!.share));
    expect(all['a:cold']!.share + all['a:warm']!.share, closeTo(1, .001));
    expect(all['a:cold']!.beside, <String>['a:warm']);
  });

  test('a noise in place of the depth makes no caves', () {
    final Map<String, ModClimate> all = _climates(_pack(<Json>[
      _box('a:one', const <String, Object>{}),
      _box('a:two', <String, Object>{'depth': <double>[.2, 2]}),
    ], router: <String, Object>{'depth': _noise('a:patch')}));
    expect(all['a:two']!.place, GroundPlace.land);
    expect(all['a:two']!.share, greaterThan(.05));
  });

  test('tags say more than the climate', () {
    final Map<String, Object> tags = <String, Object>{
      'data/minecraft/tags/worldgen/biome/is_beach.json': <String, dynamic>{'values': <String>['a:cold']},
      'data/c/tags/worldgen/biome/is_river.json': <String, dynamic>{'values': <String>['a:warm']},
    };
    final Map<String, ModClimate> all = _climates(_pack(halves, more: tags));
    expect(all['a:cold']!.place, GroundPlace.shore);
    expect(all['a:warm']!.place, GroundPlace.river);
  });

  test('the regions of a server count by their weight', () {
    final Map<String, ModClimate> all = _climates(_pack(halves, more: <String, Object>{
      'data/minecraft/iris/biome_placement/overworld.json': <String, dynamic>{
        'regions': <String, dynamic>{
          'size': 3,
          'list': <Object>[
            <String, dynamic>{'name': 'minecraft:overworld', 'weight': 3},
            <String, dynamic>{
              'name': 'b:own', 'weight': 1,
              'biomes': <Object>[_box('b:woods', const <String, Object>{})],
            },
          ],
        },
      },
    }));
    expect(all['b:woods']!.share, closeTo(.25, .001));
    expect(all['a:cold']!.share, closeTo(.375, .03));
  });

  test('where a region of TerraBlender defers, the biomes of the dimension stay', () {
    final Map<String, ModClimate> all = _climates(_pack(halves, more: <String, Object>{
      'data/minecraft/iris/biome_placement/overworld.json': <String, dynamic>{
        'regions': <String, dynamic>{
          'list': <Object>[
            <String, dynamic>{'weight': 1},
            <String, dynamic>{
              'weight': 1,
              'biomes': <Object>[
                _box('b:woods', <String, Object>{'temperature': <double>[-2, 0]}),
                _box('terrablender:deferred_placeholder', <String, Object>{'temperature': <double>[0, 2]}),
              ],
            },
          ],
        },
      },
    }));
    expect(all.keys, unorderedEquals(<String>['a:cold', 'a:warm', 'b:woods']));
    expect(all['a:warm']!.share, closeTo(2 * all['a:cold']!.share, .05));
    expect(
      _climates(_pack(const <Json>[], more: <String, Object>{
        'data/minecraft/iris/biome_placement/overworld.json': <String, dynamic>{
          'regions': <String, dynamic>{
            'list': <Object>[
              <String, dynamic>{'weight': 1, 'biomes': <Object>[_box('terrablender:deferred_placeholder', const <String, Object>{})]},
            ],
          },
        },
      })),
      isEmpty,
    );
  });

  test('biomes of the End share the areas of its islands', () {
    Map<String, ModClimate> end([List<Object> areas = const <Object>[]]) => _climates(<String, Object>{
      'data/minecraft/dimension/the_end.json': <String, dynamic>{
        'type': 'minecraft:the_end',
        'generator': <String, dynamic>{
          'type': 'minecraft:noise', 'settings': 'minecraft:end', 'biome_source': <String, dynamic>{'type': 'minecraft:the_end'}, //
        },
      },
      'data/minecraft/worldgen/noise_settings/end.json': <String, dynamic>{
        ...groundPack(blockRule('minecraft:end_stone'))['data/minecraft/worldgen/noise_settings/overworld.json']! as Json,
        'noise_router': <String, dynamic>{'depth': 0, 'erosion': <String, dynamic>{'type': 'minecraft:end_outer_islands'}},
      },
      if (areas.isNotEmpty) 'data/minecraft/iris/biome_placement/the_end.json': <String, dynamic>{'end': areas},
    });
    Json area(String name, Map<String, num> biomes, {String? of}) => <String, dynamic>{
      'area': name,
      'of': ?of,
      'biomes': <Object>[for (final MapEntry<String, num>(:String key, :num value) in biomes.entries) <String, dynamic>{'biome': key, 'weight': value}],
    };

    final Map<String, ModClimate> game = end();
    expect(game.keys, unorderedEquals(<String>['minecraft:end_highlands', 'minecraft:end_midlands', 'minecraft:end_barrens', 'minecraft:small_end_islands']));
    expect(game['minecraft:end_highlands']!.beside.first, 'minecraft:end_midlands');
    final double high = game['minecraft:end_highlands']!.share;

    final Map<String, ModClimate> tiles = end(<Object>[area('highlands', <String, num>{'minecraft:end_highlands': 10, 'b:wilds': 30})]);
    expect(tiles['b:wilds']!.share, closeTo(high * .75, .02));
    expect(tiles['minecraft:end_midlands']!.share, closeTo(game['minecraft:end_midlands']!.share, .001));

    final Map<String, ModClimate> fabric = end(<Object>[
      area('biomes', <String, num>{'minecraft:end_highlands': 1, 'b:reef': 1}, of: 'minecraft:end_highlands'),
      area('midlands', <String, num>{'b:slope': 1}, of: 'b:reef'),
    ]);
    expect(fabric['b:reef']!.share, closeTo(high / 2, .02));
    expect(fabric['b:slope']!.share, closeTo(game['minecraft:end_midlands']!.share / 2, .02));
  });

  test('without a list there is no climate', () {
    expect(_climates(<String, Object>{}), isEmpty);
    expect(climatesOf(LandFiles(const [])), isEmpty);
    expect(_climates(groundPack(blockRule('minecraft:stone'))), isEmpty);
    expect(_climates(groundPack(blockRule('minecraft:stone'), source: <String, dynamic>{'type': 'minecraft:multi_noise', 'preset': 'minecraft:overworld'})), isEmpty);
    expect(_climates(_pack(halves, router: <String, Object>{'temperature': <String, dynamic>{'type': 'b:strange'}})), isEmpty);
    expect(_climates(_pack(halves, router: <String, Object>{'temperature': 'a:round'}, more: <String, Object>{'data/a/worldgen/density_function/round.json': <String, dynamic>{'type': 'minecraft:cache', 'input': 'a:round'}})), isEmpty);
  });

  test('a spline and the older names of functions are read', () {
    final Json spline = <String, dynamic>{
      'type': 'minecraft:spline',
      'spline': <String, dynamic>{
        'coordinate': <String, dynamic>{'type': 'minecraft:shifted_noise', 'noise': 'a:patch', 'shift_x': 0, 'shift_y': 0, 'shift_z': 0, 'xz_scale': .25, 'y_scale': 0},
        'points': <Object>[
          <String, dynamic>{'location': -.01, 'value': -1, 'derivative': 0},
          <String, dynamic>{'location': .01, 'value': 1, 'derivative': 0},
        ],
      },
    };
    final Map<String, ModClimate> all = _climates(_pack(halves, router: <String, Object>{
      'temperature': <String, dynamic>{'type': 'minecraft:flat_cache', 'argument': <String, dynamic>{'type': 'minecraft:mul', 'argument1': spline, 'argument2': .5}},
    }));
    expect(all['a:cold']!.share, closeTo(.5, .03));
  });

  test('a climate keeps through its file', () {
    const ModClimate climate = ModClimate(place: GroundPlace.cave, share: .012, usual: .02, beside: <String>['a:one', 'a:two']);
    final ModClimate read = ModClimate.read(climate.toJson())!;
    expect(read.toJson(), climate.toJson());
    expect(ModClimate.read(null), isNull);
    expect(ModClimate.read(<String, dynamic>{'place': 'nowhere', 'share': 1, 'usual': 1}), isNull);
    expect(ModClimate.read(<String, dynamic>{'place': 'land', 'share': 'much', 'usual': 1}), isNull);
  });

  test('the place comes from the climate, then the tags, then the name', () {
    const ModClimate sea = ModClimate(place: GroundPlace.sea, share: .1, usual: .1, beside: <String>[]);
    expect(placeOf('a:warm_river', const <String>{'minecraft:is_beach'}, sea), GroundPlace.sea);
    expect(placeOf('a:warm_river', const <String>{'minecraft:is_beach'}, null), GroundPlace.shore);
    expect(placeOf('a:warm_river', const <String>{'other:is_beach'}, null), GroundPlace.river);
    expect(placeOf('a:cave/deep', const <String>{}, null), GroundPlace.cave);
    expect(placeOf('a:driverless_hills', const <String>{}, null), GroundPlace.land);
  });

  test('a region with the same neighbours is nearer', () {
    const ModClimate climate = ModClimate(place: GroundPlace.land, share: .1, usual: .1, beside: <String>['minecraft:plains', 'minecraft:forest', 'a:hills']);
    expect(nearness(climate, const <String>['plains', 'minecraft:forest', 'a:hills']), 1);
    expect(nearness(climate, const <String>['minecraft:plains']), greaterThan(nearness(climate, const <String>['a:hills'])));
    expect(nearness(climate, const <String>['minecraft:desert']), 0);
    expect(nearness(const ModClimate(place: GroundPlace.land, share: .1, usual: .1, beside: <String>[]), const <String>['minecraft:plains']), 0);
  });

  test('the rarity follows the share and stays in its range', () {
    ModClimate of(double share) => ModClimate(place: GroundPlace.land, share: share, usual: .1, beside: const <String>[]);
    expect(rarityOf(of(.1), const <int>[3]), 3);
    expect(rarityOf(of(.05), const <int>[1, 3, 9]), 6);
    expect(rarityOf(of(.00001), const <int>[1]), IrisBiome.rarityRange.max);
    expect(rarityOf(of(.9), const <int>[1]), IrisBiome.rarityRange.min);
    expect(rarityOf(of(.1), const <int>[]), 1);
  });
}
