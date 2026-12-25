import 'dart:convert';
import 'dart:typed_data';

import 'block_cut.dart';
import 'preview.dart';

/// Geometry from IrisObjectIO. Tile payloads stay as they are in the file.
/// Coordinates are signed, relative to the model's origin.
class FixedObject {
  final int width, height, depth, tiles;
  final Model model;
  FixedObject._(this.width, this.height, this.depth, this.tiles, this.model);

  factory FixedObject.read(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var pos = 0;
    void require(int length) {
      if (length < 0 || length > bytes.length - pos) {
        throw const FormatException('Truncated Iris object');
      }
    }

    int int32() {
      require(4);
      pos += 4;
      return data.getInt32(pos - 4);
    }

    int int16() {
      require(2);
      pos += 2;
      return data.getInt16(pos - 2);
    }

    String string() {
      require(2);
      final size = data.getUint16(pos);
      pos += 2;
      require(size);
      pos += size;
      // State names are resource identifiers. The file uses DataOutput.writeUTF.
      return utf8.decode(Uint8List.sublistView(bytes, pos - size, pos));
    }

    final width = int32(), height = int32(), depth = int32();
    if (width < 1 || height < 1 || depth < 1) {
      throw const FormatException('Invalid Iris object dimensions');
    }
    const header = 'Iris V2 IOB;';
    final v2 =
        bytes.length >= 26 &&
        data.getUint16(pos) == header.length &&
        ascii.decode(
              Uint8List.sublistView(bytes, 14, 26),
              allowInvalid: true,
            ) ==
            header;
    final palette = <String>[];
    if (v2) {
      string();
      final count = int16();
      if (count < 0) throw const FormatException('Invalid palette size');
      for (var i = 0; i < count; i++) {
        palette.add(string());
      }
    }
    final count = int32();
    if (count < 0 || count > (bytes.length - pos) ~/ 8) {
      throw const FormatException('Invalid Iris block count');
    }
    final List<Voxel> voxels = <Voxel>[];
    const skip = {
      'jigsaw',
      'structure_block',
      'structure_void',
      'moving_piston',
      'air',
      'void_air',
      'cave_air',
    };
    bool drawn(String block) =>
        !skip.contains(block.split('[').first.replaceFirst('minecraft:', ''));
    final List<bool> seen = palette.map(drawn).toList();
    for (var i = 0; i < count; i++) {
      final x = int16(), y = int16(), z = int16();
      final index = v2 ? int16() : 0;
      if (v2 && (index < 0 || index >= palette.length)) {
        throw const FormatException('Unknown object palette entry');
      }
      final block = v2 ? palette[index] : string();
      if (v2 ? !seen[index] : !drawn(block)) continue;
      voxels.add((x: x, y: y, z: z, block: block));
    }
    final tiles = (v2 || pos < bytes.length) ? int32() : 0;
    if (tiles < 0 || tiles > (bytes.length - pos) ~/ 6) {
      throw const FormatException('Invalid tile data count');
    }
    final Model model = Model()
      ..voxels.addAll(ranked(ranked(voxels, (Voxel v) => v.x + v.z), (Voxel v) => v.y))
      ..tiles.addAll(_tiles(bytes, pos, tiles))
      ..file = bytes;
    return FixedObject._(width, height, depth, tiles, model);
  }
}

/// The width, height and depth that an object file gives itself.
(int, int, int) objectSize(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  return (data.getInt32(0), data.getInt32(4), data.getInt32(8));
}

final RegExp _key = RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$');

/// The tile records from [at] to the end of the file, or none where they do not add up to it.
List<BlockTile> _tiles(Uint8List bytes, int at, int count) {
  final ByteData data = ByteData.sublistView(bytes);
  String text(int from) => String.fromCharCodes(bytes, from + 2, from + 2 + data.getUint16(from));
  int after(int from, int texts) {
    for (; texts > 0; texts--) {
      from += 2 + data.getUint16(from);
    }
    return from;
  }

  // Old files number the patterns of a banner and the creature of a spawner.
  int patterns(int from, int count) {
    int end = from;
    for (int i = 0; i < count; i++) {
      if (end + 3 > bytes.length || end + 3 + data.getUint16(end + 1) > bytes.length || !_key.hasMatch(text(end + 1))) return from + 2 * count;
      end = after(end + 1, 1);
    }
    return end;
  }

  int end(int from) => switch (data.getInt16(from)) {
    0 => after(from + 2, 4) + 1,
    1 => from + 4 + data.getUint16(from + 2) <= bytes.length && _key.hasMatch(text(from + 2)) ? after(from + 2, 1) : from + 4,
    2 => patterns(from + 4, bytes[from + 3]),
    3 => after(from + 2, 2) + 8,
    // The key of a block and its settings as JSON.
    _ => after(from, 2),
  };
  final List<BlockTile> tiles = <BlockTile>[];
  try {
    for (; count > 0; count--) {
      final int next = end(at + 6);
      tiles.add((x: data.getInt16(at), y: data.getInt16(at + 2), z: data.getInt16(at + 4), data: Uint8List.sublistView(bytes, at + 6, next)));
      at = next;
    }
  } on ArgumentError {
    return const <BlockTile>[];
  }
  return at == bytes.length ? tiles : const <BlockTile>[];
}

/// The block states of an object without its blocks. An object in the old format has none.
List<String> objectBlocks(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  if (bytes.length < 28 || data.getUint16(12) != 12 || String.fromCharCodes(bytes, 14, 21) != 'Iris V2') return const <String>[];
  final List<String> blocks = <String>[];
  int at = 28;
  for (int left = data.getInt16(26); left > 0 && at + 2 <= bytes.length; left--) {
    final int end = at + 2 + data.getUint16(at);
    if (end > bytes.length) break;
    blocks.add(String.fromCharCodes(bytes, at + 2, end));
    at = end;
  }
  return blocks;
}

/// Writes newly constructed template geometry. Imported objects always retain
/// their original bytes, including any block entities this writer cannot emit.
Uint8List encodeFixedObject(
  int width,
  int height,
  int depth,
  Iterable<Voxel> cells,
) {
  final w = BytesBuilder(copy: false);
  void short(int value) {
    if (value < -32768 || value > 32767) {
      throw const FormatException('Coordinate or palette is too large.');
    }
    w.add((ByteData(2)..setInt16(0, value)).buffer.asUint8List());
  }

  void number(int value) =>
      w.add((ByteData(4)..setInt32(0, value)).buffer.asUint8List());
  void text(String value) {
    final bytes = ascii.encode(value);
    short(bytes.length);
    w.add(bytes);
  }

  if ([width, height, depth].any((i) => i < 1 || i > 65535)) {
    throw const FormatException('Invalid object dimensions');
  }
  final palette = <String, int>{};
  final coords = <(int, int, int)>{};
  final data = cells.toList();
  for (final v in data) {
    final x = v.x + width ~/ 2, y = v.y + height ~/ 2, z = v.z + depth ~/ 2;
    if (x < 0 ||
        x >= width ||
        y < 0 ||
        y >= height ||
        z < 0 ||
        z >= depth ||
        !coords.add((x, y, z))) {
      throw const FormatException('Repeated or out-of-bounds object cell');
    }
    palette.putIfAbsent(v.block, () => palette.length);
  }
  number(width);
  number(height);
  number(depth);
  text('Iris V2 IOB;');
  short(palette.length);
  palette.keys.forEach(text);
  number(data.length);
  for (final v in data) {
    short(v.x);
    short(v.y);
    short(v.z);
    short(palette[v.block]!);
  }
  number(0);
  return w.takeBytes();
}
