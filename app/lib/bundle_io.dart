import 'dart:io';
import 'dart:typed_data';

import 'bundle.dart';

/// App data from a checkout, for command-line tools and tests.
Map<String, Uint8List> repositoryBundle(String repository, String name) {
  final File file = File('$repository/app/lib/assets/$name.gz');
  if (name.startsWith('iris/') && !file.existsSync()) throw StateError('Run tool/data.sh for ${file.path}.');
  return readBundle(Uint8List.fromList(gzip.decode(file.readAsBytesSync())));
}
