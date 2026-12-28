import 'dart:async';
import 'dart:convert';

import 'iris_data.dart';
import 'server/server_files.dart';

/// Reads the ids of the server that the open project comes from, in the background. The app has
/// ids of its own, so a read that fails changes nothing and is not reported. The ids of the last
/// session count until the server answers.
class ServerCatalog {
  final void Function(LiveCatalog? catalog) _use;
  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key, String value) _write;
  ServerFiles? _files;
  String? _digest;
  // Reads are numbered. An answer counts unless a later one came first.
  int _asked = 0, _answered = 0;
  ServerCatalog(this._use, this._read, this._write);

  /// The server of the open project, or null when it has none.
  void follow(ServerFiles? files) {
    if (identical(files, _files)) return;
    _files = files;
    _answered = _asked;
    if (_digest != null) {
      _digest = null;
      _use(null);
    }
    if (files != null) unawaited(_open(files));
  }

  /// The server of the open project is there again, or paired again. It may have other ids by now.
  void answers(ServerFiles files) => identical(files, _files) ? unawaited(refresh()) : follow(files);

  Future<void> _open(ServerFiles files) async {
    if (files.kept(ServerFiles.catalog) == null) {
      try {
        if (jsonDecode(await _read(catalogKey(files.id)) ?? 'null') case {
          'sha': final String sha,
          'document': final Map<String, dynamic> document,
        }) {
          files.keep(ServerFiles.catalog, (sha: sha, document: document));
        }
      } catch (_) {
        // The server has it.
      }
      if (!identical(files, _files)) return;
    }
    if (files.kept(ServerFiles.catalog) case final ServerDocument kept) _take(kept);
    await refresh();
  }

  void _take(ServerDocument kept) {
    final LiveCatalog catalog;
    try {
      catalog = readCatalog(kept.document);
    } on FormatException {
      return;
    }
    if (catalog.digest == _digest) return;
    _digest = catalog.digest;
    _use(catalog);
  }

  /// Asks the server whether it has other ids by now.
  Future<void> refresh() async {
    final ServerFiles? files = _files;
    if (files == null || !files.online) return;
    final int read = ++_asked;
    try {
      final ServerDocument? before = files.kept(ServerFiles.catalog);
      final ServerDocument now = await files.document(ServerFiles.catalog);
      if (read <= _answered || !identical(files, _files)) return;
      _answered = read;
      _take(now);
      if (now.sha != before?.sha) {
        await _write(catalogKey(files.id), jsonEncode(<String, Object?>{'sha': now.sha, 'document': now.document}));
      }
    } catch (_) {
      return;
    }
  }
}

bool _texts(Object? value) => value is List && value.every((Object? item) => item is String);

bool _blocks(Object? value) =>
    value is Map<String, dynamic> &&
    value.values.every((Object? block) => block is Map<String, dynamic> && block.values.every(_texts));

/// The ids in [answer]. Throws when they cannot be read.
LiveCatalog readCatalog(Map<String, dynamic> answer) {
  final Object? registries = answer['registries'];
  if (registries is Map<String, dynamic> &&
      registries.entries.every((MapEntry<String, dynamic> registry) =>
          registry.key == 'block' ? _blocks(registry.value) : _texts(registry.value))) {
    try {
      return LiveCatalog.read(answer);
    } on TypeError {
      // Reported below.
    }
  }
  throw const FormatException('Iris returned an unreadable catalog.');
}
