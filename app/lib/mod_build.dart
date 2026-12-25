/// What Iris needs to build a thing of a mod itself.
library;

import 'atlas.dart' show Json;

/// What Iris needs to build it itself, or why it cannot.
class ModBuild {
  /// Pack path to Json or Uint8List.
  final Map<String, Object> files;

  /// What goes into the list named by [list] of a biome, region or dimension.
  final List<Json> entries;
  final String list;

  /// What differs from the original, one short fact each.
  final List<String> notes;
  final String? refusal;
  const ModBuild({
    this.files = const <String, Object>{},
    this.entries = const <Json>[],
    this.list = '',
    this.notes = const <String>[],
    this.refusal,
  });
}
