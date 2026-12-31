/// The keys behind the names. Iris finds a file by its key, and people only type a name.
library;

import 'object_doors.dart' show partnerOf;
import 'pack.dart' show identifier;
import 'pack_kinds.dart' show typeNoun;
import 'pack_paths.dart';
import 'schema.dart';

const List<(String, String)> _plain = <(String, String)>[
  ('àáâãåāăą', 'a'), ('äæ', 'ae'), ('çćĉċč', 'c'), ('ďđð', 'd'), ('èéêëēĕėęě', 'e'), ('ĝğġģ', 'g'),
  ('ĥħ', 'h'), ('ìíîïĩīĭįı', 'i'), ('ĵ', 'j'), ('ķ', 'k'), ('ĺļľŀł', 'l'), ('ñńņňŉ', 'n'),
  ('òóôõōŏő', 'o'), ('öøœ', 'oe'), ('ŕŗř', 'r'), ('śŝşš', 's'), ('ß', 'ss'), ('ţťŧ', 't'), ('þ', 'th'),
  ('ùúûũūŭůűų', 'u'), ('ü', 'ue'), ('ŵ', 'w'), ('ýÿŷ', 'y'), ('źżž', 'z'),
];
final Map<String, String> _letters = <String, String>{
  for (final (String letters, String plain) in _plain)
    for (final String letter in letters.split('')) letter: plain,
};
final RegExp _between = RegExp('[^a-z0-9]+'), _ends = RegExp(r'^-+|-+$');
const int _longest = 48;

/// "old-stone-tower" for "Old stone tower". It is empty when [name] has no letter that a key
/// can have.
String slug(String name) {
  final String text = name.toLowerCase().split('').map((String letter) => _letters[letter] ?? letter).join();
  final String key = text.replaceAll("'", '').replaceAll(_between, '-').replaceAll(_ends, '');
  return key.length <= _longest ? key : key.substring(0, _longest).replaceAll(_ends, '');
}

/// The last part of the key of [file], such as "canopy" for procedural/trees/canopy.json.
String stemOf(String file) {
  final int start = file.lastIndexOf('/') + 1, end = file.lastIndexOf('.');
  return file.substring(start, end <= start ? file.length : end);
}

/// An unused path for a file of [type] called [name]. Its last part is unique within the
/// type, because Iris also finds some files by it alone.
///
/// Iris takes an object for a tree when its key starts with trees/, the [folder] of trees.
String freeFile(PackPaths paths, String type, String name, {String folder = ''}) => _free(
  paths,
  folder: folder.isEmpty ? type : '$type/$folder',
  type: type,
  ending: '.${extensionFor(type)}',
  stem: _stem(name, typeNoun(type)),
);

/// The path of [file] when it is called [name], beside where it is. It stays when the key
/// says [name] already.
String renamedFile(PackPaths paths, String file, String name, {required String title}) {
  final String stem = stemOf(file), next = _stem(name, stem);
  if (next == slug(stem) || next == slug(title)) return file;
  return _beside(paths, file, next, but: file);
}

/// An unused path beside [file] for a copy of it called [name].
String copiedFile(PackPaths paths, String file, String name) => _beside(paths, file, _stem(name, stemOf(file)));

String _stem(String name, String otherwise) => <String>[slug(name), slug(otherwise), 'new'].firstWhere((String key) => key.isNotEmpty);

String _beside(PackPaths paths, String file, String stem, {String but = ''}) {
  final int slash = file.lastIndexOf('/');
  final String last = file.substring(slash + 1);
  final int dot = last.lastIndexOf('.');
  return _free(
    paths,
    folder: slash < 0 ? '' : file.substring(0, slash),
    type: Schemas.forPath(file),
    ending: dot <= 0 ? '' : last.substring(dot),
    stem: stem,
    but: but,
  );
}

String _free(PackPaths paths, {
  required String folder,
  required String type,
  required String ending,
  required String stem,
  String but = '',
}) {
  assert(identifier.hasMatch(stem), stem);
  final String start = folder.isEmpty ? '' : '$folder/';
  // An object and its doors have one key, so neither takes that of another's.
  final String? partner = partnerOf('$start$stem$ending'), butPartner = partnerOf(but);
  final Set<String> stems = <String>{
    for (final String each in <String>[type, if (partner != null) Schemas.forPath(partner)])
      for (final String file in paths.byType[each] ?? const <String>[])
        if (file != but && file != butPartner) stemOf(file).toLowerCase(),
  };
  // Two paths that only differ in case are one file on many disks.
  final Set<String> beside = <String>{
    for (final String file in paths.files)
      if (file != but && file.length > start.length && file.startsWith(start)) file.toLowerCase(),
  };
  String key = stem;
  for (int n = 2; stems.contains(key) || beside.contains('$start$key$ending'.toLowerCase()); n++) {
    key = '$stem-$n';
  }
  return '$start$key$ending';
}
