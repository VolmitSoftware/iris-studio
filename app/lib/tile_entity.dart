import 'dart:convert';
import 'dart:typed_data';

import 'iris_tiles.dart';
import 'nbt.dart';

final RegExp _numbers = RegExp(r'"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?');
final RegExp _key = RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$');

/// The block entity of [block] with what [data] says about it in an object file.
/// Nothing where the two do not fit or the file only has numbers for it.
(String, Map<String, Nbt>)? tileEntity(String block, Uint8List data) {
  final String? entity = tileEntities[block.split('[').first];
  if (entity == null) return null;
  try {
    final _Record record = _Record(data);
    final int kind = ByteData.sublistView(data).getInt16(0);
    final Map<String, Nbt>? fields = kind < 4 ? _legacy(kind, record..at = 2, entity) : _modern(record, entity);
    return fields == null || fields.isEmpty ? null : (entity, fields..remove('id'));
  } on FormatException {
    return null;
  }
}

class _Record {
  final Uint8List bytes;
  int at = 0;
  _Record(this.bytes);
  String text() {
    final int length = bytes[at] << 8 | bytes[at + 1];
    at += 2 + length;
    if (at > bytes.length) throw const FormatException('Damaged tile data');
    return readJavaText(Uint8List.sublistView(bytes, at - length, at));
  }
}

String _dye(int color) => color < dyeColors.length ? dyeColors[color] : dyeColors.first;

/// The records of Iris before it kept block entities by their fields: signs, spawners, banners and loot.
Map<String, Nbt>? _legacy(int kind, _Record record, String entity) {
  switch (kind) {
    case 0 when entity == 'minecraft:sign' || entity == 'minecraft:hanging_sign':
      final List<Nbt> lines = <Nbt>[for (int i = 0; i < 4; i++) Nbt.text(record.text())];
      final Nbt side = Nbt.compound(<String, Nbt>{
        'messages': Nbt.list(lines),
        'color': Nbt.text(_dye(record.bytes[record.at])),
        'has_glowing_text': const Nbt.byte(0),
      });
      return <String, Nbt>{'front_text': side, 'back_text': side};
    case 1 when entity == 'minecraft:mob_spawner':
      if (record.bytes.length == 4) return null;
      final String creature = record.text();
      return !_key.hasMatch(creature)
          ? null
          : <String, Nbt>{
              'SpawnData': Nbt.compound(<String, Nbt>{
                'entity': Nbt.compound(<String, Nbt>{'id': Nbt.text(creature)}),
              }),
            };
    case 2 when entity == 'minecraft:banner':
      final int count = record.bytes[3];
      if (count == 0 || record.bytes.length == 4 + 2 * count) return null;
      record.at = 4;
      return <String, Nbt>{
        'patterns': Nbt.list(<Nbt>[
          for (int i = 0; i < count; i++)
            Nbt.compound(<String, Nbt>{
              'color': Nbt.text(_dye(record.bytes[record.at++])),
              'pattern': Nbt.text(record.text()),
            }),
        ]),
      };
    case 3:
      record.text();
      final String table = record.text();
      BigInt seed = BigInt.zero;
      for (int i = 0; i < 8; i++) {
        seed = seed << 8 | BigInt.from(record.bytes[record.at + i]);
      }
      return table.isEmpty ? null : <String, Nbt>{'LootTable': Nbt.text(table), 'LootTableSeed': Nbt.long(seed)};
  }
  return null;
}

/// The fields as JSON. They become what TileEntityNbt of Iris makes of them.
Map<String, Nbt>? _modern(_Record record, String entity) {
  final String block = record.text().toLowerCase();
  if (tileEntities[block.contains(':') ? block : 'minecraft:$block'] != entity) return null;
  // JSON loses whether a number was whole, and the browser the last digits of a long one.
  final Object? fields = jsonDecode(record.text().replaceAllMapped(_numbers, (Match m) => m[0]!.startsWith('"') ? m[0]! : '{"\\u0000":"${m[0]}"}'));
  if (fields is! Map<String, dynamic>) return null;
  const Set<String> position = <String>{'x', 'y', 'z'};
  return _compound(<String, dynamic>{
    for (final MapEntry<String, dynamic> field in fields.entries)
      if (!position.contains(field.key)) field.key: field.value,
  }, '');
}

String? _number(Object? value) => value is Map<String, dynamic> && value.length == 1 ? value['\u0000'] as String? : null;

Map<String, Nbt> _compound(Map<String, dynamic> fields, String parent) => <String, Nbt>{
  for (final String key in fields.keys.toList()..sort())
    if (fields[key] case final Object value) key: _tag(key, parent, value),
};

Nbt _tag(String key, String parent, Object value) {
  if (_number(value) case final String number?) return _typed(tileNumbers[key] ?? _kind(number), number);
  return switch (value) {
    final Map<String, dynamic> fields => Nbt.compound(_compound(fields, key)),
    final List<dynamic> entries => _list(key, parent, entries.nonNulls.toList()),
    final bool flag => Nbt.byte(flag ? 1 : 0),
    _ => Nbt.text('$value'),
  };
}

const List<String> _kinds = <String>['int', 'long', 'double'];

String _kind(String number) {
  if (number.contains(RegExp('[.eE]'))) return 'double';
  final BigInt whole = BigInt.parse(number);
  return whole == whole.toSigned(32) ? 'int' : 'long';
}

Nbt _typed(String kind, String number) {
  if (kind == 'double') return Nbt.double64(double.parse(number));
  if (kind == 'float') return Nbt.float(double.parse(number));
  final BigInt whole = BigInt.tryParse(number) ?? BigInt.from(double.parse(number).truncate());
  if (kind == 'long') return Nbt.long(whole);
  final int short = whole.toSigned(32).toInt();
  return switch (kind) { 'byte' => Nbt.byte(short), 'short' => Nbt.short(short), _ => Nbt.int32(short) };
}

Nbt _list(String key, String parent, List<Object> entries) {
  final List<String> numbers = entries.map(_number).nonNulls.toList();
  final bool whole = entries.isNotEmpty && numbers.length == entries.length;
  if (whole && (key == 'UUID' || key == 'id' && parent == 'profile')) {
    return Nbt.ints(<int>[for (final String number in numbers) _typed('int', number).value as int]);
  }
  if (whole) {
    final String kind = tileNumbers[key] ??
        numbers.map(_kind).reduce((String a, String b) => _kinds.indexOf(a) > _kinds.indexOf(b) ? a : b);
    return Nbt.list(<Nbt>[for (final String number in numbers) _typed(kind, number)]);
  }
  final List<Nbt> tags = <Nbt>[for (final Object entry in entries) _tag(key, parent, entry)];
  // A list has one type, so a mixed one becomes text.
  return tags.map((Nbt tag) => tag.type).toSet().length < 2
      ? Nbt.list(tags)
      : Nbt.list(<Nbt>[for (final Object entry in entries) Nbt.text(_number(entry) ?? '$entry')]);
}
