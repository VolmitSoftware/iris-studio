import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/server/pack_transfer.dart';
import 'package:iris_studio/server/server_connection.dart' show Delay;
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:iris_studio/zip.dart';

import 'server_fake.dart';

String hashOf(List<int> bytes) => sha256.convert(bytes).toString();

/// The files of the pack behind the fixtures.
Map<String, Uint8List> fixturePack() => <String, Uint8List>{
  for (final File file in Directory(
    '${irisFixtures.path}/pine-coast',
  ).listSync(recursive: true).whereType<File>())
    file.path
        .substring('${irisFixtures.path}/pine-coast/'.length)
        .replaceAll(Platform.pathSeparator, '/'): file.readAsBytesSync(),
};

/// Short waits are over at once, and the timeouts after a few milliseconds.
Future<void> _soon(Duration wait) => Future<void>.delayed(
  wait >= const Duration(seconds: 3)
      ? const Duration(milliseconds: 40)
      : Duration.zero,
);

/// The hub of a page that has paired [iris].
ServerHub pairedHub(
  MemoryIris iris, {
  ServerProfile profile = bothPaths,
  Delay delay = _soon,
}) {
  iris.network
    ..openScopes = iris.scopes
    ..opening = iris.opening;
  final ServerProfileStore profiles = ServerProfileStore(
    local: MemoryKeyValueStore(),
    session: MemoryKeyValueStore(),
  )..save(<ServerProfile>[profile]);
  profiles.saveToken(
    profile,
    ServerToken(
      token: liveToken,
      tokenId: liveTokenId,
      scopes: iris.scopes,
      expiresAt: DateTime.utc(2030),
    ),
  );
  return ServerHub(
    profiles: profiles,
    open: (ConnectionPath path, String url, String _) =>
        iris.network.open(path, url),
    delay: delay,
  );
}

/// Lets everything happen until [done]. False when it never is.
Future<bool> until(bool Function() done) async {
  for (int i = 0; i < 300 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  return done();
}

/// An Iris in memory that answers as PAIRING.md section 3 says. [answer]
/// belongs into a [FakeNetwork].
class MemoryIris {
  MemoryIris(this.packs) {
    network = FakeNetwork(serverHandler(serverName: 'Twin Peaks', rest: answer))
      ..opening = opening;
  }

  final Map<String, Map<String, Uint8List>> packs;
  late final FakeNetwork network;

  /// How many entries a page of the manifest has.
  int pageEntries = 4000;

  /// The most bytes of an archive or a piece it sends.
  int pieceBytes = PackTransfer.pieceBytes;

  /// Answers `working` this often before each manifest.
  int working = 0;
  int _worked = 0;

  /// Called before a request is answered, with its number from 0.
  void Function(int number, ApiRequest request)? before;
  int answered = 0;

  List<String> scopes = <String>['read', 'monitor', 'pregen', 'apply'];
  final Map<String, Uint8List> uploads = <String, Uint8List>{};
  final Map<String, BytesBuilder> _pieces = <String, BytesBuilder>{};
  final Map<String, _Job> _jobs = <String, _Job>{};

  /// How often something was written.
  int applied = 0;

  /// Why the next change is refused.
  Map<String, Object?>? refuse;

  /// What `hotload` says once a change is done.
  List<String>? hotload;

  /// Why a link is refused.
  ApiResponse? refusePairing;

  /// The packs a new pairing reaches, null for all.
  List<String>? reach;

  /// The tokens that were given back.
  final List<String> ended = <String>[];

  /// The job that runs, as the monitor names it.
  Map<String, Object?>? pregen;
  final Map<String, Object?> documents = <String, Object?>{};
  final Map<String, Uint8List> archives = <String, Uint8List>{};

  String revision(String pack) => packRevision(<String, String>{
    for (final MapEntry<String, Uint8List> file in packs[pack]!.entries)
      file.key: hashOf(file.value),
  });

  List<Object?> get packList => <Object?>[
    for (final String pack in packs.keys.toList()..sort())
      <String, Object?>{'pack': pack, 'active': false, 'studio': false},
  ];

  Map<String, Object?> opening(String? pack) => <String, Object?>{
    'scopes': scopes,
    'packs': packList,
    if (pack != null) 'revision': revision(pack),
    'monitor': <String, Object?>{
      'busy': false,
      'studio': false,
      'pregen': pregen,
    },
  };

  /// The pregeneration goes on, and the open stream says so.
  void work(Map<String, Object?>? job) {
    pregen = job;
    network.lastStream.emit(<String, Object?>{
      'type': 'monitor',
      'busy': false,
      'studio': false,
      'pregen': job,
    });
  }

  ApiResponse _pair() =>
      refusePairing ??
      _ok(<String, Object?>{
        'token': liveToken,
        'tokenId': liveTokenId,
        'scopes': scopes,
        'folders': ?reach,
        'expiresAt': '2030-01-03T10:03:12Z',
        'lifetimeSeconds': 604800,
        'fingerprint': fakeFingerprint,
        'counter': 0,
        'serverName': 'Twin Peaks',
      });

  ApiResponse _control(Map<String, Object?> body) {
    if (pregen == null || pregen!['job'] != body['job']) {
      return refusal(409, 'finished');
    }
    pregen = body['action'] == 'cancel'
        ? null
        : <String, Object?>{...pregen!, 'paused': body['action'] == 'pause'};
    return _ok(<String, Object?>{'pregen': pregen});
  }

  /// The pack changes on the server, and the open stream says so.
  void write(String pack, Map<String, Uint8List?> files, {bool named = true}) {
    final String from = revision(pack);
    files.forEach((String path, Uint8List? bytes) {
      bytes == null ? packs[pack]!.remove(path) : packs[pack]![path] = bytes;
    });
    if (network.streams.isEmpty) return;
    network.lastStream.emit(<String, Object?>{
      'type': 'pack',
      'pack': pack,
      'from': from,
      'revision': revision(pack),
      if (named)
        'files': <String, Object?>{
          for (final MapEntry<String, Uint8List?> file in files.entries)
            file.key: file.value == null
                ? null
                : <Object>[hashOf(file.value!), file.value!.length],
        },
    });
  }

  /// A restart: what it only had in memory is gone.
  void forget() {
    _jobs.clear();
    uploads.clear();
    _pieces.clear();
  }

  ApiResponse answer(ApiRequest request) {
    before?.call(answered, request);
    answered++;
    final Uri uri = Uri.parse(request.path);
    final List<String> route = uri.pathSegments.sublist(1);
    final Object? body = request.body == null
        ? null
        : jsonDecode(jsonEncode(request.body));
    return switch ((request.method, route)) {
      ('POST', ['pair']) => _pair(),
      ('DELETE', ['token']) => () {
        ended.add('${request.headers['Authorization']}');
        return const ApiResponse(204, null);
      }(),
      ('POST', ['pregen']) => _control(body! as Map<String, Object?>),
      ('GET', ['packs']) => _ok(<String, Object?>{'packs': packList}),
      ('GET', ['packs', final String pack]) => _manifest(
        pack,
        uri.queryParameters['after'],
      ),
      ('POST', ['packs', final String pack, 'files']) => _files(
        pack,
        ((body! as Map<String, Object?>)['files']! as List<Object?>)
            .cast<String>(),
      ),
      ('GET', ['packs', final String pack, 'file']) => _part(
        Uint8List.fromList(
          gzip.encode(packs[pack]![uri.queryParameters['path']]!),
        ),
        'gzip',
        uri,
      ),
      ('GET', ['catalog' || 'mods' || 'land']) => _document(route.single, uri),
      ('GET', ['mods' || 'land', final String id]) =>
        archives[id] == null
            ? refusal(404, 'not-found')
            : _part(archives[id]!, 'zip', uri),
      ('POST', ['uploads']) => _upload(body! as Map<String, Object?>),
      ('POST', ['packs', final String pack, 'apply']) => _apply(
        pack,
        body! as Map<String, Object?>,
      ),
      ('GET', ['changes', final String change]) => _change(change),
      _ => refusal(404, 'not-found'),
    };
  }

  static ApiResponse _ok(Map<String, Object?> body, [int status = 200]) =>
      ApiResponse(status, body);

  ApiResponse _manifest(String pack, String? after) {
    final Map<String, Uint8List>? files = packs[pack];
    if (files == null) return refusal(404, 'not-found');
    if (after == null && _worked < working) {
      _worked++;
      return _ok(<String, Object?>{
        'working': true,
        'done': _worked,
        'of': working,
      }, 202);
    }
    _worked = 0;
    final List<String> paths = files.keys.toList()..sort();
    final List<String> left = after == null
        ? paths
        : paths.where((String path) => path.compareTo(after) > 0).toList();
    final List<String> page = left.take(pageEntries).toList();
    return _ok(<String, Object?>{
      'pack': pack,
      'revision': revision(pack),
      'files': <Object?>[
        for (final String path in page)
          <Object>[path, hashOf(files[path]!), files[path]!.length],
      ],
      if (left.length > page.length) 'next': page.last,
    });
  }

  ApiResponse _files(String pack, List<String> asked) {
    final Map<String, Uint8List> files = packs[pack]!;
    final Map<String, Uint8List> taken = <String, Uint8List>{};
    final List<String> large = <String>[];
    final List<String> gone = <String>[];
    int bytesTaken = 0;
    for (final String path in asked) {
      final Uint8List? bytes = files[path];
      if (bytes == null) {
        gone.add(path);
        continue;
      }
      final int packed = writeZip(<String, Uint8List>{path: bytes}).length;
      if (packed > pieceBytes) {
        large.add(path);
      } else if (bytesTaken + packed <= pieceBytes) {
        taken[path] = bytes;
        bytesTaken += packed;
      } else {
        break;
      }
    }
    return _ok(<String, Object?>{
      'archive': base64Encode(writeZip(taken)),
      'large': large,
      'gone': gone,
    });
  }

  ApiResponse _document(String name, Uri uri) => documents[name] == null
      ? refusal(404, 'not-found')
      : _part(
          Uint8List.fromList(
            gzip.encode(utf8.encode(jsonEncode(documents[name]))),
          ),
          'gzip',
          uri,
        );

  ApiResponse _part(Uint8List bytes, String encoding, Uri uri) {
    final String sha = hashOf(bytes);
    final Map<String, Object?> head = <String, Object?>{
      'sha256': sha,
      'bytes': bytes.length,
      'encoding': encoding,
    };
    if (uri.queryParameters['have'] == sha) return _ok(head);
    final int at = int.parse(uri.queryParameters['at'] ?? '0');
    return _ok(<String, Object?>{
      ...head,
      'at': at,
      'data': base64Encode(
        Uint8List.sublistView(bytes, at, min(at + pieceBytes, bytes.length)),
      ),
    });
  }

  ApiResponse _upload(Map<String, Object?> body) {
    if (body['archive'] case final String archive) {
      final Uint8List zip = base64Decode(archive);
      if (zip.length > PackTransfer.pieceBytes) {
        return refusal(413, 'too-large');
      }
      final Map<String, Uint8List> files = unzip(zip);
      files.forEach((String sha, Uint8List bytes) {
        if (hashOf(bytes) != sha) throw StateError('wrong name $sha');
        uploads[sha] = bytes;
      });
      return _ok(<String, Object?>{'held': files.keys.toList()});
    }
    final String sha = body['sha256']! as String;
    final Uint8List piece = base64Decode(body['data']! as String);
    if (piece.length > PackTransfer.pieceBytes) {
      return refusal(413, 'too-large');
    }
    final int at = body['at']! as int;
    if (uploads.containsKey(sha)) {
      return _ok(<String, Object?>{
        'held': <Object?>[sha],
      });
    }
    final BytesBuilder pieces = _pieces[sha] ??= BytesBuilder();
    if (at > pieces.length) {
      return refusal(
        400,
        'invalid-request',
        extra: <String, Object?>{'at': pieces.length},
      );
    }
    if (at < pieces.length) {
      return _ok(<String, Object?>{'held': <Object?>[]});
    }
    pieces.add(piece);
    if (pieces.length < (body['bytes']! as int)) {
      return _ok(<String, Object?>{'held': <Object?>[]});
    }
    uploads[sha] = _pieces.remove(sha)!.takeBytes();
    if (hashOf(uploads[sha]!) != sha) return refusal(400, 'invalid-request');
    return _ok(<String, Object?>{
      'held': <Object?>[sha],
    });
  }

  ApiResponse _apply(String pack, Map<String, Object?> body) {
    final String id = body['change']! as String;
    if (_jobs[id] case final _Job known) return _ok(known.json, 202);
    final _Job job = _jobs[id] = _Job(id, pack);
    final Map<String, Object?> files = body['files']! as Map<String, Object?>;
    final List<String> missing = <String>[
      for (final Object? sha in files.values)
        if (sha is String && !uploads.containsKey(sha)) sha,
    ];
    if (!scopes.contains('apply')) return refusal(403, 'scope-missing');
    if (refuse != null) {
      job.refused = refuse;
      refuse = null;
    } else if (body['revision'] != revision(pack)) {
      job.refused = <String, Object?>{
        'code': 'conflict',
        'revision': revision(pack),
      };
    } else if (missing.isNotEmpty) {
      job.refused = <String, Object?>{
        'code': 'invalid-request',
        'missing': missing,
      };
    } else {
      job.files = <String, Uint8List?>{
        for (final MapEntry<String, Object?> file in files.entries)
          file.key: file.value == null ? null : uploads[file.value],
      };
    }
    return _ok(job.json, 202);
  }

  ApiResponse _change(String id) {
    final _Job? job = _jobs[id];
    if (job == null) return refusal(404, 'not-found');
    if (!job.over) {
      if (job.state == ChangeState.writing && job.refused == null) {
        write(job.pack, job.files);
        applied++;
      }
      job.state = switch (job.state) {
        ChangeState.checking when job.refused != null => ChangeState.refused,
        final ChangeState state => ChangeState.values[state.index + 1],
      };
      if (job.state == ChangeState.done) {
        job
          ..revision = revision(job.pack)
          ..hotload = hotload;
      }
    }
    return _ok(job.json);
  }
}

class _Job {
  _Job(this.id, this.pack);

  final String id, pack;
  ChangeState state = ChangeState.waiting;
  Map<String, Uint8List?> files = const <String, Uint8List?>{};
  Map<String, Object?>? refused;
  String? revision;
  List<String>? hotload;

  bool get over => state == ChangeState.done || state == ChangeState.refused;

  Map<String, Object?> get json => <String, Object?>{
    'change': id,
    'pack': pack,
    'state': state.name,
    if (state == ChangeState.done) ...<String, Object?>{
      'revision': revision,
      'backup': '$pack-0f6c1f0e',
      'hotload': ?hotload,
    },
    if (state == ChangeState.refused) 'error': refused,
  };
}
