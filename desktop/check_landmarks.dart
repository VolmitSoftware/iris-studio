import 'dart:io';
import 'dart:math';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/export_files.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/structure_replay.dart';

import 'lib/engine.dart';

/// Verify the complete catalog with Iris, including the compiled copy.
Future<void> main() async {
  final catalog = LandscapeCatalog(
    repositoryBundle('..', 'landscapes'),
  );
  final draft = Creation(Foundation.blank, catalog: catalog)
    ..name = 'Landmark survey'
    ..key = 'landmark-survey'
    ..spacing = 14
    ..landmarks.addAll(catalog.landmarks.keys);
  final pack = draft.build();
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  final index = inspector.index(pack);
  if (index.exportErrors.isNotEmpty) {
    throw StateError(index.exportErrors.join('\n'));
  }
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  try {
    final result = await engine.prepareExport(
      await exportFiles(index, const ExportOptions(removeUnused: true)),
      const ExportRequest(ExportKind.package),
    );
    if (result.errors.isNotEmpty) throw StateError(result.errors.join('\n'));
    final reopened = Pack.unzip(result.product!);
    for (final Landmark item in catalog.landmarks.values) {
      final List<String> models = pack.files.keys.where((String file) => file.startsWith('objects/${item.id}/')).toList();
      final Set<String> waiting = models.toSet();
      // Neighbouring seeds draw the same object, seeds far apart do not.
      final Random seeds = Random(1337);
      for (int round = 0; waiting.isNotEmpty; round++) {
        final StructureReplay replay = StructureReplay.read(
          await engine.assemble(reopened, 1337, 'structures/${item.id}.json', seeds.nextInt(1 << 32)),
        );
        if (replay.steps.length != 1 || round > 99) {
          throw StateError('${item.name}: ${replay.outcome}, without ${waiting.join(', ')}');
        }
        waiting.remove(replay.steps.single.path);
      }
      stdout.writeln('Assembled ${item.name} with ${models.length} models from the compiled pack.');
    }
    final chunk = await engine.generate(reopened, 1337, 0, 0);
    stdout.writeln('Generated ${chunk.height} levels.');
    File('../build/${pack.key}.iris').writeAsBytesSync(result.product!);
    File('../build/${pack.key}.zip').writeAsBytesSync(pack.zip());
  } finally {
    await engine.close();
  }
}
