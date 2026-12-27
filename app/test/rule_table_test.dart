import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show ItemFace, Json, itemFace;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/rule_table.dart';
import 'package:test/test.dart';

void main() {
  final Pack pack = (Creation(Foundation.blank)..key = 'coast'..name = 'Coast').build().edit(<String, Uint8List>{
    'entities/farm/plow-horse.json': encodeDocument(<String, Object>{'type': 'minecraft:horse'}),
    'spawners/farm/stable.json': encodeDocument(<String, Object>{
      'initialSpawns': <Object>[<String, Object>{'entity': 'farm/plow-horse', 'minSpawns': 1, 'maxSpawns': 1, 'rarity': 3}],
      'spawns': <Object>[<String, Object>{'entity': 'farm/plow-horse', 'minSpawns': 2, 'maxSpawns': 4}],
    }),
    'loot/farm/hay-rack.json': encodeDocument(<String, Object>{
      'loot': <Object>[
        <String, Object>{'type': 'minecraft:hay_block', 'minAmount': 1, 'maxAmount': 3, 'rarity': 4},
        <String, Object>{'type': 'IRON_HOE', 'minAmount': 1, 'maxAmount': 1},
      ],
    }),
  });

  List<String> rows(String type, Json doc) => <String>[
    for (final RuleRow row in RuleTable.of(pack, type, doc).rows) '${row.name}: ${row.value}',
  ];

  test('a spawn is named by its creature, with one number for a fixed group', () {
    expect(rows('spawners', pack.read('spawners/farm/stable.json')), <String>[
      'Horse: 1  ·  1/3  ·  initial',
      'Horse: 2 to 4  ·  1/${IrisEntitySpawn.rarity}',
    ]);
  });

  test('linked files show their names instead of their paths', () {
    expect(rows('markers', <String, dynamic>{'spawners': <String>['farm/stable']}).first, 'Spawn group: Stable');
    expect(
      rows('entities', <String, dynamic>{
        'type': 'minecraft:horse',
        'mainHand': <String, dynamic>{'type': 'minecraft:iron_hoe', 'rarity': 2},
        'loot': <String, dynamic>{'tables': <String>['farm/hay-rack']},
      }),
      <String>[
        'Type: Horse', 'Surface: ${IrisEntity.surface}', 'Main hand: Iron hoe  ·  1/2',
        'Loot table: Hay rack', 'Hay block: 1 to 3  ·  1/4', 'IRON HOE: 1  ·  1/${IrisLoot.rarity}',
      ],
    );
  });

  test('drops and equipment have the picture of their item', () {
    final List<RuleRow> found = RuleTable.of(pack, 'entities', <String, dynamic>{
      'helmet': <String, dynamic>{'type': 'leather_helmet', 'leatherColor': '#1020ff'},
      'loot': <String, dynamic>{'tables': <String>['farm/hay-rack']},
    }).rows;
    expect(<ItemFace?>[for (final RuleRow row in found) row.item], <ItemFace?>[
      null, null, (name: 'leather_helmet', dye: 0x1020ff, base: null, model: null), null, itemFace('hay_block'), itemFace('iron_hoe'),
    ]);
  });

  test('a shared list of drops shows each of them', () {
    final Pack shared = pack.edit(<String, Uint8List>{
      'snippet/loot/tools.json': utf8.encode('[{"type": "iron_hoe"}, {"type": "iron_axe", "rarity": 2}]'),
    });
    expect(
      <String>[
        for (final RuleRow row in RuleTable.of(shared, 'loot', <String, dynamic>{
          'loot': <Object>[<String, dynamic>{'type': 'bread'}, 'snippet/loot/tools'],
        }).rows) row.name,
      ],
      <String>['Bread', 'Iron hoe', 'Iron axe'],
    );
  });

  test('a spawn that is not limited is active at every hour', () {
    expect(RuleTable.of(pack, 'spawners', pack.read('spawners/farm/stable.json')).hours, isNotNull);
    expect(
      RuleTable.of(pack, 'snippet/time-block', <String, dynamic>{'startHour': 20, 'endHour': 5}).hours,
      (start: 20, end: 5),
    );
    expect(RuleTable.of(pack, 'loot', pack.read('loot/farm/hay-rack.json')).hours, isNull);
  });

  test('constants keep their spelling where a file has no table of its own', () {
    expect(rows('notes', <String, dynamic>{'mode': 'HIGH_RARE', 'inner': <String, dynamic>{'maxCount': 3}}), <String>['Mode: HIGH_RARE', 'Max count: 3']);
    expect(() => RuleTable.of(pack, 'notes', <String, dynamic>{}), throwsFormatException);
  });
}
