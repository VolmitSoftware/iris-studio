import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/jigsaw_kits.dart' show directions;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:test/test.dart';

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final PackInspector inspector = PackInspector(schemas);
  final Pack base =
      (Creation(Foundation.overworld)
            ..key = 'sample'
            ..name = 'Sample'
            ..trees = true)
          .build();

  Setting setting(String file, Json document, List<dynamic> trail) => schemas.resolve(
    schemas.at(Schemas.forPath(file), document, trail),
    trail.fold<Object?>(document, Schemas.entry),
  );

  Choices? at(Pack pack, String file, List<dynamic> trail) {
    final Json document = pack.read(file);
    return schemas.values.choicesFor(
      setting(file, document, trail),
      (file: file, trail: trail),
      document,
      inspector.index(pack),
    );
  }

  List<String> keys(Choices? choices) => <String>[for (final Choice choice in choices!.items) choice.key];

  test('an enum is a closed list with its descriptions', () {
    final Pack pack = base.write('image-maps/a.json', {'outOfBounds': 'CLAMP'});
    final Choices choices = at(pack, 'image-maps/a.json', ['outOfBounds'])!;
    expect(choices.open, isFalse);
    expect(keys(choices), contains('MIRROR'));
    expect(choices.has('CLAMP'), isTrue);
    expect(choices.described, isTrue);
    expect(choices.has('SMEAR'), isFalse);
    expect(at(pack, 'image-maps/a.json', ['outOfBounds']), same(choices));
  });

  test('a number with a fixed set of values is a closed list', () {
    final Pack pack = base.write('dimensions/a.json', {'terrainSamplingStep': 2});
    final Choices choices = at(pack, 'dimensions/a.json', ['terrainSamplingStep'])!;
    expect(keys(choices), <String>['1', '2', '4', '8']);
    expect(choices.open, isFalse);
  });

  test('a list that Iris extends takes other names too', () {
    final Pack pack = base.write('dimensions/a.json', {
      'hydrology': {
        'tiers': [
          {'name': 'stream'},
        ],
      },
    });
    final Choices choices = at(pack, 'dimensions/a.json', ['hydrology', 'tiers', 0, 'name'])!;
    expect(choices.open, isTrue);
    expect(keys(choices), <String>['stream', 'river', 'major', 'major_river']);
  });

  test('a registry is open and prepared once', () {
    final Pack pack = base.write('entities/a.json', {'type': 'minecraft:cow'});
    final Choices choices = at(pack, 'entities/a.json', ['type'])!;
    expect(choices.open, isTrue);
    expect(choices.has('minecraft:cow'), isTrue);
    expect(choices.has('cow'), isTrue);
    expect(choices.has('mod:golem'), isFalse);
    expect(schemas.values.registry('entity_type'), same(choices));
  });

  test('ids are listed the way Iris writes them in its packs', () {
    expect(schemas.values.registry('item').find('minecraft:bread')!.key, 'bread');
    expect(schemas.values.registry('enchantment').find('sharpness')!.key, 'sharpness');
    for (final (String key, String id) in <(String, String)>[
      ('entity_type', 'cow'),
      ('worldgen/biome', 'plains'),
      ('particle_type', 'ash'),
      ('mob_effect', 'speed'),
      ('attribute', 'scale'),
    ]) {
      expect(schemas.values.registry(key).find(id)!.key, 'minecraft:$id', reason: key);
    }
  });

  test('a resource setting lists the files of the pack', () {
    final Choices choices = at(base, 'regions/starter.json', [
      'landBiomes',
      0,
    ])!;
    expect(choices.open, isFalse);
    expect(choices.find('starter')?.file, 'biomes/starter.json');
    expect(choices.has('starter'), isTrue);
    expect(choices.has('gone'), isFalse);
    expect(at(base, 'regions/starter.json', ['seaBiomes', 0]), same(choices));
    final Pack next = base.write('biomes/new.json', {'name': 'New'});
    expect(
      at(next, 'regions/starter.json', ['landBiomes', 0])!.has('new'),
      isTrue,
    );
  });

  test('a snippet is listed with its folder', () {
    final Pack pack = base
        .write('snippet/style/soft.json', {'style': 'IRIS'})
        .write('biomes/b.json', {'biomeStyle': 'snippet/style/soft'});
    final Choices choices = at(pack, 'biomes/b.json', ['biomeStyle'])!;
    expect(keys(choices), <String>['snippet/style/soft']);
    expect(choices.has('snippet/style/soft'), isTrue);
    expect(choices.has('snippet/style/none'), isFalse);
  });

  test('water caves lead on into tunnels and caverns only', () {
    Pack pack = base.write(base.dimension, <String, dynamic>{
      'hydrology': <String, dynamic>{
        'underground': <String, dynamic>{'passages': 'tube'},
      },
      'caves': <String>['tube'],
    });
    pack = pack
        .write('caves/holes.json', <String, dynamic>{'noise': <String, dynamic>{}})
        .write('caves/room.json', <String, dynamic>{'cavern': <String, dynamic>{}})
        .write('caves/tube.json', <String, dynamic>{'tunnel': <String, dynamic>{}});
    final Choices passages = at(pack, pack.dimension, <String>['hydrology', 'underground', 'passages'])!;
    expect(keys(passages), containsAll(<String>['room', 'tube']));
    expect(passages.has('tube'), isTrue);
    expect(passages.has('holes'), isFalse);
    expect(keys(passages), isNot(contains('holes')));
    expect(at(pack, pack.dimension, <dynamic>['caves', 0])!.has('holes'), isTrue);
  });

  test('object variants of a known file are known', () {
    final String object = inspector.index(base).byType['procedural']!.first;
    final Pack pack = base.write('biomes/starter.json', {
      ...base.read('biomes/starter.json'),
      'objects': [
        {
          'place': ['${object.replaceAll('.json', '')}#2'],
        },
      ],
    });
    final Choices choices = at(pack, 'biomes/starter.json', [
      'objects',
      0,
      'place',
      0,
    ])!;
    expect(choices.has('${object.replaceAll('.json', '')}#2'), isTrue);
    expect(choices.has('procedural/none#2'), isFalse);
  });

  test(
    'fluid profiles come from the dimension and leave the seam owner out',
    () {
      final Json dimension = base.read(base.dimension);
      dimension['hydrology'] = {
        'enabled': true,
        'fluids': [
          {
            'name': 'water',
            'palette': {
              'palette': [
                {'block': 'minecraft:water'},
              ],
            },
          },
          {
            'name': 'brine',
            'palette': {
              'palette': [
                {'block': 'minecraft:water'},
              ],
            },
          },
        ],
        'tiers': [
          {'name': 'stream', 'fluid': 'brine'},
        ],
      };
      final Pack pack = base.write(base.dimension, dimension);
      final Choices fluid = at(pack, base.dimension, [
        'hydrology',
        'tiers',
        0,
        'fluid',
      ])!;
      expect(fluid.open, isFalse);
      expect(fluid.has('brine'), isTrue);
      expect(fluid.has('tar'), isFalse);
      final Choices seam = at(pack, base.dimension, [
        'hydrology',
        'fluids',
        0,
        'seam',
      ])!;
      expect(keys(seam), ['brine']);
    },
  );

  test('material roles come from the open object', () {
    final Pack pack = base.write('procedural/a.json', {
      'materials': [
        {'role': 'trunk'},
        {'role': 'leaf'},
      ],
      'parts': [
        {'role': 'trunk'},
      ],
      'rootRole': 'trunk',
    });
    final Choices role = at(pack, 'procedural/a.json', ['parts', 0, 'role'])!;
    expect(keys(role), ['trunk', 'leaf']);
    expect(at(pack, 'procedural/a.json', ['rootRole'])!.has('bark'), isFalse);
    expect(at(pack, 'procedural/a.json', ['materials', 0, 'role']), isNull);

    // Built parts bring roles of their own.
    final Pack built = pack.write('procedural/a.json', {
      'materials': [
        {'role': 'trunk'},
        {'role': 'trim'},
      ],
      'parts': [
        {'wall': <String, dynamic>{}},
      ],
    });
    final Choices roles = at(built, 'procedural/a.json', ['parts', 0, 'role'])!;
    expect(keys(roles), ['trunk', 'trim', 'window']);
    expect(<bool>[for (final String name in ['trunk', 'window', 'roof', 'bark']) roles.has(name)], [true, true, true, false]);
  });

  test('a theme of a layout is offered the roles that are painted with it', () {
    final Pack houses = base
        .write('procedural/house.json', {
          'materials': [
            {'role': 'logs'},
            {'role': 'stone', 'takes': 'rock'},
          ],
          'parts': [
            {'wall': <String, dynamic>{}},
          ],
          'decorations': [
            {'takes': 'climbers'},
            {'block': 'minecraft:moss_carpet'},
          ],
          'wear': {
            'overgrowth': [
              {'takes': 'weeds'},
            ],
          },
        })
        .write('procedural/tree.json', {
          'materials': [
            {'role': 'bark'},
          ],
        });
    Choices? painted(Json layout) => at(
      houses.write('structures/a.json', {
        'layout': {
          ...layout,
          'themes': [
            {
              'materials': [
                {'role': 'mine'},
              ],
            },
          ],
        },
      }),
      'structures/a.json',
      ['layout', 'themes', 0, 'materials', 0, 'role'],
    );
    final Choices dungeon = painted({'dungeon': <String, dynamic>{}})!;
    expect(keys(dungeon), containsAll(<String>['wall', 'ceiling', 'rubble']));
    expect(keys(dungeon), isNot(contains('rampart')));
    expect(dungeon.open, isTrue);
    expect(dungeon.has('mine'), isTrue);

    const List<String> rampart = <String>['rampart', 'rampart-trim', 'rampart-floor'];
    expect(painted({'town': <String, dynamic>{}}), isNull);
    expect(keys(painted({'town': {'wall': <String, dynamic>{}}})), rampart);
    // The roofs of its towers paint by their plain names.
    expect(
      keys(painted({
        'town': {
          'wall': {
            'towers': {
              'roofs': [
                {'shape': 'CONE'},
              ],
            },
          },
        },
      })),
      <String>[...rampart, 'gable', 'trim', 'frame', 'roof', 'spot', 'gill', 'finial', 'light'],
    );
    expect(keys(painted({'town': {'wall': {'towers': <String, dynamic>{}}}})), rampart);
    // A compound has a wall unless it says otherwise.
    expect(keys(painted({'compound': <String, dynamic>{}})), rampart);
    expect(
      keys(painted({'compound': {'ward': {'wall': {'role': 'keep'}}}})),
      <String>[...rampart, 'keep', 'keep-trim', 'keep-floor'],
    );
    expect(
      keys(painted({
        'site': {
          'objects': [
            {'place': ['procedural/house']},
          ],
        },
      })),
      <String>['logs', 'rock', 'climbers', 'weeds', 'trim', 'window'],
    );
  });

  test('the overgrowth of a dungeon grows on what the dungeon draws', () {
    final Pack pack = base.write('structures/a.json', {
      'layout': {
        'dungeon': {
          'overgrowth': [
            {'block': 'minecraft:cobweb', 'on': <String>['wall']},
          ],
        },
      },
    });
    final Choices roles = at(pack, 'structures/a.json', ['layout', 'dungeon', 'overgrowth', 0, 'on', 0])!;
    expect(keys(roles), containsAll(<String>['wall', 'floor', 'ceiling']));
    expect(roles.has('roof'), isFalse);
  });

  test('a condition in a dungeon is offered the themes of its layout', () {
    final Pack pack = base.write('structures/a.json', {
      'layout': {
        'themes': [
          {'name': 'crypt', 'materials': <Json>[]},
        ],
        'dungeon': {
          'contents': [
            {
              'furniture': [
                {'when': <String, dynamic>{}},
              ],
            },
          ],
        },
      },
    });
    final Choices themes = at(pack, 'structures/a.json', ['layout', 'dungeon', 'contents', 0, 'furniture', 0, 'when', 'theme'])!;
    expect(keys(themes), <String>['crypt']);
  });

  test('the wall of a layout is offered the roles of its themes', () {
    final Pack pack = base.write('structures/a.json', {
      'layout': {
        'themes': [
          {
            'materials': [
              {'role': 'masonry'},
              {'role': 'planks'},
            ],
          },
        ],
        'town': {
          'wall': {'role': 'masonry'},
        },
      },
    });
    final Choices roles = at(pack, 'structures/a.json', ['layout', 'town', 'wall', 'role'])!;
    expect(keys(roles), <String>['masonry', 'planks']);
    expect(roles.open, isTrue);
  });

  test('a snippet with several entries is offered to a list and nothing else', () {
    final Pack pack = base
        .write('snippet/procedural-part/post.json', {'stem': <String, dynamic>{}})
        .write('snippet/procedural-part/posts.json', [
          {'stem': <String, dynamic>{}},
          'snippet/post',
        ])
        .write('procedural/a.json', {
          'parts': [
            'snippet/post',
            {
              'cluster': {'part': 'snippet/post'},
            },
          ],
        });
    final Choices entry = at(pack, 'procedural/a.json', ['parts', 0])!;
    expect(keys(entry), ['snippet/procedural-part/post', 'snippet/procedural-part/posts']);
    final Choices single = at(pack, 'procedural/a.json', ['parts', 1, 'cluster', 'part'])!;
    expect(keys(single), ['snippet/procedural-part/post']);
    expect(<bool>[for (final String name in ['snippet/post', 'snippet/posts', 'snippet/none']) single.has(name)], [true, false, false]);
    expect(entry.has('snippet/posts'), isTrue);
    const String file = 'snippet/procedural-part/posts.json';
    const List<Object> entries = <Object>['snippet/post'];
    final Setting inFile = schemas.resolve(schemas.at(Schemas.forPath(file), entries, <int>[0]), entries.first);
    expect(schemas.values.choicesFor(inFile, (file: file, trail: <int>[0]), entries, inspector.index(pack))!.has('snippet/posts'), isTrue);
  });

  test('names of connectors come from every piece and the open one', () {
    final Pack pack = base
        .write('jigsaw-pieces/a.json', {
          'connectors': [
            {'name': 'door', 'channel': 'inside'},
          ],
        })
        .write('jigsaw-pieces/b.json', {
          'connectors': [
            {'name': 'wall', 'targetName': 'door'},
          ],
        });
    final Choices target = at(pack, 'jigsaw-pieces/b.json', ['connectors', 0, 'targetName'])!;
    expect(keys(target), <String>['door', 'wall']);
    expect(target.open, isTrue);
    final Json draft = pack.read('jigsaw-pieces/b.json')..['connectors'][0]['name'] = 'gate';
    expect(
      keys(schemas.values.choicesFor(
        setting('jigsaw-pieces/b.json', draft, ['connectors', 0, 'targetName']),
        (file: 'jigsaw-pieces/b.json', trail: ['connectors', 0, 'targetName']),
        draft,
        inspector.index(pack),
      )),
      <String>['door', 'gate'],
    );
    expect(at(pack, 'jigsaw-pieces/b.json', ['connectors', 0, 'name']), isNull, reason: 'the name itself is new');
  });

  test('themes come from the theme sets of the structures', () {
    final Pack pack = base
        .write('structures/a.json', {
          'themeSets': [
            {'key': 'mossy'},
          ],
        })
        .write('jigsaw-pieces/a.json', {
          'themes': ['mossy'],
        });
    final Choices themes = at(pack, 'jigsaw-pieces/a.json', ['themes', 0])!;
    expect(keys(themes), <String>['mossy']);
    expect(themes.has('sandy'), isFalse);
  });

  test('a mask can only name a mask of the dimension', () {
    final Json dimension = <String, dynamic>{
      'imageMaps': <dynamic>[
        <String, dynamic>{'key': 'land', 'map': 'land', 'application': 'BIOME'},
        {'key': 'coast', 'map': 'coast', 'application': 'MASK'},
      ],
    };
    expect(keys(schemas.values.masks(MapBindings(dimension))), <String>['coast']);
    dimension['imageMaps'][0]['masks'] = [
      {'map': 'coast'},
    ];
    final Pack pack = base.write('dimensions/a.json', dimension);
    expect(keys(at(pack, 'dimensions/a.json', ['imageMaps', 0, 'masks', 0, 'map'])), <String>['coast']);
  });

  test('a list of tags and blocks names each block once', () {
    final Pack pack = base.write('biomes/b.json', {
      'decorators': [
        {
          'whitelist': [
            {'block': 'stone'},
          ],
        },
      ],
      'objects': [
        {
          'groundWhitelist': ['#minecraft:logs'],
        },
      ],
    });
    final Choices choices = at(pack, 'biomes/b.json', ['objects', 0, 'groundWhitelist', 0])!;
    expect(choices.open, isTrue);
    for (final String known in <String>['#minecraft:logs', '#logs', 'minecraft:stone', 'oak_log[axis=y]']) {
      expect(choices.has(known), isTrue, reason: known);
    }
    for (final String unknown in <String>['mod:stone', '#mod:stones', '#stone']) {
      expect(choices.has(unknown), isFalse, reason: unknown);
    }
    expect(keys(choices).toSet(), hasLength(choices.items.length));
    expect(keys(choices), containsAll(<String>['minecraft:stone', '#minecraft:logs']));
  });

  test('the start of an id is known where Iris matches prefixes', () {
    final Pack pack = base.write('dimensions/a.json', {
      'importedStructures': {
        'disabled': ['minecraft:village'],
      },
    });
    final Choices choices = at(pack, 'dimensions/a.json', ['importedStructures', 'disabled', 0])!;
    for (final String known in <String>['minecraft:village_plains', 'minecraft:village', 'minecraft:village_', 'minecraft:']) {
      expect(choices.has(known), isTrue, reason: known);
    }
    for (final String unknown in <String>['minecraft:castle', 'minecraft:villag', 'minecraft', 'village', 'village_plains', 'mod:']) {
      expect(choices.has(unknown), isFalse, reason: unknown);
    }
  });

  test('a short name is known only where Iris adds the namespace', () {
    final Pack pack = base.write('dimensions/a.json', {
      'importedFeatures': {
        'disabledExact': ['ore_coal_lower'],
        'biomeRules': [
          {
            'biomes': ['minecraft:'],
          },
        ],
      },
    });
    Choices feature(List<dynamic> trail) => at(pack, 'dimensions/a.json', <dynamic>['importedFeatures', ...trail])!;
    final Choices exact = feature(<dynamic>['disabledExact', 0]);
    expect(exact.has('minecraft:ore_coal_lower'), isTrue);
    expect(exact.has('ore_coal_lower'), isFalse);
    expect(exact.has('minecraft:ore'), isFalse);
    expect(exact.has('minecraft:'), isFalse);
    final Choices biomes = feature(<dynamic>['biomeRules', 0, 'biomes', 0]);
    for (final String known in <String>['minecraft:', 'minecraft:dark_forest', '#minecraft:is_forest']) {
      expect(biomes.has(known), isTrue, reason: known);
    }
    for (final String unknown in <String>['minecraft:dark', 'dark_forest', '#is_forest', '#minecraft:', 'mod:']) {
      expect(biomes.has(unknown), isFalse, reason: unknown);
    }
  });

  test('free text and colours have no list', () {
    final Pack pack = base.write('biomes/b.json', {
      'name': 'B',
      'color': '#fff',
    });
    expect(at(pack, 'biomes/b.json', ['name']), isNull);
    expect(at(pack, 'biomes/b.json', ['color']), isNull);
    expect(setting('biomes/b.json', pack.read('biomes/b.json'), ['color']).options!.picker, OptionPicker.color);
  });

  test('a block is known from the catalog or the pack', () {
    final Pack pack = base.write('blocks/shaft.json', {
      'block': 'minecraft:oak_log',
    });
    final ResourceIndex index = inspector.index(pack);
    final Choices choices = at(pack, 'biomes/starter.json', ['layers', 0, 'palette', 0, 'block'])!;
    for (final String block in [
      'minecraft:stone',
      'STONE',
      'oak_log[axis=x]',
      'shaft',
    ]) {
      expect(schemas.values.knowsBlock(block, index), isTrue, reason: block);
      expect(choices.has(block), isTrue, reason: block);
    }
    for (final String block in ['minecraft:stoen', 'mod:stone', 'stoen']) {
      expect(schemas.values.knowsBlock(block, index), isFalse, reason: block);
      expect(choices.has(block), isFalse, reason: block);
    }
    expect(schemas.values.palette(index).items.first.key, 'shaft');
    expect(schemas.values.palette(index), same(schemas.values.palette(index)));
  });

  test('noise styles have the order, family and description of Iris', () {
    final Pack pack = base.write('generators/a.json', {
      'composite': [
        {
          'style': {'style': 'IRIS'},
        },
      ],
    });
    final Choices choices = at(pack, 'generators/a.json', ['composite', 0, 'style', 'style'])!;
    expect(choices, same(schemas.values.noise));
    expect(choices.open, isFalse);
    expect(keys(choices), schemas.values.noiseNames);
    expect(choices.find('IRIS')!.detail, startsWith('Smooth   ·   SIMPLEX'));
    expect(choices.match('wisps').map((Choice c) => c.key), contains('IRIS'));
    expect(choices.match('vascular').map((Choice c) => c.key), contains('VASCULAR'));
    expect(choices.has('PERLN'), isFalse);
  });

  test('the dimension is read once for the fluids of a revision', () {
    final Json biome = {
      ...base.read('biomes/starter.json'),
      'hydrologyPolicy': {'fluid': 'water'},
    };
    final ResourceIndex index = inspector.index(
      base.write('biomes/starter.json', biome),
    );
    expect(schemas.values.hydrology(index), same(schemas.values.hydrology(index)));
  });

  test('an unreadable dimension marks no fluid of its biomes', () {
    for (final String text in ['{"name": ', '[]']) {
      final Pack pack =
          Pack(base.key, <String, Uint8List>{
            ...base.files,
            base.dimension: utf8.encode(text),
          }).write('biomes/starter.json', <String, dynamic>{
            ...base.read('biomes/starter.json'),
            'hydrologyPolicy': <String, dynamic>{'fluid': 'brine'},
          });
      final Choices fluid = at(pack, 'biomes/starter.json', [
        'hydrologyPolicy',
        'fluid',
      ])!;
      expect(fluid.has('brine'), isTrue, reason: text);
    }
  });

  group('a connected server', () {
    LiveCatalog catalog(String digest, [Set<String> incomplete = const <String>{}]) => LiveCatalog(
      version: '4.4.0',
      minecraft: '26.4.1',
      digest: digest,
      registries: Registries(<String, dynamic>{
        'block': <String, dynamic>{
          'minecraft:stone': <String, dynamic>{},
          'create:cogwheel': <String, dynamic>{
            'axis': <String>['x', 'y', 'z'],
          },
        },
        'item': <String>['minecraft:bread', 'create:wrench'],
        'worldgen/biome': <String>['minecraft:plains', 'iris:biomes/0f3a', 'terralith:cliffs'],
        'dimension_type': <String>['minecraft:overworld', 'iris:sample'],
        'entity_type': <String>['minecraft:cow', 'create:contraption'],
      }, incomplete: incomplete),
      specialEntities: <String>['mythicmobs:boss'],
      terrainTransforms: <String, List<String>>{
        'terra:erode': <String>['1', '2'],
      },
    );
    final Pack pack = base.write('entities/a.json', {
      'type': 'minecraft:cow',
      'specialType': 'mythicmobs:boss',
    });

    tearDown(() => schemas.values.server = null);

    test('replaces the ids of the app data and gives them back', () {
      final ResourceIndex index = inspector.index(pack);
      final Choices own = schemas.values.registry('entity_type');
      expect(own.has('create:contraption'), isFalse);
      expect(schemas.values.knowsBlock('create:cogwheel', index), isFalse);
      schemas.values.server = catalog('a');
      final Choices live = at(pack, 'entities/a.json', ['type'])!;
      expect(keys(live), <String>['minecraft:cow', 'create:contraption']);
      expect(live.has('zombie'), isFalse);
      expect(schemas.values.knowsBlock('create:cogwheel', index), isTrue);
      expect(keys(schemas.values.palette(index)), containsAll(<String>['minecraft:stone', 'create:cogwheel']));
      expect(schemas.values.states('create:cogwheel'), <String, Set<String>>{
        'axis': <String>{'x', 'y', 'z'},
      });
      expect(keys(schemas.values.registry('item')), <String>['bread', 'create:wrench']);
      schemas.values.server = null;
      expect(keys(schemas.values.registry('entity_type')), keys(own));
      expect(schemas.values.knowsBlock('create:cogwheel', index), isFalse);
    });

    test('keeps every list when the same catalog comes again', () {
      schemas.values.server = catalog('a');
      final Choices items = schemas.values.registry('item');
      final Choices noise = schemas.values.noise;
      schemas.values.server = catalog('a');
      expect(schemas.values.registry('item'), same(items));
      schemas.values.server = catalog('b');
      expect(schemas.values.registry('item'), isNot(same(items)));
      expect(schemas.values.noise, same(noise));
    });

    test('never offers the biomes that packs generate', () {
      schemas.values.server = catalog('a');
      for (final Choices biomes in <Choices>[
        schemas.values.registry('worldgen/biome'),
        schemas.values.registry('worldgen/biome', prefixes: true, tags: true),
      ]) {
        expect(keys(biomes), <String>['minecraft:plains', 'terralith:cliffs']);
      }
      expect(keys(schemas.values.registry('dimension_type')), contains('iris:sample'));
    });

    test('names the entities and transforms of its plugins', () {
      expect(keys(at(pack, 'entities/a.json', ['specialType'])), isEmpty);
      expect(at(pack, 'entities/a.json', ['specialType'])!.has('mythicmobs:boss'), isTrue);
      schemas.values.server = catalog('a');
      expect(keys(at(pack, 'entities/a.json', ['specialType'])), <String>['mythicmobs:boss']);
      expect(at(pack, 'entities/a.json', ['specialType'])!.has('mythicmobs:none'), isFalse);
      final Pack shaped = base.write('dimensions/a.json', {
        'terrainTransform': {'id': 'terra:erode', 'version': '1'},
      });
      expect(keys(at(shaped, 'dimensions/a.json', ['terrainTransform', 'id'])), <String>['terra:erode']);
      expect(keys(at(shaped, 'dimensions/a.json', ['terrainTransform', 'version'])), <String>['1', '2']);
    });

    test('judges the blocks of its mods and their states', () {
      final Pack modded = base.write('blocks/a.json', {'block': 'create:cogwheel[axis=w]'});
      Iterable<String> warned() => inspector.index(modded).warnings.where((String text) => text.contains('blocks/a.json'));
      expect(warned(), isEmpty);
      schemas.values.server = catalog('a');
      expect(warned().single, endsWith('create:cogwheel has no listed state axis=w'));
      final Pack missing = base.write('blocks/a.json', {'block': 'create:gear'});
      expect(inspector.index(missing).warnings, contains(contains('create:gear is outside the block catalog')));
      schemas.values.server = null;
      expect(warned(), isEmpty);
    });

    test('does not judge the blocks of a plugin that it could not read', () {
      Pack placed(String block) => base.write('blocks/a.json', {'block': block});
      final ResourceIndex index = inspector.index(base);
      Iterable<String> warned(String block) => inspector.index(placed(block)).warnings.where((String text) => text.contains('blocks/a.json'));
      schemas.values.server = catalog('a', <String>{'create'});
      for (final String block in <String>['create:gear', 'create:cogwheel[axis=w]', 'gears:large']) {
        expect(schemas.values.knowsBlock(block, index), isTrue, reason: block);
        expect(warned(block), isEmpty, reason: block);
      }
      expect(schemas.values.knowsBlock('stoen', index), isFalse);
      expect(warned('minecraft:stoen'), hasLength(1));
      schemas.values.server = catalog('b');
      expect(schemas.values.knowsBlock('create:gear', index), isFalse);
      expect(warned('create:gear'), hasLength(1));
    });
  });

  test('the schema lists every value the design views offer', () {
    void offers(String file, List<dynamic> trail, List<String> values) {
      dynamic document = <String, dynamic>{};
      for (final dynamic step
          in trail.take(trail.length - 1).toList().reversed) {
        document = step is int
            ? <dynamic>[document]
            : <String, dynamic>{step as String: document};
      }
      final Choices choices = at(base.write(file, document), file, trail)!;
      expect(choices.open, isFalse, reason: '$file $trail');
      expect(
        choices.items.map((Choice c) => c.key).toSet(),
        values.toSet(),
        reason: '$file $trail',
      );
    }

    const String map = 'image-maps/a.json', object = 'procedural/a.json';
    offers(
      map,
      ['outOfBounds'],
      ['FALLBACK', 'CLAMP', 'REPEAT', 'MIRROR', 'ERROR'],
    );
    offers(
      map,
      ['alpha'],
      ['IGNORE', 'MASK', 'TRANSPARENT_IS_FALLBACK', 'ERROR'],
    );
    offers(map, ['unknownColor'], ['ERROR', 'FALLBACK', 'IGNORE']);
    offers(map, ['rotation'], ['DEG_0', 'DEG_90', 'DEG_180', 'DEG_270']);
    offers(
      'dimensions/a.json',
      ['imageMaps', 0, 'masks', 0, 'operation'],
      ['MULTIPLY', 'MINIMUM', 'MAXIMUM', 'ADD', 'SUBTRACT'],
    );
    offers(object, ['parts', 0, 'mode'], ['ADD', 'FILL', 'CARVE']);
    offers(
      object,
      ['parts', 0, 'branches', 'azimuth'],
      ['RANDOM', 'GOLDEN', 'ALTERNATE', 'WHORL', 'EVEN', 'FAN'],
    );
    offers(
      object,
      ['parts', 0, 'cluster', 'layout'],
      ['RANDOM', 'RING', 'LINE', 'GOLDEN', 'GRID', 'SURFACE'],
    );
    for (final String shape in ['blob', 'stem']) {
      offers(
        object,
        ['parts', 0, shape, 'section'],
        ['ROUND', 'SQUARE', 'DIAMOND', 'HEX'],
      );
    }
    offers(
      object,
      ['materials', 0, 'rules', 0, 'face'],
      ['ANY', 'UP', 'DOWN', 'SIDE'],
    );
    offers(
      object,
      ['decorations', 0, 'at'],
      ['ABOVE', 'BELOW', 'SIDE', 'TOP', 'BOTTOM', 'TIPS', 'GROUND'],
    );
    offers('caves/a.json', ['fluid'], ['DIMENSION', 'WATER', 'LAVA']);
    offers('jigsaw-pieces/a.json', ['connectors', 0, 'direction'], directions);
    offers('jigsaw-pieces/a.json', ['connectors', 0, 'top'], directions);
    offers(
      'jigsaw-pieces/a.json',
      ['connectors', 0, 'joint'],
      ['ROLLABLE', 'ALIGNED'],
    );
    for (final String key in ['streams', 'ponds']) {
      offers('biomes/a.json', ['hydrologyPolicy', key], ['ALLOW', 'BLOCK']);
    }
    for (final List<dynamic> trail in [
      ['hydrology', 'tiers', 0, 'bankStyle'],
      ['hydrology', 'underground', 'seaInlets', 'bankStyle'],
    ]) {
      offers('dimensions/a.json', trail, [
        'SMOOTH',
        'LINEAR',
        'CONCAVE',
        'TERRACED',
        'CLIFF',
      ]);
    }
  });
}
