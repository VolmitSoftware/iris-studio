import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structures.dart';
import 'package:iris_studio/nbt.dart';
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

final Pack pack = Pack.open(<String, Uint8List>{
  'dimensions/land.json': utf8.encode(jsonEncode(const <String, dynamic>{
    'name': 'Land', 'fluidHeight': 63, 'dimensionHeight': <String, dynamic>{'min': -64, 'max': 320}, 'regions': <String>[],
  })),
});

Future<ModJar> jarOf(Json structure, Map<String, Object> files) =>
    structureJar(<String, Object>{'worldgen/structure/place': structure, 'worldgen/structure_set/places': setJson(<String, int>{'test:place': 1}), ...files});

Future<ModBuild> built(Json structure, Map<String, Object> files) async => modStructure('test:place', await jarOf(structure, files), pack: pack);

Json layoutOf(ModBuild build) => (build.files['structures/test/place.json']! as Json)['layout'] as Json;
Json pieceOf(Object? list, String name) => (list! as List<Json>).firstWhere((Json piece) => (piece['place'] as List<String>).first.contains(name));

ObjectFile objectOf(ModBuild build, String key) => ObjectFile.read(build.files['objects/$key.iob']! as Uint8List);
Map<String, int> countsOf(ObjectFile file) {
  final Map<String, int> counts = <String, int>{};
  for (int i = 3; i < file.cells.length; i += 4) {
    counts[file.palette[file.cells[i]]] = (counts[file.palette[file.cells[i]]] ?? 0) + 1;
  }
  return counts;
}

const Json beard = <String, dynamic>{'terrain_adaptation': 'beard_thin'};
final Map<String, Object> hut = <String, Object>{
  'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:huts/small', weight: 3), elementJson('test:huts/large')]),
  'structure/huts/small': templateOf(5, 4, 5, shell(5, 4, 5, 'minecraft:oak_planks')),
  'structure/huts/large': templateOf(7, 5, 6, shell(7, 5, 6, 'minecraft:oak_planks')),
};

void main() {
  group('a structure of one piece', () {
    test('stands on the ground as a site', () async {
      final ModBuild build = await built(jigsawJson('test:start', height: const <String, dynamic>{'absolute': -1}, more: beard), hut);
      expect(build.refusal, isNull);
      expect(build.list, 'structures');
      expect(build.entries.single['structures'], <String>['test/place']);
      expect(build.files.keys, unorderedEquals(<String>['structures/test/place.json', 'objects/test/place/small.iob', 'objects/test/place/large.iob']));
      final Json structure = build.files['structures/test/place.json']! as Json;
      expect(structure['standsInFor'], <String>['test:place']);
      expect(layoutOf(build), <String, dynamic>{
        'site': <String, dynamic>{
          'center': <Json>[
            <String, dynamic>{'place': <String>['test/place/small'], 'weight': 3, 'sink': 2},
            <String, dynamic>{'place': <String>['test/place/large'], 'sink': 2},
          ],
        },
      });
      // The second layer lies in the ground, so its air has to stay.
      expect(countsOf(objectOf(build, 'test/place/small'))['minecraft:air'], 9);
      expect(build.notes, isEmpty);
    });

    test('gets level land when the original starts at a height of its own', () async {
      final ModBuild build = await built(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 70}, more: beard), hut);
      expect(build.entries.single['anchor'], 'SURFACE');
      final Json site = layoutOf(build)['site'] as Json;
      expect((site['ground'], site['maxCut']), ('LEVEL', 32), reason: 'it also stands where the land is steep');
    });

    test('stands under the ground as an assembly without doors', () async {
      final ModBuild build = await built(
        jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': -20}, more: const <String, dynamic>{'terrain_adaptation': 'beard_box'}),
        hut,
      );
      final Json assembly = layoutOf(build)['assembly'] as Json;
      expect((assembly['count'], assembly['buried'], assembly['dig']), (1, true, true));
      expect(build.files.keys.where((String file) => file.startsWith('doors/')), isEmpty);
      expect(build.entries.single['anchor'], 'HEIGHT_BAND');
      expect((build.entries.single['minHeight'], build.entries.single['maxHeight']), (-20, -20));
      expect(countsOf(objectOf(build, 'test/place/small')).keys, <String>['minecraft:oak_planks'], reason: 'dig clears the box');
    });

    test('asks for the cave that the original asks for', () async {
      final Json under = jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': -20});
      Future<ModBuild> room(Object corners) => built(under, <String, Object>{
        ...hut,
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:huts/small', more: caveJson(corners))]),
      });
      final ModBuild build = await room(2);
      expect((layoutOf(build)['assembly'] as Json)['openCorners'], 2);
      expect(build.notes, isEmpty);
      expect((layoutOf(await room(const <int>[1, 3]))['assembly'] as Json)['openCorners'], <String, dynamic>{'min': 1, 'max': 3});
      final ModBuild plain = await built(under, hut);
      expect((layoutOf(plain)['assembly'] as Json).containsKey('openCorners'), isFalse);
      final ModBuild mixed = await built(under, <String, Object>{
        ...hut,
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:huts/small', more: caveJson(2)), elementJson('test:huts/large')]),
      });
      expect(mixed.notes, contains('Where the original asks for rock or a cave at its corners, this one does not'));
    });

    test('keeps its height where it leaves the land alone', () async {
      final ModBuild build = await built(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 92}), hut);
      final Json assembly = layoutOf(build)['assembly'] as Json;
      expect((assembly['count'], assembly['levelLand'], assembly.containsKey('buried')), (1, false, false));
      expect(build.entries.single['minHeight'], 90, reason: 'the lowest layer is the block below the start, and Iris puts it one above this height');
    });

    test('comes in variants when its furniture is drawn, with the same bytes each time', () async {
      final Map<String, Object> files = <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:room')]),
        'worldgen/template_pool/things': poolJson(<Json>[elementJson('test:chair'), elementJson('test:table')]),
        'structure/room': templateOf(5, 3, 5, <Cell, Object>{
          ...shell(5, 3, 5, 'minecraft:stone'),
          (2, 0, 2): const Joint('up_north', target: 'test:thing', pool: 'test:things', becomes: 'minecraft:stone'),
        }),
        for (final (String name, String block) in const <(String, String)>[('chair', 'minecraft:oak_slab'), ('table', 'minecraft:crafting_table')])
          'structure/$name': templateOf(1, 1, 1, <Cell, Object>{(0, 0, 0): Joint('down_north', name: 'test:thing', becomes: block)}),
      };
      final ModBuild build = await built(jigsawJson('test:start', more: beard), files);
      final List<String> place = (pieceOf((layoutOf(build)['site'] as Json)['center'], 'room')['place'] as List<String>);
      expect(place, <String>['test/place/room-1', 'test/place/room-2']);
      expect(<int>{for (final String key in place) countsOf(objectOf(build, key))['minecraft:crafting_table'] ?? 0}, <int>{0, 1});
      final ModBuild again = await built(jigsawJson('test:start', more: beard), files);
      expect(again.files.map((String key, Object file) => MapEntry<String, Object>(key, file is Uint8List ? base64Encode(file) : jsonEncode(file))),
          build.files.map((String key, Object file) => MapEntry<String, Object>(key, file is Uint8List ? base64Encode(file) : jsonEncode(file))));
    });
  });

  group('processors', () {
    Json aged(String output) => <String, dynamic>{
      'processors': <Json>[
        <String, dynamic>{
          'processor_type': 'minecraft:rule',
          'rules': <Json>[
            <String, dynamic>{
              'input_predicate': <String, dynamic>{'predicate_type': 'minecraft:random_block_match', 'block': 'minecraft:oak_planks', 'probability': .25},
              'location_predicate': <String, dynamic>{'predicate_type': 'minecraft:always_true'},
              'output_state': output,
            },
          ],
        },
      ],
    };
    Map<String, Object> files(String output, {Object other = 'minecraft:empty'}) => <String, Object>{
      ...hut,
      'worldgen/processor_list/aged': aged(output),
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:huts/small', processors: 'test:aged'), elementJson('test:huts/large', processors: other)]),
    };

    test('become an edit when they hold for every object', () async {
      final ModBuild build = await built(jigsawJson('test:start', more: beard), files('minecraft:spruce_planks', other: 'test:aged'));
      expect((build.files['structures/test/place.json']! as Json)['edit'], <Json>[
        <String, dynamic>{
          'find': <Json>[<String, dynamic>{'block': 'minecraft:oak_planks'}],
          'replace': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:spruce_planks'}]},
          'chance': .25,
        },
      ]);
      expect(countsOf(objectOf(build, 'test/place/small')).keys, isNot(contains('minecraft:spruce_planks')));
    });

    test('are done in variants when another object has the same block, or a result has a direction', () async {
      for (final ModBuild build in <ModBuild>[
        await built(jigsawJson('test:start', more: beard), files('minecraft:spruce_planks')),
        await built(jigsawJson('test:start', more: beard), files('minecraft:oak_log[axis=x]', other: 'test:aged')),
      ]) {
        expect((build.files['structures/test/place.json']! as Json).containsKey('edit'), isFalse);
        final List<String> place = pieceOf((layoutOf(build)['site'] as Json)['center'], 'small')['place'] as List<String>;
        expect(place.length, greaterThan(2));
        expect(countsOf(objectOf(build, place.first)).length, greaterThanOrEqualTo(2));
      }
    });
  });

  group('a structure of several pieces', () {
    final Map<String, Object> village = <String, Object>{
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:square')]),
      'worldgen/template_pool/ways': poolJson(<Json>[elementJson('test:way', projection: 'terrain_matching')], fallback: 'test:ends'),
      'worldgen/template_pool/ends': poolJson(<Json>[elementJson('test:end', projection: 'terrain_matching')]),
      'worldgen/template_pool/houses': poolJson(<Json>[elementJson('test:hut', weight: 4), elementJson('test:shed', more: const <String, dynamic>{'max_count': 2})]),
      'structure/square': templateOf(5, 2, 5, <Cell, Object>{
        (0, 0, 0): 'minecraft:stone',
        (2, 1, 0): const Joint('north_up', target: 'test:way', pool: 'test:ways'),
        (2, 1, 4): const Joint('south_up', target: 'test:way', pool: 'test:ways'),
      }),
      'structure/way': templateOf(3, 2, 9, <Cell, Object>{
        for (int z = 0; z < 9; z++) (1, 0, z): 'minecraft:dirt_path',
        (1, 1, 0): const Joint('north_up', name: 'test:way', target: 'test:way', pool: 'test:ways'),
        (1, 1, 8): const Joint('south_up', name: 'test:way', target: 'test:way', pool: 'test:ways'),
        (0, 1, 4): const Joint('west_up', target: 'test:front', pool: 'test:houses'),
      }),
      'structure/end': templateOf(1, 2, 1, <Cell, Object>{(0, 0, 0): 'minecraft:gravel', (0, 1, 0): const Joint('north_up', name: 'test:way')}),
      'structure/hut': templateOf(5, 4, 5, <Cell, Object>{...shell(5, 4, 5, 'minecraft:oak_planks'), (4, 1, 2): const Joint('east_up', name: 'test:front', becomes: 'minecraft:oak_door')}),
      'structure/shed': templateOf(3, 3, 3, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (2, 1, 1): const Joint('east_up', name: 'test:front')}),
    };

    test('becomes an assembly with doors', () async {
      final ModBuild build = await built(jigsawJson('test:start', size: 5, reach: 60, more: beard), village);
      expect(build.refusal, isNull);
      final Json assembly = layoutOf(build)['assembly'] as Json;
      expect(pieceOf(assembly['start'], 'square'), <String, dynamic>{'place': <String>['test/place/square'], 'sink': 1});
      expect(pieceOf(assembly['pieces'], 'way'), <String, dynamic>{'place': <String>['test/place/way'], 'sink': 1, 'followGround': true});
      expect(pieceOf(assembly['pieces'], 'hut'), <String, dynamic>{'place': <String>['test/place/hut'], 'weight': 4, 'sink': 1});
      expect(pieceOf(assembly['pieces'], 'shed')['max'], 2);
      expect(pieceOf(assembly['caps'], 'end')['followGround'], isTrue);
      final <int>[int least, int most] = assembly['count'] as List<int>;
      expect(least, lessThanOrEqualTo(most));
      expect(most, inInclusiveRange(4, 40));
      expect((build.files['doors/test/place/hut.json']! as Json)['doors'], <Json>[
        <String, dynamic>{
          'side': 'EAST', 'position': <String, dynamic>{'x': 4, 'y': 1, 'z': 2}, 'width': 1, 'height': 1,
          'kind': 'front', 'leadsTo': <String>['none'], 'cuts': false,
        },
      ]);
      expect(countsOf(objectOf(build, 'test/place/hut'))['minecraft:oak_door'], 1);
      expect((build.files['structures/test/place.json']! as Json)['maxSizeChunks'], inInclusiveRange(3, 5));
    });

    test('counts around the usual number of pieces, whatever a few long ones have', () async {
      final ModBuild build = await built(jigsawJson('test:start', size: 20, reach: 116, more: beard), <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:hall')]),
        'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:hall'), elementJson('test:end')]),
        'structure/hall': templateOf(3, 3, 3, <Cell, Object>{
          (0, 0, 0): 'minecraft:stone',
          (1, 1, 0): const Joint('north_up', name: 'test:hall'),
          (1, 1, 2): const Joint('south_up', name: 'test:back', target: 'test:hall', pool: 'test:halls'),
        }),
        'structure/end': templateOf(3, 3, 1, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (1, 1, 0): const Joint('north_up', name: 'test:hall')}),
      });
      expect((layoutOf(build)['assembly'] as Json)['count'], <int>[2, 4]);
    });

    test('that is always the same becomes one object', () async {
      final ModBuild build = await built(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 70}), <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:middle')]),
        'worldgen/template_pool/roots': poolJson(<Json>[elementJson('test:root')]),
        'structure/middle': templateOf(3, 3, 3, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (1, 0, 1): const Joint('down_north', target: 'test:top', pool: 'test:roots', joint: 'aligned')}),
        'structure/root': templateOf(3, 5, 3, <Cell, Object>{(0, 0, 0): 'minecraft:dirt', (1, 4, 1): const Joint('up_north', name: 'test:top')}),
      });
      final String key = ((layoutOf(build)['assembly'] as Json)['start'] as List<Json>).single['place'].toString();
      expect(key, '[test/place/place]');
      expect(objectOf(build, 'test/place/place').height, 6);
      expect(build.entries.single['minHeight'], 63, reason: 'its first layer is five blocks lower than the one that starts');
    });

    test('whose pools change their names comes in finished variants', () async {
      final ModBuild build = await built(jigsawJson('test:start', reach: 60, more: const <String, dynamic>{
        ...beard,
        'pool_aliases': <Json>[
          <String, dynamic>{
            'type': 'minecraft:random',
            'alias': 'test:houses',
            'targets': <Json>[<String, dynamic>{'data': 'test:huts', 'weight': 1}, <String, dynamic>{'data': 'test:sheds', 'weight': 1}],
          },
        ],
      }), <String, Object>{
        ...village,
        'worldgen/template_pool/huts': poolJson(<Json>[elementJson('test:hut')]),
        'worldgen/template_pool/sheds': poolJson(<Json>[elementJson('test:shed')]),
      });
      final List<String> place = ((layoutOf(build)['site'] as Json)['center'] as List<Json>).single['place'] as List<String>;
      expect(place.length, greaterThan(3));
      expect(build.notes, contains('${place.length} finished variants, because the mod draws anew which pools it uses'));
    });
  });

  test('a structure whose biomes are sea in the pack keeps its height there', () async {
    Pack home(String list, {int sea = 63, bool sky = false, bool land = false}) => Pack.open(<String, Uint8List>{
      'dimensions/land.json': utf8.encode(jsonEncode(<String, dynamic>{
        'name': 'Land', 'fluidHeight': sea, 'dimensionHeight': <String, dynamic>{'min': -64, 'max': 512}, 'regions': <String>['all'],
      })),
      'regions/all.json': utf8.encode(jsonEncode(<String, dynamic>{'name': 'All', list: <String>['sky'], if (land) 'landBiomes': <String>['sky/sky']})),
      'biomes/sky.json': utf8.encode(jsonEncode(<String, dynamic>{
        'name': 'Sky', 'derivative': 'test:meadow',
        if (sky) 'floatingChildBiomes': <Json>[<String, dynamic>{'biome': 'sky/sky'}],
      })),
      if (sky) 'biomes/sky/sky.json': utf8.encode(jsonEncode(const <String, dynamic>{'name': 'Islands', 'derivative': 'test:meadow'})),
    });
    final ModJar jar = await jarOf(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 243}, more: beard), hut);
    final ModBuild sea = modStructure('test:place', jar, pack: home('seaBiomes'));
    expect((sea.entries.single['anchor'], sea.entries.single['minHeight']), ('HEIGHT_BAND', 241), reason: 'its lowest layer lies in the ground');
    expect((layoutOf(sea)['assembly'] as Json)['levelLand'], isFalse);
    for (final String list in <String>['landBiomes', 'shoreBiomes']) {
      expect(modStructure('test:place', jar, pack: home(list)).entries.single['anchor'], 'SURFACE', reason: list);
    }
    expect(modStructure('test:place', jar, pack: pack).entries.single['anchor'], 'SURFACE', reason: 'the user chooses the biomes');
    for (final bool land in <bool>[false, true]) {
      final ModBuild islands = modStructure('test:place', jar, pack: home('seaBiomes', sea: 50, sky: true, land: land));
      expect((islands.entries.single['anchor'], islands.entries.single['minHeight']), ('HEIGHT_BAND', 241), reason: 'the island counts as land: $land');
      expect(islands.notes.where((String note) => note.contains('height') || note.contains('air')), isEmpty);
    }
  });

  test('pipes of the nether keep their height in a pack that is one', () async {
    final Pack nether = Pack.open(<String, Uint8List>{
      'dimensions/deep.json': utf8.encode(jsonEncode(const <String, dynamic>{
        'name': 'Deep', 'environment': 'NETHER', 'fluidHeight': 40, 'dimensionHeight': <String, dynamic>{'min': 0, 'max': 256}, 'regions': <String>[],
      })),
    });
    final ModBuild build = modStructure('test:place', await jarOf(
      jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 36}, biomes: '#test:ashes'),
      <String, Object>{
        ...hut,
        'tags/worldgen/biome/ashes': const <String, dynamic>{'values': <String>['test:ash']},
        'data/minecraft/tags/worldgen/biome/is_nether': const <String, dynamic>{'values': <String>['test:ash']},
      },
    ), pack: nether);
    expect((build.entries.single['anchor'], build.entries.single['minHeight']), ('HEIGHT_BAND', 42));
    expect((layoutOf(build)['assembly'] as Json)['levelLand'], isFalse);
  });

  group('is refused', () {
    test('when code builds it', () async {
      final ModJar jar = await jarOf(const <String, dynamic>{'type': 'test:volcano', 'biomes': <String>[]}, const <String, Object>{});
      expect(modStructure('test:place', jar, pack: pack).refusal, 'Built by code: test:volcano');
      final ModLand land = jar.mods.single.land;
      expect(structureRefusal(land.structures['test:place']!, land), 'Built by code: test:volcano');
      expect(modStructure('test:other', jar, pack: pack).refusal, 'The mod does not have it');
    });

    test('when most of it is of Minecraft', () async {
      final Map<String, Object> files = <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('minecraft:camp/tent')]),
      };
      expect((await built(jigsawJson('test:start'), files)).refusal, "Built from Minecraft's own pieces: minecraft:camp/tent");
      expect((await built(jigsawJson('test:start'), <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:fire')]),
        'worldgen/template_pool/tents': poolJson(<Json>[elementJson('minecraft:camp/tent', weight: 3), elementJson('test:own')]),
        'structure/fire': templateOf(1, 1, 1, const <Cell, Object>{(0, 0, 0): Joint('north_up', target: 'test:in', pool: 'test:tents', becomes: 'minecraft:campfire')}),
        'structure/own': templateOf(1, 1, 1, const <Cell, Object>{(0, 0, 0): Joint('north_up', name: 'test:in')}),
      })).refusal, "Built from Minecraft's own pieces: minecraft:camp/tent");
    });

    test('when code finishes its blocks', () async {
      expect((await built(jigsawJson('test:start'), <String, Object>{
        ...hut,
        'worldgen/template_pool/start': poolJson(<Json>[
          elementJson('test:huts/small', processors: const <String, dynamic>{'processors': <Json>[<String, dynamic>{'processor_type': 'test:legs'}]}),
        ]),
      })).refusal, 'Code finishes its blocks: test:legs');
    });

    test('never by its data alone when pools or templates are named', () async {
      final ModJar jar = await jarOf(<String, dynamic>{...jigsawJson('test:start'), 'type': 'test:own_jigsaw'}, hut);
      final ModLand land = jar.mods.single.land;
      expect(structureRefusal(land.structures['test:place']!, land), isNull);
      final ModBuild build = modStructure('test:place', jar, pack: pack);
      expect(build.refusal, isNull);
      expect(build.notes, contains('What the code of test:own_jigsaw adds is missing'));
    });
  });

  test('a type of a mod that names templates is built from them', () async {
    final ModJar jar = await jarOf(const <String, dynamic>{
      'type': 'test:ruin', 'biomes': <String>[], 'template': 'test:huts/small', 'others': <String>['test:huts/large', 'test:missing'],
    }, hut);
    final ModBuild build = modStructure('test:place', jar, pack: pack);
    expect(build.refusal, isNull);
    expect(((layoutOf(build)['site'] as Json)['center'] as List<Json>).map((Json piece) => piece['place']), <List<String>>[<String>['test/place/small'], <String>['test/place/large']]);
  });

  group('creatures', () {
    const Being guard = Being('minecraft:piglin', at: (2, 1, 2), fields: <String, Nbt>{'PersistenceRequired': Nbt.byte(1)});
    const Being child = Being('minecraft:piglin', at: (3, 1, 2), fields: <String, Nbt>{'IsBaby': Nbt.byte(1), 'Tags': Nbt.list(<Nbt>[Nbt.text('test.small')])});
    final Map<String, Object> files = <String, Object>{
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:post')]),
      'structure/post': templateOf(5, 4, 5, shell(5, 4, 5, 'minecraft:stone'), entities: const <Being>[
        guard, Being('minecraft:piglin', at: (1, 1, 1), fields: <String, Nbt>{'PersistenceRequired': Nbt.byte(1)}), child, Being('minecraft:armor_stand', alive: false),
      ]),
    };

    test('come once through a marker on their block', () async {
      final ModBuild build = await built(jigsawJson('test:start', more: beard), files);
      expect(build.files['entities/test/place/piglin.json'], <String, dynamic>{'type': 'minecraft:piglin', 'keepEntity': true});
      expect(build.files['entities/test/place/piglin-2.json'], <String, dynamic>{'type': 'minecraft:piglin', 'baby': true});
      expect(build.files['spawners/test/place/piglin.json'], <String, dynamic>{
        'initialSpawns': <Json>[<String, dynamic>{'entity': 'test/place/piglin'}],
      });
      expect(build.files['markers/test/place/piglin.json'], <String, dynamic>{'spawners': <String>['test/place/piglin'], 'emptyAbove': false});
      expect(build.files['doors/test/place/post.json'], <String, dynamic>{
        'markers': <Json>[
          <String, dynamic>{'position': <String, dynamic>{'x': 2, 'y': 0, 'z': 2}, 'marker': 'test/place/piglin'},
          <String, dynamic>{'position': <String, dynamic>{'x': 1, 'y': 0, 'z': 1}, 'marker': 'test/place/piglin'},
          <String, dynamic>{'position': <String, dynamic>{'x': 3, 'y': 0, 'z': 2}, 'marker': 'test/place/piglin-2'},
        ],
      });
      expect(build.notes, <String>['Without these entities: minecraft:armor_stand', 'Iris has no setting for these of its creatures: tags']);
    });

    test('of a piece stand beside its doors', () async {
      final ModBuild build = await built(jigsawJson('test:start', size: 5, reach: 60, more: beard), <String, Object>{
        'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:hall')]),
        'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:hall'), elementJson('test:end')]),
        'structure/hall': templateOf(5, 4, 5, <Cell, Object>{
          ...shell(5, 4, 5, 'minecraft:stone'),
          (2, 1, 0): const Joint('north_up', name: 'test:hall', target: 'test:hall', pool: 'test:halls'),
          (2, 1, 4): const Joint('south_up', name: 'test:hall', target: 'test:hall', pool: 'test:halls'),
        }, entities: const <Being>[guard]),
        'structure/end': templateOf(5, 4, 2, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (2, 1, 0): const Joint('north_up', name: 'test:hall')}),
      });
      final Json hall = build.files['doors/test/place/hall.json']! as Json;
      expect(hall['doors'], hasLength(2));
      expect(hall['markers'], <Json>[<String, dynamic>{'position': <String, dynamic>{'x': 2, 'y': 0, 'z': 2}, 'marker': 'test/place/piglin'}]);
      expect((build.files['doors/test/place/end.json']! as Json).containsKey('markers'), isFalse);
    });
  });

  test('what is left out is named', () async {
    final ModBuild build = await built(jigsawJson('test:start', more: const <String, dynamic>{
      ...beard,
      'spawn_overrides': <String, dynamic>{
        'monster': <String, dynamic>{'bounding_box': 'piece', 'spawns': <Json>[<String, dynamic>{'type': 'minecraft:witch', 'weight': 1}]},
      },
    }), <String, Object>{
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:pen')]),
      'worldgen/template_pool/people': poolJson(<Json>[elementJson('minecraft:village/people')]),
      'structure/pen': templateOf(5, 3, 5, <Cell, Object>{
        ...shell(5, 3, 5, 'minecraft:stone'),
        (2, 0, 2): const Joint('up_north', target: 'test:thing', pool: 'test:people', becomes: 'minecraft:stone'),
      }, entities: const <Being>[Being('minecraft:item_frame', alive: false)]),
    });
    expect(build.notes, unorderedEquals(<String>[
      'Without these entities: minecraft:item_frame',
      "Without Minecraft's own pieces: minecraft:village/people",
      'These creatures do not spawn in it: minecraft:witch',
    ]));
  });
}
