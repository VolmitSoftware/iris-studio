import 'dart:io';
import 'dart:typed_data';

import 'block_file.dart';

/// The whole file of [cut], with a schematic packed piece by piece.
Uint8List packBlocks(BlockCut cut, BlockFormat format) {
  final BytesBuilder out = BytesBuilder(copy: false);
  if (format == BlockFormat.object) {
    blockFile(cut, format).forEach(out.add);
    return out.takeBytes();
  }
  final RawZLibFilter gzip = RawZLibFilter.deflateFilter(gzip: true);
  void drain({required bool end}) {
    for (List<int>? part = gzip.processed(flush: end, end: end); part != null; part = gzip.processed(flush: end, end: end)) {
      out.add(part);
    }
  }

  for (final Uint8List piece in blockFile(cut, format)) {
    gzip.process(piece, 0, piece.length);
    drain(end: false);
  }
  drain(end: true);
  return out.takeBytes();
}
