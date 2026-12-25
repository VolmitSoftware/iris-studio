import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/loot_chests.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

const String _barn = 'loot/farm/barn.json';

Json _drop(String type, [int rarity = 1]) => <String, dynamic>{'type': type, 'rarity': rarity};

void main() {
  Pack pack(Object loot, [Map<String, Object> others = const <String, Object>{}]) {
    Pack pack = (Creation(Foundation.blank)..key = 'test'..name = 'Test').build().write(_barn, <String, Object>{'loot': loot});
    others.forEach((String path, Object document) => pack = pack.write(path, document));
    return pack;
  }

  Int32List numbers(List<int> held) => Int32List(ChestFilling.slots * 2 + held.length)..setAll(ChestFilling.slots * 2, held);

  test('a row stands for the entries of the shared file it names', () {
    final Pack barn = pack(<Object>[_drop('bread'), 'snippet/loot/tools', 'snippet/egg', _drop('hay_block')]).edit(<String, Uint8List?>{
      'snippet/loot/tools.json': utf8.encode('[{"type": "IRON_HOE"}, "snippet/loot/egg"]'),
      'snippet/loot/egg.json': utf8.encode('{"type": "minecraft:egg"}'),
    });
    final LootEntries entries = LootEntries.of(barn, _barn);
    expect(<String>[for (int i = 0; i < entries.length; i++) entries.item(i)], <String>[
      'minecraft:bread', 'minecraft:iron_hoe', 'minecraft:egg', 'minecraft:egg', 'minecraft:hay_block',
    ]);
    final LootShares shares = LootShares(entries, numbers(<int>[1000, 421, 3, 260, 0]));
    expect(<String?>[for (int row = 0; row < 5; row++) shares.ofRow(row)], <String?>[
      '100% of chests', null, '26% of chests', '0% of chests', null,
    ]);
    expect(shares.of(1), .421);
    expect(shares.text(1), '42.1% of chests');
  });

  test('a table without a list has no entries', () {
    expect(LootEntries.of(pack(<Object>[]), _barn).length, 0);
    expect(LootEntries.of(pack('nothing'), _barn).length, 0);
    expect(LootEntries.of(pack(<Object>[]), 'loot/missing.json').length, 0);
    expect(LootEntries.of(pack(<Object>[]).edit(<String, Uint8List?>{_barn: utf8.encode('{"loot": [')}), _barn).length, 0);
  });

  test('a slot takes as many of an item as the game does', () {
    final LootEntries entries = LootEntries.of(
        pack(<Object>[_drop('IRON_HOE'), _drop('minecraft:egg'), _drop('bread'), _drop('oraxen:ruby'), <String, Object>{}]), _barn);
    expect(entries.sizes(const <String, int>{'minecraft:iron_hoe': 1, 'minecraft:egg': 16}), <int>[1, 16, 64, 64, 64]);
    expect(entries.item(3), 'oraxen:ruby');
    expect(entries.item(4), '');
  });

  test('a chest without an item is empty', () {
    final Int32List slots = numbers(<int>[0, 0]);
    for (int slot = 0; slot < ChestFilling.slots; slot++) {
      slots[slot * 2] = -1;
    }
    final LootEntries entries = LootEntries.of(pack(<Object>[_drop('bread'), _drop('egg')]), _barn);
    expect(ChestFilling(entries, slots).empty, isTrue);
    slots
      ..[20] = 1
      ..[21] = 12;
    final ChestFilling chest = ChestFilling(entries, slots);
    expect(chest.empty, isFalse);
    expect((chest.itemIn(10), chest.amountIn(10)), ('minecraft:egg', 12));
    expect(chest.itemIn(0), isNull);
  });
}
