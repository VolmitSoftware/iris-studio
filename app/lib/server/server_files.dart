import 'dart:convert';
import 'dart:typed_data';

import '../mod_link.dart';
import 'pack_transfer.dart';
import 'pairing.dart';
import 'server_connection.dart';
import 'server_hub.dart';

/// A list that a server sent, with the hash that tells whether it is still the
/// same.
typedef ServerDocument = ({String sha, Map<String, Object?> document});

/// What a server has beside its packs: its ids, its mods and its land. A list
/// stays until the server has another one. Nothing waits for a server that does
/// not answer.
class ServerFiles {
  ServerFiles(this.hub, this.id);

  final ServerHub hub;
  final String id;
  final Map<String, ServerDocument> _kept = <String, ServerDocument>{};

  static const String catalog = '/v1/catalog';

  bool get online => hub.server(id) != null && hub.status(id).online;

  Future<T> _read<T>(Future<T> Function(PackTransfer transfer) read) async {
    final String name = hub.server(id)?.name ?? 'The server';
    final FormatException away = FormatException('$name not reachable');
    if (!online) throw away;
    try {
      return await read(PackTransfer(hub.connection(id), wanted: () => online));
    } on NotWanted {
      throw away;
    } on NotConnected {
      throw away;
    }
  }

  /// The list at [route] as it was sent last.
  ServerDocument? kept(String route) => _kept[route];

  /// Goes on from a list of an earlier session.
  void keep(String route, ServerDocument document) => _kept[route] ??= document;

  Future<ServerDocument> document(String route) => _read(
    (PackTransfer transfer) async => _kept[route] =
        await transfer.document(route, have: _kept[route]?.sha) ??
        _kept[route]!,
  );

  /// The mods and datapacks of the server that bring blocks, items or land.
  Future<ServerMods> mods() async =>
      ServerMods.read((await document('/v1/mods')).document);

  /// The files of [mod] that Studio reads, as a ZIP.
  Future<Uint8List> modFiles(ServerMod mod) => _archive('mods', mod.id);

  /// The dimensions that Iris does not make, and what is missing in the land of
  /// each.
  Future<Map<String, Object?>> land() => _land(() async {
    final Map<String, Object?> list = (await document('/v1/land')).document;
    landDigest(list);
    return list;
  });

  /// The files that describe [dimension], as a ZIP.
  Future<Uint8List> landFiles(String dimension) =>
      _land(() => _archive('land', dimension));

  /// Iris does not know the land of every version of Minecraft.
  static Future<T> _land<T>(Future<T> Function() read) async {
    try {
      return await read();
    } on ServerRefusal catch (refusal) {
      if (refusal.code != 'internal' && refusal.code != 'not-found') rethrow;
      throw const FormatException('Iris cannot read the land of this server.');
    }
  }

  Future<Uint8List> _archive(String list, String entry) => _read(
    (PackTransfer transfer) async =>
        (await transfer.part('/v1/$list/${Uri.encodeComponent(entry)}'))!.bytes,
  );
}

/// Where the ids of a server are kept for the next session.
String catalogKey(String server) => 'catalog-$server';

/// Which pack of which server a draft follows, as the list of projects shows it.
class LinkedDraft {
  const LinkedDraft({
    required this.server,
    required this.pack,
    required this.name,
    this.changed = false,
  });

  /// The fingerprint of the server.
  final String server;
  final String pack;

  /// What the server was called last.
  final String name;

  /// Whether the draft has something that the server lacks.
  final bool changed;

  String get id => serverIdOf(server);

  bool isOf(String server, String pack) =>
      this.server == server && this.pack == pack;

  static String encode(Map<String, LinkedDraft> drafts) =>
      jsonEncode(<String, Object?>{
        for (final MapEntry<String, LinkedDraft> draft in drafts.entries)
          draft.key: <String, Object?>{
            'server': draft.value.server,
            'pack': draft.value.pack,
            'name': draft.value.name,
            'changed': draft.value.changed,
          },
      });

  /// By the id of the draft. Empty for a text that is missing or damaged.
  static Map<String, LinkedDraft> read(String? text) {
    final Map<String, LinkedDraft> drafts = <String, LinkedDraft>{};
    try {
      if (text == null) return drafts;
      final Object? json = jsonDecode(text);
      if (json is! Map<String, Object?>) return drafts;
      for (final MapEntry<String, Object?> draft in json.entries) {
        if (draft.value case {
          'server': final String server,
          'pack': final String pack,
          'name': final String name,
          'changed': final bool changed,
        }) {
          drafts[draft.key] = LinkedDraft(
            server: server,
            pack: pack,
            name: name,
            changed: changed,
          );
        }
      }
    } on FormatException {
      return drafts;
    }
    return drafts;
  }

  @override
  bool operator ==(Object other) =>
      other is LinkedDraft &&
      other.server == server &&
      other.pack == pack &&
      other.name == name &&
      other.changed == changed;

  @override
  int get hashCode => Object.hash(server, pack, name, changed);
}
