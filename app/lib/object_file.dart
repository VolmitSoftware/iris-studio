import 'dart:convert';
import 'dart:typed_data';

import 'block_cut.dart';
import 'iris_engine.dart' show IrisObjectIO;
import 'nbt.dart';

const String _header = 'Iris V2 IOB;';

/// Whether [bytes] start like an object that Iris can load.
bool isObjectFile(Uint8List bytes) =>
    bytes.length >= 26 && bytes[12] == 0 && bytes[13] == _header.length && String.fromCharCodes(bytes, 14, 26) == _header;

/// Everything in an object file, air and tile data included. What was not changed is
/// written back byte for byte. Coordinates are relative to the origin of the object.
class ObjectFile {
  /// The box that the file gives itself. Some files have blocks one step outside of it.
  final int width, height, depth;

  /// The block states in the order of the file, also those that no block has.
  final List<String> palette;

  /// Four numbers for each block: x, y, z and the place in [palette].
  final Int16List cells;
  final List<BlockTile> tiles;
  const ObjectFile(this.width, this.height, this.depth, this.palette, this.cells, this.tiles);

  int get length => cells.length ~/ 4;

  factory ObjectFile.read(Uint8List bytes) {
    final ByteData data = ByteData.sublistView(bytes);
    int at = 0;
    int skip(int length) {
      if (length < 0 || length > bytes.length - at) throw const FormatException('Truncated Iris object');
      at += length;
      return at - length;
    }

    int number() => data.getInt32(skip(4));
    // The file uses DataOutput.writeUTF.
    String text() {
      final int length = data.getUint16(skip(2)), from = skip(length);
      return utf8.decode(Uint8List.sublistView(bytes, from, from + length));
    }

    final int width = number(), height = number(), depth = number();
    if (width < 1 || height < 1 || depth < 1) throw const FormatException('Invalid Iris object dimensions');
    if (!isObjectFile(bytes)) throw const FormatException('This object has an old format that Iris cannot load.');
    text();
    final int states = data.getInt16(skip(2));
    if (states < 0) throw const FormatException('Invalid palette size');
    final List<String> palette = <String>[for (int i = 0; i < states; i++) text()];
    final int count = number();
    if (count < 0 || count > (bytes.length - at) ~/ 8) throw const FormatException('Invalid Iris block count');
    final Int16List cells = Int16List(count * 4);
    final int blocks = skip(count * 8);
    for (int i = 0; i < cells.length; i++) {
      cells[i] = data.getInt16(blocks + i * 2);
    }
    for (int i = 3; i < cells.length; i += 4) {
      if (cells[i] < 0 || cells[i] >= palette.length) throw const FormatException('Unknown object palette entry');
    }
    final int records = number();
    if (records < 0 || records > (bytes.length - at) ~/ 6) throw const FormatException('Invalid tile data count');

    // The key of a block and its settings as JSON.
    Uint8List tile() {
      final int from = at, key = data.getUint16(skip(2));
      if (key < 4) throw const FormatException('The tile data of this object has an old format that Iris cannot load.');
      skip(key);
      skip(data.getUint16(skip(2)));
      return Uint8List.sublistView(bytes, from, at);
    }

    return ObjectFile(width, height, depth, palette, cells, <BlockTile>[
      for (int i = 0; i < records; i++)
        (x: data.getInt16(skip(2)), y: data.getInt16(skip(2)), z: data.getInt16(skip(2)), data: tile()),
    ]);
  }

  /// The file as Iris writes it.
  Uint8List write() {
    if (palette.length > IrisObjectIO.MAX_PALETTE_ENTRIES) {
      throw FormatException('${palette.length} block states are too many for an Iris object, which holds up to ${IrisObjectIO.MAX_PALETTE_ENTRIES}.');
    }
    final NbtWriter out = NbtWriter()
      ..number(width)
      ..number(height)
      ..number(depth)
      ..text(_header)
      ..short(palette.length);
    palette.forEach(out.text);
    out
      ..number(length)
      ..bytes(_swapped(cells))
      ..number(tiles.length);
    for (final BlockTile tile in tiles) {
      out
        ..short(tile.x)
        ..short(tile.y)
        ..short(tile.z)
        ..bytes(tile.data);
    }
    return out.take();
  }

  static Uint8List _swapped(Int16List numbers) {
    final ByteData data = ByteData(numbers.length * 2);
    for (int i = 0; i < numbers.length; i++) {
      data.setInt16(i * 2, numbers[i]);
    }
    return data.buffer.asUint8List();
  }
}
