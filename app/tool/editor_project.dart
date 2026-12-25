import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/schema_export.dart';

/// Writes the project files of VSCode and Zed into a pack folder.
Future<void> main(List<String> args) async {
  final Directory root = Directory(args.single);
  final Map<String, Uint8List> files = <String, Uint8List>{
    for (final FileSystemEntity item in root.listSync(recursive: true, followLinks: false))
      if (item is File) item.path.substring(root.path.length + 1).replaceAll(Platform.pathSeparator, '/'): item.readAsBytesSync(),
  }..removeWhere((String path, Uint8List bytes) => path.startsWith('.'));
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack pack = Pack.open(files);
  final Map<String, Uint8List> project = await editorProject(inspector.index(pack), inspector.schemas);
  for (final MapEntry<String, Uint8List> file in project.entries) {
    File('${root.path}/${file.key}')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(file.value);
  }
  stdout.writeln(workspaceFile(pack.key));
}
