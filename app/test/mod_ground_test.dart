import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_ground.dart';
import 'package:iris_studio/mod_ground_land.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import 'formula_sample.dart';
import 'ground_fixture.dart';

ModGround _ground(
  Object rules, {
  String biome = 'a:hills',
  GroundPlace place = GroundPlace.land,
  bool older = false,
  Map<String, Object> more = const <String, Object>{},
  double temperature = .8,
  List<List<String>> features = const <List<String>>[],
}) => groundOf(
  landOf(landFiles(<String, Object>{...groundPack(rules, older: older), ...more}), biome),
  groundBiome(biome, temperature: temperature, features: features),
  place,
  folder: 'a/hills',
);

List<Json> _layers(ModGround ground) => (ground.settings['layers'] as List<dynamic>).cast<Json>();
List<String> _blocks(Json layer) => <String>[for (final dynamic block in layer['palette'] as List<dynamic>) '${(block as Json)['block']}'.split(':').last];

/// The blocks of the only layer of [ground], from the top down, where every noise has the value [noise].
List<String> _column(ModGround ground, {required double height, required double noise}) {
  final Json layer = _layers(ground).single, file = ground.files['expressions/${(layer['style'] as Json)['expression']}.json']!;
  final List<String> palette = <String>[
    for (final Json block in (layer['palette'] as List<dynamic>).cast<Json>())
      for (int i = (block['weight'] ?? 1) as int; i > 0; i--) '${block['block']}',
  ];
  final Sample formula = FormulaSample(
    '${file['expression']}',
    <String, Sample>{'sea': (double x, double y) => 63},
    (double x, double y) => 0,
    <String, Sample>{
      for (final Json each in (file['functions'] as List<dynamic>).cast<Json>())
        '${each['name']}': (double x, double z) => each['engineStreamValue'] == 'HEIGHT' ? height : noise,
    },
  ).parse();
  return <String>[
    for (int y = 0; y < (layer['maxHeight'] ?? IrisBiomePaletteLayer.maxHeight); y++)
      palette[(formula(0, y.toDouble()) * (palette.length - 1)).round()],
  ];
}

void main() {
  final Json usual = sequence(<Object>[
    when(isBiome('a:other'), blockRule('minecraft:clay')),
    when(depth(0), when(water(-1), blockRule('minecraft:grass_block'))),
    when(depth(0, surface: true), blockRule('minecraft:dirt')),
  ]);

  test('grass lies on dirt that is as thick as the surface depth', () {
    final ModGround ground = _ground(usual);
    expect(ground.state, GroundState.whole);
    expect(_layers(ground).map(_blocks), <List<String>>[
      <String>['grass_block'],
      <String>['dirt'],
    ]);
    expect(_layers(ground).first.keys, <String>['palette']);
    expect(_layers(ground).last['minHeight'], lessThanOrEqualTo(2));
    expect(_layers(ground).last['maxHeight'], inInclusiveRange(4, 6));
    expect(ground.notes, isEmpty);
    expect(ground.rock.single['block'], 'minecraft:stone');
  });

  test('the form of 1.21.1 and rules under their own keys say the same', () {
    final Json older = sequence(<Object>[
      when(isBiome(<String>['a:other']), oldBlock('minecraft:clay')),
      when(depth(0), when(water(-1), oldBlock('minecraft:grass_block'))),
      when(depth(0, surface: true), oldBlock('minecraft:dirt')),
    ]);
    expect(_ground(older, older: true).settings, _ground(usual).settings);
    expect(
      _ground(
        'a:all',
        more: <String, Object>{
          'data/a/worldgen/material_rule/all.json': sequence(<Object>[when('a:top', when(water(-1), blockRule('minecraft:grass_block'))), 'a:below']),
          'data/a/worldgen/material_rule/below.json': when(depth(0, surface: true), blockRule('minecraft:dirt')),
          'data/a/worldgen/material_condition/top.json': depth(0),
        },
      ).settings,
      _ground(usual).settings,
    );
  });

  test('the ground below water is another than on land', () {
    final Json rules = sequence(<Object>[
      when(depth(0), sequence(<Object>[when(water(-1), blockRule('minecraft:grass_block')), blockRule('minecraft:gravel')])),
      when(depth(0, surface: true), blockRule('minecraft:dirt')),
    ]);
    expect(_blocks(_layers(_ground(rules)).first), <String>['grass_block']);
    expect(_blocks(_layers(_ground(rules, place: GroundPlace.sea)).first), <String>['gravel']);
  });

  test('steep ground has layers of its own', () {
    final ModGround ground = _ground(when(depth(0), sequence(<Object>[when(steep, blockRule('minecraft:stone')), blockRule('minecraft:snow_block')])));
    final [Json flat, Json cliff] = _layers(ground);
    expect(_blocks(flat), <String>['snow_block']);
    expect(_blocks(cliff), <String>['stone']);
    expect((flat['slopeCondition'] as Json)['maximumSlope'], (cliff['slopeCondition'] as Json)['minimumSlope']);
    expect((cliff['slopeCondition'] as Json)['maximumSlope'], IrisSlopeClip.maximumSlopeRange.max);
    expect(ground.state, GroundState.whole);
    expect(ground.notes, <String>['Its cliffs look the same on all four sides']);
  });

  test('a noise becomes a palette in the order of its values', () {
    final ModGround ground = _ground(
      when(depth(0), sequence(<Object>[
        when(noiseRange('a:patch', .3, endless), blockRule('minecraft:podzol')),
        when(noiseRange('a:patch', -.1, .1), blockRule('minecraft:moss_block')),
        blockRule('minecraft:grass_block'),
      ])),
    );
    final Json layer = _layers(ground).first;
    expect(_blocks(layer), <String>['grass_block', 'moss_block', 'grass_block', 'podzol']);
    final Json style = layer['style'] as Json;
    expect(style['seed'], isA<int>());
    expect(style['zoom'], closeTo(.95, .05));
    expect(ground.files, isEmpty);
    for (final dynamic block in layer['palette'] as List<dynamic>) {
      expect((block as Json)['weight'] ?? 1, inInclusiveRange(IrisBlockData.weightRange.min, IrisBlockData.weightRange.max));
    }
  });

  test('a noise that is always or never met leaves no trace', () {
    final ModGround ground = _ground(
      when(depth(0), sequence(<Object>[
        when(noiseRange('a:patch', 3, endless), blockRule('minecraft:podzol')),
        when(noiseRange('a:patch', -5, endless), blockRule('minecraft:grass_block')),
        blockRule('minecraft:clay'),
      ])),
    );
    expect(_layers(ground).first, <String, dynamic>{
      'palette': <Json>[<String, dynamic>{'block': 'minecraft:grass_block'}],
    });
  });

  test('two noises and heights become a formula', () {
    final ModGround ground = _ground(
      when(depth(0), sequence(<Object>[
        when(above(120), blockRule('minecraft:calcite')),
        when(noiseRange('a:patch', 0, endless), when(noiseRange('a:other', 0, endless), blockRule('minecraft:podzol'))),
        blockRule('minecraft:grass_block'),
      ])),
    );
    final Json layer = _layers(ground).first;
    expect(ground.files.keys, <String>['expressions/${(layer['style'] as Json)['expression']}.json']);
    expect(layer['zoom'], 1);
    final Json file = ground.files.values.single;
    expect(file['expression'], contains('ground(x - y, z + y) - sea < 57.5'));
    expect(<String>[for (final Json each in (file['functions'] as List<dynamic>).cast<Json>()) '${each['name']}'], <String>['ground', 'noise1', 'noise2']);
  });

  group('bands', () {
    final Json lower = when(depth(0, surface: true), when(noiseRange('a:patch', 0, endless), blockRule('minecraft:calcite')));

    test('have one colour at each height, however deep it lies', () {
      final ModGround ground = _ground(sequence(<Object>[when(depth(0), blockRule('minecraft:grass_block')), lower, when(upper, bandlands)]));
      expect(ground.files, hasLength(1));
      expect(_layers(ground).single['minHeight'], inInclusiveRange(9, 14));
      expect(_layers(ground).single['maxHeight'], inInclusiveRange(24, 30));
      final Map<int, Set<String>> colors = <int, Set<String>>{};
      final Set<int> starts = <int>{};
      for (double height = 100; height < 110; height += .3) {
        for (final double noise in const <double>[.3, .6, .8]) {
          final List<String> column = _column(ground, height: height, noise: noise);
          expect(column.first, 'minecraft:grass_block');
          starts.add(column.indexWhere((String block) => block.endsWith('terracotta')));
          for (int y = 0; y < column.length; y++) {
            if (column[y].endsWith('terracotta')) (colors[height.round() - y] ??= <String>{}).add(column[y]);
          }
        }
      }
      expect(starts, hasLength(greaterThan(2)));
      expect(colors, hasLength(greaterThan(12)));
      expect(colors.values, everyElement(hasLength(1)));
      expect(colors.values.expand((Set<String> each) => each).toSet(), hasLength(greaterThan(2)));
    });

    test('rise and fall by a few blocks', () {
      final ModGround ground = _ground(
        sequence(<Object>[when(upper, bandlands)]),
        more: const <String, Object>{
          'data/minecraft/worldgen/noise/clay_bands_offset.json': <String, dynamic>{'firstOctave': -8, 'amplitudes': <double>[1]},
        },
      );
      List<String> bands(double noise) => <String>[
        for (int height = 299; height >= 100; height--) _column(ground, height: height.toDouble(), noise: noise).first,
      ];
      final List<String> middle = bands(.5), high = bands(.8);
      final int moved = <int>[1, 2, 3, 4].firstWhere((int by) => '${high.sublist(by, by + 190)}' == '${middle.sublist(0, 190)}');
      expect('${bands(.2).sublist(0, 190)}', '${middle.sublist(moved, moved + 190)}');
    });
  });

  test('a cave has walls and a ceiling', () {
    final ModGround ground = _ground(
      sequence(<Object>[
        when(depth(0, ceiling: true), blockRule('minecraft:sandstone')),
        when(depth(0), blockRule('minecraft:sand')),
        when(noiseRange('a:patch', 0, endless, solid: true), blockRule('minecraft:calcite')),
      ]),
      place: GroundPlace.cave,
    );
    expect(_blocks(_layers(ground).first), <String>['sand']);
    expect(_blocks((ground.settings['caveCeilingLayers'] as List<dynamic>).single as Json), <String>['sandstone']);
    final Json wall = ground.settings['wall'] as Json;
    expect(_blocks(wall), <String>['stone', 'calcite']);
    expect(wall['style'], isNot(contains('seed')));
  });

  test('cold land has snow and cold water has ice', () {
    final Map<String, Object> more = <String, Object>{
      'data/minecraft/worldgen/placed_feature/freeze_top_layer.json': <String, dynamic>{'feature': 'minecraft:freeze_top_layer', 'placement': <Json>[]},
      'data/minecraft/worldgen/feature/freeze_top_layer.json': <String, dynamic>{'type': 'minecraft:freeze_top_layer'},
    };
    const List<List<String>> features = <List<String>>[<String>['minecraft:freeze_top_layer']];
    ModGround at(double temperature, GroundPlace place, [List<List<String>> steps = features]) =>
        _ground(usual, more: more, temperature: temperature, features: steps, place: place);
    expect(at(0, GroundPlace.land).snow.single['palette'].toString(), contains('minecraft:snow'));
    expect(at(0, GroundPlace.sea).settings['seaLayers'].toString(), contains('minecraft:ice'));
    expect(at(.8, GroundPlace.land).snow, isEmpty);
    expect(at(.8, GroundPlace.sea).settings, isNot(contains('seaLayers')));
    expect(at(0, GroundPlace.land, const <List<String>>[]).snow, isEmpty);
    final ModGround high = at(.25, GroundPlace.land);
    expect(high.snow, isEmpty);
    expect(high.notes.single, contains('97 blocks above the sea'));
  });

  test('a mod that lays its ground by code is unknown', () {
    final ModGround ground = _ground(usual, biome: 'mod:grove');
    expect(ground.state, GroundState.unknown);
    expect(ground.notes, hasLength(1));
    expect(ground.settings, isEmpty);
    // The rules of a server are complete.
    final Json settings = groundPack(usual)['data/minecraft/worldgen/noise_settings/overworld.json']! as Json;
    final GroundLand server = GroundLand('minecraft:overworld', landFiles(groundPack(usual)), settings, complete: true);
    expect(groundOf(server, groundBiome('mod:grove'), GroundPlace.land, folder: 'x').state, GroundState.whole);
  });

  test('what it cannot read is named', () {
    final ModGround ground = _ground(sequence(<Object>[
      const <String, dynamic>{'type': 'b:glitter'},
      when(depth(0), when(above(62), blockRule('minecraft:water'))),
      when(depth(0), blockRule('minecraft:grass_block')),
    ]));
    expect(ground.state, GroundState.partly);
    expect(ground.notes, hasLength(2));
    expect(ground.notes.first, contains('b:glitter'));
    expect(_blocks(_layers(ground).first), <String>['grass_block']);
  });

  test('rules that refer to themselves have an end', () {
    final ModGround ground = _ground('a:all', more: <String, Object>{'data/a/worldgen/material_rule/all.json': sequence(<Object>['a:all'])});
    expect(ground.state, GroundState.unknown);
    expect(ground.notes.single, contains('themselves'));
  });

  test('ground of another rock reaches deeper than its rules', () {
    final Map<String, Object> pack = groundPack(when(depth(0), blockRule('minecraft:grass_block')));
    final Json settings = <String, dynamic>{
      ...pack['data/minecraft/worldgen/noise_settings/overworld.json']! as Json,
      'default_block': 'minecraft:end_stone',
    };
    final ModGround ground = groundOf(GroundLand('a:sky', landFiles(pack), settings, complete: true), groundBiome('a:hills'), GroundPlace.land, folder: 'x');
    expect(_blocks(_layers(ground).last), <String>['end_stone']);
    expect(_layers(ground).last['minHeight'], greaterThan(20));
  });

  test('Lithostitched puts its rules before the others', () {
    final ModGround ground = _ground(
      usual,
      biome: 'b:bog',
      more: <String, Object>{
        'data/b/lithostitched/worldgen_modifier/rules.json': <String, dynamic>{
          'type': 'lithostitched:add_surface_rule',
          'levels': <String>['minecraft:overworld'],
          'surface_rule': <String, dynamic>{'type': 'lithostitched:reference', 'rules': 'b:bog'},
        },
        'data/b/lithostitched/surface_rule/bog.json': when(
          <String, dynamic>{
            'type': 'lithostitched:all_of',
            'conditions': <Object>[<String, dynamic>{'type': 'lithostitched:biome', 'biomes': '#b:wet'}, depth(0)],
          },
          blockRule('b:peat'),
        ),
        'data/b/tags/worldgen/biome/wet.json': <String, dynamic>{'values': <String>['b:bog']},
      },
    );
    expect(ground.state, GroundState.whole);
    expect(_layers(ground).map(_blocks), <List<String>>[
      <String>['peat'],
      <String>['dirt'],
    ]);
  });

  test('rules with many noises are asked one after the other', () {
    final List<String> noises = <String>[for (int i = 0; i < 8; i++) 'a:n$i'];
    final ModGround ground = _ground(
      when(depth(0), sequence(<Object>[
        for (final String noise in noises)
          when(noiseRange(noise, .1, .4), when(above(80 + noises.indexOf(noise) * 10), blockRule('minecraft:${noises.indexOf(noise).isEven ? 'calcite' : 'tuff'}'))),
        blockRule('minecraft:grass_block'),
      ])),
      more: <String, Object>{for (final String noise in noises) 'data/a/worldgen/noise/${noise.substring(2)}.json': const <String, dynamic>{'firstOctave': -5, 'amplitudes': <double>[1]}},
    );
    expect(ground.state, GroundState.whole);
    final Json file = ground.files.values.first;
    final List<Json> functions = (file['functions'] as List<dynamic>).cast<Json>();
    final Iterable<Json> styles = <Json>[for (final Json each in functions) ?each['styleValue'] as Json?];
    expect(styles, hasLength(noises.length));
    // Iris would give noises without a seed the same values.
    expect(<Object?>{for (final Json style in styles) style['seed']}, hasLength(noises.length));
    expect(<Object?>{for (final Json style in styles) style['seed']}, isNot(contains(null)));
    expect('if('.allMatches(file['expression'] as String), hasLength(noises.length));
  });

  test('small patches in a thick layer stand upright', () {
    Json patches(int thick) => when(depth(thick), sequence(<Object>[when(noiseRange('a:patch', 0, endless), blockRule('minecraft:tuff')), blockRule('minecraft:calcite')]));
    expect(_ground(patches(2)).files, isEmpty);
    final ModGround thick = _ground(patches(15));
    final Json layer = _layers(thick).single;
    expect(_blocks(layer), <String>['calcite', 'tuff']);
    expect((layer['style'] as Json)['expression'], 'a/hills/1');
    expect(layer['zoom'], 1);
    expect(thick.files.values.single['expression'], 'noise1(x - y, z + y)');
  });

  test('formulas lie in the folder of the biome', () {
    final ModGround ground = _ground(when(depth(0), sequence(<Object>[
      when(noiseRange('a:patch', 0, endless), when(noiseRange('a:other', 0, endless), blockRule('minecraft:podzol'))),
      blockRule('minecraft:grass_block'),
    ])));
    expect(ground.files.keys, <String>['expressions/a/hills/1.json']);
  });

  test('water and air in the few holes of the ground are no loss, others are', () {
    Json at(Object test, String block) => when(depth(0), when(test, blockRule(block)));
    final ModGround holes = _ground(sequence(<Object>[at(const <String, dynamic>{'type': 'minecraft:hole'}, 'minecraft:lava'), usual]));
    expect(holes.state, GroundState.whole);
    final ModGround pools = _ground(sequence(<Object>[at(noiseRange('a:patch', .5, endless), 'minecraft:water'), usual]));
    expect(pools.state, GroundState.partly);
    expect(pools.notes.single, 'Pools of water in its ground are left out');
    expect(_layers(pools).map(_blocks), _layers(holes).map(_blocks));
  });

  test('bedrock of Paper is no layer either', () {
    final Json flat = <String, dynamic>{
      'type': 'paper:optionally_flat_bedrock_material_condition', 'random_name': 'minecraft:bedrock_floor', 'is_roof': false, //
      'true_at_and_below': <String, dynamic>{'above_bottom': 0}, 'false_at_and_above': <String, dynamic>{'above_bottom': 5},
    };
    final ModGround ground = _ground(sequence(<Object>[when(flat, blockRule('minecraft:bedrock')), usual]));
    expect(ground.state, GroundState.whole);
    expect(ground.settings, _ground(usual).settings);
  });

  test('rock that comes in by chance with the depth is no layer', () {
    final Json deep = when(<String, dynamic>{
      'type': 'minecraft:vertical_gradient',
      'random_name': 'minecraft:deepslate',
      'true_at_and_below': <String, dynamic>{'absolute': 0},
      'false_at_and_above': <String, dynamic>{'absolute': 8},
    }, blockRule('minecraft:deepslate'));
    final ModGround sea = _ground(sequence(<Object>[usual, deep]), place: GroundPlace.sea);
    expect(_layers(sea).expand(_blocks), isNot(contains('deepslate')));
  });

  test('a cave of another rock has it on the floor as deep as Iris paints', () {
    final ModGround cave = _ground(sequence(<Object>[blockRule('minecraft:tuff')]), place: GroundPlace.cave);
    expect(_blocks(_layers(cave).single), <String>['tuff']);
    expect(_layers(cave).single['maxHeight'], 3);
    // Empty layers leave the rock of the pack.
    expect(_layers(_ground(sequence(<Object>[]), place: GroundPlace.cave)), isEmpty);
  });

  test('the ground comes out of a jar and the files of Minecraft', () {
    final Map<String, Uint8List> all = bytesOf(groundPack(usual));
    final Map<String, Uint8List> game = <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in all.entries)
        if (file.key.contains('/noise')) file.key: file.value,
    };
    final Map<String, Uint8List> own = <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in all.entries)
        if (!game.containsKey(file.key)) file.key: file.value,
    };
    ModJar jar(Map<String, Uint8List> data) => ModJar(id: 'a', mods: const <ModContent>[], media: const <String, Uint8List>{}, data: data, archive: Uint8List(0));
    final GroundLand land = groundLandOf(jar(own), VanillaLand(game), 'a:hills')!;
    expect(groundOf(land, groundBiome('a:hills'), GroundPlace.land, folder: 'a/hills').settings, _ground(usual).settings);
    expect(groundLandOf(jar(own), null, 'a:hills'), isNull);
    expect(groundOf(null, groundBiome('a:hills'), GroundPlace.land, folder: 'a/hills').state, GroundState.unknown);
  });

  test('a server holds the settings in the dimension and has more biomes than its list', () {
    final Map<String, Object> pack = groundPack(sequence(<Object>[when(isBiome('mod:grove'), blockRule('mod:moss')), usual]));
    final Json settings = pack.remove('data/minecraft/worldgen/noise_settings/overworld.json')! as Json;
    ((pack['data/minecraft/dimension/overworld.json']! as Json)['generator'] as Json)['settings'] = settings;
    pack['data/minecraft/iris/biome_placement/overworld.json'] = <String, dynamic>{
      'regions': <String, dynamic>{
        'list': <Object>[
          <String, dynamic>{'weight': 1, 'biomes': <Object>[<String, dynamic>{'biome': 'mod:grove', 'parameters': <String, dynamic>{}}]},
        ],
      },
    };
    final GroundLand land = landOf(landFiles(pack), 'mod:grove')!;
    final ModGround ground = groundOf(land, groundBiome('mod:grove'), GroundPlace.land, folder: 'mod/grove');
    expect(land.names('mod:grove'), isTrue);
    expect(_blocks(_layers(ground).first), <String>['moss']);
  });
}
