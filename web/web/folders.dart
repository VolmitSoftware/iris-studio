import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'archive_streams.dart' show isDocument, together;

/// Reads [files] in the order of the map. [early] gets the documents, which
/// the result holds too, before the objects are read.
Future<Map<String, Uint8List>> readFolder(
  Map<String, web.Blob> files, [
  void Function(Map<String, Uint8List> documents)? early,
]) async {
  final Map<String, Uint8List> read = <String, Uint8List>{};
  Future<void> readAll({required bool documents}) {
    final List<String> names = <String>[
      for (final String name in files.keys)
        if (isDocument(name) == documents) name,
    ];
    return together(names.length, (int i) async {
      final JSArrayBuffer buffer = await files[names[i]]!.arrayBuffer().toDart;
      read[names[i]] = buffer.toDart.asUint8List();
    });
  }

  await readAll(documents: true);
  early?.call(Map<String, Uint8List>.of(read));
  await readAll(documents: false);
  return <String, Uint8List>{
    for (final String name in files.keys) name: read[name]!,
  };
}
