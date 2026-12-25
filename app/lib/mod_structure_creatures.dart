/// The creatures that templates of a mod hold, as entities of a pack.
library;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisEnchantment, IrisEntity, IrisLoot;
import 'mod_json.dart';
import 'nbt.dart';
import 'object_build.dart' show fieldsOf, tagsOf;
import 'tile_upgrade.dart';

/// What everything alive has in its file, whatever mod it comes from.
const Set<String> _alive = <String>{'PersistenceRequired', 'CanPickUpLoot', 'LeftHanded'};

/// Fields that Iris has no setting for, by what is lost with them.
const Map<String, List<String>> _unknown = <String, List<String>>{
  'colour, kind or size': <String>['Variant', 'variant', 'Color', 'CollarColor', 'Size', 'Type', 'MainGene', 'HiddenGene'],
  'effects': <String>['ActiveEffects', 'active_effects'],
  'jobs and trades': <String>['Offers'],
  'loot': <String>['DeathLootTable'],
  'saddles and body armour': <String>['Saddle', 'SaddleItem', 'ArmorItem', 'body_armor_item'],
  'tags': <String>['Tags'],
};

/// Slots by their names in Iris. Older files list the armour from the feet up.
const Map<String, String> _slots = <String, String>{
  'feet': 'boots', 'legs': 'leggings', 'chest': 'chestplate', 'head': 'helmet', 'mainhand': 'mainHand', 'offhand': 'offHand',
};

/// The colours of texts in the order of their numbers after an &.
const List<String> _colours = <String>[
  'black', 'dark_blue', 'dark_green', 'dark_aqua', 'dark_red', 'dark_purple', 'gold', 'gray',
  'dark_gray', 'blue', 'green', 'aqua', 'red', 'light_purple', 'yellow', 'white',
];

Map<String, Nbt> _fields(Nbt? tag) => tag == null || tag.type != NbtType.compound ? const <String, Nbt>{} : fieldsOf(tag);
int _whole(Nbt? tag) => switch (tag?.value) { final int number => number, _ => 0 };

bool _says(Nbt? tag) => switch (tag?.value) {
  null || 0 || '' => false,
  final List<Object?> list => list.isNotEmpty,
  final Map<Object?, Object?> fields => fields.isNotEmpty,
  _ => true,
};

/// The entity of a pack for one that a file with the data [version] saves as [saved]. Null for things that are not
/// alive. What Iris cannot set goes into [lost].
Json? creatureOf(Map<String, Nbt> saved, int version, Set<String> lost) {
  final Object? id = saved['id']?.value;
  if (id is! String || !saved.keys.any(_alive.contains)) return null;
  for (final MapEntry<String, List<String>> each in _unknown.entries) {
    if (each.value.any((String field) => _says(saved[field]))) lost.add(each.key);
  }
  final Object? job = _fields(saved['VillagerData'])['profession']?.value;
  if (job is String && fullId(job) != 'minecraft:none') lost.add('jobs and trades');
  final Map<String, Nbt> worn = _worn(saved, version);
  if (worn.keys.any((String slot) => !_slots.containsKey(slot))) lost.add('saddles and body armour');
  final List<Json> riders = <Json>[];
  for (final Nbt rider in tagsOf(saved['Passengers'])) {
    final Json? creature = creatureOf(_fields(rider), version, lost);
    creature == null ? lost.add('riders that are no creatures') : riders.add(creature);
  }
  bool flag(String field) => _whole(saved[field]) != 0;
  final Map<String, (bool value, bool usual)> flags = <String, (bool, bool)>{
    'customNameVisible': (flag('CustomNameVisible'), IrisEntity.customNameVisible),
    'ai': (!flag('NoAI'), IrisEntity.ai),
    'glowing': (flag('Glowing'), IrisEntity.glowing),
    'gravity': (!flag('NoGravity'), IrisEntity.gravity),
    'invulnerable': (flag('Invulnerable'), IrisEntity.invulnerable),
    'silent': (flag('Silent'), IrisEntity.silent),
    'pickupItems': (flag('CanPickUpLoot'), IrisEntity.pickupItems),
    'baby': (flag('IsBaby') || _whole(saved['Age']) < 0, IrisEntity.baby),
    'keepEntity': (flag('PersistenceRequired'), IrisEntity.keepEntity),
  };
  final Nbt? name = saved['CustomName'];
  return <String, dynamic>{
    'type': fullId(id),
    'customName': ?name == null ? null : _plain(currentText(name, version)),
    for (final MapEntry<String, (bool, bool)> each in flags.entries) if (each.value.$1 != each.value.$2) each.key: each.value.$1,
    for (final MapEntry<String, String> slot in _slots.entries)
      if (worn[slot.key] case final Nbt item) slot.value: ?_loot(_fields(item)),
    if (riders.isNotEmpty) 'passengers': riders,
  };
}

/// Items by the names of their slots, as the current game has them.
Map<String, Nbt> _worn(Map<String, Nbt> saved, int version) {
  final List<String> slots = _slots.keys.toList();
  final Map<String, Nbt> worn = <String, Nbt>{
    for (final (int i, Nbt item) in tagsOf(saved['ArmorItems']).take(4).indexed) slots[i]: item,
    for (final (int i, Nbt item) in tagsOf(saved['HandItems']).take(2).indexed) slots[4 + i]: item,
    ..._fields(saved['equipment']),
  };
  return <String, Nbt>{
    for (final MapEntry<String, Nbt> each in worn.entries) if (_fields(each.value).containsKey('id')) each.key: currentItem(each.value, version),
  };
}

Json? _loot(Map<String, Nbt> item) {
  final Object? id = item['id']?.value;
  if (id is! String) return null;
  final Map<String, Nbt> says = _fields(item['components']);
  final int count = _whole(item['count']).clamp(IrisLoot.MIN_AMOUNT, IrisLoot.MAX_AMOUNT);
  final Map<String, Nbt> levels = _fields(says['minecraft:enchantments']);
  final Object? dye = says['minecraft:dyed_color']?.value;
  final int? colour = switch (dye) { final int colour => colour, _ => _fields(says['minecraft:dyed_color'])['rgb']?.value as int? };
  final Nbt? name = says['minecraft:custom_name'];
  final List<String> lore = <String>[for (final Nbt line in tagsOf(says['minecraft:lore'])) ?_plain(line)];
  return <String, dynamic>{
    'type': fullId(id),
    if (count != 1) ...<String, dynamic>{'minAmount': count, 'maxAmount': count},
    // Iris draws how worn an item is when nothing is said.
    'minDurability': 1,
    'displayName': ?name == null ? null : _plain(name),
    if (lore.isNotEmpty) 'lore': lore,
    if (says.containsKey('minecraft:unbreakable')) 'unbreakable': true,
    if (colour != null) 'leatherColor': '#${(colour & 0xffffff).toRadixString(16).padLeft(6, '0')}',
    if (levels.isNotEmpty)
      'enchantments': <Json>[
        for (final MapEntry<String, Nbt> each in (levels['levels'] == null ? levels : _fields(levels['levels'])).entries)
          <String, dynamic>{
            'enchantment': fullId(each.key),
            if (_whole(each.value) case final int level when level > IrisEnchantment.maxLevel) ...<String, dynamic>{'minLevel': level, 'maxLevel': level},
          },
      ],
  };
}

/// [text] as Iris takes texts, with its colour.
String? _plain(Nbt text) {
  if (text.value case final String plain) return plain.isEmpty ? null : plain;
  final Map<String, Nbt> fields = _fields(text);
  final int colour = _colours.indexOf('${fields['color']?.value}');
  final String said = <String>[
    '${fields['text']?.value ?? ''}',
    for (final Nbt part in tagsOf(fields['extra'])) ?_plain(part),
  ].join();
  return said.isEmpty ? null : '${colour < 0 ? '' : '&${colour.toRadixString(16)}'}$said';
}
