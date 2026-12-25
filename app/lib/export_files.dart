import 'dart:typed_data';

import 'distribution.dart';
import 'hidden_names.dart';
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';
import 'schema_export.dart';
import 'unused_files.dart';

/// The pack of [index] as the [options] change it. Only formats that hold a
/// folder to go on editing take the project files, which need the [schemas].
/// Only a [compiled] pack, which nobody edits, can hide the names of its objects.
Future<Pack> exportFiles(ResourceIndex index, ExportOptions options, {Schemas? schemas, bool compiled = false}) async {
  final Pack pack = options.removeUnused ? (await unusedFiles(index)).without(index.pack) : index.pack;
  if (compiled && options.hideObjects) return hideObjectNames(index, pack);
  if (!options.editorFiles || schemas == null) return pack;
  final Map<String, Uint8List> project = await editorProject(await _indexed(pack, index, schemas), schemas);
  return pack.edit(<String, Uint8List?>{...project});
}

/// [index], or that of [pack] when files are gone from it.
Future<ResourceIndex> _indexed(Pack pack, ResourceIndex index, Schemas schemas) async {
  if (identical(pack, index.pack)) return index;
  final PackInspector inspector = PackInspector(schemas);
  await inspector.prepare(pack);
  return inspector.index(pack);
}
