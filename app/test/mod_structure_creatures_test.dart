import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_structure_creatures.dart';
import 'package:iris_studio/nbt.dart';
import 'package:test/test.dart';

const Map<String, Nbt> _alive = <String, Nbt>{'PersistenceRequired': Nbt.byte(0), 'CanPickUpLoot': Nbt.byte(0), 'LeftHanded': Nbt.byte(0)};

Json? _creature(Map<String, Nbt> fields, {int version = 3000, Set<String>? lost}) =>
    creatureOf(<String, Nbt>{..._alive, ...fields}, version, lost ?? <String>{});

Nbt _item(String id, [Map<String, Nbt> tag = const <String, Nbt>{}]) =>
    Nbt.compound(<String, Nbt>{'id': Nbt.text(id), 'Count': const Nbt.byte(1), if (tag.isNotEmpty) 'tag': Nbt.compound(tag)});

void main() {
  test('has only its type when nothing about it is special', () {
    final Set<String> lost = <String>{};
    expect(_creature(const <String, Nbt>{'id': Nbt.text('pig'), 'Age': Nbt.int32(0), 'Health': Nbt.float(10)}, lost: lost), <String, dynamic>{'type': 'minecraft:pig'});
    expect(lost, isEmpty);
  });

  test('is none when the game does not call it alive', () {
    expect(creatureOf(const <String, Nbt>{'id': Nbt.text('minecraft:armor_stand')}, 3000, <String>{}), isNull);
    expect(creatureOf(_alive, 3000, <String>{}), isNull);
  });

  test('keeps the settings that Iris has', () {
    expect(_creature(const <String, Nbt>{
      'id': Nbt.text('minecraft:zombie'),
      'PersistenceRequired': Nbt.byte(1),
      'CanPickUpLoot': Nbt.byte(1),
      'NoAI': Nbt.byte(1),
      'Silent': Nbt.byte(1),
      'Invulnerable': Nbt.byte(1),
      'Glowing': Nbt.byte(1),
      'NoGravity': Nbt.byte(1),
      'IsBaby': Nbt.byte(1),
      'CustomName': Nbt.text('{"text":"Scout","color":"red"}'),
      'CustomNameVisible': Nbt.byte(1),
    }), <String, dynamic>{
      'type': 'minecraft:zombie',
      'customName': '&cScout',
      'customNameVisible': true,
      'ai': false,
      'glowing': true,
      'gravity': false,
      'invulnerable': true,
      'silent': true,
      'pickupItems': true,
      'baby': true,
      'keepEntity': true,
    });
    expect(_creature(const <String, Nbt>{'id': Nbt.text('minecraft:sheep'), 'Age': Nbt.int32(-4000)})!['baby'], isTrue);
  });

  test('wears and holds what it did, in files of all versions', () {
    final Json expected = <String, dynamic>{
      'type': 'minecraft:skeleton',
      'helmet': <String, dynamic>{'type': 'minecraft:leather_helmet', 'minDurability': 1, 'unbreakable': true, 'leatherColor': '#806fdf'},
      'boots': <String, dynamic>{'type': 'minecraft:iron_boots', 'minDurability': 1},
      'mainHand': <String, dynamic>{
        'type': 'minecraft:bow',
        'minDurability': 1,
        'displayName': 'Longshot',
        'enchantments': <Json>[
          <String, dynamic>{'enchantment': 'minecraft:power', 'minLevel': 5, 'maxLevel': 5},
          <String, dynamic>{'enchantment': 'minecraft:flame'},
        ],
      },
    };
    expect(_creature(<String, Nbt>{
      'id': const Nbt.text('minecraft:skeleton'),
      'ArmorItems': Nbt.list(<Nbt>[
        _item('minecraft:iron_boots', const <String, Nbt>{'Damage': Nbt.int32(0)}),
        const Nbt.compound(<String, Nbt>{}),
        const Nbt.compound(<String, Nbt>{}),
        _item('minecraft:leather_helmet', const <String, Nbt>{
          'Unbreakable': Nbt.byte(1),
          'display': Nbt.compound(<String, Nbt>{'color': Nbt.int32(0x806fdf)}),
        }),
      ]),
      'HandItems': Nbt.list(<Nbt>[
        _item('minecraft:bow', const <String, Nbt>{
          'display': Nbt.compound(<String, Nbt>{'Name': Nbt.text('{"text":"Longshot"}')}),
          'Enchantments': Nbt.list(<Nbt>[
            Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:power'), 'lvl': Nbt.short(5)}),
            Nbt.compound(<String, Nbt>{'id': Nbt.text('flame'), 'lvl': Nbt.short(1)}),
          ]),
        }),
        const Nbt.compound(<String, Nbt>{}),
      ]),
    }), expected);
    expect(_creature(const <String, Nbt>{
      'id': Nbt.text('minecraft:skeleton'),
      'equipment': Nbt.compound(<String, Nbt>{
        'feet': Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:iron_boots'), 'count': Nbt.int32(1)}),
        'head': Nbt.compound(<String, Nbt>{
          'id': Nbt.text('minecraft:leather_helmet'),
          'components': Nbt.compound(<String, Nbt>{
            'minecraft:unbreakable': Nbt.compound(<String, Nbt>{}),
            'minecraft:dyed_color': Nbt.int32(0x806fdf),
          }),
        }),
        'mainhand': Nbt.compound(<String, Nbt>{
          'id': Nbt.text('minecraft:bow'),
          'components': Nbt.compound(<String, Nbt>{
            'minecraft:custom_name': Nbt.text('Longshot'),
            'minecraft:enchantments': Nbt.compound(<String, Nbt>{'minecraft:power': Nbt.int32(5), 'minecraft:flame': Nbt.int32(1)}),
          }),
        }),
      }),
    }, version: 4500), expected);
  });

  test('brings its riders', () {
    final Set<String> lost = <String>{};
    expect(_creature(const <String, Nbt>{
      'id': Nbt.text('minecraft:ravager'),
      'Passengers': Nbt.list(<Nbt>[
        Nbt.compound(<String, Nbt>{..._alive, 'id': Nbt.text('minecraft:pillager')}),
        Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:item_display')}),
      ]),
    }, lost: lost), <String, dynamic>{
      'type': 'minecraft:ravager',
      'passengers': <Json>[<String, dynamic>{'type': 'minecraft:pillager'}],
    });
    expect(lost, <String>{'riders that are no creatures'});
  });

  test('says what Iris has no setting for', () {
    final Set<String> lost = <String>{};
    _creature(const <String, Nbt>{
      'id': Nbt.text('minecraft:villager'),
      'Tags': Nbt.list(<Nbt>[Nbt.text('test.guard')]),
      'ActiveEffects': Nbt.list(<Nbt>[Nbt.compound(<String, Nbt>{'Id': Nbt.byte(1)})]),
      'VillagerData': Nbt.compound(<String, Nbt>{'profession': Nbt.text('minecraft:mason')}),
      'Variant': Nbt.int32(4),
      'Saddle': Nbt.byte(1),
      'DeathLootTable': Nbt.text('test:entities/guard'),
    }, lost: lost);
    expect(lost, <String>{'colour, kind or size', 'effects', 'jobs and trades', 'loot', 'saddles and body armour', 'tags'});
    lost.clear();
    _creature(const <String, Nbt>{
      'id': Nbt.text('minecraft:villager'),
      'Tags': Nbt.list(<Nbt>[]),
      'VillagerData': Nbt.compound(<String, Nbt>{'profession': Nbt.text('minecraft:none')}),
      'Saddle': Nbt.byte(0),
    }, lost: lost);
    expect(lost, isEmpty);
  });
}
