import 'dart:typed_data';

import 'inflate.dart';
import 'nbt.dart';

/// The game stops at the same depth.
const int _deepest = 512;

const FormatException _damaged = FormatException('The file is damaged.');

/// The name and the fields of the root of an NBT file, packed with gzip or not.
/// Arrays of bytes stay views of the file.
(String, Map<String, Nbt>) readNbt(Uint8List file) {
  final Uint8List bytes = _isGzip(file) ? gunzip(file) : file;
  final _NbtInput input = _NbtInput(bytes);
  try {
    if (input.type() != NbtType.compound) throw _damaged;
    final String name = input.text();
    return (name, input.value(NbtType.compound, 0).value as Map<String, Nbt>);
    // The compiled browser client has no RangeError for a typed list.
  } on ArgumentError {
    throw _damaged;
  }
}

bool _isGzip(Uint8List file) => file.length > 2 && file[0] == 0x1f && file[1] == 0x8b;

/// More than any build that a pack can hold.
const int _largest = 512 << 20;

Uint8List gunzip(Uint8List file) {
  if (file.length < 18 || !_isGzip(file) || file[2] != 8) throw _damaged;
  final int flags = file[3];
  int at = 10;
  if (flags & 4 != 0) at += 2 + (file[at] | file[at + 1] << 8);
  for (final int text in const <int>[8, 16]) {
    if (flags & text == 0) continue;
    while (at < file.length && file[at] != 0) {
      at++;
    }
    at++;
  }
  if (flags & 2 != 0) at += 2;
  if (at >= file.length - 8) throw _damaged;
  final int size = ByteData.sublistView(file).getUint32(file.length - 4, Endian.little);
  if (size > _largest) throw const FormatException('The file is too large.');
  return inflate(Uint8List.sublistView(file, at, file.length - 8), size);
}

class _NbtInput {
  final Uint8List _bytes;
  final ByteData _data;
  int _at = 0;
  _NbtInput(this._bytes) : _data = ByteData.sublistView(_bytes);

  int _skip(int length) {
    if (length < 0 || length > _bytes.length - _at) throw _damaged;
    _at += length;
    return _at - length;
  }

  NbtType type() {
    final int number = _bytes[_skip(1)];
    return number < NbtType.values.length ? NbtType.values[number] : throw _damaged;
  }

  int _number() => _data.getInt32(_skip(4));

  /// A length that the rest of the file has room for, at [size] bytes each.
  int _count(int size) {
    final int count = _number();
    return count < 0 || count * size > _bytes.length - _at ? throw _damaged : count;
  }

  BigInt _long() {
    final int at = _skip(8);
    return BigInt.from(_data.getInt32(at)) << 32 | BigInt.from(_data.getUint32(at + 4));
  }

  String text() {
    final int length = _data.getUint16(_skip(2)), at = _skip(length);
    return readJavaText(Uint8List.sublistView(_bytes, at, at + length));
  }

  Nbt value(NbtType type, int depth) {
    if (depth > _deepest) throw _damaged;
    switch (type) {
      case NbtType.end:
        throw _damaged;
      case NbtType.byte:
        return Nbt.byte(_data.getInt8(_skip(1)));
      case NbtType.short:
        return Nbt.short(_data.getInt16(_skip(2)));
      case NbtType.int32:
        return Nbt.int32(_number());
      case NbtType.long:
        return Nbt.long(_long());
      case NbtType.float:
        return Nbt.float(_data.getFloat32(_skip(4)));
      case NbtType.double64:
        return Nbt.double64(_data.getFloat64(_skip(8)));
      case NbtType.text:
        return Nbt.text(text());
      case NbtType.bytes:
        final int length = _count(1), at = _skip(length);
        return Nbt.bytes(Uint8List.sublistView(_bytes, at, at + length));
      case NbtType.ints:
        final Int32List ints = Int32List(_count(4));
        for (int i = 0; i < ints.length; i++) {
          ints[i] = _number();
        }
        return Nbt.ints(ints);
      case NbtType.longs:
        return Nbt.longs(<BigInt>[for (int left = _count(8); left > 0; left--) _long()]);
      case NbtType.list:
        final NbtType kind = this.type();
        final int length = _count(kind == NbtType.end ? 0 : 1);
        if (kind == NbtType.end && length > 0) throw _damaged;
        return Nbt.list(<Nbt>[for (int i = 0; i < length; i++) value(kind, depth + 1)]);
      case NbtType.compound:
        final Map<String, Nbt> fields = <String, Nbt>{};
        for (NbtType kind = this.type(); kind != NbtType.end; kind = this.type()) {
          final String name = text();
          fields[name] = value(kind, depth + 1);
        }
        return Nbt.compound(fields);
    }
  }
}
