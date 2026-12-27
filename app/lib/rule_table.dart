import 'dart:math' as math;

import 'package:image/image.dart' as im;

import 'atlas.dart' show Atlas, ItemFace, ItemPictures, Json;
import 'iris_values.dart';
import 'loot_chests.dart' show lootFace;
import 'materials.dart';
import 'pack.dart';
import 'pack_kinds.dart';
import 'picture_text.dart';
import 'pixels.dart';
import 'population.dart';
import 'water_config.dart' show numberOr;

/// [share] is how likely the row is.
typedef RuleRow = ({String name, String value, double? share, ItemFace? item});

/// What a file says that has no picture of its own.
class RuleTable {
  final Pack _pack;
  final String title;
  final List<RuleRow> rows = <RuleRow>[];

  /// The hours of the day in which a spawn group is active.
  ({num start, num end})? hours;

  RuleTable._(this._pack, this.title);

  factory RuleTable.of(Pack pack, String type, Json doc) {
    final RuleTable table = RuleTable._(pack, switch (type) {
      'markers' => 'Marker spawns',
      'spawners' => 'Spawns',
      'snippet/time-block' => 'Active hours',
      'entities' => 'Loadout',
      'loot' || 'snippet/loot' => 'Drops',
      _ => 'Settings',
    });
    switch (type) {
      case 'markers':
        if (doc['spawners'] case final List<dynamic> keys) {
          for (final Object? key in keys) {
            final String file = 'spawners/$key.json';
            table._add('Spawn group', keyTitle(file));
            table._spawns(table._linked(file));
          }
        }
      case 'spawners':
        table._spawns(doc);
        final Json? time = resolveMaterial(pack, doc['timeBlock']);
        if (time != null || doc['spawns'] is List) table._time(time ?? <String, dynamic>{});
      case 'snippet/time-block':
        table._time(doc);
      case 'entities':
        table._equipment(doc);
      case 'loot':
        table._drops(doc);
      case 'snippet/loot':
        table._drops(<String, dynamic>{'loot': <Json>[doc]});
    }
    if (table.rows.isEmpty && table.hours == null) table._settings(doc, '');
    if (table.rows.isEmpty && table.hours == null) {
      throw const FormatException('Add a setting to preview this resource.');
    }
    return table;
  }

  Json? _linked(String file) => _pack.files.containsKey(file) ? _pack.read(file) : null;

  List<Json> _entries(Object? items) => items is List
      ? <Json>[for (final Object? item in items) ?resolveMaterial(_pack, item)]
      : const <Json>[];

  void _add(String name, String value, [num? rarity, Json? item]) => rows.add((
    name: name,
    value: rarity == null ? value : <String>[if (value.isNotEmpty) value, '1/$rarity'].join('  ·  '),
    share: rarity == null ? null : 1 / rarity,
    item: item == null ? null : lootFace(item),
  ));

  static String _thing(Object? id) => words('$id'.replaceFirst('minecraft:', ''));
  static num _rarity(Json item, num fallback) => math.max(1, numberOr(item['rarity'], fallback));
  static String _range(Object low, Object high) => low == high ? '$low' : '$low to $high';

  void _time(Json time) => hours = (
    start: numberOr(time['startHour'], IrisTimeBlock.startHour),
    end: numberOr(time['endHour'], IrisTimeBlock.endHour),
  );

  void _spawns(Json? source) {
    if (source == null) return;
    for (final String group in <String>['initialSpawns', 'spawns']) {
      for (final Json item in _entries(source[group])) {
        final String file = 'entities/${item['entity']}.json';
        final Object? type = _linked(file)?['type'];
        final num rarity = _rarity(item, IrisEntitySpawn.rarity);
        rows.add((
          name: type == null ? keyTitle(file) : _thing(type),
          value: <String>[
            _range(item['minSpawns'] ?? IrisEntitySpawn.minSpawns, item['maxSpawns'] ?? IrisEntitySpawn.maxSpawns),
            '1/$rarity',
            if (group == 'initialSpawns') 'initial',
          ].join('  ·  '),
          share: 1 / rarity,
          item: null,
        ));
      }
    }
  }

  void _drops(Json? source) {
    if (source?['loot'] case final List<dynamic> written) {
      for (final Object? row in written) {
        snippetEntries(_pack, 'snippet/loot', row).forEach(_drop);
      }
    }
  }

  void _drop(Json item) => _add(
    _thing(item['type']),
    _range(item['minAmount'] ?? IrisLoot.minAmount, item['maxAmount'] ?? IrisLoot.maxAmount),
    _rarity(item, IrisLoot.rarity),
    item,
  );

  void _equipment(Json doc) {
    _add('Type', doc['type'] == null ? 'Unset' : _thing(doc['type']));
    _add('Surface', '${doc['surface'] ?? IrisEntity.surface}');
    for (final String slot in <String>['helmet', 'chestplate', 'leggings', 'boots', 'mainHand', 'offHand']) {
      final Json? item = resolveMaterial(_pack, doc[slot]);
      if (item != null) _add(words(slot), _thing(item['type']), _rarity(item, IrisLoot.rarity), item);
    }
    if (resolveMaterial(_pack, doc['loot'])?['tables'] case final List<dynamic> tables) {
      for (final Object? key in tables) {
        final String file = 'loot/$key.json';
        _add('Loot table', keyTitle(file));
        _drops(_linked(file));
      }
    }
  }

  /// The first settings of any other file.
  void _settings(Object? value, String name) {
    if (rows.length >= 24) return;
    switch (value) {
      case final Map<dynamic, dynamic> map:
        for (final MapEntry<dynamic, dynamic> entry in map.entries) {
          if (entry.key != r'$schema') _settings(entry.value, '${entry.key}');
        }
      case final List<dynamic> list:
        for (final Object? child in list.take(24)) {
          _settings(child, name);
        }
      default:
        rows.add((
          name: words(name),
          value: '$value'.replaceFirst('minecraft:', ''),
          share: switch (value) {
            final bool set => set ? 1 : 0,
            final num number when number >= 0 && number <= 1 => number.toDouble(),
            _ => null,
          },
          item: null,
        ));
    }
  }

  /// The first [most] rows as a picture to save.
  Pixels picture(int most, Atlas atlas) {
    const int width = 600;
    final List<RuleRow> shown = rows.take(most).toList();
    final int left = shown.any((RuleRow row) => row.item != null) ? 66 : 14;
    final int header = hours == null ? 0 : 88;
    final im.Image canvas = im.Image(width: width, height: header + shown.length * 54 + 16, numChannels: 4);
    void rect(int x, int y, int w, int h, int rgb) => fillOpaque(canvas, x, y, x + w - 1, y + h - 1, rgb);
    void text(String value, int x, int y, int room, int rgb) => PictureFont.large.write(canvas, _cut(value, room), x, y, rgb);
    if (hours case (:final num start, :final num end)) {
      for (int hour = 0; hour < 24; hour++) {
        final int x = 12 + hour * 24;
        if (hour % 6 == 0) text('$hour:00', x, 8, 100, 0xc7d4e0);
        rect(x, 45, 21, 29, activeHour(start, end, hour) ? 0x64b8ab : 0x404754);
      }
    }
    for (final (int i, RuleRow row) in shown.indexed) {
      final int y = header + 8 + i * 54;
      rect(0, y, width, 52, i.isEven ? 0x292d33 : 0x22262c);
      text(row.name, left, y + 7, 304 - left, 0xdde3ed);
      text(row.value, 320, y + 7, 270, 0x9cc2ff);
      if (row.item case final ItemFace item) {
        if (atlas.item(item) case final Pixels picture) {
          Pixels.of(canvas).draw(picture.scaled(48, 48), 10, y + 2);
        } else {
          rect(18, y + 10, 32, 32, 0x68717d);
          rect(20, y + 12, 28, 28, i.isEven ? 0x292d33 : 0x22262c);
        }
      }
      if (row.share case final double share? when share > 0) {
        rect(left, y + 43, math.max(1, ((586 - left) * math.min(1, share)).round()), 5, 0x62afa8);
      }
    }
    return Pixels.of(canvas);
  }

  static String _cut(String text, int room) {
    if (PictureFont.large.width(text) <= room) return text;
    int end = text.length;
    while (end > 0 && PictureFont.large.width('${text.substring(0, end)}...') > room) {
      end--;
    }
    return '${text.substring(0, end).trimRight()}...';
  }
}
