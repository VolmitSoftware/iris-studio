/// Several edits of a pack that end as one step.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'pack.dart';

/// A copy that can be changed. Bytes stay as they are.
Object? copyOf(Object? value) => switch (value) {
  final Uint8List bytes => bytes,
  final Json json => <String, dynamic>{for (final MapEntry<String, dynamic> each in json.entries) each.key: copyOf(each.value)},
  final List<Object?> list => <Object?>[for (final Object? each in list) copyOf(each)],
  _ => value,
};

bool sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Json && b is Json) {
    return a.length == b.length && a.entries.every((MapEntry<String, dynamic> each) => b.containsKey(each.key) && sameJson(each.value, b[each.key]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// The JSON of a file of the pack, or null when it has none.
Object? documentIn(Pack pack, String file) {
  final Uint8List? bytes = pack.files[file];
  if (bytes == null || !file.endsWith('.json')) return null;
  try {
    return jsonDecode(utf8.decode(bytes, allowMalformed: true));
  } on FormatException {
    return null;
  }
}

class PackDraft {
  final Pack pack;
  final Map<String, Object?> _changed = <String, Object?>{};
  PackDraft(this.pack);

  bool has(String file) => _changed.containsKey(file) ? _changed[file] != null : pack.files.containsKey(file);

  /// Whether [file] was opened or written.
  bool changed(String file) => _changed.containsKey(file);

  /// The JSON of [file] to change in place. Null for a missing or damaged one. It is a copy because
  /// in a browser the maps of a decoder are of another type once they were written to.
  Object? open(String file) => _changed.containsKey(file) ? _changed[file] : switch (documentIn(pack, file)) {
    null => null,
    final Object document => _changed[file] = copyOf(document),
  };
  Json? object(String file) => asJson(open(file));

  /// The JSON or the bytes of a file.
  void put(String file, Object data) => _changed[file] = copyOf(data);
  void remove(String file) => _changed[file] = null;

  /// Files that say the same as before keep their bytes.
  Pack finish() {
    final Map<String, Uint8List?> edits = <String, Uint8List?>{};
    _changed.forEach((String file, Object? data) {
      final Uint8List? before = pack.files[file];
      if (data == null) {
        if (before != null) edits[file] = null;
      } else if (data is Uint8List) {
        if (!identical(before, data)) edits[file] = data;
      } else if (before == null || !sameJson(documentIn(pack, file), data)) {
        edits[file] = encodeDocument(data);
      }
    });
    return edits.isEmpty ? pack : pack.edit(edits);
  }
}

/// The list [name] of [owner], new when there is none.
List<Object?> listIn(Json owner, String name) {
  final Object? list = owner[name];
  if (list is List<Object?>) return list;
  return owner[name] = <Object?>[?list];
}

/// Removes entries of a list, and the list when nothing is left of it.
bool dropFrom(Json owner, String name, bool Function(Object? entry) drop) {
  final Object? list = owner[name];
  if (list is! List<Object?>) return false;
  final int before = list.length;
  list.removeWhere(drop);
  if (list.length == before) return false;
  if (list.isEmpty) owner.remove(name);
  return true;
}
