import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'atlas.dart';
import 'iris_data.dart';
import 'iris_release.dart';
import 'mod_link.dart';
import 'pack.dart';
import 'revisions.dart';
import 'zip.dart';

// A 48 MiB archive expands to 64 MiB in the JSON transport. An id in the
// catalog takes 43 bytes on average, a block with its states 94, so 100,000
// each of blocks, items, loot tables and sounds need 22 MB.
int directResponseLimit(Uri uri) => switch (uri.path) {
  '/iris/v1/project' => (64 << 20) + 4096,
  '/iris/v1/catalog' || '/iris/v1/mods' || '/iris/v1/land' => 32 << 20,
  final String path when path.startsWith('/iris/v1/mods/') || path.startsWith('/iris/v1/land/') => (64 << 20) + 4096,
  '/iris/v1/preview' => 8 << 20,
  _ => 16384,
};

typedef DirectRequest = Future<(int, String)> Function(
  Uri uri, {
  String? body,
  String? bearer,
});

typedef ArchiveReader = Future<Map<String, Uint8List>> Function(Uint8List bytes);
Future<Map<String, Uint8List>> _unzip(Uint8List bytes) async => unzip(bytes);

/// VolmLib editor-link v1. A link is only exchanged after the author sees the
/// selected pack and endpoint. No URL fragment or credential goes into a draft.
class StudioCode {
  final Uri address;
  final String pack, fingerprint, _id, _secret;
  final DateTime expires;
  final bool writable, pregen;
  StudioCode._(
    this.address,
    this.pack,
    this.fingerprint,
    this._id,
    this._secret,
    this.expires,
    this.writable,
    this.pregen,
  );

  String get access => _access(writable, pregen);

  static StudioCode parse(String value) {
    const invalid = FormatException('Choose a valid, direct Iris Studio code.');
    final code = value.trim();
    if (code.length > 4096 ||
        !RegExp(r'^IRS1\.[a-zA-Z0-9_-]+$').hasMatch(code)) {
      throw invalid;
    }
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(code.substring(5)))),
      ) as Json;
      final uri = Uri.parse(payload['directUrl']);
      final key = payload['serverKey'] as String;
      final secret = payload['secret'] as String;
      final id = payload['tokenId'] as String;
      final pack = (payload['folders'] as List).single as String;
      final fingerprint = payload['fingerprint'] as String;
      final scopes = payload['scopes'] as List;
      final writable = scopes.contains('apply');
      final pregen = scopes.contains('pregen');
      final raw = RegExp(r'^[A-Za-z0-9_-]{43}$');
      if (payload['v'] != 1 ||
          payload.containsKey('relayUrl') ||
          scopes.first != 'read' ||
          scopes.length != 1 + (writable ? 1 : 0) + (pregen ? 1 : 0) ||
          !identifier.hasMatch(pack) ||
          !RegExp(r'^tok_[a-zA-Z0-9_-]{8,60}$').hasMatch(id) ||
          !raw.hasMatch(secret) ||
          !raw.hasMatch(key) ||
          fingerprint !=
              'sha256:${sha256.convert(base64Url.decode(base64Url.normalize(key)))}' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          uri.hasQuery ||
          uri.path.isNotEmpty ||
          uri.port <= 0 ||
          uri.port > 65535 ||
          uri.scheme != 'https' &&
              !(uri.scheme == 'http' &&
                  ['127.0.0.1', 'localhost'].contains(uri.host))) {
        throw invalid;
      }
      final expires = DateTime.parse(payload['expiresAt']);
      if (!expires.isUtc) throw invalid;
      return StudioCode._(
        uri,
        pack,
        fingerprint,
        id,
        secret,
        expires,
        writable,
        pregen,
      );
    } catch (_) {
      throw invalid;
    }
  }

  Future<DirectSession> exchange(
    DirectRequest request, [
    ArchiveReader read = _unzip,
  ]) async {
    if (!expires.isAfter(DateTime.now())) {
      throw const FormatException(
        'This code expired. Request another from Iris.',
      );
    }
    final answer = await _send(
      request,
      address.resolve('/iris/v1/pair'),
      body: jsonEncode({'tokenId': _id, 'secret': _secret}),
    );
    final token = answer['token'];
    final until = DateTime.tryParse('${answer["expiresAt"]}');
    final Object? version = answer['version'];
    if (answer['fingerprint'] != fingerprint ||
        answer['pack'] != pack ||
        (answer['apply'] ?? false) != writable ||
        (answer['pregen'] ?? false) != pregen ||
        token is! String ||
        !token.startsWith('irs_$_id.') ||
        !RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(token.split('.').last) ||
        token.split('.').length != 2 ||
        until == null ||
        !until.isUtc ||
        !until.isAfter(DateTime.now())) {
      throw const FormatException(
        'The server did not confirm this Studio link.',
      );
    }
    return DirectSession._(
      address,
      pack,
      token,
      until,
      writable,
      pregen,
      version is String && RegExp(r'^[0-9A-Za-z.+-]{1,40}$').hasMatch(version)
          ? version
          : null,
      request,
      read,
    );
  }
}

String _access(bool writable, bool pregen) => switch ((writable, pregen)) {
  (true, true) => 'Apply and pregeneration control',
  (true, false) => 'Apply enabled',
  (false, true) => 'Pregeneration control',
  _ => 'Read only',
};

Future<Json> _send(
  DirectRequest request,
  Uri url, {
  String? bearer,
  String? body,
}) async {
  final (int, String) response;
  try {
    response = await request(
      url,
      body: body,
      bearer: bearer,
    ).timeout(const Duration(seconds: 100));
  } catch (_) {
    throw const FormatException(
      'Cannot reach Iris. Check the server and local network access.',
    );
  }
  if (response.$1 == 401 || response.$1 == 410) throw const LinkExpired();
  if (response.$1 != 200) {
    throw FormatException(switch (response.$1) {
      403 when url.path.endsWith('/pregen') =>
        'This link cannot control pregeneration. Connect with a new code.',
      403 => 'No Apply grant. Connect with a new code from the console.',
      413 => 'Too many changes for one transfer. Export a ZIP.',
      422 =>
        'Iris rejected the changes. Check the resources and validation report.',
      423 => 'A running world uses this pack, or the link ended. Stop the world or connect with a new code.',
      409 when url.path.endsWith('/apply') =>
        'Apply could not be confirmed. Check for updates before retrying.',
      404 when url.path.startsWith('/iris/v1/mods/') => 'The server no longer has this mod.',
      404 || 409 || 503 when url.path.startsWith('/iris/v1/land') => 'Iris cannot read the land of this server.',
      409 when url.path.endsWith('/pregen') =>
        'That pregeneration job is no longer running.',
      409 => 'The pack is busy, changed during transfer or could not be read. Retry or open a ZIP.',
      429 => 'Too many pairing attempts. Wait a minute before trying again.',
      _ => 'Iris declined the connection (${response.$1}).',
    });
  }
  try {
    return jsonDecode(response.$2) as Json;
  } catch (_) {
    throw const FormatException('Iris returned an unreadable response.');
  }
}

class LinkExpired extends FormatException {
  const LinkExpired()
    : super('This link expired or was used. Request a fresh code in Iris.');
}

bool _texts(Object? value) =>
    value is List && value.every((Object? item) => item is String);

bool _blocks(Object? value) =>
    value is Json &&
    value.values.every((Object? block) => block is Json && block.values.every(_texts));

enum PregenAction { pause, resume, cancel }

/// What the server did with an Apply. [hotload] is why studio worlds on the pack did not take the
/// files over. It is empty when they did, and null when none is open.
typedef Applied = ({ServerCopy copy, String backup, List<String>? hotload});

class DirectSession {
  final Uri address;
  final String key, _token;
  final DateTime expires;
  final bool writable, pregen;

  /// The Iris version of the server. Null when it did not send a usable one.
  final String? version;
  final DirectRequest _request;
  final ArchiveReader _read;
  DirectSession._(
    this.address,
    this.key,
    this._token,
    this.expires,
    this.writable,
    this.pregen,
    this.version,
    this._request,
    this._read,
  );

  /// Another Iris version may read the same files in another way.
  bool get sameVersion => version == irisVersion;
  bool get canApply => writable && sameVersion;

  String get access => _access(canApply, pregen);

  Future<Applied> apply(
    ServerCopy base,
    Pack draft,
    RevisionJournal journal,
  ) async {
    if (!writable ||
        base.source.key != key ||
        draft.key != key ||
        !expires.isAfter(DateTime.now())) {
      throw const FormatException('Request an Apply code for this pack.');
    }
    if (!sameVersion) {
      throw const FormatException('Apply needs the same version of Iris and Studio.');
    }
    final paths = journal.changed(base.source, draft);
    if (paths.isEmpty || !draft.files.containsKey(draft.dimension)) {
      throw const FormatException('Nothing to apply.');
    }
    final changes = <String, String?>{};
    var size = 0;
    for (final path in paths) {
      final bytes = draft.files[path];
      size += bytes?.length ?? 0;
      if (size > (12 << 20)) {
        throw const FormatException('Changes exceed 12 MiB. Export a ZIP.');
      }
      changes[path] = bytes == null ? null : base64Encode(bytes);
    }
    final body = jsonEncode({'revision': base.revision, 'files': changes});
    if (utf8.encode(body).length > (16 << 20)) {
      throw const FormatException(
        'Changes exceed the transfer limit. Export a ZIP.',
      );
    }
    final answer = await _send(
      _request,
      address.resolve('/iris/v1/apply'),
      body: body,
      bearer: _token,
    );
    final backup = answer['backup'];
    if (answer['pack'] != key ||
        backup is! String ||
        !backup.startsWith('$key-') ||
        !RegExp(r'^[a-z0-9_-]+$').hasMatch(backup) ||
        answer.containsKey('hotload') && !_texts(answer['hotload'])) {
      throw const FormatException(
        'No full confirmation. Check the server before retrying.',
      );
    }
    final verified = await fetch();
    if (verified.revision != answer['revision'] ||
        journal.changed(draft, verified.source).isNotEmpty) {
      throw const FormatException(
        'The server copy differs from this draft. Check for updates before retrying.',
      );
    }
    return (copy: verified, backup: backup, hotload: (answer['hotload'] as List<dynamic>?)?.cast<String>());
  }

  /// The ids of the server, with everything its plugins and datapacks add.
  Future<LiveCatalog> catalog() async {
    final Json answer = await _send(
      _request,
      address.resolve('/iris/v1/catalog'),
      bearer: _token,
    );
    try {
      final Json registries = answer['registries'] as Json;
      if (registries.entries.every(
        (MapEntry<String, dynamic> registry) =>
            registry.key == 'block' ? _blocks(registry.value) : _texts(registry.value),
      )) {
        return LiveCatalog.read(answer);
      }
    } catch (_) {
      // No part of the answer belongs in an error text.
    }
    throw const FormatException('Iris returned an unreadable catalog.');
  }

  /// The mods and datapacks of the server that bring blocks, items or land.
  Future<ServerMods> mods() async =>
      ServerMods.read(await _send(_request, address.resolve('/iris/v1/mods'), bearer: _token));

  /// The files of [mod] that Studio reads, as a ZIP.
  Future<Uint8List> modFiles(ServerMod mod) async => readModArchive(
    await _send(_request, address.resolve('/iris/v1/mods/${Uri.encodeComponent(mod.id)}'), bearer: _token),
    mod.id,
  );

  /// The dimensions that Iris does not make, and what is missing in the land of each.
  Future<Json> land() async {
    final Json list = await _send(_request, address.resolve('/iris/v1/land'), bearer: _token);
    landDigest(list);
    return list;
  }

  /// The files that describe [dimension], as a ZIP.
  Future<Uint8List> landFiles(String dimension) async => readModArchive(
    await _send(_request, address.resolve('/iris/v1/land/${Uri.encodeComponent(dimension)}'), bearer: _token),
    dimension,
  );

  Future<ServerStatus> status() async => _status(
    await _send(_request, address.resolve('/iris/v1/status'), bearer: _token),
  );

  /// The job id keeps an old panel from stopping a newer job.
  Future<ServerStatus> control(String job, PregenAction action) async {
    if (!pregen) {
      throw const FormatException('Request a code with pregen=true.');
    }
    return _status(
      await _send(
        _request,
        address.resolve('/iris/v1/pregen'),
        body: jsonEncode({'job': job, 'action': action.name}),
        bearer: _token,
      ),
    );
  }

  ServerStatus _status(Json doc) {
    try {
      if (doc['pack'] != key) throw const FormatException();
      return ServerStatus.from(doc);
    } catch (_) {
      throw const FormatException(
        'Iris returned unreadable server diagnostics.',
      );
    }
  }

  Future<ServerCopy> fetch() async {
    if (!expires.isAfter(DateTime.now())) {
      throw const FormatException(
        'Session expired. Request a fresh code in Iris.',
      );
    }
    final doc = await _send(
      _request,
      address.resolve('/iris/v1/project'),
      bearer: _token,
    );
    try {
      if ((doc['archive'] as String).length > (64 << 20)) {
        throw const FormatException();
      }
      final bytes = base64Decode(doc['archive']);
      final revision = sha256.convert(bytes).toString();
      if (doc['pack'] == key && revision == doc['revision']) {
        final Pack pack = Pack.open(await _read(bytes));
        if (pack.key == key && pack.files.containsKey(pack.dimension)) {
          return ServerCopy(pack, revision);
        }
      }
    } catch (_) {
      // No transport response or pack content belongs in a connection error.
    }
    throw const FormatException(
      'The snapshot is incomplete or does not match the paired pack.',
    );
  }
}

class ServerStatus {
  final String version;
  final bool busy, studio, active;
  final DateTime? validated;
  final int errors, warnings;
  final PregenStatus? pregen;
  ServerStatus.from(Json doc)
    : version = doc['version'],
      busy = doc['busy'],
      studio = doc['studio'],
      active = doc['active'],
      validated = doc['validated'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(doc['validated']),
      errors = doc['errors'] ?? 0,
      warnings = doc['warnings'] ?? 0,
      pregen = doc['pregen'] == null ? null : PregenStatus.from(doc['pregen']);
}

class PregenStatus {
  final int generated, total, pending, failed, eta;
  final bool paused, stopping;
  final String? job, world;
  final double rate;
  PregenStatus.from(Json doc)
    : generated = doc['generated'],
      total = doc['total'],
      pending = doc['pending'],
      failed = doc['failed'],
      eta = doc['eta'],
      paused = doc['paused'],
      stopping = doc['stopping'],
      job = doc['job'],
      world = doc['world'],
      rate = (doc['rate'] as num).toDouble();
  double get fraction => total <= 0 ? 0 : (generated / total).clamp(0, 1);
}

class ServerCopy {
  final Pack source;
  final String revision;
  ServerCopy(this.source, this.revision);
}

/// Three-way review. Server deletions participate in the same revision as
/// additions. A file changed only in the local editor is never offered.
class ServerReview {
  final Pack local, incoming;
  final List<String> paths;
  final Set<String> conflicts;
  ServerReview(RevisionJournal journal, Pack base, this.local, this.incoming)
    : paths = journal
          .changed(base, incoming)
          .where(journal.changed(local, incoming).toSet().contains)
          .toList(),
      conflicts = journal.changed(base, local).toSet() {
    if (base.key != local.key || base.key != incoming.key) {
      throw const FormatException('Wrong project.');
    }
    conflicts.retainAll(paths);
  }

  Pack merge(Set<String> selection) {
    return local.edit(<String, Uint8List?>{
      for (final String path in paths.where(selection.contains))
        path: incoming.files[path],
    });
  }
}
