import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/zip.dart';

const String firstSha = '7a4c9b42dd6416191f29c4c3346673ecb1e6ad94', secondSha = 'c8aa75ee86c268ef50a156a51de05aea1d5fe03a';

/// The files as GitHub archives them: in a folder, with the commit as the comment.
Uint8List githubZip(Map<String, Uint8List> files, {String root = 'overworld-master', String comment = firstSha}) {
  final Uint8List zip = writeZip(<String, Uint8List>{
    for (final MapEntry<String, Uint8List> file in files.entries) '$root/${file.key}': file.value,
  });
  final Uint8List bytes = Uint8List.fromList(<int>[...zip, ...latin1.encode(comment)]);
  ByteData.sublistView(bytes).setUint16(zip.length - 2, comment.length, Endian.little);
  return bytes;
}
