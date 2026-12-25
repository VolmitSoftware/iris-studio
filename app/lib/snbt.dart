import 'dart:typed_data';

import 'nbt.dart';

final RegExp _plain = RegExp(r'^[A-Za-z0-9._+-]+$'),
    _number = RegExp(r'^([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)([bBsSlLfFdD]?)$');

/// [tag] as the game writes it in commands, with the type of every number.
String snbt(Nbt tag) {
  final StringBuffer out = StringBuffer();
  _write(tag, out);
  return '$out';
}

String _quoted(String text) => '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// A double with a point or an exponent, also where it was compiled to JavaScript.
String decimal(double value) {
  final String text = '$value';
  return text.contains(RegExp('[.eEN]')) || value.isInfinite ? text : '$text.0';
}

void _write(Nbt tag, StringBuffer out) {
  final Object value = tag.value;
  void all<T>(String open, Iterable<T> entries, void Function(T entry) write, String close) {
    out.write(open);
    bool first = true;
    for (final T entry in entries) {
      if (!first) out.write(',');
      first = false;
      write(entry);
    }
    out.write(close);
  }

  switch (tag.type) {
    case NbtType.end:
      break;
    case NbtType.byte:
      out.write('${value}b');
    case NbtType.short:
      out.write('${value}s');
    case NbtType.int32:
      out.write(value);
    case NbtType.long:
      out.write('${value}L');
    case NbtType.float:
      out.write('${decimal(value as double)}f');
    case NbtType.double64:
      out.write('${decimal(value as double)}d');
    case NbtType.text:
      out.write(_quoted(value as String));
    case NbtType.bytes:
      all('[B;', Int8List.sublistView(value as Uint8List), (int byte) => out.write('${byte}b'), ']');
    case NbtType.ints:
      all('[I;', value as List<int>, out.write, ']');
    case NbtType.longs:
      all('[L;', value as List<BigInt>, (BigInt long) => out.write('${long}L'), ']');
    case NbtType.list:
      all('[', value as List<Nbt>, (Nbt entry) => _write(entry, out), ']');
    case NbtType.compound:
      all('{', (value as Map<String, Nbt>).entries, (MapEntry<String, Nbt> field) {
        out
          ..write(_plain.hasMatch(field.key) ? field.key : _quoted(field.key))
          ..write(':');
        _write(field.value, out);
      }, '}');
  }
}

/// The compound that [text] describes. Throws a FormatException for anything else.
Map<String, Nbt> readSnbt(String text) {
  final _Snbt input = _Snbt(text);
  final Nbt root = input.value(0);
  input.space();
  if (root.type != NbtType.compound || input.at < text.length) throw _unreadable;
  return root.value as Map<String, Nbt>;
}

const FormatException _unreadable = FormatException('Unreadable tile data');

class _Snbt {
  final String text;
  int at = 0;
  _Snbt(this.text);

  String get _next => at < text.length ? text[at] : throw _unreadable;

  void space() {
    while (at < text.length && ' \t\r\n'.contains(text[at])) {
      at++;
    }
  }

  bool _take(String mark) {
    space();
    if (!text.startsWith(mark, at)) return false;
    at += mark.length;
    return true;
  }

  String _word() {
    space();
    final String first = _next;
    if (first == '"' || first == "'") {
      final StringBuffer out = StringBuffer();
      for (at++; _next != first; at++) {
        if (_next == r'\') at++;
        out.write(_next);
      }
      at++;
      return '$out';
    }
    final int start = at;
    while (at < text.length && !',:]}'.contains(text[at]) && text[at] != ' ') {
      at++;
    }
    if (at == start) throw _unreadable;
    return text.substring(start, at);
  }

  List<T> _all<T>(String end, T Function() read) {
    final List<T> entries = <T>[];
    if (_take(end)) return entries;
    do {
      entries.add(read());
    } while (_take(','));
    return _take(end) ? entries : throw _unreadable;
  }

  Nbt value(int depth) {
    if (depth > 512) throw _unreadable;
    if (_take('{')) {
      return Nbt.compound(<String, Nbt>{
        for (final (String name, Nbt value) in _all('}', () {
          final String name = _word();
          return _take(':') ? (name, value(depth + 1)) : throw _unreadable;
        }))
          name: value,
      });
    }
    if (_take('[B;')) return Nbt.bytes(Uint8List.fromList(<int>[for (final BigInt byte in _whole()) byte.toInt()]));
    if (_take('[I;')) return Nbt.ints(<int>[for (final BigInt number in _whole()) number.toInt()]);
    if (_take('[L;')) return Nbt.longs(_whole());
    if (_take('[')) return Nbt.list(_all(']', () => value(depth + 1)));
    space();
    final bool quoted = _next == '"' || _next == "'";
    final String word = _word();
    return quoted ? Nbt.text(word) : _plainValue(word);
  }

  List<BigInt> _whole() => _all(']', () {
    final String word = _word(), digits = word.replaceFirst(RegExp(r'[bBsSlL]$'), '');
    return BigInt.tryParse(digits) ?? (throw _unreadable);
  });
}

Nbt _plainValue(String word) {
  if (word == 'true' || word == 'false') return Nbt.byte(word == 'true' ? 1 : 0);
  final RegExpMatch? match = _number.firstMatch(word);
  if (match == null) return Nbt.text(word);
  final String digits = match[1]!, kind = match[2]!.toLowerCase();
  if (kind == 'f') return Nbt.float(double.parse(digits));
  final BigInt? whole = BigInt.tryParse(digits);
  if (kind == 'd' || kind.isEmpty && whole == null) return Nbt.double64(double.parse(digits));
  if (whole == null) return Nbt.text(word);
  return switch (kind) {
    'b' => Nbt.byte(whole.toSigned(8).toInt()),
    's' => Nbt.short(whole.toSigned(16).toInt()),
    'l' => Nbt.long(whole),
    _ => whole == whole.toSigned(32) ? Nbt.int32(whole.toInt()) : Nbt.long(whole),
  };
}
