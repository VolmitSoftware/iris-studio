import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';

/// Pack paths use slashes even when these checks read a folder on Windows.
Map<String, Uint8List> checkFiles(Directory folder, {bool resourcesOnly = false}) {
  final String root = folder.path;
  final int start = root.length + (root.endsWith('/') || root.endsWith(Platform.pathSeparator) ? 0 : 1);
  final files = <String, Uint8List>{};
  for (final File file in folder.listSync(recursive: true, followLinks: false).whereType<File>()) {
    final path = file.path.substring(start).replaceAll(Platform.pathSeparator, '/');
    if (path.split('/').contains('.git')) continue;
    if (resourcesOnly && (path.startsWith('.') || !path.contains('/'))) continue;
    files[path] = file.readAsBytesSync();
  }
  return files;
}

Pack checkPack(Directory folder) => Pack(
  folder.uri.pathSegments.lastWhere((String part) => part.isNotEmpty),
  checkFiles(folder, resourcesOnly: true),
);
