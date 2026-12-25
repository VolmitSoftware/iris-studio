import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:iris_studio/mod_structure_rules.dart';
import 'package:iris_studio/nbt.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

Json always() => <String, dynamic>{'predicate_type': 'minecraft:always_true'};
Json block(String block) => <String, dynamic>{'predicate_type': 'minecraft:block_match', 'block': block};
Json some(String block, double chance) =>
    <String, dynamic>{'predicate_type': 'minecraft:random_block_match', 'block': block, 'probability': chance};
Json rule(Json input, Object output, {Json? land, Json? place, Json? tile}) => <String, dynamic>{
  'input_predicate': input,
  'location_predicate': land ?? always(),
  'position_predicate': ?place,
  'output_state': output,
  'block_entity_modifier': ?tile,
};
Json rules(List<Json> rules) => <String, dynamic>{'processor_type': 'minecraft:rule', 'rules': rules};

PlacedBlock at(int x, String state, {int y = 0, Map<String, Nbt>? tile}) => (x: x, y: y, z: 0, state: state, tile: tile);
List<PlacedBlock> row(String state, [int length = 2000]) => <PlacedBlock>[for (int x = 0; x < length; x++) at(x, state)];

Future<TemplateRules> read(Object? processors, [Map<String, Object> files = const <String, Object>{}]) async {
  final ModJar jar = await structureJar(files);
  return TemplateRules.read(processors, StructureFiles(jar).land);
}

Map<String, int> counted(Iterable<PlacedBlock> blocks) {
  final Map<String, int> counts = <String, int>{};
  for (final PlacedBlock block in blocks) {
    counts[block.state] = (counts[block.state] ?? 0) + 1;
  }
  return counts;
}

void main() {
  test('the first rule that fits replaces a block, whatever form its state has', () async {
    final TemplateRules found = await read('test:aged', <String, Object>{
      'worldgen/processor_list/aged': <String, dynamic>{
        'processors': <Json>[
          rules(<Json>[
            rule(block('minecraft:stone'), 'minecraft:oak_log[axis=x]'),
            rule(block('minecraft:stone'), const <String, dynamic>{'Name': 'minecraft:dirt'}),
            rule(block('minecraft:dirt'), const <String, dynamic>{'id': 'minecraft:furnace', 'properties': <String, dynamic>{'lit': 'false', 'facing': 'east'}}),
          ]),
        ],
      },
    });
    expect(found.apply(<PlacedBlock>[at(0, 'minecraft:stone'), at(1, 'minecraft:dirt'), at(2, 'minecraft:sand')], 1).map((PlacedBlock b) => b.state), <String>[
      'minecraft:oak_log[axis=x]',
      'minecraft:furnace[facing=east,lit=false]',
      'minecraft:sand',
    ]);
    expect(found.chance, isFalse);
  });

  test('a mod for an older version can use the names of its time', () async {
    final TemplateRules found = await read(<Json>[
      rules(<Json>[
        rule(block('minecraft:grass'), 'minecraft:chain[axis=y]'),
        rule(block('minecraft:stone'), const <String, dynamic>{'Name': 'minecraft:grass_path'}),
      ]),
    ]);
    expect(found.apply(<PlacedBlock>[at(0, 'minecraft:short_grass'), at(1, 'minecraft:stone')], 1).map((PlacedBlock b) => b.state), <String>[
      'minecraft:iron_chain[axis=y]',
      'minecraft:dirt_path',
    ]);
    expect('${found.edits}', allOf(contains('minecraft:short_grass'), contains('minecraft:iron_chain'), contains('minecraft:dirt_path')));
  });

  test('chances follow the numbers, and one block draws the same number in every processor', () async {
    final TemplateRules found = await read(<Json>[
      rules(<Json>[rule(some('minecraft:stone', .25), 'minecraft:dirt'), rule(some('minecraft:stone', .5), 'minecraft:sand')]),
      rules(<Json>[rule(some('minecraft:stone', .25), 'minecraft:glass')]),
    ]);
    final Map<String, int> counts = counted(found.apply(row('minecraft:stone', 20000), 7));
    expect(counts['minecraft:dirt']! / 20000, closeTo(.25, .02));
    expect(counts['minecraft:sand']! / 20000, closeTo(.375, .02));
    expect(counts['minecraft:glass'], isNull, reason: 'the number that kept the block below .25 before does so again');
    expect(found.chance, isTrue);
    expect(counted(found.apply(row('minecraft:stone'), 7)), counted(found.apply(row('minecraft:stone'), 7)));
    expect(counted(found.apply(row('minecraft:stone'), 7)), isNot(counted(found.apply(row('minecraft:stone'), 8))));
  });

  test('rot and ignored blocks leave holes', () async {
    final TemplateRules found = await read(<Json>[
      <String, dynamic>{'processor_type': 'block_rot', 'integrity': .75, 'rottable_blocks': 'minecraft:stone'},
      <String, dynamic>{'processor_type': 'minecraft:block_ignore', 'blocks': <Json>[<String, dynamic>{'Name': 'minecraft:sand'}]},
    ]);
    final List<PlacedBlock> left = found.apply(<PlacedBlock>[...row('minecraft:stone', 4000), ...row('minecraft:dirt', 50), ...row('minecraft:sand', 50)], 3);
    final Map<String, int> counts = counted(left);
    expect(counts['minecraft:stone']! / 4000, closeTo(.75, .04));
    expect(counts['minecraft:dirt'], 50);
    expect(counts['minecraft:sand'], isNull);
  });

  test('a capped processor changes as many blocks as its limit allows', () async {
    final TemplateRules found = await read(<Json>[
      <String, dynamic>{
        'processor_type': 'minecraft:capped',
        'limit': 5,
        'delegate': rules(<Json>[
          rule(block('minecraft:sand'), 'minecraft:suspicious_sand', tile: const <String, dynamic>{'type': 'minecraft:append_loot', 'loot_table': 'test:dig'}),
        ]),
      },
    ]);
    final List<PlacedBlock> changed = found.apply(row('minecraft:sand', 300), 3).where((PlacedBlock b) => b.state.contains('suspicious')).toList();
    expect(changed, hasLength(5));
    expect(changed.first.tile!['LootTable']!.value, 'test:dig');
    expect(found.lootTables, <String>{'test:dig'});
  });

  test('a rule can add to a block entity, clear it or keep it', () async {
    final Map<String, Nbt> old = <String, Nbt>{'CustomName': const Nbt.text('Old')};
    Future<Map<String, Nbt>?> after(Json? tile) async =>
        (await read(<Json>[rules(<Json>[rule(block('minecraft:chest'), 'minecraft:barrel', tile: tile)])]))
            .apply(<PlacedBlock>[at(0, 'minecraft:chest', tile: old)], 1).single.tile;
    expect((await after(null))!.keys, <String>['CustomName']);
    expect(await after(const <String, dynamic>{'type': 'clear'}), isEmpty);
    final Map<String, Nbt> more = (await after(const <String, dynamic>{
      'type': 'minecraft:append_static',
      'data': <String, dynamic>{'Lock': 'key', 'Level': 3},
    }))!;
    expect(more.map((String key, Nbt value) => MapEntry<String, Object?>(key, value.value)), <String, Object?>{'CustomName': 'Old', 'Lock': 'key', 'Level': 3});
  });

  test('heights count from the bottom of the first piece', () async {
    final TemplateRules found = await read(<Json>[
      rules(<Json>[
        rule(always(), 'minecraft:gold_block', place: const <String, dynamic>{
          'predicate_type': 'minecraft:axis_aligned_linear_pos',
          'axis': 'y', 'min_dist': 0, 'max_dist': 10, 'min_chance': 0.0, 'max_chance': 1.0,
        }),
      ]),
    ]);
    double share(int y) => found.apply(<PlacedBlock>[for (int x = 0; x < 4000; x++) at(x, 'minecraft:stone', y: y)], 5)
        .where((PlacedBlock b) => b.state == 'minecraft:gold_block').length / 4000;
    expect(share(0), 0);
    expect(share(5), closeTo(.5, .04));
    expect(share(12), 1);
  });

  test('tests can be joined, and a tag holds blocks', () async {
    final TemplateRules found = await read(<Json>[
      rules(<Json>[
        rule(<String, dynamic>{
          'predicate_type': 'all_of',
          'rules': <Json>[
            const <String, dynamic>{'predicate_type': 'tag_match', 'tag': 'test:rocks'},
            <String, dynamic>{'predicate_type': 'not', 'rule': block('minecraft:andesite')},
          ],
        }, 'minecraft:mud'),
        rule(const <String, dynamic>{
          'predicate_type': 'blockstate_match',
          'block_state': <String, dynamic>{'Name': 'minecraft:lantern', 'Properties': <String, dynamic>{'hanging': 'true'}},
        }, 'minecraft:soul_lantern[hanging=true]'),
      ]),
    ], <String, Object>{
      'tags/block/rocks': const <String, dynamic>{'values': <String>['minecraft:stone', 'minecraft:andesite']},
    });
    expect(
      found.apply(<PlacedBlock>[
        at(0, 'minecraft:stone'),
        at(1, 'minecraft:andesite'),
        at(2, 'minecraft:lantern[hanging=true,waterlogged=false]'),
        at(3, 'minecraft:lantern[hanging=false,waterlogged=false]'),
      ], 1).map((PlacedBlock b) => b.state),
      <String>['minecraft:mud', 'minecraft:andesite', 'minecraft:soul_lantern[hanging=true]', 'minecraft:lantern[hanging=false,waterlogged=false]'],
    );
  });

  test('what looks at the land and what runs on code is told', () async {
    final TemplateRules found = await read(<Json>[
      rules(<Json>[
        rule(block('minecraft:stone'), 'minecraft:mud', land: block('minecraft:water')),
        rule(block('minecraft:dirt'), 'minecraft:gold_block', place: const <String, dynamic>{'predicate_type': 'somemod:above'}),
      ]),
      const <String, dynamic>{'processor_type': 'somemod:banner'},
      const <String, dynamic>{'processor_type': 'minecraft:gravity', 'heightmap': 'WORLD_SURFACE_WG', 'offset': -1},
    ]);
    expect(found.apply(<PlacedBlock>[at(0, 'minecraft:stone'), at(1, 'minecraft:dirt')], 1).map((PlacedBlock b) => b.state), <String>['minecraft:stone', 'minecraft:dirt']);
    expect(found.asksLand, isTrue);
    expect(found.code, <String>{'somemod:above', 'somemod:banner'});
    expect(found.ground, -1);
  });

  group('edits', () {
    test('say what one processor does as long as no rule meets the work of another', () async {
      final TemplateRules found = await read(<Json>[
        rules(<Json>[
          rule(some('minecraft:stone', .25), 'minecraft:andesite'),
          rule(some('minecraft:stone', .5), 'minecraft:oak_log[axis=x]'),
          rule(const <String, dynamic>{
            'predicate_type': 'random_blockstate_match',
            'block_state': 'minecraft:lantern[hanging=true]',
            'probability': .1,
          }, 'minecraft:soul_lantern[hanging=true]'),
        ]),
      ]);
      expect(found.edits, <Json>[
        <String, dynamic>{
          'find': <Json>[<String, dynamic>{'block': 'minecraft:stone'}],
          'replace': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:andesite'}]},
          'chance': .25,
        },
        <String, dynamic>{
          'find': <Json>[<String, dynamic>{'block': 'minecraft:stone'}],
          'replace': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:oak_log', 'data': <String, String>{'axis': 'x'}}]},
          'chance': .5,
        },
        <String, dynamic>{
          'find': <Json>[<String, dynamic>{'block': 'minecraft:lantern', 'data': <String, String>{'hanging': 'true'}}],
          'exact': true,
          'replace': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:soul_lantern', 'data': <String, String>{'hanging': 'true'}}]},
          'chance': .1,
        },
      ]);
    });

    test('are missing where a rule finds what another one made, or turns with the piece', () async {
      Future<List<Json>?> edits(List<Json> list) async => (await read(<Json>[rules(list)])).edits;
      expect(await edits(<Json>[rule(block('minecraft:stone'), 'minecraft:dirt'), rule(block('minecraft:dirt'), 'minecraft:mud')]), isNull);
      expect(await edits(<Json>[rule(always(), 'minecraft:dirt')]), isNull);
      expect(await edits(<Json>[rule(block('minecraft:chest'), 'minecraft:barrel', tile: const <String, dynamic>{'type': 'clear'})]), isNull);
    });

    test('of a list with nothing in it are none', () async {
      expect((await read('minecraft:empty')).edits, isEmpty);
      expect((await read(null)).apply(row('minecraft:stone', 3), 1), hasLength(3));
    });
  });

  test('a limit is drawn anew for each piece', () async {
    final TemplateRules found = await read(<Json>[
      <String, dynamic>{
        'processor_type': 'minecraft:capped',
        'limit': const <String, dynamic>{'type': 'uniform', 'min_inclusive': 1, 'max_inclusive': 6},
        'delegate': rules(<Json>[rule(block('minecraft:sand'), 'minecraft:mud')]),
      },
    ]);
    final Set<int> limits = <int>{
      for (int seed = 0; seed < 60; seed++) counted(found.apply(row('minecraft:sand', 50), math.Random(seed).nextInt(1 << 30)))['minecraft:mud']!,
    };
    expect(limits, <int>{1, 2, 3, 4, 5, 6});
  });
}
