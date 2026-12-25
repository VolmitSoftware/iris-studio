import 'dart:convert';
import 'dart:typed_data';

import 'object_file.dart';
import 'preview.dart';

/// The blocks of an object file that can be seen. Tile payloads stay as they are in the file.
/// Coordinates are signed, relative to the model's origin.
class FixedObject {
  final int width, height, depth, tiles;
  final Model model;
  FixedObject._(this.width, this.height, this.depth, this.tiles, this.model);

  factory FixedObject.read(Uint8List bytes) {
    final ObjectFile file = ObjectFile.read(bytes);
    final List<bool> seen = _seen(file);
    final Int16List cells = file.cells;
    final List<Voxel> voxels = <Voxel>[
      for (int i = 0; i < cells.length; i += 4)
        if (seen[cells[i + 3]])
          (x: cells[i], y: cells[i + 1], z: cells[i + 2], block: file.palette[cells[i + 3]]),
    ];
    final Model model = Model()
      ..voxels.addAll(ranked(ranked(voxels, (Voxel v) => v.x + v.z), (Voxel v) => v.y))
      ..tiles.addAll(file.tiles)
      ..file = bytes;
    return FixedObject._(file.width, file.height, file.depth, file.tiles.length, model);
  }
}

const Set<String> _skipped = <String>{
  'jigsaw',
  'structure_block',
  'structure_void',
  'moving_piston',
  'air',
  'void_air',
  'cave_air',
};

/// Whether Iris places each block state of an object.
List<bool> _seen(ObjectFile file) => <bool>[
  for (final String block in file.palette) !_skipped.contains(block.split('[').first.replaceFirst('minecraft:', '')),
];

/// Those of the [spots] where an object file has a block.
Set<(int, int, int)> filledSpots(Uint8List bytes, Set<(int, int, int)> spots) {
  final ObjectFile file = ObjectFile.read(bytes);
  final List<bool> seen = _seen(file);
  final Int16List cells = file.cells;
  return <(int, int, int)>{
    for (int i = 0; i < cells.length; i += 4)
      if (spots.contains((cells[i], cells[i + 1], cells[i + 2])) && seen[cells[i + 3]]) (cells[i], cells[i + 1], cells[i + 2]),
  };
}

/// The width, height and depth that an object file gives itself.
(int, int, int) objectSize(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  return (data.getInt32(0), data.getInt32(4), data.getInt32(8));
}

/// The block states of an object without its blocks. A file that Iris cannot load has none.
List<String> objectBlocks(Uint8List bytes) {
  if (bytes.length < 28 || !isObjectFile(bytes)) return const <String>[];
  final ByteData data = ByteData.sublistView(bytes);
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

/// Writes an object of new blocks. Imported objects always retain their original
/// bytes, including any block entities this writer cannot emit.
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
