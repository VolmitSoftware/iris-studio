/// What a connected server says about its mods and datapacks.
library;

import 'atlas.dart' show Json;

class ServerMod {
  final String id, name, version;

  /// Of the file on the server. What it sends of the mod is another archive.
  final String sha256;
  final bool datapack;
  final List<String> namespaces;

  /// The bytes of its file on the server.
  final int size;
  const ServerMod({
    required this.id,
    required this.name,
    required this.version,
    required this.datapack,
    required this.namespaces,
    required this.size,
    required this.sha256,
  });

  static final RegExp _hash = RegExp(r'^[0-9a-f]{64}$'), _id = RegExp(r'^[a-z0-9_.-]+$');

  static bool _text(Object? value, int longest) => value is String && value.isNotEmpty && value.length <= longest;

  factory ServerMod.read(Object? entry) {
    if (entry case {
      'id': final String id,
      'kind': final String kind && ('mod' || 'datapack'),
      'name': final String name,
      'namespaces': final List<dynamic> namespaces,
      'size': final int size,
      'sha256': final String sha256,
    } when _text(id, 128) &&
        _id.hasMatch(id) &&
        id != '.' &&
        id != '..' &&
        _text(name, 256) &&
        size >= 0 &&
        namespaces.every((Object? space) => _text(space, 128)) &&
        _hash.hasMatch(sha256)) {
      final Object? version = (entry as Json)['version'];
      if (version is String?) {
        return ServerMod(
          id: id,
          name: name,
          version: version ?? '',
          datapack: kind == 'datapack',
          namespaces: List<String>.from(namespaces),
          size: size,
          sha256: sha256,
        );
      }
    }
    throw const FormatException();
  }
}

class ServerMods {
  /// The data format of the running game, in which the server hands its files over.
  final int format;
  final List<ServerMod> mods;

  /// The land that the server knows, with what mods add to it in their code. Empty when it cannot tell.
  final Json worldgen;
  const ServerMods(this.format, this.mods, this.worldgen);

  factory ServerMods.read(Json answer) {
    try {
      if (answer case {'format': final int format, 'mods': final List<dynamic> mods, 'worldgen': final Json worldgen}
          when mods.length <= 4096) {
        return ServerMods(format, mods.map(ServerMod.read).toList(), worldgen);
      }
    } on FormatException {
      // No part of the answer belongs in an error text.
    }
    throw const FormatException('Iris returned an unreadable list of mods.');
  }
}

/// Names the state of the land that a server [list]s.
String landDigest(Json list) {
  if (list['digest'] case final String digest when ServerMod._hash.hasMatch(digest)) return digest;
  throw const FormatException('Iris returned an unreadable list of its land.');
}
