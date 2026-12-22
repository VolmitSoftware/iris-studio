import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;

/// Named files with a JSON head in one block of bytes. A null file stands for
/// a removed one.
class FileRecord {
  final Json head;
  final Map<String, Uint8List?> files;
  const FileRecord(this.head, this.files);

  Uint8List encode() {
    final Uint8List text = utf8.encode(
      jsonEncode(<String, dynamic>{
        ...head,
        'files': <List<dynamic>>[
          for (final MapEntry<String, Uint8List?> file in files.entries)
            <dynamic>[file.key, file.value?.length ?? -1],
        ],
      }),
    );
    int length = 4 + text.length;
    for (final Uint8List? data in files.values) {
      length += data?.length ?? 0;
    }
    final Uint8List bytes = Uint8List(length);
    ByteData.sublistView(bytes).setUint32(0, text.length, Endian.little);
    int at = 4;
    bytes.setAll(at, text);
    at += text.length;
    for (final Uint8List data in files.values.nonNulls) {
      bytes.setAll(at, data);
      at += data.length;
    }
    return bytes;
  }

  /// Every file gets a buffer of its own.
  factory FileRecord.decode(Uint8List bytes) {
    const FormatException damaged = FormatException('Damaged draft record');
    if (bytes.length < 4) throw damaged;
    int at = 4 + ByteData.sublistView(bytes).getUint32(0, Endian.little);
    if (at > bytes.length) throw damaged;
    final Object? head = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 4, at)),
    );
    if (head is! Json) throw damaged;
    final Object? listed = head.remove('files');
    if (listed is! List) throw damaged;
    final Map<String, Uint8List?> files = <String, Uint8List?>{};
    for (final Object? file in listed) {
      if (file case [final String path, final int length]
          when length < 0 || at + length <= bytes.length) {
        files[path] = length < 0 ? null : bytes.sublist(at, at += length);
      } else {
        throw damaged;
      }
    }
    if (at != bytes.length) throw damaged;
    return FileRecord(head, files);
  }
}
