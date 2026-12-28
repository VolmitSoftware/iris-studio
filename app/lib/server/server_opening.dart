import 'dart:async';
import 'dart:typed_data';

import '../pack_files.dart';
import 'pack_transfer.dart';
import 'server_connection.dart';
import 'server_hub.dart';

/// Reads a pack of a server that has no draft yet. What has come stays here, so
/// that a break or another press goes on where it stopped.
class ServerOpening {
  ServerOpening(
    this.hub,
    this.id,
    this.pack, {
    required this.read,
    this.changed,
  });

  final ServerHub hub;
  final String id, pack;
  final ArchiveReader read;
  final void Function()? changed;

  /// The contents that have come, by their hash.
  final Map<String, Uint8List> held = <String, Uint8List>{};

  /// How many files are here, and of how many. Null before the list of them.
  (int, int)? progress;
  bool _wanted = false;

  bool get wanted => _wanted;

  void cancel() => _wanted = false;

  /// The files of the pack, and the hash of each. Throws [NotWanted] after
  /// [cancel], and a [FormatException] in words when there is no pack to have.
  Future<(PackFiles, Map<String, String>)> run() async {
    _wanted = true;
    try {
      await _reached();
      final PackManifest manifest =
          await PackTransfer(
            hub.connection(id),
            read: read,
            wanted: () => _wanted,
          ).fetch(
            pack,
            held,
            progress: (int done, int of) {
              progress = (done, of);
              changed?.call();
            },
          );
      if (!_wanted) throw const NotWanted();
      return (
        PackFiles(<String, Uint8List>{
          for (final MapEntry<String, String> file in manifest.hashes.entries)
            file.key: held[file.value]!,
        }),
        manifest.hashes,
      );
    } on NotConnected {
      throw FormatException(_away);
    }
  }

  String get _away =>
      hub.status(id).message ??
      '${hub.server(id)?.name ?? 'The server'} not reachable';

  /// The first answer of a server says whether there is one. Later breaks are waited for.
  Future<void> _reached() async {
    if (hub.server(id) == null) throw const NotWanted();
    unawaited(hub.connection(id).connect());
    if (hub.state(id) == ServerState.checking) {
      final Completer<void> told = Completer<void>();
      void look() {
        if (told.isCompleted ||
            _wanted &&
                hub.server(id) != null &&
                hub.state(id) == ServerState.checking) {
          return;
        }
        told.complete();
      }

      hub.addListener(look);
      await told.future;
      hub.removeListener(look);
    }
    if (!_wanted || hub.server(id) == null) throw const NotWanted();
    if (hub.state(id) != ServerState.online) throw FormatException(_away);
  }
}
