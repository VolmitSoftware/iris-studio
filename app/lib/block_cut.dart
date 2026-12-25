import 'dart:typed_data';

/// The files that blocks can leave Studio in.
enum BlockFormat { schematic, object }

/// What an object file says about one block, in the bytes that follow its position.
typedef BlockTile = ({int x, int y, int z, Uint8List data});

/// The blocks of a box as vertical runs. The columns go along x first, then along z.
final class BlockCut {
  final int width, height, length;

  /// Where the lowest corner stands, in the world or around the origin of an object.
  final int x, y, z;
  final List<String> palette;

  /// The place in [palette] times 65536, plus the layer where the run starts.
  final Uint32List runs;

  /// The first run of each column, and after them the end of the last.
  final Uint32List offsets;

  /// Counted from the lowest corner.
  final List<BlockTile> tiles;

  const BlockCut({
    required this.width,
    required this.height,
    required this.length,
    required this.x,
    required this.y,
    required this.z,
    required this.palette,
    required this.runs,
    required this.offsets,
    required this.tiles,
  });
}
