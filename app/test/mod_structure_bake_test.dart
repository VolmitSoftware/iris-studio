import 'dart:math' as math;

import 'package:iris_studio/block_cut.dart' show BlockTile;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structure_bake.dart';
import 'package:iris_studio/mod_structure_growth.dart';
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:iris_studio/nbt.dart';
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/tile_entity.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

Future<JigsawStructure> structureOf(Map<String, Object> files) async {
  final ModJar jar = await structureJar(files);
  return JigsawStructure.read('test:place', StructureFiles(jar))!;
}

/// The blocks of an object by their place in it.
Map<Cell, String> blocksOf(BakedObject object) {
  final ObjectFile file = ObjectFile.read(object.file);
  return <Cell, String>{
    for (int i = 0; i < file.cells.length; i += 4)
      (file.cells[i] + file.width ~/ 2, file.cells[i + 1] + file.height ~/ 2, file.cells[i + 2] + file.depth ~/ 2): file.palette[file.cells[i + 3]],
  };
}

BakedObject bakeFirst(JigsawStructure structure, {bool Function(int y)? air, int seed = 1}) {
  final PoolElement element = structure.pools().first.elements.first;
  return StructureBake(structure.files).bake(furnishElement(structure, element, math.Random(seed)).pieces, seed: seed, air: air ?? (_) => true)!;
}

void main() {
  test('a template becomes an object with its box, its air and its block entities', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:hut')]),
      'structure/hut': templateOf(3, 2, 3, <Cell, Object>{
        (0, 0, 0): 'minecraft:stone',
        (1, 0, 0): 'minecraft:air',
        (2, 1, 2): const Tile('minecraft:chest[facing=north]', <String, Nbt>{'id': Nbt.text('minecraft:chest'), 'LootTable': Nbt.text('test:chests/hut')}),
      }),
    });
    final BakedObject object = bakeFirst(structure);
    expect((object.width, object.height, object.depth), (3, 2, 3));
    expect(object.low, (x: 0, y: 0, z: 0));
    expect(blocksOf(object), <Cell, String>{
      (0, 0, 0): 'minecraft:stone',
      (1, 0, 0): 'minecraft:air',
      (2, 1, 2): 'minecraft:chest[facing=north]',
    });
    final BlockTile chest = ObjectFile.read(object.file).tiles.single;
    expect((chest.x, chest.y, chest.z), (1, 0, 1));
    expect(tileEntity('minecraft:chest', chest.data)!.$2['LootTable']!.value, 'test:chests/hut');
    expect(blocksOf(bakeFirst(structure, air: (int y) => false)), hasLength(2));
  });

  test('furniture stands in its room, turned with its blocks', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:room')]),
      'worldgen/template_pool/bed': poolJson(<Map<String, dynamic>>[elementJson('test:chair')]),
      'structure/room': templateOf(5, 3, 5, <Cell, Object>{
        ...shell(5, 3, 5, 'minecraft:stone'),
        (2, 0, 2): const Joint('up_east', name: 'test:floor', target: 'test:seat', pool: 'test:bed', becomes: 'minecraft:dirt', joint: 'aligned'),
      }),
      'structure/chair': templateOf(2, 2, 1, <Cell, Object>{
        (0, 0, 0): const Joint('down_north', name: 'test:seat', becomes: 'minecraft:oak_stairs[facing=north]', joint: 'aligned'),
        (1, 0, 0): 'minecraft:oak_log[axis=x]',
      }),
    });
    final Map<Cell, String> blocks = blocksOf(bakeFirst(structure));
    expect(blocks[(2, 0, 2)], 'minecraft:dirt');
    expect(blocks[(2, 1, 2)], 'minecraft:oak_stairs[facing=east]');
    expect(blocks[(2, 1, 3)], 'minecraft:oak_log[axis=z]');
    expect(blocks[(1, 1, 1)], 'minecraft:air');
  });

  test('processors work on the template before it turns, and old elements lose their air', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[
        elementJson('test:wall', type: 'minecraft:legacy_single_pool_element', processors: const <String, dynamic>{
          'processors': <Map<String, dynamic>>[
            <String, dynamic>{
              'processor_type': 'rule',
              'rules': <Map<String, dynamic>>[
                <String, dynamic>{
                  'input_predicate': <String, dynamic>{'predicate_type': 'block_match', 'block': 'minecraft:stone'},
                  'location_predicate': <String, dynamic>{'predicate_type': 'always_true'},
                  'output_state': 'minecraft:oak_stairs[facing=north]',
                },
                <String, dynamic>{
                  'input_predicate': <String, dynamic>{'predicate_type': 'block_match', 'block': 'minecraft:sand'},
                  'location_predicate': <String, dynamic>{'predicate_type': 'always_true'},
                  'output_state': 'minecraft:air',
                },
              ],
            },
          ],
        }),
      ]),
      'structure/wall': templateOf(3, 1, 1, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (1, 0, 0): 'minecraft:sand', (2, 0, 0): 'minecraft:air'}),
    });
    final PoolElement wall = structure.pools().first.elements.first;
    final GrownPiece turned = GrownPiece(wall, (x: 0, y: 0, z: 0), 1, wall.template!.box.turned(1), 0);
    final BakedObject object = StructureBake(structure.files).bake(<GrownPiece>[turned], seed: 1, air: (_) => true)!;
    expect(blocksOf(object).values, <String>['minecraft:oak_stairs[facing=east]']);
  });

  test('a path lies on flat ground, and later pieces win', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:path', projection: 'terrain_matching'), elementJson('test:block')]),
      'structure/path': templateOf(2, 1, 1, <Cell, Object>{(0, 0, 0): 'minecraft:dirt_path', (1, 0, 0): 'minecraft:dirt_path'}),
      'structure/block': templateOf(1, 1, 1, <Cell, Object>{(0, 0, 0): 'minecraft:stone'}),
    });
    final List<PoolElement> elements = structure.pools().first.elements;
    GrownPiece piece(int element, int x, int y) =>
        GrownPiece(elements[element], (x: x, y: y, z: 0), 0, elements[element].template!.box.moved((x: x, y: y, z: 0)), 0);
    final BakedObject object = StructureBake(structure.files).bake(<GrownPiece>[piece(0, 0, 5), piece(1, 1, -1)], seed: 1, air: (_) => true)!;
    expect(object.low, (x: 0, y: -1, z: 0));
    expect(blocksOf(object), <Cell, String>{(0, 0, 0): 'minecraft:dirt_path', (1, 0, 0): 'minecraft:stone'});
  });

  test('a box can reach further down than its blocks', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:post')]),
      'structure/post': templateOf(1, 2, 1, <Cell, Object>{(0, 1, 0): const Tile('minecraft:chest', <String, Nbt>{'Lock': Nbt.text('a')})}),
    });
    final BakedObject post = bakeFirst(structure);
    expect((post.height, post.low.y), (1, 1));
    for (final int y in <int>[-1, -2, -3]) {
      final BakedObject deeper = post.from(y);
      expect((deeper.height, deeper.low.y), (2 - y, y));
      expect(blocksOf(deeper).keys, <Cell>[(0, 1 - y, 0)]);
      expect(deeper.object.tiles.single.y + deeper.height ~/ 2, 1 - y);
    }
    expect(identical(post.from(1), post), isTrue);
  });

  test('materials change with the seed, and the same seed gives the same file', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:ship')]),
      'structure/ship': templateOf(1, 1, 1, <Cell, Object>{(0, 0, 0): 'minecraft:oak_planks'}, materials: const <Map<String, String>>[
        <String, String>{'minecraft:oak_planks': 'minecraft:birch_planks'},
      ]),
    });
    expect(<String>{for (int seed = 0; seed < 8; seed++) blocksOf(bakeFirst(structure, seed: seed)).values.single}, <String>{'minecraft:oak_planks', 'minecraft:birch_planks'});
    expect(bakeFirst(structure, seed: 3).file, bakeFirst(structure, seed: 3).file);
  });

  group('a creature', () {
    /// The places of the markers in a room of 5 by 4 by 5 blocks with the floor at y 0, by the type that they bring.
    Future<List<(String, int, int, int)>> marks(List<Being> beings, {Map<Cell, Object> more = const <Cell, Object>{}, int turn = 0, bool air = true}) async {
      final JigsawStructure structure = await structureOf(<String, Object>{
        'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
        'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:room')]),
        'structure/room': templateOf(5, 4, 6, <Cell, Object>{...shell(5, 4, 6, 'minecraft:stone'), ...more}, entities: beings),
      });
      final BakedObject object = StructureBake(structure.files).bake(
        furnishElement(structure, structure.pools().first.elements.first, math.Random(1), turn: turn).pieces, seed: 1, air: (_) => air)!;
      return <(String, int, int, int)>[
        for (final MarkedCreature each in object.creatures) ('${each.creature['type']}'.split(':').last, each.at.x, each.at.y, each.at.z),
      ];
    }

    test('is marked on the block it stands on, which turns with the object', () async {
      const List<Being> pig = <Being>[Being('minecraft:pig', at: (1, 1, 3))];
      expect(await marks(pig), <Object>[('pig', 1, 0, 3)]);
      expect(await marks(pig, air: false), <Object>[('pig', 1, 0, 3)]);
      expect(await marks(pig, turn: 1), <Object>[('pig', 2, 0, 1)]);
      expect(await marks(pig, turn: 2), <Object>[('pig', 3, 0, 2)]);
    });

    test('that stands on a low block is marked on that one', () async {
      expect(await marks(const <Being>[Being('minecraft:pig', at: (2, 1, 2), above: .5)], more: const <Cell, Object>{(2, 1, 2): 'minecraft:oak_slab'}), <Object>[('pig', 2, 1, 2)]);
      expect(await marks(const <Being>[Being('minecraft:pig', at: (2, 1, 2))], more: const <Cell, Object>{(2, 1, 2): 'minecraft:fern'}), <Object>[('pig', 2, 0, 2)]);
    });

    test('in the air is marked on the block below it', () async {
      expect(await marks(const <Being>[Being('minecraft:bat', at: (2, 2, 2), above: .4)]), <Object>[('bat', 2, 0, 2)]);
    });

    test('that shares its block with another one stands beside it', () async {
      final List<(String, int, int, int)> two = await marks(const <Being>[Being('minecraft:pig', at: (2, 1, 2)), Being('minecraft:cow', at: (2, 1, 2))]);
      expect(two.first, ('pig', 2, 0, 2));
      expect(two.last.$1, 'cow');
      expect((two.last.$2 - 2).abs() + (two.last.$4 - 2).abs(), 1);
    });

    test('keeps its place when the box grows down', () async {
      final JigsawStructure structure = await structureOf(<String, Object>{
        'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
        'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:pen')]),
        'structure/pen': templateOf(1, 2, 1, <Cell, Object>{(0, 0, 0): 'minecraft:hay_block'}, entities: const <Being>[Being('minecraft:pig', at: (0, 1, 0))]),
      });
      final BakedObject object = StructureBake(structure.files).bake(
        furnishElement(structure, structure.pools().first.elements.first, math.Random(1)).pieces, seed: 1, air: (_) => true)!;
      expect(object.from(object.low.y - 3).creatures.single.at, (x: 0, y: 3, z: 0));
    });
  });

  test('what an object cannot hold is named, and nothing gives no object', () async {
    final JigsawStructure structure = await structureOf(<String, Object>{
      'worldgen/structure/place': jigsawJson('test:start', height: const <String, dynamic>{'absolute': 1}),
      'worldgen/template_pool/start': poolJson(<Map<String, dynamic>>[elementJson('test:pen'), elementJson('test:nothing')]),
      'structure/pen': templateOf(3, 1, 1, <Cell, Object>{(0, 0, 0): 'minecraft:hay_block'}, entities: const <Being>[Being('minecraft:painting', alive: false), Being('minecraft:sheep', at: (2, 0, 0))]),
      'structure/nothing': templateOf(2, 2, 2, <Cell, Object>{(0, 0, 0): 'minecraft:air'}),
    });
    final StructureBake bake = StructureBake(structure.files);
    BakedObject? one(int element) => bake.bake(
      furnishElement(structure, structure.pools().first.elements[element], math.Random(1)).pieces, seed: 1, air: (_) => true);
    expect(one(0), isNotNull);
    expect(bake.lost, <String>{'minecraft:painting', 'minecraft:sheep'}, reason: 'the sheep has no floor');
    expect(one(1), isNull);
  });
}
