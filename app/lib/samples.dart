import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'pack.dart';
import 'preview.dart';

/// Offline Iris output for one template, kept outside its authoring files.
class TerrainSamples {
  final Map<String, Uint8List> _files;
  TerrainSamples(this._files);

  static String fingerprint(Pack pack) {
    final files = pack.files.keys.toList()..sort();
    return sha256
        .convert(
          encodeDocument({
            for (final file in files)
              file: sha256.convert(pack.files[file]!).toString(),
          }),
        )
        .toString();
  }

  int get count => _files.keys.where((String name) => name.endsWith('.bin')).length;
  Chunk chunk(int index) => Chunk.read(_files['$index.bin']!);
  String get version => String.fromCharCodes(_files['source']!);
}

class GalleryView {
  int location = 0;
  Chunk? _chunk;

  void select(int next) {
    location = next;
    _chunk = null;
  }

  Chunk load(TerrainSamples samples) => _chunk ??= samples.chunk(location);
}
