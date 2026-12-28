import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../nbt_file.dart' show gunzip;
import '../turn.dart';
import '../zip.dart';
import 'error_copy.dart';
import 'pack_change.dart';
import 'server_connection.dart';
import 'server_state.dart';
import 'transport.dart';

export 'pack_change.dart';

/// The server answered and refused. The message says it in words.
class ServerRefusal extends FormatException {
  ServerRefusal(this.copy, [this.error = const <String, Object?>{}])
    : super(copy.text);

  ServerRefusal.of(ApiResponse answer)
    : this(answer.problem(), answer.error ?? const <String, Object?>{});

  final ErrorCopy copy;

  /// The whole error object.
  final Map<String, Object?> error;

  String get code => copy.code;
}

/// The files of a pack on the server, by path.
class PackManifest {
  const PackManifest(this.pack, this.revision, this.files);

  final String pack, revision;
  final Map<String, ({String sha, int bytes})> files;

  Map<String, String> get hashes => <String, String>{
    for (final MapEntry<String, ({String sha, int bytes})> file
        in files.entries)
      file.key: file.value.sha,
  };
}

/// Names the state of a pack by the hashes of its files, as the server does.
String packRevision(Map<String, String> hashes) {
  final List<String> paths = hashes.keys.toList()..sort();
  final StringBuffer text = StringBuffer();
  for (final String path in paths) {
    text
      ..write(path)
      ..write('\n')
      ..write(hashes[path])
      ..write('\n');
  }
  return sha256.convert(utf8.encode(text.toString())).toString();
}

typedef ArchiveReader = Future<Map<String, Uint8List>> Function(
  Uint8List bytes,
);

typedef Progress = void Function(int done, int of);

/// Reads packs from a server and writes changes to it. What it has received
/// stays in the maps it was given, so that a transfer goes on after a break
/// where it stopped.
class PackTransfer {
  PackTransfer(this.connection, {this.read = _unzip, this.wanted});

  final ServerConnection connection;
  final ArchiveReader read;

  /// Whether somebody still waits for this.
  final bool Function()? wanted;

  /// The most a request or an answer carries of an archive or of a file.
  static const int pieceBytes = 704 * 1024;

  /// The most paths of one `files` request.
  static const int _paths = 500;

  /// Files asked for at once, before packing. A server sends as many of them as
  /// fit, so more would only be asked for again.
  static const int _askedBytes = 6 << 20;
  static const int _atOnce = 3;

  /// The most an `apply` request may weigh.
  static const int applyBytes = 960 * 1024;

  static Future<Map<String, Uint8List>> _unzip(Uint8List bytes) async =>
      unzip(bytes);

  Future<ApiResponse> _ask(ApiRequest request, {Progress? working}) async {
    final ApiResponse answer = await connection.ask(
      request,
      wanted: wanted,
      working: working,
    );
    if (!answer.ok) throw ServerRefusal.of(answer);
    return answer;
  }

  Future<Map<String, Object?>> _json(
    ApiRequest request, {
    Progress? working,
  }) async {
    final Object? body = (await _ask(request, working: working)).body;
    return body is Map<String, Object?> ? body : throw _unreadable;
  }

  static const FormatException _unreadable = FormatException(
    'Iris sent an unreadable answer.',
  );

  static String _pack(String pack) => '/v1/packs/${Uri.encodeComponent(pack)}';

  Future<PackManifest> manifest(String pack) async {
    while (true) {
      final Map<String, ({String sha, int bytes})> files =
          <String, ({String sha, int bytes})>{};
      String? revision;
      String? after;
      do {
        final Map<String, Object?> page = await _json(
          ApiRequest(
            'GET',
            after == null
                ? _pack(pack)
                : '${_pack(pack)}?after=${Uri.encodeQueryComponent(after)}',
          ),
        );
        final Object? named = page['revision'];
        final Object? entries = page['files'];
        if (named is! String || entries is! List<Object?>) throw _unreadable;
        // The pack changed while its pages were read.
        if (revision != null && revision != named) {
          revision = null;
          break;
        }
        revision = named;
        for (final Object? entry in entries) {
          if (entry case [
            final String path,
            final String sha,
            final int bytes,
          ]) {
            files[path] = (sha: sha, bytes: bytes);
          } else {
            throw _unreadable;
          }
        }
        final Object? next = page['next'];
        after = next is String ? next : null;
      } while (after != null);
      if (revision == null) continue;
      final PackManifest manifest = PackManifest(pack, revision, files);
      if (packRevision(manifest.hashes) != revision) throw _unreadable;
      return manifest;
    }
  }

  /// Reads the files of [pack] whose contents [held] lacks, and the manifest
  /// again when the pack changes meanwhile. [held] has every content of the
  /// returned manifest, by hash.
  Future<PackManifest> fetch(
    String pack,
    Map<String, Uint8List> held, {
    PackManifest? known,
    Progress? progress,
  }) async {
    PackManifest manifest = known ?? await this.manifest(pack);
    while (true) {
      final bool whole = await contents(
        pack,
        manifest.files,
        held,
        progress: progress,
      );
      if (whole) return manifest;
      await connection.delay(askAgain);
      manifest = await this.manifest(pack);
    }
  }

  /// Reads the contents of [files] that [held] lacks. False when the pack has
  /// other ones by now.
  Future<bool> contents(
    String pack,
    Map<String, ({String sha, int bytes})> files,
    Map<String, Uint8List> held, {
    Progress? progress,
  }) async {
    final Set<String> waiting = <String>{
      for (final MapEntry<String, ({String sha, int bytes})> file
          in files.entries)
        if (!held.containsKey(file.value.sha)) file.key,
    };
    bool whole = true;
    void report() =>
        progress?.call(files.length - waiting.length, files.length);
    report();

    Future<void> take(String path, Uint8List bytes) async {
      final String sha = sha256.convert(bytes).toString();
      if (sha != files[path]!.sha) whole = false;
      held[sha] = bytes;
      waiting.remove(path);
    }

    final List<String> queue = waiting.toList();
    Future<void> work() async {
      while (queue.isNotEmpty) {
        int bytes = 0;
        int count = 0;
        while (count < queue.length &&
            count < _paths &&
            (count == 0 || bytes + files[queue[count]]!.bytes <= _askedBytes)) {
          bytes += files[queue[count++]]!.bytes;
        }
        final List<String> asked = queue.sublist(0, count);
        queue.removeRange(0, count);
        try {
          final Map<String, Object?> answer = await _json(
            ApiRequest(
              'POST',
              '${_pack(pack)}/files',
              body: <String, Object?>{'files': asked},
            ),
          );
          final Object? archive = answer['archive'];
          final Map<String, Uint8List> received = archive is String
              ? await read(_decode(archive))
              : const <String, Uint8List>{};
          final Stopwatch turn = Stopwatch()..start();
          for (final MapEntry<String, Uint8List> file in received.entries) {
            if (waiting.contains(file.key)) await take(file.key, file.value);
            if (turn.elapsedMilliseconds < 8) continue;
            await nextTurn();
            turn.reset();
          }
          for (final String path in _texts(answer['gone'])) {
            if (waiting.remove(path)) whole = false;
          }
          for (final String path in _texts(answer['large'])) {
            if (!waiting.contains(path)) continue;
            await take(
              path,
              gunzip(
                (await part(
                  '${_pack(pack)}/file?path=${Uri.encodeQueryComponent(path)}',
                ))!.bytes,
              ),
            );
          }
          final List<String> left = asked.where(waiting.contains).toList();
          // Nothing of what was asked for came.
          if (left.length == asked.length) throw _unreadable;
          queue.insertAll(0, left);
          report();
        } on Object {
          // The others stop too.
          queue.clear();
          rethrow;
        }
      }
    }

    await Future.wait(<Future<void>>[
      for (int i = 0; i < _atOnce; i++) work(),
    ], eagerError: true);
    return whole;
  }

  static List<String> _texts(Object? json) => json is List<Object?>
      ? <String>[
          for (final Object? path in json)
            if (path is String) path,
        ]
      : const <String>[];

  static Uint8List _decode(String text) {
    try {
      return base64Decode(text);
    } on FormatException {
      throw _unreadable;
    }
  }

  /// Reads what the server sends in pieces. Null when it is what [have] names.
  Future<({String sha, Uint8List bytes})?> part(
    String route, {
    String? have,
    Progress? progress,
  }) async {
    final String join = route.contains('?') ? '&' : '?';
    BytesBuilder pieces = BytesBuilder(copy: false);
    String? sha;
    while (true) {
      final Map<String, Object?> answer = await _json(
        ApiRequest(
          'GET',
          pieces.isEmpty
              ? have == null
                    ? route
                    : '$route${join}have=$have'
              : '$route${join}at=${pieces.length}',
        ),
      );
      final Object? named = answer['sha256'];
      final Object? bytes = answer['bytes'];
      final Object? data = answer['data'];
      if (named is! String || bytes is! int) throw _unreadable;
      if (data == null) {
        if (named == have) return null;
        throw _unreadable;
      }
      // Another content by now, of which this is not the start.
      if (sha != null && sha != named) {
        pieces = BytesBuilder(copy: false);
        sha = null;
        continue;
      }
      sha = named;
      if (data is! String || answer['at'] != pieces.length) throw _unreadable;
      final Uint8List piece = _decode(data);
      if (piece.isEmpty && bytes > pieces.length) throw _unreadable;
      pieces.add(piece);
      progress?.call(pieces.length, bytes);
      if (pieces.length < bytes) continue;
      final Uint8List all = pieces.takeBytes();
      if (sha256.convert(all).toString() != sha) throw _unreadable;
      return (sha: sha, bytes: all);
    }
  }

  /// The JSON document at [route], packed with gzip on the way.
  Future<({String sha, Map<String, Object?> document})?> document(
    String route, {
    String? have,
  }) async {
    final ({String sha, Uint8List bytes})? answer = await part(
      route,
      have: have,
    );
    if (answer == null) return null;
    final Object? document;
    try {
      document = jsonDecode(utf8.decode(gunzip(answer.bytes)));
    } on FormatException {
      throw _unreadable;
    }
    return document is Map<String, Object?>
        ? (sha: answer.sha, document: document)
        : throw _unreadable;
  }

  /// Sends [contents] by their hashes, and removes from [waiting] what the
  /// server holds.
  Future<void> upload(
    Set<String> waiting,
    Uint8List Function(String sha) contents, {
    Progress? progress,
  }) async {
    final int all = waiting.length;
    void report() => progress?.call(all - waiting.length, all);
    report();
    while (waiting.isNotEmpty) {
      final Map<String, Uint8List> batch = <String, Uint8List>{};
      int size = 0;
      for (final String sha in waiting) {
        final Uint8List bytes = contents(sha);
        if (batch.isNotEmpty && size + bytes.length > _askedBytes) break;
        batch[sha] = bytes;
        size += bytes.length;
        if (batch.length == _paths) break;
      }
      Uint8List archive = writeZip(batch);
      while (archive.length > pieceBytes && batch.length > 1) {
        for (final String sha
            in batch.keys.skip((batch.length + 1) ~/ 2).toList()) {
          batch.remove(sha);
        }
        archive = writeZip(batch);
      }
      final Set<String> held = archive.length <= pieceBytes
          ? await _uploaded(<String, Object?>{'archive': base64Encode(archive)})
          : await _uploadLarge(batch.keys.single, batch.values.single);
      if (!held.any(waiting.contains)) throw _unreadable;
      waiting.removeAll(held);
      report();
      await nextTurn();
    }
  }

  Future<Set<String>> _uploadLarge(String sha, Uint8List bytes) async {
    int at = 0;
    while (true) {
      final int end = min(at + pieceBytes, bytes.length);
      try {
        final Set<String> held = await _uploaded(<String, Object?>{
          'sha256': sha,
          'bytes': bytes.length,
          'at': at,
          'data': base64Encode(Uint8List.sublistView(bytes, at, end)),
        });
        if (end == bytes.length) return held;
        at = end;
      } on ServerRefusal catch (refusal) {
        // A server that restarted meanwhile says how much it holds.
        final Object? holds = refusal.error['at'];
        if (holds is! int || holds < 0 || holds >= at) rethrow;
        at = holds;
      }
    }
  }

  Future<Set<String>> _uploaded(Map<String, Object?> body) async => _texts(
    (await _json(ApiRequest('POST', '/v1/uploads', body: body)))['held'],
  ).toSet();

  /// Pauses, resumes or cancels the pregeneration [job]. Answers with how it is now.
  Future<PregenStatus?> pregen(String job, PregenAction action) async =>
      PregenStatus.read(
        (await _json(
          ApiRequest(
            'POST',
            '/v1/pregen',
            body: <String, Object?>{'job': job, 'action': action.name},
            counted: true,
          ),
        ))['pregen'],
      );

  /// Asks the server to apply [change]. The same change again only answers how
  /// it stands.
  Future<ChangeStatus> apply(PackChange change) async {
    final Map<String, Object?> body = <String, Object?>{
      'change': change.id,
      'revision': change.revision,
      'files': change.files,
    };
    if (utf8Length(jsonEncode(body)) > applyBytes) {
      throw const FormatException('Too many changed files. Export a ZIP.');
    }
    return ChangeStatus.read(
      await _json(
        ApiRequest(
          'POST',
          '${_pack(change.pack)}/apply',
          body: body,
          counted: true,
        ),
      ),
    );
  }

  /// Follows [change] until it is over. Null when the server does not know it,
  /// as after a restart.
  Future<ChangeStatus?> follow(
    PackChange change, {
    void Function(ChangeState state)? state,
  }) async {
    while (true) {
      final ApiResponse answer = await connection.ask(
        ApiRequest('GET', '/v1/changes/${change.id}'),
        wanted: wanted,
      );
      if (answer.errorCode == 'not-found') return null;
      if (!answer.ok) throw ServerRefusal.of(answer);
      final Object? body = answer.body;
      if (body is! Map<String, Object?>) throw _unreadable;
      final ChangeStatus status = ChangeStatus.read(body);
      state?.call(status.state);
      if (status.over) return status;
      await connection.delay(askAgain);
    }
  }
}
