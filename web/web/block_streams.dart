import 'dart:typed_data';

import 'package:iris_studio/block_file.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketch_codec.dart';

import 'archive_streams.dart';

/// What [area] holds inside [box], as a message for [runBlocks].
Parcel blockParcel(RegionVolume area, SliceBox box, BlockFormat format) => Parcel.blocks(area.cut(box), format);

/// The whole file of the blocks in [parcel], with a schematic packed piece by piece.
Future<Parcel> runBlocks(Parcel parcel) async {
  final (BlockCut cut, BlockFormat format) = parcel.toBlocks();
  final Iterable<Uint8List> pieces = blockFile(cut, format);
  if (format == BlockFormat.schematic) return _file(await gzip(pieces));
  final BytesBuilder out = BytesBuilder(copy: false);
  pieces.forEach(out.add);
  return _file(out.takeBytes());
}

Parcel _file(Uint8List bytes) => Parcel(const <String, dynamic>{}, <TypedData>[bytes]);
