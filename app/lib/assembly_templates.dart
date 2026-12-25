import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;

/// Structures of saved objects one can start from, as tool/assemblies.py packs them.
class AssemblyTemplates {
  final Map<String, Map<String, Uint8List>> _templates = <String, Map<String, Uint8List>>{};
  AssemblyTemplates(Map<String, Uint8List> bundle) {
    for (final MapEntry<String, Uint8List> file in bundle.entries) {
      final int end = file.key.indexOf('/');
      (_templates[file.key.substring(0, end)] ??= <String, Uint8List>{})[file.key.substring(end + 1)] = file.value;
    }
  }

  Iterable<String> get names => _templates.keys;

  /// The files of a new structure [key]: the structure first, then the objects that only it uses
  /// and their doors.
  Map<String, Object> files(String name, String key) {
    final Map<String, Uint8List> files = _templates[name]!;
    final Json structure = jsonDecode(utf8.decode(files['structure.json']!)) as Json;
    final Json assembly = (structure['layout'] as Json)['assembly'] as Json;
    for (final Json piece in <Object?>[...?assembly['start'], ...?assembly['pieces'], ...?assembly['caps']].cast<Json>()) {
      piece['place'] = <String>[for (final Object? object in piece['place'] as List<dynamic>) '$key/$object'];
    }
    return <String, Object>{
      'structures/$key.json': structure,
      for (final MapEntry<String, Uint8List> file in files.entries)
        if (file.key.split('/') case <String>[final String folder, final String object]) '$folder/$key/$object': file.value,
    };
  }
}
