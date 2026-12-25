import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/zip.dart';

const int _maxFiles = 65535, _maxBytes = 512 << 20;

/// The datapack in the folder [path] as a ZIP. Null when it is no datapack.
Future<Uint8List?> packDatapack(String path) => Isolate.run(() {
  if (!File('$path/pack.mcmeta').existsSync()) return null;
  final Map<String, Uint8List> files = <String, Uint8List>{};
  int size = 0;
  for (final FileSystemEntity file in Directory(path).listSync(recursive: true, followLinks: false)) {
    final String name = file.path.substring(path.length + 1).replaceAll(Platform.pathSeparator, '/');
    if (file is! File || name.split('/').any((String part) => part.startsWith('.'))) continue;
    size += file.lengthSync();
    if (files.length == _maxFiles || size > _maxBytes) throw const FormatException('This datapack is too large.');
    files[name] = file.readAsBytesSync();
  }
  return writeZip(files);
});
