import 'dart:typed_data';

import 'package:iris_studio/mod_structure_template.dart';
import 'package:iris_studio/nbt.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

void main() {
  test('reads blocks, tile data and entities', () {
    final StructureTemplate template = StructureTemplate.read(templateOf(3, 2, 1, <Cell, Object>{
      (0, 0, 0): 'minecraft:oak_log[axis=x]',
      (1, 0, 0): const Tile('minecraft:chest[facing=north]', <String, Nbt>{'LootTable': Nbt.text('test:chests/hut')}),
      (2, 0, 0): 'minecraft:structure_void',
      (0, 1, 0): 'minecraft:air',
    }, entities: const <Being>[Being('minecraft:villager'), Being('villager', at: (2, 1, 0), above: .5)]))!;
    expect((template.width, template.height, template.depth), (3, 2, 1));
    expect(template.blocks.map((TemplateBlock b) => (b.x, b.y, b.z, template.palettes.single[b.state])), <Object>[
      (0, 0, 0, 'minecraft:oak_log[axis=x]'),
      (1, 0, 0, 'minecraft:chest[facing=north]'),
      (0, 1, 0, 'minecraft:air'),
    ]);
    expect(template.blocks[1].tile!['LootTable']!.value, 'test:chests/hut');
    expect(template.entities.map((TemplateEntity each) => (each.type, each.at, each.above)), <Object>[
      ('minecraft:villager', (x: 0, y: 0, z: 0), 0.0),
      ('minecraft:villager', (x: 2, y: 1, z: 0), .5),
    ]);
  });

  test('blocks have the names of today', () {
    final StructureTemplate template = StructureTemplate.read(templateOf(3, 1, 1, <Cell, Object>{
      (0, 0, 0): 'minecraft:chain[axis=y]',
      (1, 0, 0): 'minecraft:cauldron[level=0]',
      (2, 0, 0): const Joint('west_up', becomes: 'minecraft:grass_path'),
    }))!;
    expect(template.blocks.map((TemplateBlock b) => template.palettes.single[b.state]), <String>['minecraft:iron_chain[axis=y]', 'minecraft:cauldron', 'minecraft:dirt_path']);
  });

  test('a jigsaw becomes its final block and keeps where it leads', () {
    final StructureTemplate template = StructureTemplate.read(templateOf(3, 1, 1, <Cell, Object>{
      (0, 0, 0): const Joint('west_up', name: 'test:a', target: 'b', pool: 'test:halls', becomes: 'oak_planks', selection: 2, placement: 3),
      (1, 0, 0): const Joint('up_south', becomes: 'minecraft:structure_void'),
      (2, 0, 0): const Joint('east_up', joint: 'rollable'),
    }))!;
    expect(template.blocks.map((TemplateBlock b) => (b.x, template.palettes.single[b.state])), <Object>[(0, 'minecraft:oak_planks'), (2, 'minecraft:air')]);
    final TemplateJigsaw first = template.jigsaws.first;
    expect((first.name, first.target, first.pool), ('test:a', 'minecraft:b', 'test:halls'));
    expect((first.front, first.top, first.selection, first.placement), ((x: -1, y: 0, z: 0), (x: 0, y: 1, z: 0), 2, 3));
    expect(template.jigsaws.map((TemplateJigsaw each) => each.rollable), <bool>[false, true, true]);
    expect(template.jigsaws[1].front, (x: 0, y: 1, z: 0));
  });

  test('block entities are as the current game has them', () {
    final StructureTemplate template = StructureTemplate.read(templateOf(1, 1, 1, <Cell, Object>{
      (0, 0, 0): Tile('minecraft:chest', <String, Nbt>{'LootTable': const Nbt.text('test:loot'), 'LootTableSeed': Nbt.long(BigInt.two), 'CustomName': const Nbt.text('{"text":"Box"}')}),
    }))!;
    expect(template.blocks.single.tile!.map((String key, Nbt value) => MapEntry<String, Object>(key, value.value)), <String, Object>{'LootTable': 'test:loot', 'CustomName': 'Box'});
  });

  test('keeps every material', () {
    final StructureTemplate template = StructureTemplate.read(templateOf(1, 1, 1, <Cell, Object>{
      (0, 0, 0): 'minecraft:oak_planks',
    }, materials: <Map<String, String>>[<String, String>{'minecraft:oak_planks': 'minecraft:birch_planks'}]))!;
    expect(template.palettes, <List<String>>[<String>['minecraft:oak_planks'], <String>['minecraft:birch_planks']]);
  });

  test('a damaged file is no template', () {
    final Uint8List file = templateOf(1, 1, 1, const <Cell, Object>{(0, 0, 0): 'minecraft:stone'});
    expect(StructureTemplate.read(Uint8List.sublistView(file, 0, file.length - 9)), isNull);
    expect(StructureTemplate.read(templateOf(0, 0, 0, const <Cell, Object>{})), isNull);
  });
}
