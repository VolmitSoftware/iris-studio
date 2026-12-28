import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/server/storage_area.dart';

import 'file_mode.dart';

/// The paired servers and their tokens, in a file that only the user reads. Every call reads it
/// again, since a second Studio may be open.
class ServerFile implements StorageArea {
  final File _file;
  const ServerFile(this._file);

  Map<String, String> _load() {
    if (!_file.existsSync()) return <String, String>{};
    try {
      final Object? stored = jsonDecode(_file.readAsStringSync());
      return stored is Map<String, Object?>
          ? <String, String>{
              for (final MapEntry<String, Object?>(:String key, :Object? value) in stored.entries)
                if (value is String) key: value,
            }
          : <String, String>{};
    } on FormatException {
      return <String, String>{};
    }
  }

  void _save(Map<String, String> values) {
    final File next = File('${_file.path}.tmp')..writeAsBytesSync(const <int>[]);
    if (!Platform.isWindows) setFileMode(next.path, 0x180);
    next
      ..writeAsStringSync(jsonEncode(values), flush: true)
      ..renameSync(_file.path);
  }

  @override
  String? getItem(String key) => _load()[key];

  @override
  void setItem(String key, String value) => _save(_load()..[key] = value);

  @override
  void removeItem(String key) {
    final Map<String, String> values = _load();
    if (values.remove(key) != null) _save(values);
  }
}
