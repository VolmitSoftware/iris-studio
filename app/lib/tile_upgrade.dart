/// Block entities as older versions of Minecraft saved them. The game renews them when it reads a structure,
/// but Iris hands on what an object says.
library;

import 'dart:convert';

import 'nbt.dart';

/// Texts are JSON in files before this version of the data.
const int _plainTexts = 4290;

const List<String> _dyes = <String>[
  'white', 'orange', 'magenta', 'light_blue', 'yellow', 'lime', 'pink', 'gray',
  'light_gray', 'cyan', 'purple', 'blue', 'brown', 'green', 'red', 'black',
];

const Map<String, String> _patterns = <String, String>{
  'b': 'base', 'bl': 'square_bottom_left', 'br': 'square_bottom_right', 'tl': 'square_top_left', 'tr': 'square_top_right',
  'bs': 'stripe_bottom', 'ts': 'stripe_top', 'ls': 'stripe_left', 'rs': 'stripe_right', 'cs': 'stripe_center', 'ms': 'stripe_middle',
  'drs': 'stripe_downright', 'dls': 'stripe_downleft', 'ss': 'small_stripes', 'cr': 'cross', 'sc': 'straight_cross',
  'bt': 'triangle_bottom', 'tt': 'triangle_top', 'bts': 'triangles_bottom', 'tts': 'triangles_top',
  'ld': 'diagonal_left', 'rd': 'diagonal_up_right', 'lud': 'diagonal_up_left', 'rud': 'diagonal_right', 'mc': 'circle', 'mr': 'rhombus',
  'vh': 'half_vertical', 'hh': 'half_horizontal', 'vhr': 'half_vertical_right', 'hhb': 'half_horizontal_bottom',
  'bo': 'border', 'cbo': 'curly_border', 'gra': 'gradient', 'gru': 'gradient_up',
  'bri': 'bricks', 'glb': 'globe', 'cre': 'creeper', 'sku': 'skull', 'flo': 'flower', 'moj': 'mojang', 'pig': 'piglin',
};

/// Components that the game no longer has.
const Set<String> _gone = <String>{'minecraft:hide_additional_tooltip', 'minecraft:hide_tooltip'};

Map<String, Nbt> _fields(Nbt? tag) => switch (tag?.value) { final Map<String, Nbt> fields => fields, _ => const <String, Nbt>{} };
List<Nbt> _entries(Nbt? tag) => switch (tag?.value) { final List<Nbt> entries => entries, _ => const <Nbt>[] };
int _whole(Nbt? tag, [int otherwise = 0]) => switch (tag?.value) { final int number => number, _ => otherwise };
Nbt _named(String name) => Nbt.text('minecraft:$name');

/// The block entity [fields] of a structure with the data [version] as the current game has it.
Map<String, Nbt> currentTile(Map<String, Nbt> fields, int version) {
  final Map<String, Nbt> out = <String, Nbt>{...fields};
  final bool json = version < _plainTexts;
  void change(String from, String to, Nbt? Function(Nbt old) by) {
    if (out.remove(from) case final Nbt old) {
      if (by(old) case final Nbt renewed) out[to] = renewed;
    }
  }

  if (out.containsKey('Text1')) {
    out['front_text'] = Nbt.compound(<String, Nbt>{
      'messages': _texts(<Nbt>[for (int line = 1; line <= 4; line++) out.remove('Text$line') ?? const Nbt.text('')]),
      'color': out.remove('Color') ?? const Nbt.text('black'),
      'has_glowing_text': out.remove('GlowingText') ?? const Nbt.byte(0),
    });
  } else if (json) {
    for (final String side in const <String>['front_text', 'back_text']) {
      change(side, side, (Nbt old) => Nbt.compound(<String, Nbt>{
        for (final MapEntry<String, Nbt> field in _fields(old).entries)
          field.key: field.value.type == NbtType.list ? _texts(_entries(field.value)) : field.value,
      }));
    }
  }
  if (json) change('CustomName', 'CustomName', _text);
  change('Patterns', 'patterns', (Nbt old) => Nbt.list(<Nbt>[
    for (final Nbt entry in _entries(old))
      if (_patterns[_fields(entry)['Pattern']?.value] case final String pattern)
        Nbt.compound(<String, Nbt>{'pattern': _named(pattern), 'color': Nbt.text(_dyes[_whole(_fields(entry)['Color']) & 15])}),
  ]));
  change('SkullOwner', 'profile', _profile);
  change('sherds', 'sherds', (Nbt old) => old.type != NbtType.list ? old : Nbt.compound(<String, Nbt>{
    for (final (int i, Nbt sherd) in _entries(old).take(4).indexed)
      const <String>['back', 'left', 'right', 'front'][i]: Nbt.compound(<String, Nbt>{'id': sherd}),
  }));
  // The place of the flower counts from the world that the structure was saved in.
  out..remove('FlowerPos')..remove('flower_pos');
  change('Bees', 'bees', (Nbt old) => Nbt.list(<Nbt>[
    for (final Nbt bee in _entries(old))
      Nbt.compound(<String, Nbt>{
        'entity_data': Nbt.compound(<String, Nbt>{
          'id': _fields(_fields(bee)['EntityData'])['id'] ?? _named('bee'),
          'Age': ?_fields(_fields(bee)['EntityData'])['Age'],
        }),
        'ticks_in_hive': Nbt.int32(_whole(_fields(bee)['TicksInHive'])),
        'min_ticks_in_hive': Nbt.int32(_whole(_fields(bee)['MinOccupationTicks'])),
      }),
  ]));
  change('SpawnData', 'SpawnData', _spawn);
  change('SpawnPotentials', 'SpawnPotentials', (Nbt old) => Nbt.list(<Nbt>[
    for (final Nbt entry in _entries(old))
      _fields(entry)['Entity'] == null
          ? entry
          : Nbt.compound(<String, Nbt>{'data': _spawn(_fields(entry)['Entity']!), 'weight': Nbt.int32(_whole(_fields(entry)['Weight'], 1))}),
  ]));
  if (out['BurnTime'] case final Nbt time) out['lit_total_time'] = time;
  change('BurnTime', 'lit_time_remaining', (Nbt old) => old);
  change('CookTime', 'cooking_time_spent', (Nbt old) => old);
  change('CookTimeTotal', 'cooking_total_time', (Nbt old) => old);
  change('Items', 'Items', (Nbt old) => Nbt.list(<Nbt>[for (final Nbt item in _entries(old)) _item(item, json)]));
  for (final String single in const <String>['Book', 'RecordItem', 'item']) {
    change(single, single, (Nbt old) => _item(old, json));
  }
  change('components', 'components', (Nbt old) => _components(_fields(old), json));
  // The game draws a new number for every copy of a structure.
  if (out.containsKey('LootTable')) out.remove('LootTableSeed');
  return out;
}

/// The same for an item, and for a text.
Nbt currentItem(Nbt item, int version) => _item(item, version < _plainTexts);
Nbt currentText(Nbt text, int version) => version < _plainTexts ? _text(text) : text;

Nbt _spawn(Nbt old) => _fields(old)['id'] == null ? old : Nbt.compound(<String, Nbt>{'entity': old});

Nbt? _profile(Nbt old) {
  if (old.type == NbtType.text) return Nbt.compound(<String, Nbt>{'name': old});
  final Map<String, Nbt> fields = _fields(old);
  return Nbt.compound(<String, Nbt>{
    'id': ?fields['Id'],
    'name': ?fields['Name'],
    'properties': Nbt.list(<Nbt>[
      for (final MapEntry<String, Nbt> property in _fields(fields['Properties']).entries)
        for (final Nbt value in _entries(property.value))
          Nbt.compound(<String, Nbt>{
            'name': Nbt.text(property.key),
            'value': ?_fields(value)['Value'],
            'signature': ?_fields(value)['Signature'],
          }),
    ]),
  });
}

Nbt _item(Nbt old, bool json) {
  final Map<String, Nbt> fields = _fields(old), tag = _fields(fields['tag']);
  final Nbt? components = fields.containsKey('tag') ? _components(_ofTag(tag), true) : _components(_fields(fields['components']), json);
  return Nbt.compound(<String, Nbt>{
    'Slot': ?fields['Slot'],
    'id': ?fields['id'],
    'count': Nbt.int32(_whole(fields['count'] ?? fields['Count'], 1)),
    'components': ?components,
  });
}

/// The fields that items had before their components, as far as things in a building use them.
Map<String, Nbt> _ofTag(Map<String, Nbt> tag) {
  final Map<String, Nbt> shown = _fields(tag['display']);
  Nbt? levels(String field) => tag[field] == null
      ? null
      : Nbt.compound(<String, Nbt>{
          for (final Nbt each in _entries(tag[field]))
            if (_fields(each)['id']?.value case final String id) id: Nbt.int32(_whole(_fields(each)['lvl'], 1)),
        });
  Nbt pages() => Nbt.list(<Nbt>[for (final Nbt page in _entries(tag['pages'])) Nbt.compound(<String, Nbt>{'raw': page})]);
  final int damage = _whole(tag['Damage']);
  return <String, Nbt>{
    if (tag['Potion'] case final Nbt potion) 'minecraft:potion_contents': Nbt.compound(<String, Nbt>{'potion': potion}),
    'minecraft:enchantments': ?levels('Enchantments'),
    'minecraft:stored_enchantments': ?levels('StoredEnchantments'),
    if (damage > 0) 'minecraft:damage': Nbt.int32(damage),
    if (_whole(tag['Unbreakable']) != 0) 'minecraft:unbreakable': const Nbt.compound(<String, Nbt>{}),
    if (tag['CustomModelData'] case final Nbt model)
      'minecraft:custom_model_data': Nbt.compound(<String, Nbt>{'floats': Nbt.list(<Nbt>[Nbt.float(_whole(model).toDouble())])}),
    'minecraft:custom_name': ?shown['Name'],
    'minecraft:lore': ?shown['Lore'],
    'minecraft:dyed_color': ?shown['color'],
    if (tag['SkullOwner'] case final Nbt owner) 'minecraft:profile': ?_profile(owner),
    if (tag['title'] case final Nbt title)
      'minecraft:written_book_content': Nbt.compound(<String, Nbt>{
        'title': Nbt.compound(<String, Nbt>{'raw': title}),
        'author': tag['author'] ?? const Nbt.text(''),
        'generation': ?tag['generation'],
        'resolved': ?tag['resolved'],
        'pages': pages(),
      })
    else if (tag['pages'] != null)
      'minecraft:writable_book_content': Nbt.compound(<String, Nbt>{'pages': pages()}),
  };
}

Nbt? _components(Map<String, Nbt> old, bool json) {
  final Map<String, Nbt> out = <String, Nbt>{
    for (final MapEntry<String, Nbt> each in old.entries)
      if (!_gone.contains(each.key))
        each.key: !json
            ? each.value
            : switch (each.key) {
                'minecraft:custom_name' || 'minecraft:item_name' => _text(each.value),
                'minecraft:lore' => _texts(_entries(each.value)),
                'minecraft:written_book_content' => Nbt.compound(<String, Nbt>{
                  ..._fields(each.value),
                  'pages': Nbt.list(<Nbt>[
                    for (final Nbt page in _entries(_fields(each.value)['pages']))
                      Nbt.compound(<String, Nbt>{
                        for (final MapEntry<String, Nbt> side in _fields(page).entries) side.key: _text(side.value),
                      }),
                  ]),
                }),
                _ => each.value,
              },
  };
  return out.isEmpty ? null : Nbt.compound(out);
}

/// All entries of a list have one type.
Nbt _texts(List<Nbt> old) {
  final List<Nbt> texts = old.map(_text).toList();
  return Nbt.list(texts.every((Nbt text) => text.type == NbtType.text) ? texts : texts.map(_asParts).toList());
}

Nbt _asParts(Nbt text) => text.type == NbtType.text ? Nbt.compound(<String, Nbt>{'text': text}) : text;

/// A text that was JSON.
Nbt _text(Nbt old) {
  final Object value = old.value;
  if (value is! String || value.isEmpty) return old;
  try {
    return _part(jsonDecode(value));
  } on FormatException {
    return old;
  }
}

Nbt _part(Object? json) => switch (json) {
  final Map<String, dynamic> fields when fields.length == 1 && fields['text'] is String => Nbt.text(fields['text'] as String),
  final Map<String, dynamic> fields => Nbt.compound(<String, Nbt>{
    for (final MapEntry<String, dynamic> field in fields.entries)
      if (field.key == 'clickEvent' && field.value is Map<String, dynamic>)
        'click_event': _click(field.value as Map<String, dynamic>)
      else if (field.key == 'hoverEvent' && field.value is Map<String, dynamic>)
        ...?_hover(field.value as Map<String, dynamic>)
      else if (_value(field.value) case final Nbt value)
        field.key: value,
  }),
  final List<dynamic> parts when parts.isNotEmpty => Nbt.compound(<String, Nbt>{
    ..._fields(_asParts(_part(parts.first))),
    if (parts.length > 1) 'extra': Nbt.list(<Nbt>[for (final Object? part in parts.skip(1)) _asParts(_part(part))]),
  }),
  _ => Nbt.text('${json ?? ''}'),
};

Nbt? _value(Object? json) => switch (json) {
  null => null,
  final bool flag => Nbt.byte(flag ? 1 : 0),
  final int number => Nbt.int32(number),
  final double number => Nbt.double64(number),
  final String text => Nbt.text(text),
  final List<dynamic> parts => Nbt.list(<Nbt>[for (final Object? part in parts) _asParts(_part(part))]),
  _ => _part(json),
};

Nbt _click(Map<String, dynamic> old) {
  final String action = '${old['action']}', value = '${old['value'] ?? ''}';
  return Nbt.compound(<String, Nbt>{
    'action': Nbt.text(action),
    ...switch (action) {
      'run_command' || 'suggest_command' => <String, Nbt>{'command': Nbt.text(value)},
      'open_url' => <String, Nbt>{'url': Nbt.text(value)},
      'change_page' => <String, Nbt>{'page': Nbt.int32(int.tryParse(value) ?? 1)},
      _ => <String, Nbt>{'value': Nbt.text(value)},
    },
  });
}

Map<String, Nbt>? _hover(Map<String, dynamic> old) => old['action'] != 'show_text'
    ? null
    : <String, Nbt>{
        'hover_event': Nbt.compound(<String, Nbt>{'action': const Nbt.text('show_text'), 'value': _part(old['contents'] ?? old['value'])}),
      };
