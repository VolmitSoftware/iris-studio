import 'dart:convert';
import 'dart:typed_data';

import 'iris_tiles.dart';
import 'nbt.dart';
import 'snbt.dart';

final RegExp _numbers = RegExp(r'"(?:[^"\\]|\\.)*"|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?');

/// The block entity of [block] with what [data] says about it in an object file.
/// Nothing where the two do not fit.
(String, Map<String, Nbt>)? tileEntity(String block, Uint8List data) {
  final String? entity = tileEntities[block.split('[').first];
  if (entity == null) return null;
  try {
    final Map<String, Nbt>? fields = _fields(_Record(data), entity);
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

/// The fields as JSON. They become what TileEntityNbt of Iris makes of them.
Map<String, Nbt>? _fields(_Record record, String entity) {
  final String block = record.text().toLowerCase();
  if (tileEntities[block.contains(':') ? block : 'minecraft:$block'] != entity) return null;
  // JSON loses whether a number was whole, and the browser the last digits of a long one.
  final Object? fields = jsonDecode(record.text().replaceAllMapped(_numbers, (Match m) => m[0]!.startsWith('"') ? m[0]! : '{"\\u0000":"${m[0]}"}'));
  if (fields is! Map<String, dynamic>) return null;
  if (fields.remove(_whole) case final String text) {
    try {
      return readSnbt(text)..removeWhere((String key, _) => _position.contains(key));
    } on FormatException {
      // The fields beside it say the same without the types.
    }
  }
  return _compound(<String, dynamic>{
    for (final MapEntry<String, dynamic> field in fields.entries)
      if (!_position.contains(field.key)) field.key: field.value,
  }, '');
}

const Set<String> _position = <String>{'x', 'y', 'z'};

/// Iris on a mod loader also keeps the block entity as text here, with all types.
const String _whole = 'nbt';

/// The record of a block entity for an object file, as Iris on a mod loader writes it.
/// Null where the block has none or [fields] say nothing.
Uint8List? tileData(String block, Map<String, Nbt> fields) {
  final String key = block.split('[').first;
  final Map<String, Nbt> own = <String, Nbt>{
    for (final MapEntry<String, Nbt> field in fields.entries)
      if (!_position.contains(field.key) && field.key != 'id') field.key: field.value,
  };
  if (!tileEntities.containsKey(key) || own.isEmpty) return null;
  Uint8List? record({required bool typed}) {
    final StringBuffer json = StringBuffer();
    _json(Nbt.compound(own), json, typed && !own.containsKey(_whole) ? snbt(Nbt.compound(own)) : null);
    final Uint8List text = javaText('$json');
    return text.length > 65535 ? null : (NbtWriter()..text(key)..text('$json')).take();
  }

  return record(typed: true) ?? record(typed: false) ?? (throw const FormatException('A text of the tile data is too long.'));
}

void _json(Nbt tag, StringBuffer out, [String? whole]) {
  void all<T>(Iterable<T> entries, void Function(T entry) write) {
    bool first = true;
    for (final T entry in entries) {
      if (!first) out.write(',');
      first = false;
      write(entry);
    }
  }

  switch (tag.value) {
    case final Map<String, Nbt> fields:
      out.write('{');
      all(fields.entries, (MapEntry<String, Nbt> field) {
        out.write('${jsonEncode(field.key)}:');
        _json(field.value, out);
      });
      if (whole != null) out.write('${fields.isEmpty ? '' : ','}${jsonEncode(_whole)}:${jsonEncode(whole)}');
      out.write('}');
    case final List<Nbt> entries:
      out.write('[');
      all(entries, (Nbt entry) => _json(entry, out));
      out.write(']');
    case final Uint8List bytes:
      out.write('[${Int8List.sublistView(bytes).join(',')}]');
    case final List<Object> numbers:
      out.write('[${numbers.join(',')}]');
    case final String text:
      out.write(jsonEncode(text));
    case final Object number:
      out.write(tag.type == NbtType.float || tag.type == NbtType.double64 ? decimal(number as double) : number);
  }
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
