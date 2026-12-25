import 'dart:math' as math;
import 'dart:typed_data';

import 'block_cut.dart';
import 'iris_engine.dart' show IrisObjectFrameReader, IrisObjectIO;
import 'iris_release.dart';
import 'nbt.dart';
import 'preview.dart' show isAir;
import 'tile_entity.dart';

export 'block_cut.dart';

const int _piece = 1 << 16;
const String _header = 'Iris V2 IOB;';

/// The file of [cut] piece by piece, so that a region never stands in memory block by block.
/// A schematic still has to be packed with gzip.
Iterable<Uint8List> blockFile(BlockCut cut, BlockFormat format) => switch (format) {
  BlockFormat.schematic => _schematic(cut),
  BlockFormat.object => _object(cut),
};

/// Version 2 of the Sponge format, the newest one that WorldEdit, Litematica and Iris all read.
Iterable<Uint8List> _schematic(BlockCut cut) sync* {
  final _States states = _States(cut);
  states.names.sort((String a, String b) => switch (states.counts[b]!.compareTo(states.counts[a]!)) {
    0 => states.found[a]!.compareTo(states.found[b]!),
    final int order => order,
  });
  int size = 0;
  for (final (int id, String name) in states.names.indexed) {
    size += states.counts[name]! * (id < 1 << 7 ? 1 : id < 1 << 14 ? 2 : 3);
  }
  if (size > 0x7fffffff) throw FormatException('${_grouped(cut.width * cut.height * cut.length)} blocks are too many for a schematic. Cut it smaller.');
  final NbtWriter out = NbtWriter()
    ..open(NbtType.compound, 'Schematic')
    ..add('Version', const Nbt.int32(2))
    ..add('DataVersion', const Nbt.int32(dataVersion))
    // WorldEdit pastes the box this far from the player, and at the offset itself with -o.
    ..add('Metadata', Nbt.compound(<String, Nbt>{
      'WEOffsetX': Nbt.int32(-(cut.width ~/ 2)),
      'WEOffsetY': const Nbt.int32(0),
      'WEOffsetZ': Nbt.int32(-(cut.length ~/ 2)),
    }))
    ..add('Offset', Nbt.ints(<int>[cut.x, cut.y, cut.z]))
    ..add('Width', Nbt.short(cut.width))
    ..add('Height', Nbt.short(cut.height))
    ..add('Length', Nbt.short(cut.length))
    ..add('PaletteMax', Nbt.int32(states.names.length))
    ..add('Palette', Nbt.compound(<String, Nbt>{
      for (final (int id, String name) in states.names.indexed) name: Nbt.int32(id),
    }))
    ..open(NbtType.bytes, 'BlockData')
    ..number(size);
  yield out.take();
  final _Layers layers = _Layers(cut, states.ids);
  while (layers.more) {
    yield layers.next();
  }
  final List<Nbt> tiles = <Nbt>[
    for (final BlockTile tile in cut.tiles)
      if (tileEntity(cut.blockAt(tile.x, tile.y, tile.z), tile.data) case (final String id, final Map<String, Nbt> data))
        Nbt.compound(<String, Nbt>{
          'Pos': Nbt.ints(<int>[tile.x, tile.y, tile.z]),
          'Id': Nbt.text(id),
          ...data,
        }),
  ];
  if (tiles.isNotEmpty) out.add('BlockEntities', Nbt.list(tiles));
  out.close();
  yield out.take();
}

/// The file of an Iris object. It leaves air out, as Iris does when it saves one.
Iterable<Uint8List> _object(BlockCut cut) sync* {
  final _States states = _States(cut);
  states.names.removeWhere(isAir);
  int blocks = 0, tiles = 0;
  for (final String name in states.names) {
    blocks += states.counts[name]!;
  }
  for (final BlockTile tile in cut.tiles) {
    tiles += 6 + tile.data.length;
  }
  if (blocks == 0) throw const FormatException('There are no blocks in this cut.');
  final NbtWriter names = NbtWriter();
  states.names.forEach(names.text);
  final Uint8List palette = names.take();
  final ByteData head = ByteData(28)
    ..setInt32(0, cut.width)
    ..setInt32(4, cut.height)
    ..setInt32(8, cut.length)
    ..setInt16(12, _header.length)
    ..setInt16(26, states.names.length);
  for (int i = 0; i < _header.length; i++) {
    head.setUint8(14 + i, _header.codeUnitAt(i));
  }
  final int room = (IrisObjectFrameReader.MAX_FILE_BYTES - head.lengthInBytes - palette.length - tiles) ~/ 8 - 1;
  for (final (int found, int most, String what) in <(int, int, String)>[
    (blocks, room, 'blocks'),
    (states.names.length, IrisObjectIO.MAX_PALETTE_ENTRIES, 'block states'),
    (cut.tiles.length, IrisObjectFrameReader.MAX_TILE_COUNT, 'blocks with contents'),
  ]) {
    if (found > most) throw FormatException('${_grouped(found)} $what are too many for an Iris object, which holds up to ${_grouped(most)}. Cut it smaller.');
  }
  yield head.buffer.asUint8List();
  yield palette;
  yield (ByteData(4)..setInt32(0, blocks)).buffer.asUint8List();
  final _Cells cells = _Cells(cut, states.ids);
  while (cells.more) {
    yield cells.next();
  }
  yield (ByteData(4)..setInt32(0, cut.tiles.length)).buffer.asUint8List();
  for (final BlockTile tile in cut.tiles) {
    yield (ByteData(6)
          ..setInt16(0, tile.x - cut.width ~/ 2)
          ..setInt16(2, tile.y - cut.height ~/ 2)
          ..setInt16(4, tile.z - cut.length ~/ 2))
        .buffer
        .asUint8List();
    yield tile.data;
  }
}

extension on BlockCut {
  /// The end of a run, which is the start of the next one in the same column.
  int end(int run, int column) => run + 1 < offsets[column + 1] ? runs[run + 1] & 65535 : height;

  String blockAt(int x, int y, int z) {
    final int column = z * width + x;
    int run = offsets[column];
    while (end(run, column) <= y) {
      run++;
    }
    return _fullName(palette[runs[run] >>> 16]);
  }
}

String _grouped(int number) => '$number'.replaceAll(RegExp(r'\B(?=(\d{3})+$)'), ',');

String _fullName(String block) {
  final int colon = block.indexOf(':'), states = block.indexOf('[');
  return colon < 0 || states >= 0 && states < colon ? 'minecraft:$block' : block;
}

/// The block states that a cut has, by their full names.
class _States {
  final BlockCut cut;
  final Map<String, int> counts = <String, int>{}, found = <String, int>{};

  /// In the order of their first blocks.
  late final List<String> names;

  _States(this.cut) {
    final List<int> blocks = List<int>.filled(cut.palette.length, 0);
    final List<int> order = <int>[];
    final Uint32List runs = cut.runs;
    for (int column = 0; column + 1 < cut.offsets.length; column++) {
      for (int run = cut.offsets[column]; run < cut.offsets[column + 1]; run++) {
        final int id = runs[run] >>> 16;
        if (blocks[id] == 0) order.add(id);
        blocks[id] += cut.end(run, column) - (runs[run] & 65535);
      }
    }
    for (final int id in order) {
      final String name = _fullName(cut.palette[id]);
      found.putIfAbsent(name, () => found.length);
      counts[name] = (counts[name] ?? 0) + blocks[id];
    }
    names = found.keys.toList();
  }

  /// The place in [names] by the place in the palette of the cut, or 65535 for a block that is left out.
  Uint16List get ids {
    final Map<String, int> places = <String, int>{for (final (int id, String name) in names.indexed) name: id};
    return Uint16List.fromList(<int>[for (final String block in cut.palette) places[_fullName(block)] ?? 65535]);
  }
}

/// The blocks layer by layer as numbers of one byte or more.
class _Layers {
  final BlockCut cut;
  final Uint16List ids;
  final Uint32List _run, _end;
  int _y = 0, _column = 0;
  _Layers(this.cut, this.ids)
    : _run = Uint32List.fromList(Uint32List.sublistView(cut.offsets, 0, cut.offsets.length - 1)),
      _end = Uint32List(cut.offsets.length - 1) {
    for (int column = 0; column < _end.length; column++) {
      _end[column] = cut.end(_run[column], column);
    }
  }

  bool get more => _y < cut.height;

  Uint8List next() {
    final Uint8List out = Uint8List(_piece);
    final Uint32List runs = cut.runs, run = _run, ends = _end;
    final int columns = ends.length;
    int at = 0, y = _y, column = _column;
    while (at <= _piece - 3) {
      if (ends[column] == y) ends[column] = cut.end(++run[column], column);
      int id = ids[runs[run[column]] >>> 16];
      while (id > 127) {
        out[at++] = id & 127 | 128;
        id >>>= 7;
      }
      out[at++] = id;
      if (++column == columns) {
        column = 0;
        if (++y == cut.height) break;
      }
    }
    _y = y;
    _column = column;
    return Uint8List.sublistView(out, 0, at);
  }
}

/// The position and the state of each block, column by column.
class _Cells {
  final BlockCut cut;
  final Uint16List ids;
  int _column = 0, _run = 0, _y = 0;
  _Cells(this.cut, this.ids);

  bool get more => _run < cut.runs.length;

  Uint8List next() {
    final Uint8List out = Uint8List(_piece);
    final ByteData data = ByteData.sublistView(out);
    int at = 0;
    while (at < _piece && more) {
      while (_run == cut.offsets[_column + 1]) {
        _column++;
      }
      final int entry = cut.runs[_run], id = ids[entry >>> 16], end = cut.end(_run, _column);
      int y = math.max(_y, entry & 65535);
      if (id == 65535) y = end;
      final int x = _column % cut.width - cut.width ~/ 2, z = _column ~/ cut.width - cut.length ~/ 2, middle = cut.height ~/ 2;
      for (; y < end && at < _piece; y++, at += 8) {
        data
          ..setInt16(at, x)
          ..setInt16(at + 2, y - middle)
          ..setInt16(at + 4, z)
          ..setInt16(at + 6, id);
      }
      _y = y;
      if (y < end) break;
      _run++;
      _y = 0;
    }
    return Uint8List.sublistView(out, 0, at);
  }
}
