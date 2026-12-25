import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

void main(List<String> args) {
  final PackInspector inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  for (final arg in args) {
    final root = Directory(arg);
    final files = <String, Uint8List>{};
    for (final item
        in root
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()) {
      final name = item.path
          .substring(root.path.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      if (!name.split('/').contains('.git')) {
        files[name] = item.readAsBytesSync();
      }
    }
    final pack = Pack.open(files);
    final ResourceIndex index = inspector.index(pack);
    final Set<String> errors = index.exportErrors, warnings = index.warnings;
    stdout.writeln(
      '${pack.key} · ${files.length} files, ${errors.length} errors, '
      '${warnings.length} warnings, ${index.detached.length} unused files',
    );
    stdout.writeln(errors.followedBy(warnings).followedBy(index.detached.map((String path) => '$path   Unused')).join('\n'));
    final roundTrip = Pack.unzip(pack.zip());
    for (final entry in files.entries) {
      final data = roundTrip.files[entry.key]!;
      if (data.length != entry.value.length) {
        throw StateError('Length changed for ${entry.key}');
      }
      for (var i = 0; i < data.length; i++) {
        if (data[i] != entry.value[i]) {
          throw StateError('Byte $i changed for ${entry.key}');
        }
      }
    }
    stdout.writeln('Verified every file in ${pack.key}');
  }
}
