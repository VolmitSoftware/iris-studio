import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/zip.dart';

import 'lib/engine.dart';

Future<void> main(List<String> args) async {
  final home = File('../build/engine-path').readAsStringSync().trim();
  final engine = Engine(home);
  final schemas = Schemas(
    repositoryBundle('..', 'iris/editor'),
  );
  final inspector = PackInspector(schemas);
  void verify(bool ok, String message) {
    if (!ok) throw StateError(message);
  }

  final pack =
      (Creation(Foundation.blank)
            ..key = 'plain'
            ..name = 'Flower fields')
          .build();
  try {
    final invalid = pack.remove('regions/starter.json');
    final invalidReport = await engine.prepareExport(
      invalid,
      const ExportRequest(ExportKind.validate),
    );
    verify(
      invalidReport.errors.isNotEmpty && invalidReport.product == null,
      'Invalid dimension unexpectedly passed.',
    );
    for (final file in args) {
      final source = Pack.unzip(File('../build/$file.zip').readAsBytesSync());
      final selected = distributionFiles(inspector.index(source));
      final report = await engine.prepareExport(
        selected,
        const ExportRequest(ExportKind.package),
      );
      verify(report.errors.isEmpty, '$file   ${report.errors}');
      final bytes = report.product!;
      File('../build/${source.key}.iris').writeAsBytesSync(bytes);
      final reopened = Pack.unzip(bytes);
      verify(
        reopened.files.containsKey('package.json'),
        'Missing package manifest',
      );
      verify(inspector.index(reopened).errors.isEmpty, 'Broken links in $file');
      final chunk = await engine.generate(reopened, 1337, 0, 0);
      stdout.writeln(
        '$file   ${reopened.files.length} files   ${chunk.height} levels',
      );
    }
    for (final (mode, version) in [
      ('overworld', minecraftVersion),
      ('preset', '26.3'),
      ('dimension', minecraftVersion),
    ]) {
      final req = ExportRequest(
        ExportKind.datapack,
        mode: mode,
        version: version,
      );
      final result = await engine.prepareExport(pack, req);
      verify(result.errors.isEmpty, '$mode   ${result.errors}');
      final Map<String, Uint8List> files = unzip(result.product!);
      verify(
        files.containsKey('pack.mcmeta') &&
            files.keys.any((k) => k.contains('worldgen/biome/')),
        'Invalid output',
      );
      File('../build/${req.filename(pack.key)}')
          .writeAsBytesSync(result.product!);
      stdout.writeln(
        '$mode   $version   ${files.length} files   ${result.diagnostics.length} diagnostics',
      );
    }
    final caves =
        (Creation(Foundation.cavernous)
              ..key = 'cave'
              ..name = 'Cavern')
            .build();
    final result = await engine.prepareExport(
      caves,
      const ExportRequest(ExportKind.datapack),
    );
    verify(
      result.errors.isNotEmpty && result.product == null,
      'Expected cave rejection.',
    );
    stdout.writeln(
      'Unsupported cave request rejected with ${result.errors.first}',
    );
  } finally {
    await engine.close();
  }
}
