import 'dart:convert';
import 'dart:typed_data';

/// Reads NBT for the tests, apart from the writer. A list keeps the type of its entries.
class NbtReader {
  final Uint8List bytes;
  final ByteData _data;
  int at = 0;
  NbtReader(this.bytes) : _data = ByteData.sublistView(bytes);

  /// The name and the value of the root, which has to fill all bytes.
  static (String, Map<String, Object>) root(Uint8List bytes) {
    final NbtReader reader = NbtReader(bytes);
    if (reader._byte() != 10) throw const FormatException('The root is no compound');
    final String name = reader._text();
    final Map<String, Object> value = reader._value(10) as Map<String, Object>;
    if (reader.at != bytes.length) throw FormatException('${bytes.length - reader.at} bytes follow the root');
    return (name, value);
  }

  int _byte() => bytes[at++];

  int _int() {
    at += 4;
    return _data.getInt32(at - 4);
  }

  String _text() {
    final int length = _data.getUint16(at);
    at += 2 + length;
    return utf8.decode(Uint8List.sublistView(bytes, at - length, at));
  }

  Object _value(int type) {
    switch (type) {
      case 1:
        return Tagged('byte', _data.getInt8(at++));
      case 2:
        at += 2;
        return Tagged('short', _data.getInt16(at - 2));
      case 3:
        return _int();
      case 4:
        at += 8;
        return Tagged('long', _data.getInt64(at - 8));
      case 5:
        at += 4;
        return Tagged('float', _data.getFloat32(at - 4));
      case 6:
        at += 8;
        return _data.getFloat64(at - 8);
      case 7:
        final int length = _int();
        at += length;
        return Uint8List.sublistView(bytes, at - length, at);
      case 8:
        return _text();
      case 9:
        final int kind = _byte(), length = _int();
        return <Object>[for (int i = 0; i < length; i++) _value(kind)];
      case 10:
        final Map<String, Object> entries = <String, Object>{};
        for (int kind = _byte(); kind != 0; kind = _byte()) {
          final String name = _text();
          if (entries.containsKey(name)) throw FormatException('Repeated name: $name');
          entries[name] = _value(kind);
        }
        return entries;
      case 11:
        final int length = _int();
        return Int32List.fromList(<int>[for (int i = 0; i < length; i++) _int()]);
      default:
        throw FormatException('Unknown type: $type');
    }
  }
}

/// A number whose type matters: byte, short, long or float.
class Tagged {
  final String type;
  final num value;
  const Tagged(this.type, this.value);
  @override
  bool operator ==(Object other) => other is Tagged && other.type == type && other.value == value;
  @override
  int get hashCode => Object.hash(type, value);
  @override
  String toString() => '$type $value';
}

/// A schematic of version 2 as its readers understand it.
class ReadSchematic {
  final int width, height, length;
  final List<int> offset;
  final Map<String, Object> root;
  final Map<int, String> _names;
  final Uint32List _cells;
  ReadSchematic._(this.width, this.height, this.length, this.offset, this.root, this._names, this._cells);

  factory ReadSchematic(Uint8List bytes) {
    final (String name, Map<String, Object> root) = NbtReader.root(bytes);
    if (name != 'Schematic' || root['Version'] != 2) throw const FormatException('No schematic of version 2');
    int side(String name) => ((root[name]! as Tagged).value as int) & 65535;
    final int width = side('Width'), height = side('Height'), length = side('Length');
    final Uint8List data = root['BlockData']! as Uint8List;
    final Uint32List cells = Uint32List(width * height * length);
    int at = 0;
    for (int i = 0; i < cells.length; i++) {
      int value = 0, shift = 0;
      while (true) {
        final int byte = data[at++];
        value |= (byte & 127) << shift;
        shift += 7;
        if (byte < 128) break;
      }
      cells[i] = value;
    }
    if (at != data.length) throw FormatException('${data.length - at} bytes follow the blocks');
    final Map<int, String> names = <int, String>{
      for (final MapEntry<String, Object> entry in (root['Palette']! as Map<String, Object>).entries) entry.value as int: entry.key,
    };
    if (names.length != root['PaletteMax'] || !<int>[for (int i = 0; i < names.length; i++) i].every(names.containsKey)) {
      throw const FormatException('The palette has gaps');
    }
    return ReadSchematic._(width, height, length, (root['Offset']! as Int32List).toList(), root, names, cells);
  }

  int get states => _names.length;
  String block(int x, int y, int z) => _names[_cells[x + z * width + y * width * length]]!;
  int number(String name) => (root['Metadata']! as Map<String, Object>)[name]! as int;
  List<Map<String, Object>> get tiles => (root['BlockEntities'] as List<Object>? ?? <Object>[]).cast<Map<String, Object>>();
}
