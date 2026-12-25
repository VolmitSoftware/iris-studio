import 'dart:convert';
import 'dart:typed_data';

/// One reason why a studio world kept its old files, with the settings that it names.
typedef ReloadProblem = ({String text, List<({String file, List<Object> trail})> places});

// Iris calls a file by its path, which can start on the server's disk, or by its type and its key.
final RegExp _file = RegExp(r"([\w.-]+(?:/[\w.-]+)+\.(?:json|iob|png))\b|\b([A-Za-z]+)(?: [a-z]+)? '([\w./-]+)'"),
    _setting = RegExp(r"[.:]? ?([A-Za-z]\w*(?:\[\d+\])*(?:\.[A-Za-z]\w*(?:\[\d+\])*)*)"),
    _step = RegExp(r'\w+');

ReloadProblem reloadProblem(String text, Map<String, Uint8List> files) => (text: text, places: placesIn(text, files));

/// The files of the pack that [text] names, each with the setting that comes after it.
List<({String file, List<Object> trail})> placesIn(String text, Map<String, Uint8List> files) {
  final Map<String, ({String file, List<Object> trail})> places = <String, ({String file, List<Object> trail})>{};
  for (final Match match in _file.allMatches(text)) {
    final String? file = match[1] == null ? _ofType(match[2]!, match[3]!, files) : _inPack(match[1]!, files);
    if (file == null) continue;
    final List<Object> trail = _trail(files[file]!, file, _setting.matchAsPrefix(text, match.end)?[1] ?? '');
    places['$file $trail'] = (file: file, trail: trail);
  }
  return places.values.toList();
}

String? _inPack(String path, Map<String, Uint8List> files) {
  for (String file = path; ; file = file.substring(file.indexOf('/') + 1)) {
    if (files.containsKey(file)) return file;
    if (!file.contains('/')) return null;
  }
}

/// "Biome" stands for the folder biomes, "Loot table" for loot.
String? _ofType(String type, String key, Map<String, Uint8List> files) {
  final String start = type.toLowerCase(), end = '/$key.json';
  for (final String file in files.keys) {
    if (file.startsWith(start) && file.endsWith(end) && file.indexOf('/') == file.length - end.length) return file;
  }
  return null;
}

/// The part of [setting] that the file has.
List<Object> _trail(Uint8List bytes, String file, String setting) {
  if (setting.isEmpty || !file.endsWith('.json')) return const <Object>[];
  dynamic value;
  try {
    value = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return const <Object>[];
  }
  final List<Object> trail = <Object>[];
  for (final Match match in _step.allMatches(setting)) {
    final Object step = value is List ? int.tryParse(match[0]!) ?? -1 : match[0]!;
    if (value is Map && value.containsKey(step) || step is int && step >= 0 && step < (value as List<dynamic>).length) {
      value = value[step];
      trail.add(step);
    } else {
      break;
    }
  }
  return trail;
}
