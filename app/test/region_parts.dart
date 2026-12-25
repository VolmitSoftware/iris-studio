import 'dart:typed_data';

/// Where a chunk of a region lies in its parts.
int chunkAt(int dx, int dz) => dx * 32 + dz;
Iterable<int> chunksFrom(int first, int count) => Iterable<int>.generate(count, (int i) => first + i);

/// A part of a region as the generator sends it. Its chunks are of [block] from the floor to the roof,
/// or have the [runs] of each column over the palette of [block] and [others].
Uint8List regionPart(int x, int z, String block,
    {Iterable<int> land = const <int>[], Iterable<int> complete = const <int>[], int floor = 0, int height = 16,
    List<String> others = const <String>[], List<int> Function(int column)? runs}) {
  final List<int> places = <int>[...land, for (final int chunk in complete) chunk + 1024];
  final List<String> palette = <String>[block, ...others];
  final BytesBuilder part = BytesBuilder()
    ..add((ByteData(24)
          ..setUint32(0, 0x49525032)
          ..setInt32(4, x)
          ..setInt32(8, z)
          ..setInt32(12, floor)
          ..setUint16(16, height)
          ..setUint16(18, places.length)
          ..setUint32(20, palette.length))
        .buffer
        .asUint8List());
  for (final String name in palette) {
    part.add(<int>[0, name.length, ...name.codeUnits]);
  }
  final List<int> blocks = <int>[
    for (int i = 0; i < 256; i++) ...?runs?.call(i),
    if (runs == null) for (int i = 0; i < 256; i++) 0,
  ];
  final ByteData table = ByteData(places.length * 8);
  for (final (int i, int place) in places.indexed) {
    table
      ..setUint32(i * 8, place)
      ..setUint32(i * 8 + 4, blocks.length);
  }
  part.add(table.buffer.asUint8List());
  final Uint8List columns = Uint32List.fromList(blocks).buffer.asUint8List();
  for (int i = 0; i < places.length; i++) {
    part.add(columns);
  }
  return part.takeBytes();
}

/// Every chunk of a region filled with [block], as one finished volume.
Uint8List filledRegion(int x, int z, String block) =>
    (ByteData(26 + block.length + 1024 * 256 * 4)
          ..setUint32(0, 0x49525331)
          ..setInt32(4, x)
          ..setInt32(8, z)
          ..setUint16(16, 16)
          ..setUint16(18, 32)
          ..setUint32(20, 1)
          ..setUint16(24, block.length))
        .buffer
        .asUint8List()
      ..setAll(26, block.codeUnits);
