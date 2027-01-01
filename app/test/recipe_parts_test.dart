import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:test/test.dart';

const Json _stone = <String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'};
const PartPlace _ground = (parent: null, slot: PartSlot.child, index: null);

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  Json doc(Object parts, [Json rest = const <String, dynamic>{}]) => Schemas.copy(<String, dynamic>{
    'materials': <Json>[_stone],
    'parts': parts is List ? parts : <Object>[parts],
    ...rest,
  }) as Json;
  List<Voxel> grown(Json doc, {int seed = 42, int variant = 0, double? decay, Pack? source}) {
    final Recipe recipe = Recipe(doc);
    expect(recipe.issues, isEmpty);
    final Growth growth = Growth(source ?? pack, recipe, seed, variant, decay: decay);
    expect(growth.clipped, isFalse);
    return growth.model().voxels;
  }

  Json stem(num length, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{
    'stem': <String, dynamic>{'length': length, 'radius': .4},
    ...rest,
  };
  int tall(List<Voxel> model) =>
      model.isEmpty ? 0 : model.map((Voxel v) => v.y).reduce(math.max) - model.map((Voxel v) => v.y).reduce(math.min) + 1;

  test('the part kinds are the ones that Iris has', () {
    final Json part = schemas.resolve(schemas.at('procedural', null, <dynamic>['parts', 0]))['properties'] as Json;
    bool shaped(Setting setting) => switch (setting['type']) {
      'object' => RegExp('-(built|part)-part(?!offset)').hasMatch(setting.definition ?? ''),
      'array' => !(setting['items'] as Json)[r'$ref'].toString().endsWith('-proceduralpart'),
      _ => false,
    };
    expect(shapesByName.keys, <String>[
      for (final String key in part.keys)
        if (shaped(schemas.resolve(part[key] as Json))) key,
    ]);
    // Those that place copies are the ones with a part of their own.
    for (final PartShape shape in partShapes) {
      final Setting settings = schemas.resolve(part[shape.id] as Json);
      expect((settings['properties'] as Json?)?.containsKey('part') ?? false, shape.copies, reason: shape.id);
      expect((settings['required'] as List<dynamic>?)?.contains('part') ?? false, shape.needsCopy, reason: shape.id);
    }
  });

  test('every kind can be added, sketched, moved and removed', () {
    final Pack source = pack.write('procedural/pebble.json', doc(stem(2)));
    for (final String kind in shapesByName.keys) {
      final Recipe recipe = Recipe(doc(stem(4)));
      final Json data = Recipe.newPart(kind);
      if (kind == 'object') (data['object'] as Json)['place'] = <String>['procedural/pebble'];
      final String key = recipe.append(recipe.nodes.first, data);
      final Recipe next = Recipe(recipe.doc);
      expect(next.byKey(key).kind, kind);
      expect(next.issues, isEmpty, reason: kind);
      final Growth growth = Growth(source, next, 7, 0);
      expect(growth.model(key).voxels, isNotEmpty, reason: kind);
      expect(growth.clipped, isFalse, reason: kind);
      final String root = next.move(next.byKey(key), _ground).key!;
      expect(root, 'parts.1');
      final Recipe moved = Recipe(next.doc);
      final RecipePart last = moved.byKey(root);
      expect(moved.move(last, moved.neighbor(last, PartStep.up)!).key, 'parts.0');
      final Recipe first = Recipe(moved.doc);
      expect(first.nodes.first.kind, kind);
      first.remove(first.nodes.first);
      expect(Recipe(first.doc).nodes.single.kind, 'stem');
    }
  });

  test('alternatives hold parts, and may be empty', () {
    final Recipe recipe = Recipe(doc(Recipe.newPart('choose')));
    final RecipePart choice = recipe.nodes.first;
    expect(<int?>[for (final RecipePart node in recipe.nodes) node.option], <int?>[null, 0, 1]);
    final String nothing = recipe.append(choice, Recipe.newPart(partGroup), slot: PartSlot.option);
    expect(nothing, 'parts.0.choose.2.part');
    Recipe next = Recipe(recipe.doc);
    expect(next.issues, isEmpty);
    expect(next.byKey(nothing).title, 'Option 3  Group');
    final String copy = next.duplicate(next.byKey('parts.0.choose.0.part'));
    expect(copy, 'parts.0.choose.3.part');
    next = Recipe(next.doc);
    for (int i = 0; i < 3; i++) {
      next.remove(next.byKey('parts.0.choose.0.part'));
      next = Recipe(next.doc);
    }
    final RecipePart last = next.byKey('parts.0.choose.0.part');
    expect(next.removable(last), isFalse);
    expect(() => next.remove(last), throwsStateError);
  });

  test('alternatives are drawn by weight', () {
    Set<int> heights(List<Json> choices) => <int>{
      for (int variant = 0; variant < 24; variant++)
        tall(grown(doc(<String, dynamic>{'choose': choices}), variant: variant)),
    };
    final Json short = <String, dynamic>{'weight': 1, 'part': stem(3)}, long = <String, dynamic>{'weight': 1, 'part': stem(12)};
    expect(heights(<Json>[short, long]), hasLength(2));
    expect(heights(<Json>[short]), hasLength(1));
    expect(heights(<Json>[short, <String, dynamic>{'part': <String, dynamic>{}}]), contains(0));
  });

  test('the part at the tips of a colony can go', () {
    final Recipe recipe = Recipe(doc(Recipe.newPart('colony')));
    final RecipePart tips = recipe.nodes.last;
    expect(tips.isCopy, isTrue);
    expect(recipe.removable(tips), isTrue);
    recipe.remove(tips);
    final Recipe bare = Recipe(recipe.doc);
    expect(bare.nodes, hasLength(1));
    expect(bare.issues, isEmpty);
    expect(bare.append(bare.nodes.single, stem(1), slot: PartSlot.copy), 'parts.0.colony.part');
    final Recipe cluster = Recipe(doc(Recipe.newPart('cluster')));
    expect(cluster.removable(cluster.nodes.last), isFalse);
  });

  test('a part has one shape, or something on it', () {
    List<String> issues(Json part) => Recipe(doc(part)).issues;
    expect(issues(<String, dynamic>{...stem(2), 'box': <String, dynamic>{}}).single, contains('set only one of stem, box'));
    expect(issues(<String, dynamic>{}).single, contains('add a shape or a child'));
    expect(issues(<String, dynamic>{'children': <Json>[stem(2)]}), isEmpty);
    expect(issues(<String, dynamic>{'object': <String, dynamic>{'place': <String>[]}}).single, contains('choose an object'));
    expect(issues(stem(2, <String, dynamic>{'role': 'roof'})).single, contains('unknown role roof'));
    // Built parts paint with roles that need no material.
    expect(issues(<String, dynamic>{'box': <String, dynamic>{}, 'role': 'roof'}), isEmpty);
    expect(issues(<String, dynamic>{'box': <String, dynamic>{}, 'role': 'root'}).single, contains('unknown role root'));
    expect(Recipe(doc(stem(2), <String, dynamic>{'rootRole': 'roof'})).issues.single, contains('Unknown rootRole'));
    expect(Recipe(doc(<String, dynamic>{'box': <String, dynamic>{}}, <String, dynamic>{'rootRole': 'roof'})).issues, isEmpty);
  });

  test('a built part paints with the roles that Iris names', () {
    for (final PartShape shape in partShapes.where((PartShape shape) => shape.built)) {
      final List<Voxel> model = <Voxel>[
        for (int variant = 0; variant < 6; variant++)
          ...grown(doc(Recipe.newPart(shape.id), <String, dynamic>{
            'materials': <Json>[
              _stone,
              for (final BuildRole role in buildRoles) <String, dynamic>{'role': role.id, 'block': 'iris:${role.id}'},
            ],
          }), variant: variant),
      ];
      final Set<String> painted = <String>{for (final Voxel v in model) v.block}..remove('minecraft:stone');
      expect(<String>{for (final String role in shape.roles) 'iris:$role'}, containsAll(painted), reason: shape.id);
      expect(Recipe(doc(Recipe.newPart(shape.id))).builtRoles, shape.roles.toSet(), reason: shape.id);
    }
  });

  test('a role without a material takes the next one that Iris names, or its block', () {
    Set<String> painted(List<String> roles, String role) => <String>{
      for (final Voxel v in grown(<String, dynamic>{
        'materials': <Json>[_stone, for (final String own in roles) <String, dynamic>{'role': own, 'block': 'iris:$own'}],
        'parts': <Json>[
          <String, dynamic>{'blocks': <Json>[<String, dynamic>{'role': role}]},
        ],
      }))
        v.block,
    };
    expect(painted(<String>['wall', 'roof'], 'roof'), <String>{'iris:roof'});
    expect(painted(<String>['wall', 'trim'], 'roof'), <String>{'iris:trim'});
    expect(painted(<String>['wall'], 'shutter'), <String>{'iris:wall'});
    expect(painted(<String>['wall'], 'window'), <String>{'minecraft:glass_pane'});
    expect(painted(<String>['wall', 'window'], 'window'), <String>{'iris:window'});
    expect(painted(<String>['floor'], 'gable'), <String>{'minecraft:stone'});
  });

  test('a setting that is left out is what Iris says it stands for', () {
    final Json part = schemas.resolve(schemas.at('procedural', null, <dynamic>['parts', 0]))['properties'] as Json;
    Map<String, Object> unset(Json settings) => <String, Object>{
      for (final MapEntry<String, dynamic> entry in settings.entries)
        if (schemas.resolve(entry.value as Json).unset case final Object meaning) entry.key: meaning,
    };
    Json as(String setting) => <String, dynamic>{'setting': setting};
    // The sketch has to follow each of these.
    expect(unset(part), <String, Object>{'role': 'parent', 'at': 1, 'joined': 'parent'});
    expect(<String, Map<String, Object>>{
      for (final String kind in shapesByName.keys)
        if (schemas.resolve(part[kind] as Json)['properties'] case final Json settings)
          if (unset(settings) case final Map<String, Object> found when found.isNotEmpty) kind: found,
    }, <String, Map<String, Object>>{
      'stem': <String, Object>{'pitch': 'parent', 'azimuth': 'parent', 'facing': 'outward'},
      'blob': <String, Object>{'height': as('radius'), 'depth': as('height'), 'profile': 'ellipsoid'},
      'branches': <String, Object>{'chance': 'none'},
      'cluster': <String, Object>{'radius': 2, 'facing': 'random', 'rows': 'fitted', 'spacing': 'fitted'},
      'colony': <String, Object>{
        'profile': as('crown'), 'reach': 'none', 'pitch': 'parent', 'azimuth': as('facing'), 'facing': 'outward', //
      },
      'field': <String, Object>{'profile': 'boulder', 'facing': 'outward'},
      'object': <String, Object>{'facing': 'outward'},
      'hand': <String, Object>{
        'into': 'none', 'pair': as('pose'), 'otherPose': as('pose'), 'gap': as('pair'), 'apart': 'fitted', 'bend': as('pose'), //
        'curl': as('pose'), 'spread': as('pose'), 'claws': as('pose'), 'cup': as('pose'), 'wrist': as('pose'), 'tilt': as('pose'), //
        'twist': as('pose'), 'elbow': as('pose'), 'lean': as('pose'), 'buried': as('pose'), 'pitch': 'parent', //
        'azimuth': as('facing'), 'facing': 'outward', 'armRole': 'parent', 'palmRole': 'parent', 'fingerRole': 'parent', //
        'jointRole': 'parent', 'sinewRole': 'parent', 'nailRole': 'parent', 'poolRole': 'none', 'fallRole': 'none', //
      },
      'box': <String, Object>{'walls': 'none'},
      'wall': <String, Object>{'pillars': 'none'},
      'roof': <String, Object>{'width': 'parent', 'depth': 'parent', 'finial': 'fitted'},
      'building': <String, Object>{'wingStoreys': 'random', 'leanSide': 'random'},
    });
    List<Voxel> of(Json part) => grown(doc(stem(6, <String, dynamic>{'children': <Json>[part]})));
    for (final (String kind, Json given, Json written) in <(String, Json, Json)>[
      ('stem', <String, dynamic>{'length': 5}, <String, dynamic>{'pitch': 90, 'taper': 1}),
      ('stem', <String, dynamic>{'length': 7, 'pitch': 40, 'lean': 20, 'facing': 0}, <String, dynamic>{'leanCurve': <String, dynamic>{'shape': 'linear'}}),
      ('blob', <String, dynamic>{'radius': 3}, <String, dynamic>{'height': 3, 'depth': 3}),
      ('blob', <String, dynamic>{'radius': 2, 'height': 4}, <String, dynamic>{'depth': 4}),
      ('cluster', <String, dynamic>{'layout': 'RING', 'facing': 0, 'part': stem(1)}, <String, dynamic>{'radius': 2}),
    ]) {
      final List<Voxel> usual = of(<String, dynamic>{kind: given});
      expect(of(<String, dynamic>{kind: <String, dynamic>{...given, ...written}}), usual, reason: '$kind $written');
      expect(of(<String, dynamic>{kind: given, 'at': 1}), usual, reason: '$kind at');
    }
  });

  test('a param stands for a number in every form of a value', () {
    const Map<String, double> params = <String, double>{'size': 4};
    final Json half = <String, dynamic>{'param': 'size', 'times': .5};
    double value(Object? value, [double t = 0]) => recipeValue(value, t, fallback: -1, params: params);
    expect(value(<String, dynamic>{'param': 'size'}), 4);
    expect(value(<String, dynamic>{'param': 'size', 'times': .5, 'plus': 1}), 3);
    expect(value(<String, dynamic>{'param': 'size', 'times': <num>[1, 3]}), 8);
    expect(value(<Object>[half, 4]), 3);
    expect(value(<String, dynamic>{'min': half, 'max': <String, dynamic>{'param': 'size'}}), 3);
    expect(value(<Object>[<Object>[0, 0], <Object>[1, half]], .5), 1);
    expect(value(<String, dynamic>{'shape': 'linear', 'from': 0, 'to': half}, .5), 1);
    expect(value(<String, dynamic>{'param': 'other'}), -1);
  });

  test('params are rolled once for a variant and pass into the sketch', () {
    final Json size = <String, dynamic>{
      'name': 'size',
      'value': <num>[4, 20],
    };
    final Json twice = <String, dynamic>{
      'name': 'twice',
      'value': <String, dynamic>{'param': 'size', 'times': 2},
    };
    final Json source = doc(<String, dynamic>{
      'stem': <String, dynamic>{'length': <String, dynamic>{'param': 'twice'}, 'radius': .4},
    }, <String, dynamic>{
      'params': <Json>[size, twice],
    });
    final Recipe recipe = Recipe(source);
    expect(recipe.usualParams, <String, double>{'size': 12, 'twice': 24});
    for (int variant = 0; variant < 4; variant++) {
      final Growth growth = Growth(pack, recipe, 5, variant);
      expect(growth.params['twice'], growth.params['size']! * 2);
      expect(tall(growth.model().voxels), closeTo(growth.params['twice']!, 1.5));
    }
    expect(
      Recipe(doc(stem(2), <String, dynamic>{'params': <Json>[twice, size]})).issues.single,
      'twice uses size, which is not listed before it.',
    );
    expect(
      Recipe(doc(<String, dynamic>{'box': <String, dynamic>{'width': <String, dynamic>{'param': 'gone'}}})).issues.single,
      'Unknown param gone',
    );
  });

  test('a renamed param, theme or role changes everywhere', () {
    final Json source = doc(<Json>[
      stem(3, <String, dynamic>{'when': <String, dynamic>{'param': 'size', 'min': 2, 'theme': 'dry'}}),
      <String, dynamic>{
        'cluster': <String, dynamic>{
          'layout': 'SURFACE',
          'on': 'stone',
          'count': <String, dynamic>{'param': 'size', 'times': <Object>[1, <String, dynamic>{'param': 'size'}]},
          'part': stem(1),
        },
      },
    ], <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size'}],
      'themes': <Json>[<String, dynamic>{'name': 'dry', 'materials': <Json>[_stone]}],
      'wear': <String, dynamic>{'keep': <String>['stone']},
    });
    final Recipe recipe = Recipe(source)
      ..renameParam('size', 'width')
      ..renameTheme('dry', 'desert')
      ..renameRole('stone', 'rock');
    expect(jsonEncode(recipe.doc), isNot(contains(RegExp('"(size|dry|stone)"'))));
    expect(Recipe(recipe.doc).issues, isEmpty);
    expect(() => recipe.renameParam('width', ' '), throwsStateError);
  });

  test('a theme replaces materials and opens the parts that ask for it', () {
    Json theme(String name) => <String, dynamic>{
      'name': name,
      'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:$name'}],
    };
    final Json source = doc(<Json>[
      stem(3),
      stem(9, <String, dynamic>{'offset': <String, dynamic>{'x': 4}, 'when': <String, dynamic>{'theme': 'tuff'}}),
    ], <String, dynamic>{
      'themes': <Json>[theme('tuff'), theme('granite')],
    });
    final Map<String, int> heights = <String, int>{
      for (int variant = 0; variant < 12; variant++)
        if (grown(source, variant: variant) case final List<Voxel> model) model.first.block: tall(model),
    };
    expect(heights.keys, unorderedEquals(<String>['minecraft:tuff', 'minecraft:granite']));
    expect(heights['minecraft:tuff']!, greaterThan(heights['minecraft:granite']!));
    (source['parts'] as List<dynamic>).cast<Json>().last['when']['theme'] = 'ice';
    expect(Recipe(source).issues.single, contains('unknown theme ice'));
  });

  test('a theme sets params, and one from outside stands in for those of the recipe', () {
    Json theme(String name, Object? size) => <String, dynamic>{
      'name': name,
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': size}, <String, dynamic>{'name': 'other', 'value': 40}],
      'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:$name'}],
    };
    final Recipe recipe = Recipe(doc(<String, dynamic>{'stem': <String, dynamic>{'length': <String, dynamic>{'param': 'twice'}, 'radius': .4}}, <String, dynamic>{
      'params': <Json>[
        <String, dynamic>{'name': 'size', 'whole': true, 'value': 2},
        <String, dynamic>{'name': 'twice', 'value': <String, dynamic>{'param': 'size', 'times': 2}},
      ],
      'themes': <Json>[theme('tuff', 4.4)],
    }));
    final Growth own = Growth(pack, recipe, 42, 0), given = Growth(pack, recipe, 42, 0, theme: theme('granite', 8));
    expect(own.params, <String, double>{'size': 4, 'twice': 8});
    expect(given.params, <String, double>{'size': 8, 'twice': 16});
    expect(own.model().voxels.first.block, 'minecraft:tuff');
    expect(given.model().voxels.first.block, 'minecraft:granite');
    expect(tall(given.model().voxels), greaterThan(tall(own.model().voxels)));
  });

  test('a part grows by its chance and while its param is in range', () {
    int height(Json rest, [int variant = 0]) => tall(grown(doc(<Json>[stem(2), stem(9, rest)], <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': 5}],
    }), variant: variant));
    expect(height(<String, dynamic>{'chance': 0}), lessThan(5));
    expect(height(<String, dynamic>{'chance': 1}), greaterThan(8));
    expect(<bool>{for (int i = 0; i < 20; i++) height(<String, dynamic>{'chance': .5}, i) > 5}, hasLength(2));
    Json when(num? min, num? max) => <String, dynamic>{
      'when': <String, dynamic>{'param': 'size', 'min': ?min, 'max': ?max},
    };
    expect(height(when(5, null)), greaterThan(8));
    expect(height(when(null, 5)), greaterThan(8));
    expect(height(when(6, null)), lessThan(5));
    expect(height(when(null, 4)), lessThan(5));
    Json ruin(num decay) => doc(<Json>[
      stem(2),
      stem(9, <String, dynamic>{'when': <String, dynamic>{'decay': <String, dynamic>{'from': .3}}}),
    ], <String, dynamic>{
      'wear': <String, dynamic>{'decay': decay, 'keep': <String>['stone'], 'rubble': 0},
    });
    expect(tall(grown(ruin(.2))), lessThan(5));
    expect(tall(grown(ruin(.4))), greaterThan(8));
    expect(tall(grown(ruin(.2), decay: .4)), greaterThan(8));
  });

  test('a whole param has no fraction', () {
    final Json recipe = doc(stem(1), <String, dynamic>{
      'params': <Json>[
        <String, dynamic>{'name': 'size', 'value': <num>[2, 9], 'whole': true},
        <String, dynamic>{'name': 'half', 'value': <String, dynamic>{'param': 'size', 'times': .5}},
      ],
    });
    final Set<double> sizes = <double>{};
    for (int seed = 0; seed < 40; seed++) {
      final Map<String, double> rolled = Recipe(recipe).rollParams(math.Random(seed));
      expect(rolled['half'], rolled['size']! / 2);
      sizes.add(rolled['size']!);
    }
    expect(sizes, <double>{for (int size = 2; size <= 9; size++) size.toDouble()});
  });

  test('a whole param rolls every number as often and takes its middle otherwise', () {
    Map<double, int> rolled(Object value, [int times = 6000]) {
      final Recipe recipe = Recipe(doc(stem(1), <String, dynamic>{
        'params': <Json>[
          <String, dynamic>{'name': 'base', 'value': 3},
          <String, dynamic>{'name': 'size', 'value': value, 'whole': true},
        ],
      }));
      final math.Random random = math.Random(4);
      final Map<double, int> counts = <double, int>{};
      for (int i = 0; i < times; i++) {
        final double size = recipe.rollParams(random)['size']!;
        counts[size] = (counts[size] ?? 0) + 1;
      }
      return counts;
    }

    double usual(Object value) => Recipe(doc(stem(1), <String, dynamic>{
      'params': <Json>[
        <String, dynamic>{'name': 'base', 'value': 3},
        <String, dynamic>{'name': 'size', 'value': value, 'whole': true},
      ],
    })).usualParams['size']!;

    for (final Object value in <Object>[
      <num>[4, 6],
      <num>[6, 4],
      <num>[3.4, 6.2],
      <String, dynamic>{'min': 4, 'max': 6},
      <String, dynamic>{'param': 'base', 'plus': <num>[1, 3]},
      <String, dynamic>{'param': 'base', 'times': <num>[1.2, 2.1]},
    ]) {
      final Map<double, int> counts = rolled(value);
      expect(counts.keys.toSet(), <double>{4, 5, 6}, reason: '$value');
      expect(counts.values, everyElement(closeTo(2000, 160)), reason: '$value');
      expect(usual(value), 5, reason: '$value');
    }
    expect(usual(<num>[5, 8]), 7);
    expect(rolled(<num>[2.2, 2.7], 20).keys, <double>[3]);
    expect(rolled(4.5, 5).keys, <double>[5]);
    expect(rolled(<String, dynamic>{'param': 'base', 'times': .5}, 5).keys, <double>[2]);
    expect(rolled(-2.5, 5).keys, <double>[-2]);
    // Iris reads a curve at the roll.
    final Object curve = <List<num>>[<num>[0, 1], <num>[1, 3]];
    expect(rolled(curve).keys.toSet(), <double>{1, 2, 3});
    expect(usual(curve), 2);
  });

  test('a decoration can wait for a theme and take its material', () {
    Set<String> vines(String theme, Json decoration) => <String>{
      for (final Voxel v in grown(doc(stem(5), <String, dynamic>{
        'themes': <Json>[
          <String, dynamic>{
            'name': theme,
            'materials': <Json>[
              _stone,
              if (theme == 'lush') <String, dynamic>{'role': 'climbers', 'block': 'minecraft:glow_lichen'},
            ],
          },
        ],
        'decorations': <Json>[
          <String, dynamic>{'at': 'SIDE', 'chance': 1, 'block': 'minecraft:vine', ...decoration},
        ],
      })))
        if (v.block != 'minecraft:stone') v.block.split('[').first,
    };
    const Json taking = <String, dynamic>{'takes': 'climbers'};
    expect(vines('lush', taking), <String>{'minecraft:glow_lichen'});
    expect(vines('bare', taking), <String>{'minecraft:vine'});
    const Json lushOnly = <String, dynamic>{'when': <String, dynamic>{'theme': 'lush'}};
    expect(vines('lush', lushOnly), <String>{'minecraft:vine'});
    expect(vines('bare', lushOnly), isEmpty);
  });

  test('a field can be undercut and cracked', () {
    List<Voxel> rock(Json more) =>
        grown(doc(<String, dynamic>{'field': <String, dynamic>{'radius': 7, 'height': 10, ...more}}));
    int foot(List<Voxel> model) => model.where((Voxel v) => v.y == model.map((Voxel v) => v.y).reduce(math.min)).length;
    final List<Voxel> whole = rock(const <String, dynamic>{});
    final List<Voxel> cut = rock(const <String, dynamic>{'undercut': 1});
    expect(foot(cut), inExclusiveRange(0, foot(whole)));
    expect(cut.where((Voxel v) => v.y > 6), whole.where((Voxel v) => v.y > 6));
    expect(rock(const <String, dynamic>{'cracks': 3}).length, inExclusiveRange(whole.length ~/ 2, whole.length));
  });

  test('a part takes its params along to another recipe', () {
    final Json size = <String, dynamic>{'name': 'size', 'value': 6};
    final Json column = <String, dynamic>{
      'stem': <String, dynamic>{'length': <String, dynamic>{'param': 'size'}, 'radius': .4},
    };
    final Recipe from = Recipe(doc(column, <String, dynamic>{'params': <Json>[size, <String, dynamic>{'name': 'spare'}]}));
    final Json template = from.template(from.nodes.first);
    expect((template['params'] as List<dynamic>).single, size);
    final Recipe same = Recipe(doc(stem(2), <String, dynamic>{'params': <Json>[size]}))..graft(null, template);
    expect(same.params, hasLength(1));
    final Recipe other = Recipe(doc(stem(2), <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': 2}],
    }))..graft(null, template);
    expect(<Object?>[for (final Json param in other.params) param['name']], <String>['size', 'size-2']);
    expect(Recipe(other.doc).issues, isEmpty);
    expect(tall(Growth(pack, Recipe(other.doc), 1, 0).model('parts.1').voxels), 6);
  });

  test('single blocks stand around their spot, turned with the part', () {
    Json lamp(int turn) => doc(<String, dynamic>{
      'role': 'stone',
      'turn': turn,
      'blocks': <Json>[
        const <String, dynamic>{},
        <String, dynamic>{'right': 2, 'up': 1, 'fixture': <String, dynamic>{'block': 'minecraft:lantern'}},
        <String, dynamic>{'out': 3, 'role': 'furniture'},
      ],
    }, <String, dynamic>{
      'materials': <Json>[_stone, <String, dynamic>{'role': 'furniture', 'block': 'minecraft:oak_planks'}],
    });
    expect(grown(lamp(0)).toSet(), <Voxel>{
      (x: 0, y: 0, z: 0, block: 'minecraft:stone'),
      (x: 2, y: 1, z: 0, block: 'minecraft:lantern'),
      (x: 0, y: 0, z: 3, block: 'minecraft:oak_planks'),
    });
    expect(grown(lamp(90)).toSet(), <Voxel>{
      (x: 0, y: 0, z: 0, block: 'minecraft:stone'),
      (x: 0, y: 1, z: 2, block: 'minecraft:lantern'),
      (x: -3, y: 0, z: 0, block: 'minecraft:oak_planks'),
    });
  });

  test('a turned roof still covers what it is on', () {
    final List<Voxel> model = grown(doc(<String, dynamic>{
      'box': <String, dynamic>{'width': 9, 'height': 1, 'depth': 5},
      'children': <Json>[
        <String, dynamic>{
          'turn': 90,
          'roof': <String, dynamic>{'shape': 'FLAT', 'parapet': 0},
        },
      ],
    }, <String, dynamic>{
      'materials': <Json>[_stone, <String, dynamic>{'role': 'trim', 'block': 'minecraft:oak_planks'}],
    }));
    Set<(int, int)> plan(bool top) => <(int, int)>{
      for (final Voxel v in model)
        if ((v.block != 'minecraft:stone') == top) (v.x, v.z),
    };
    expect(plan(true), plan(false));
  });

  test('a part can be only a named spot', () {
    final Recipe recipe = Recipe(doc(<Json>[stem(2), <String, dynamic>{'anchor': 'entrance'}]));
    expect(recipe.issues, isEmpty);
    expect(recipe.nodes.last.title, '2  entrance');
  });

  test('a material can take that of another role from the theme', () {
    Set<String> tower(Json material) => <String>{
      for (final Voxel v in grown(doc(stem(3), <String, dynamic>{
        'materials': <Json>[<String, dynamic>{..._stone, ...material}],
        'themes': <Json>[
          <String, dynamic>{
            'materials': <Json>[
              <String, dynamic>{'role': 'stone', 'block': 'minecraft:oak_log'},
              <String, dynamic>{'role': 'masonry', 'block': 'minecraft:bricks'},
            ],
          },
        ],
      })))
        v.block,
    };
    expect(tower(const <String, dynamic>{}), <String>{'minecraft:oak_log'});
    expect(tower(const <String, dynamic>{'takes': 'masonry'}), <String>{'minecraft:bricks'});
    expect(tower(const <String, dynamic>{'takes': 'other'}), <String>{'minecraft:stone'});
  });

  test('a building has the size, floors and roof that its settings say', () {
    List<Voxel> building(Json settings) => grown(doc(<String, dynamic>{'building': settings}, <String, dynamic>{
      'materials': <Json>[
        for (final String role in <String>['wall', 'roof']) <String, dynamic>{'role': role, 'block': 'minecraft:$role'},
      ],
    }));
    final List<Voxel> small = building(<String, dynamic>{'width': 9, 'depth': 7});
    expect(small.map((Voxel v) => v.x).toSet(), hasLength(9));
    expect(small.map((Voxel v) => v.z).toSet(), hasLength(7));
    final List<Voxel> flat = building(<String, dynamic>{
      'width': 9,
      'depth': 9,
      'storeys': 3,
      'storeyHeight': 5,
      'roofs': <Json>[<String, dynamic>{'shape': 'FLAT', 'parapet': 0}],
    });
    expect(<int>{for (final Voxel v in flat) if (v.x == 0 && v.z == 0) v.y}, <int>{0, 5, 10, 15});
  });

  test('a building only draws the roofs whose condition holds', () {
    final Json recipe = doc(<String, dynamic>{
      'building': <String, dynamic>{
        'width': 9,
        'depth': 9,
        'storeys': 1,
        'storeyHeight': 4,
        'roofs': <Json>[
          <String, dynamic>{'shape': 'HIP', 'pitch': 1, 'when': <String, dynamic>{'param': 'flat', 'max': 0}},
          <String, dynamic>{'shape': 'FLAT', 'parapet': 0, 'when': <String, dynamic>{'param': 'flat', 'min': 1}},
        ],
      },
    }, <String, dynamic>{
      'materials': <Json>[
        for (final String role in <String>['wall', 'roof']) <String, dynamic>{'role': role, 'block': 'minecraft:$role'},
      ],
    });
    for (final (int flat, bool level) in <(int, bool)>[(0, false), (1, true)]) {
      recipe['params'] = <Json>[<String, dynamic>{'name': 'flat', 'value': flat}];
      for (int seed = 0; seed < 6; seed++) {
        final Set<int> heights = grown(recipe, seed: seed).where((Voxel v) => v.block.endsWith('roof')).map((Voxel v) => v.y).toSet();
        // The deck of a flat roof is trim.
        expect(heights.isEmpty, level, reason: 'flat $flat, seed $seed');
      }
    }
  });

  test('a roof without a size covers the part it is on', () {
    final Json box = <String, dynamic>{
      'box': <String, dynamic>{'width': 7, 'depth': 9, 'height': 3},
      'children': <Json>[
        <String, dynamic>{'roof': <String, dynamic>{'shape': 'FLAT', 'parapet': 0}},
      ],
    };
    final Growth growth = Growth(pack, Recipe(doc(box)), 1, 0);
    final List<Voxel> roof = growth.model('parts.0.children.0').voxels;
    expect(roof, hasLength(63));
    expect(roof.map((Voxel v) => v.y).toSet(), <int>{3});
  });

  test('a field with a height below zero hangs from its spot', () {
    int middle(num height) => grown(doc(<String, dynamic>{'field': <String, dynamic>{'height': height, 'erosion': 0}}))
        .map((Voxel v) => v.y)
        .reduce((int a, int b) => a.abs() > b.abs() ? a : b);
    expect(middle(9), 8);
    expect(middle(-9), -8);
  });

  test('a direction written on a block turns with the part and with the block', () {
    List<String> blocks(int turn, Json block) => <String>[
      for (final Voxel voxel in grown(doc(<String, dynamic>{'turn': turn, 'blocks': <Json>[block]}))) voxel.block,
    ];
    Json fixture(String block, [int turn = 0]) => <String, dynamic>{
      'turn': turn,
      'fixture': <String, dynamic>{'block': 'minecraft:$block'},
    };
    expect(blocks(90, fixture('chest[facing=south]')), <String>['minecraft:chest[facing=west]']);
    expect(blocks(90, fixture('chest[facing=south]', 180)), <String>['minecraft:chest[facing=east]']);
    expect(blocks(90, fixture('oak_log[axis=x]')), <String>['minecraft:oak_log[axis=z]']);
    expect(blocks(90, fixture('hopper[facing=down]')), <String>['minecraft:hopper[facing=down]']);
    expect(blocks(90, fixture('oak_sign[rotation=14]')), <String>['minecraft:oak_sign[rotation=2]']);
    expect(blocks(90, fixture('rail[shape=east_west]')), <String>['minecraft:rail[shape=north_south]']);
    expect(blocks(90, fixture('rail[shape=south_east]')), <String>['minecraft:rail[shape=south_west]']);
    expect(blocks(90, fixture('oak_fence[east=true,north=false]')), <String>['minecraft:oak_fence[south=true,east=false]']);
  });

  test('a block without a direction of its own looks to the front, and stairs and beds have their back there', () {
    Set<Voxel> blocks(int turn, Json block) =>
        grown(doc(<String, dynamic>{'turn': turn, 'blocks': <Json>[block]})).toSet();
    Json fixture(String block, [int turn = 0]) => <String, dynamic>{
      'turn': turn,
      'fixture': <String, dynamic>{'block': 'minecraft:$block'},
    };
    Voxel at(int x, int z, String block) => (x: x, y: 0, z: z, block: 'minecraft:$block');
    expect(blocks(0, fixture('chest')), <Voxel>{at(0, 0, 'chest[facing=south]')});
    expect(blocks(90, fixture('chest')), <Voxel>{at(0, 0, 'chest[facing=west]')});
    expect(blocks(0, fixture('wall_torch', 90)), <Voxel>{at(0, 0, 'wall_torch[facing=west]')});
    expect(blocks(0, fixture('oak_stairs')), <Voxel>{at(0, 0, 'oak_stairs[facing=north]')});
    expect(blocks(0, fixture('crafting_table')), <Voxel>{at(0, 0, 'crafting_table')});
    expect(blocks(0, fixture('red_bed')), <Voxel>{
      at(0, 0, 'red_bed[facing=north,part=head]'), at(0, 1, 'red_bed[facing=north,part=foot]'), //
    });
    expect(blocks(0, fixture('red_bed', 90)), <Voxel>{
      at(0, 0, 'red_bed[facing=east,part=head]'), at(-1, 0, 'red_bed[facing=east,part=foot]'), //
    });
  });

  test('a drawing stands centered, its characters turn blocks and clear what was there', () {
    Json drawing(List<Json> legend, List<Json> layers, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{
      'drawing': <String, dynamic>{'legend': legend, 'layers': layers},
      ...rest,
    };
    Json symbol(String symbol, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{'symbol': symbol, ...rest};
    Json layer(List<String> rows, [Json rest = const <String, dynamic>{}]) => <String, dynamic>{'rows': rows, ...rest};
    Voxel at(int x, int y, int z, String block) => (x: x, y: y, z: z, block: 'minecraft:$block');

    final Json stairs = symbol('^>v<', <String, dynamic>{'fixture': <String, dynamic>{'block': 'minecraft:oak_stairs'}});
    final List<Json> legend = <Json>[symbol('#'), stairs];
    final List<Json> layers = <Json>[
      layer(<String>['# ^', '  >']),
      layer(<String>['#'], <String, dynamic>{'height': 2, 'right': 1, 'out': 1}),
    ];
    expect(grown(doc(drawing(legend, layers))).toSet(), <Voxel>{
      at(-1, 0, -1, 'stone'),
      at(1, 0, -1, 'oak_stairs[facing=north]'),
      at(1, 0, 0, 'oak_stairs[facing=east]'),
      at(0, 1, 0, 'stone'),
      at(0, 2, 0, 'stone'),
    });
    expect(
      grown(doc(drawing(legend, <Json>[layer(<String>['^'])], const <String, dynamic>{'turn': 90}))).single.block,
      'minecraft:oak_stairs[facing=east]',
    );

    final Json bed = symbol('b', <String, dynamic>{'fixture': <String, dynamic>{'block': 'minecraft:red_bed'}});
    final List<Object> room = <Object>[
      <String, dynamic>{
        'box': <String, dynamic>{'width': 3, 'height': 1, 'depth': 3},
      },
      drawing(<Json>[symbol('.', <String, dynamic>{'clear': true}), bed], <Json>[
        layer(<String>['', ' b', ' .']),
      ]),
    ];
    final Set<Voxel> furnished = grown(doc(room)).toSet();
    expect(furnished, hasLength(9));
    expect(furnished, containsAll(<Voxel>[
      at(0, 0, 0, 'red_bed[facing=north,part=head]'), at(0, 0, 1, 'red_bed[facing=north,part=foot]'), //
    ]));
  });

  test('a drawing can come from a file that several parts share', () {
    final Pack source = pack.write('snippet/procedural-drawing/post.json', <String, dynamic>{
      'legend': <Json>[<String, dynamic>{'symbol': '#'}],
      'layers': <Json>[<String, dynamic>{'height': 3, 'rows': <String>['#']}],
    });
    final List<Voxel> model = grown(doc(<Json>[
      <String, dynamic>{'drawing': 'snippet/procedural-drawing/post'},
      <String, dynamic>{'drawing': 'snippet/procedural-drawing/post', 'offset': <String, dynamic>{'x': 4}},
    ]), source: source);
    expect(<(int, int)>[for (final Voxel voxel in model) (voxel.x, voxel.y)], unorderedEquals(<(int, int)>[
      (0, 0), (0, 1), (0, 2), (4, 0), (4, 1), (4, 2), //
    ]));
    expect(snippetSample(source, 'snippet/procedural-drawing/post.json', 0)!.voxels, hasLength(3));
  });

  test('a mirrored part swaps left and right before it is turned', () {
    final Json lamp = doc(<String, dynamic>{
      'mirror': true,
      'blocks': <Json>[
        const <String, dynamic>{},
        <String, dynamic>{'right': 2, 'fixture': <String, dynamic>{'block': 'minecraft:red_bed'}, 'turn': 90},
        <String, dynamic>{'right': 3, 'form': 'STAIRS', 'turn': 270},
      ],
    }, <String, dynamic>{
      'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:oak_planks'}],
    });
    Voxel at(int x, int z, String block) => (x: x, y: 0, z: z, block: 'minecraft:$block');
    expect(grown(lamp).toSet(), <Voxel>{
      at(0, 0, 'oak_planks'),
      at(-2, 0, 'red_bed[facing=west,part=head]'),
      at(-1, 0, 'red_bed[facing=west,part=foot]'),
      at(-3, 0, 'oak_stairs[facing=east]'),
    });
    // An even width has no middle column, and stays on its plot.
    final Json drawing = <String, dynamic>{
      'legend': <Json>[<String, dynamic>{'symbol': '#'}],
      'layers': <Json>[
        <String, dynamic>{'rows': <String>['##  ', '#']},
      ],
    };
    Set<(int, int)> spots(Json rest) => <(int, int)>{
      for (final Voxel voxel in grown(doc(<String, dynamic>{'drawing': drawing, ...rest}))) (voxel.x, voxel.z),
    };
    expect(spots(const <String, dynamic>{}), <(int, int)>{(-2, -1), (-1, -1), (-2, 0)});
    expect(spots(const <String, dynamic>{'mirror': true}), <(int, int)>{(1, -1), (0, -1), (1, 0)});
    expect(spots(const <String, dynamic>{'mirror': true, 'turn': 90}), <(int, int)>{(1, 1), (1, 0), (0, 1)});
  });

  test('a turned building turns its doors and stairs', () {
    List<String> doors(Json rest) => <String>[
      for (final Voxel voxel in grown(doc(<String, dynamic>{
        ...Recipe.newPart('building'),
        ...rest,
      }, <String, dynamic>{
        'materials': <Json>[_stone, <String, dynamic>{'role': 'door', 'block': 'minecraft:oak_planks'}],
      })))
        if (voxel.block.contains('_door')) voxel.block,
    ];
    expect(doors(const <String, dynamic>{}), everyElement(contains('facing=south')));
    expect(doors(const <String, dynamic>{'turn': 90}), allOf(isNotEmpty, everyElement(contains('facing=west'))));
  });

  test('a block cut from a role takes the shape that its form names', () {
    String cut(String block, Json settings) => grown(doc(<String, dynamic>{
      'blocks': <Json>[settings],
    }, <String, dynamic>{
      'materials': <Json>[<String, dynamic>{'role': 'wood', 'block': 'minecraft:$block'}],
    })).single.block.replaceFirst('minecraft:', '');
    expect(cut('oak_planks', <String, dynamic>{'form': 'STAIRS'}), 'oak_stairs[facing=north]');
    expect(cut('oak_planks', <String, dynamic>{'form': 'STAIRS', 'turn': 180, 'upper': true}), 'oak_stairs[facing=south,half=top]');
    expect(cut('stripped_spruce_log', <String, dynamic>{'form': 'SLAB', 'upper': true}), 'spruce_slab[type=top]');
    expect(cut('cracked_stone_bricks', <String, dynamic>{'form': 'WALL'}), 'stone_brick_wall');
    expect(cut('oak_planks', <String, dynamic>{'form': 'WALL'}), 'oak_fence');
    expect(cut('cobblestone', <String, dynamic>{'form': 'FENCE'}), 'cobblestone_wall');
    expect(cut('oak_planks', <String, dynamic>{'form': 'PRESSURE_PLATE'}), 'oak_pressure_plate');
    expect(cut('oak_planks', <String, dynamic>{'form': 'TRAPDOOR'}), 'oak_trapdoor[facing=south]');
    expect(cut('light_blue_wool', <String, dynamic>{'form': 'CARPET'}), 'light_blue_carpet');
    expect(cut('oak_planks', <String, dynamic>{'form': 'CARPET'}), 'oak_slab');
    expect(cut('blue_terracotta', <String, dynamic>{'form': 'CARPET'}), 'blue_terracotta');
    // Terracotta has no stairs.
    expect(cut('white_terracotta', <String, dynamic>{'form': 'STAIRS'}), 'white_terracotta');
    expect(cut('oak_planks', <String, dynamic>{'form': 'FULL'}), 'oak_planks');
  });

  test('an embedded object is mirrored in about half of its places', () {
    final Pack source = pack.write('procedural/seat.json', doc(<String, dynamic>{
      'blocks': <Json>[
        <String, dynamic>{'fixture': <String, dynamic>{'block': 'minecraft:oak_stairs[facing=east,shape=outer_left]'}},
        <String, dynamic>{'right': 2},
      ],
    }));
    Set<String> built(Json rest) => <String>{
      for (int seed = 0; seed < 20; seed++)
        (grown(doc(<String, dynamic>{
          'object': <String, dynamic>{'place': <String>['procedural/seat'], ...rest},
        }), source: source, seed: seed).map((Voxel v) => '${v.x} ${v.block}').toList()..sort()).join(', '),
    };
    const String plain = '0 minecraft:oak_stairs[facing=east,shape=outer_left], 2 minecraft:stone';
    expect(built(const <String, dynamic>{}), <String>{plain});
    expect(built(const <String, dynamic>{'mirror': 'RANDOM'}), <String>{
      plain, '-2 minecraft:stone, 0 minecraft:oak_stairs[facing=west,shape=outer_right]', //
    });
  });

  test('an embedded object keeps its blocks and cannot hold itself', () {
    Pack source = pack.write('procedural/pebble.json', doc(stem(2), <String, dynamic>{
      'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:tuff'}],
      'variants': 1,
    }));
    final Json host = doc(<Json>[
      stem(5),
      <String, dynamic>{
        'offset': <String, dynamic>{'x': 5},
        'object': <String, dynamic>{'place': <String>['procedural/pebble']},
      },
    ]);
    expect(grown(host, source: source).map((Voxel v) => v.block).toSet(), <String>{'minecraft:stone', 'minecraft:tuff'});
    source = source.write('procedural/pebble.json', doc(<Json>[
      stem(2),
      <String, dynamic>{'object': <String, dynamic>{'place': <String>['procedural/pebble']}},
    ]));
    expect(Growth(source, Recipe(source.read('procedural/pebble.json')), 1, 0).clipped, isFalse);
  });

  /// Grows each recipe that Iris baked for the comparison.
  void growAsInIris(String name, {required int least}) {
    final List<Object?> baked = jsonDecode(File('../build/iris/golden/$name.json').readAsStringSync()) as List<Object?>;
    expect(baked, hasLength(greaterThan(least)));
    // Iris also writes the states that a block starts with, such as facing north. Leaves of a recipe never wither.
    final Json usual = (jsonDecode(File('../build/iris/registries.json').readAsStringSync()) as Json)['default_state'] as Json;
    String plain(String block) {
      final String id = block.split('[').first;
      final Map<String, dynamic> states = <String, dynamic>{...?usual[id] as Json?, ...inlineStates(block)}..remove('persistent');
      return '$id ${(<String>[for (final MapEntry<String, dynamic> state in states.entries) '${state.key}=${state.value}']..sort()).join(' ')}';
    }

    Set<String> placed(Iterable<(int, int, int, String)> blocks) {
      int least(int Function((int, int, int, String)) axis) => blocks.map(axis).reduce(math.min);
      final int x = least((b) => b.$1), y = least((b) => b.$2), z = least((b) => b.$3);
      return <String>{for (final b in blocks) '${b.$1 - x} ${b.$2 - y} ${b.$3 - z} ${plain(b.$4)}'};
    }

    for (final (int index, Object? entry) in baked.indexed) {
      final Json object = entry! as Json;
      final Json recipe = object['recipe'] as Json;
      expect(
        placed(grown(recipe).map((Voxel v) => (v.x, v.y, v.z, v.block))),
        placed((object['blocks'] as List<Object?>).cast<List<Object?>>().map(
          (List<Object?> b) => (b[0]! as int, b[1]! as int, b[2]! as int, b[3]! as String),
        )),
        reason: '$name $index ${jsonEncode(recipe['parts'])} ${recipe['decorations'] ?? ''}',
      );
    }
  }

  test('decorations stand and hang as Iris places them', () => growAsInIris('strands', least: 50));

  test('blocks that meet at an edge or corner are joined as in Iris', () => growAsInIris('joined', least: 50));

  test('hands stand, hold and meet as in Iris', () => growAsInIris('hands', least: 30));

  test('a decoration has no more blocks than its most', () {
    final Json post = doc(<String, dynamic>{'box': <String, dynamic>{'width': 1, 'depth': 1, 'height': 6}}, <String, dynamic>{
      'decorations': <Json>[<String, dynamic>{'chance': 1, 'max': 3}],
    });
    expect(grown(post).where((Voxel v) => v.block.startsWith('minecraft:vine')), hasLength(3));
  });

  test('decay leaves nothing in the air, not even what it keeps', () {
    final Json tower = doc(<Json>[
      <String, dynamic>{'box': <String, dynamic>{'width': 7, 'depth': 7, 'height': 12, 'walls': 1}},
      <String, dynamic>{
        'role': 'lamp',
        'offset': <String, dynamic>{'y': 11},
        'box': <String, dynamic>{'width': 5, 'depth': 5, 'height': 1},
      },
    ], <String, dynamic>{
      'materials': <Json>[_stone, <String, dynamic>{'role': 'lamp', 'block': 'minecraft:glowstone'}],
      'wear': <String, dynamic>{'keep': <String>['lamp'], 'rubble': 0},
    });
    int lamps(double decay) => grown(tower, decay: decay).where((Voxel v) => v.block == 'minecraft:glowstone').length;
    expect(lamps(0), 25);
    expect(lamps(.9), 0);
  });

  test('decay wears a model down from the top and spares what it keeps', () {
    final Json tower = doc(<String, dynamic>{'box': <String, dynamic>{'width': 6, 'depth': 6, 'height': 12}});
    final List<int> left = <int>[
      for (final double decay in <double>[0, .3, .6, .9]) grown(tower, decay: decay).length,
    ];
    expect(left, orderedEquals(List<int>.of(left)..sort((int a, int b) => b - a)));
    expect(left.toSet(), hasLength(4));
    expect(grown(<String, dynamic>{...tower, 'wear': <String, dynamic>{'decay': 0}}), hasLength(left.first));
    expect(
      grown(<String, dynamic>{...tower, 'wear': <String, dynamic>{'decay': .6, 'keep': <String>['stone']}}),
      hasLength(left.first),
    );
    // The slider stands in for the decay of the recipe.
    expect(
      grown(<String, dynamic>{...tower, 'wear': <String, dynamic>{'decay': .9}}, decay: 0),
      hasLength(left.first),
    );
  });

  test('a mutation scales a param and keeps its name', () {
    final Recipe recipe = Recipe(doc(<String, dynamic>{
      'stem': <String, dynamic>{
        'length': <String, dynamic>{'param': 'size', 'plus': 2},
      },
    }, <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': 5}],
    }))..vary(schemas, 3, <String>{});
    final Json length = recipe.nodes.first.shape['length'] as Json;
    expect(length['param'], 'size');
    expect(length['times'], isNot(1));
    expect(length['plus'], isNot(2));
  });

  test('a mutation changes the amounts of any part, within what Iris takes', () {
    final Json house = doc(<String, dynamic>{
      'offset': <String, dynamic>{'x': 10, 'z': 20},
      'building': <String, dynamic>{
        'width': 21,
        'wingStoreys': 3,
        'windows': <Json>[<String, dynamic>{'width': 2, 'shape': 'ARCHED'}],
      },
      'children': <Json>[
        <String, dynamic>{
          'field': <String, dynamic>{'radius': 9, 'erosion': .95, 'ledges': <num>[.1, .9]},
        },
      ],
    });
    expect(Recipe(house).amounts(schemas), <String>{'offset', 'width', 'wingStoreys', 'windows', 'radius', 'erosion', 'ledges'});
    for (int seed = 0; seed < 20; seed++) {
      final Recipe recipe = Recipe(Schemas.copy(house) as Json)..vary(schemas, seed, <String>{'windows', 'radius'});
      final Json building = recipe.nodes.first.shape, field = recipe.nodes.last.shape;
      expect(recipe.nodes.first.data['offset'], isNot(<String, dynamic>{'x': 10, 'z': 20}));
      expect(building['width'], isNot(21));
      expect(building['wingStoreys'], isNot(3));
      expect(building['windows'], <Json>[<String, dynamic>{'width': 2, 'shape': 'ARCHED'}]);
      expect(field['radius'], 9);
      expect(field['erosion'], allOf(isNot(.95), inInclusiveRange(0, 1)));
      expect(field['ledges'], everyElement(inInclusiveRange(0, 1)));
    }
  });

  group('parts from snippet files', () {
    const String folder = 'snippet/procedural-part';
    final Pack source = pack
        .write('$folder/post.json', stem(4))
        .write('$folder/trees/posts.json', <Json>[stem(3), stem(6), stem(9)])
        .write('$folder/loop.json', stem(2, <String, dynamic>{'children': <String>['snippet/loop']}))
        .write('snippet/procedural-theme/red.json', <String, dynamic>{
          'name': 'red',
          'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:red_wool'}],
        });

    test('a list can name one or several parts, by the short name too', () {
      List<Voxel> of(Object part) => grown(doc(part), source: source);
      final List<Voxel> post = grown(doc(stem(4)));
      expect(of('$folder/post'), post);
      expect(of('snippet/post'), post);
      expect(tall(of('snippet/trees/posts')), tall(grown(doc(stem(9)))));
      expect(of('snippet/none'), isEmpty);
      expect(
        of(stem(4, <String, dynamic>{'children': <String>['snippet/trees/posts']})),
        of(stem(4, <String, dynamic>{'children': <Json>[stem(3), stem(6), stem(9)]})),
      );
      expect(of(<String, dynamic>{'choose': <Json>[<String, dynamic>{'part': 'snippet/post'}]}), post);
      // A place for one part does not take a file with several.
      expect(of(<String, dynamic>{'choose': <Json>[<String, dynamic>{'part': 'snippet/trees/posts'}]}), isEmpty);
      final Json copies = <String, dynamic>{'count': 3, 'layout': 'LINE', 'facing': 0, 'part': 'snippet/post'};
      expect(of(<String, dynamic>{'cluster': copies}).length, 3 * post.length);
      for (final Json shape in <Json>[
        <String, dynamic>{'colony': <String, dynamic>{'part': 'snippet/post'}},
        <String, dynamic>{'branches': <String, dynamic>{'count': 3, 'part': 'snippet/post'}},
      ]) {
        expect(of(shape), isNotEmpty);
      }
    });

    test('a file that names itself ends', () {
      expect(tall(grown(doc('snippet/loop'), source: source)), lessThan(3 * PackLimits.MAX_PROCEDURAL_PART_DEPTH));
    });

    test('a file with several parts is checked entry by entry', () {
      final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
      final ResourceIndex index = ResourceIndex(
        source.write('$folder/mixed.json', <Object>[
          stem(2, <String, dynamic>{'strange': 1}),
          'snippet/post',
          <String, dynamic>{'object': <String, dynamic>{'place': <String>['procedural/none']}},
        ]),
        PackInspector(schemas),
      );
      expect(index.errors.where((String error) => error.contains('snippet/')), isEmpty);
      expect(index.unrecognized['$folder/mixed.json'], hasLength(1));
      expect(
        <String>[for (final Link link in index.uses['$folder/mixed.json']!) link.to],
        <String>['$folder/post.json', 'procedural/none.json'],
      );
      final Object? mixed = jsonDecode(utf8.decode(source.files['$folder/trees/posts.json']!));
      expect(schemas.resolve(schemas.at(folder, mixed, <dynamic>[0, 'stem', 'length'])).definition, 'procedural-value');
    });

    test('a theme can be a file', () {
      final Json recipe = doc(stem(3), <String, dynamic>{'themes': <String>['snippet/red']});
      expect(grown(recipe, source: source).map((Voxel v) => v.block).toSet(), <String>{'minecraft:red_wool'});
    });

    test('a named part moves, copies and goes like the others', () {
      final Recipe recipe = Recipe(doc(<Object>[stem(4), 'snippet/post', 'snippet/post']));
      expect(recipe.issues, isEmpty);
      expect(recipe.nodes.map((RecipePart part) => part.kind), <String>['stem', partFile, partFile]);
      expect(recipe.nodes.last.title, '3  post');
      expect(recipe.move(recipe.byKey('parts.2'), (parent: null, slot: PartSlot.child, index: 1)).key, 'parts.1');
      expect(recipe.duplicate(recipe.byKey('parts.1')), 'parts.3');
      final Recipe longer = Recipe(recipe.doc);
      expect(longer.move(longer.byKey('parts.3'), (parent: 'parts.0', slot: PartSlot.child, index: null)).key, 'parts.0.children.0');
      final Recipe moved = Recipe(recipe.doc);
      moved.remove(moved.byKey('parts.1'));
      expect(moved.doc['parts'], <Object>[
        stem(4, <String, dynamic>{'children': <String>['snippet/post']}),
        'snippet/post',
      ]);
      expect(Recipe(moved.doc).append(null, 'snippet/trees/posts'), 'parts.2');
      expect(moved.template(moved.byKey('parts.1'))['parts'], <String>['snippet/post']);
      final Recipe target = Recipe(doc(stem(2)));
      expect(target.graft(null, moved.doc), 'parts.3');
    });

    test('the roles of a file are not known', () {
      final Recipe recipe = Recipe(<String, dynamic>{
        'materials': <Object>['snippet/oak', _stone],
        'parts': <Json>[stem(2, <String, dynamic>{'role': 'leaves'})],
      });
      expect(recipe.issues, isEmpty);
    });
  });
}
