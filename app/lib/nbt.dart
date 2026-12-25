import 'dart:convert';
import 'dart:typed_data';

/// The place of a type is its number in the format.
enum NbtType { end, byte, short, int32, long, float, double64, bytes, text, list, compound, ints, longs }

/// A value of Minecraft's binary format with its type.
final class Nbt {
  final NbtType type;

  /// An int, a BigInt for a long, a double, a String, a Uint8List, a List of int, of BigInt or of Nbt, or a Map.
  final Object value;
  const Nbt.byte(int this.value) : type = NbtType.byte;
  const Nbt.short(int this.value) : type = NbtType.short;
  const Nbt.int32(int this.value) : type = NbtType.int32;
  const Nbt.long(BigInt this.value) : type = NbtType.long;
  const Nbt.float(double this.value) : type = NbtType.float;
  const Nbt.double64(double this.value) : type = NbtType.double64;
  const Nbt.text(String this.value) : type = NbtType.text;
  const Nbt.bytes(Uint8List this.value) : type = NbtType.bytes;
  const Nbt.ints(List<int> this.value) : type = NbtType.ints;
  const Nbt.longs(List<BigInt> this.value) : type = NbtType.longs;

  /// All of one type.
  const Nbt.list(List<Nbt> this.value) : type = NbtType.list;
  const Nbt.compound(Map<String, Nbt> this.value) : type = NbtType.compound;
}

/// Writes tags one after another, big-endian.
final class NbtWriter {
  final BytesBuilder _out = BytesBuilder();
  Uint8List take() => _out.takeBytes();

  void add(String name, Nbt tag) {
    open(tag.type, name);
    _value(tag);
  }

  /// A tag whose value follows.
  void open(NbtType type, String name) {
    _out.addByte(type.index);
    text(name);
  }

  void close() => _out.addByte(NbtType.end.index);

  void number(int value) => _data(4, (ByteData data) => data.setInt32(0, value));

  void _data(int size, void Function(ByteData data) fill) {
    final ByteData data = ByteData(size);
    fill(data);
    _out.add(data.buffer.asUint8List());
  }

  void _long(BigInt value) {
    final BigInt long = value.toUnsigned(64);
    number((long >> 32).toInt());
    number((long & BigInt.from(0xffffffff)).toInt());
  }

  void short(int value) => _data(2, (ByteData data) => data.setInt16(0, value));

  void bytes(Uint8List value) => _out.add(value);

  /// The length and the characters, as an object file holds them too.
  void text(String value) {
    final Uint8List bytes = javaText(value);
    if (bytes.length > 65535) throw const FormatException('A text of the tile data is too long.');
    short(bytes.length);
    _out.add(bytes);
  }

  void _value(Nbt tag) {
    final Object value = tag.value;
    switch (tag.type) {
      case NbtType.byte:
        _out.addByte((value as int) & 255);
      case NbtType.short:
        short(value as int);
      case NbtType.int32:
        number(value as int);
      case NbtType.long:
        _long(value as BigInt);
      case NbtType.float:
        _data(4, (ByteData data) => data.setFloat32(0, value as double));
      case NbtType.double64:
        _data(8, (ByteData data) => data.setFloat64(0, value as double));
      case NbtType.text:
        text(value as String);
      case NbtType.ints:
        final List<int> ints = value as List<int>;
        number(ints.length);
        ints.forEach(number);
      case NbtType.bytes:
        final Uint8List bytes = value as Uint8List;
        number(bytes.length);
        _out.add(bytes);
      case NbtType.longs:
        final List<BigInt> longs = value as List<BigInt>;
        number(longs.length);
        longs.forEach(_long);
      case NbtType.list:
        final List<Nbt> entries = value as List<Nbt>;
        _out.addByte((entries.isEmpty ? NbtType.end : entries.first.type).index);
        number(entries.length);
        entries.forEach(_value);
      case NbtType.compound:
        (value as Map<String, Nbt>).forEach(add);
        close();
      case NbtType.end:
        throw UnsupportedError('${tag.type}');
    }
  }
}

/// UTF-8 as Java writes it: the zero takes two bytes, and what lies above U+FFFF two groups of three.
Uint8List javaText(String text) {
  if (!text.codeUnits.any((int unit) => unit == 0 || unit >= 0xd800 && unit < 0xe000)) return utf8.encode(text);
  return Uint8List.fromList(<int>[
    for (final int unit in text.codeUnits)
      if (unit > 0 && unit < 0x80)
        unit
      else ...<int>[
        if (unit < 0x800) 0xc0 | unit >> 6 else ...<int>[0xe0 | unit >> 12, 0x80 | unit >> 6 & 63],
        0x80 | unit & 63,
      ],
  ]);
}

String readJavaText(Uint8List bytes) {
  final List<int> units = <int>[];
  for (int i = 0; i < bytes.length;) {
    final int first = bytes[i++];
    if (first < 0x80) {
      units.add(first);
    } else if (first < 0xe0) {
      units.add((first & 31) << 6 | bytes[i++] & 63);
    } else {
      units.add((first & 15) << 12 | (bytes[i] & 63) << 6 | bytes[i + 1] & 63);
      i += 2;
    }
  }
  return String.fromCharCodes(units);
}
