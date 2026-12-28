import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/server/pack_transfer.dart';
import 'package:iris_studio/server/server_connection.dart';
import 'package:iris_studio/server/server_state.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

import 'server_fake.dart';
import 'server_iris.dart';

/// Bytes that no archive makes smaller.
Uint8List noise(int length, [int seed = 7]) {
  final Random random = Random(seed);
  return Uint8List.fromList(
    List<int>.generate(length, (int _) => random.nextInt(256)),
  );
}

Uint8List text(String words) => Uint8List.fromList(utf8.encode(words));

/// A connected transfer. Every wait is over at once.
Future<(PackTransfer, ServerConnection)> connected(
  MemoryIris iris, {
  bool Function()? wanted,
}) async {
  final ServerConnection connection = ServerConnection(
    profile: bothPaths,
    token: liveServerToken,
    open: iris.network.open,
    delay: (Duration _) => Future<void>.delayed(Duration.zero),
  );
  addTearDown(connection.dispose);
  unawaited(connection.connect());
  for (int i = 0; i < 50 && !connection.status.online; i++) {
    await settle();
  }
  return (PackTransfer(connection, wanted: wanted), connection);
}

/// Answers the requests that [number] picks like a path that breaks.
void breakAt(
  MemoryIris iris,
  bool Function(int number, ApiRequest request) at,
) {
  final Set<int> broken = <int>{};
  final FakeHandler whole = iris.network.handler;
  int number = 0;
  iris.network.handler = (ApiRequest request) async {
    final int now = number++;
    if (at(now, request) && broken.add(now)) {
      await whole(request);
      throw const TransportFailure(ConnectionPath.direct, 'unreachable');
    }
    return whole(request);
  };
}

void main() {
  group('manifest', () {
    test('has the revision of the fixture', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      });
      final (PackTransfer transfer, _) = await connected(iris);
      final PackManifest manifest = await transfer.manifest('pine-coast');
      final Map<String, Object?> fixture = irisFixture('manifest');
      expect(manifest.revision, fixture['revision']);
      expect(<Object>[
        for (final MapEntry<String, ({String sha, int bytes})> file
            in manifest.files.entries)
          <Object>[file.key, file.value.sha, file.value.bytes],
      ], fixture['files']);
    });

    test('comes in pages', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      })..pageEntries = 2;
      final (PackTransfer transfer, _) = await connected(iris);
      final PackManifest manifest = await transfer.manifest('pine-coast');
      expect(manifest.files.keys, hasLength(fixturePack().length));
    });

    test('starts again when the pack changes between two pages', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      })..pageEntries = 2;
      bool changed = false;
      iris.before = (int _, ApiRequest request) {
        if (changed || !request.path.contains('after=')) return;
        changed = true;
        iris.packs['pine-coast']!['biomes/new.json'] = text('{}');
      };
      final (PackTransfer transfer, _) = await connected(iris);
      final PackManifest manifest = await transfer.manifest('pine-coast');
      expect(manifest.revision, iris.revision('pine-coast'));
      expect(manifest.files, contains('biomes/new.json'));
    });

    test('waits while the server hashes', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      })..working = 3;
      final (PackTransfer transfer, _) = await connected(iris);
      expect((await transfer.manifest('pine-coast')).files, isNotEmpty);
    });

    test('of a pack that is gone is refused in words', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      final (PackTransfer transfer, _) = await connected(iris);
      await expectLater(
        transfer.manifest('pine-coast'),
        throwsA(
          isA<ServerRefusal>().having(
            (ServerRefusal refusal) => refusal.code,
            'code',
            'not-found',
          ),
        ),
      );
    });
  });

  group('files', () {
    test('of the fixture archive are read', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      });
      final (PackTransfer transfer, _) = await connected(iris);
      final FakeHandler whole = iris.network.handler;
      iris.network.handler = (ApiRequest request) =>
          request.path.endsWith('/files')
          ? ApiResponse(200, irisFixture('files-answer'))
          : whole(request);
      final List<Object?> asked =
          irisFixture('files-request')['files']! as List<Object?>;
      final Map<String, Uint8List> held = <String, Uint8List>{};
      final PackManifest manifest = await transfer.manifest('pine-coast');
      final List<Object?> large =
          irisFixture('files-answer')['large']! as List<Object?>;
      await transfer.contents('pine-coast', <String, ({String sha, int bytes})>{
        for (final Object? path in asked)
          if (!large.contains(path) && manifest.files[path] != null)
            path! as String: manifest.files[path]!,
      }, held);
      expect(held, isNotEmpty);
    });

    test('only come when they are not held', () async {
      final Map<String, Uint8List> files = fixturePack();
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': files,
      });
      final (PackTransfer transfer, _) = await connected(iris);
      final Map<String, Uint8List> held = <String, Uint8List>{
        for (final Uint8List bytes in files.values.skip(1))
          hashOf(bytes): bytes,
      };
      await transfer.fetch('pine-coast', held);
      final List<Object?> asked =
          (iris.network.sentTo('/v1/packs/pine-coast/files').single.$2.body!
                  as Map<String, Object?>)['files']!
              as List<Object?>;
      expect(asked, <String>[files.keys.first]);
    });

    test('come whole in many archives and pieces', () async {
      final Map<String, Uint8List> files = <String, Uint8List>{
        for (int i = 0; i < 40; i++) 'objects/a$i.iob': noise(3000, i),
        'objects/large.iob': noise(30000, 99),
        'dimensions/pine-coast.json': text('{}'),
      };
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': files,
      })..pieceBytes = 12000;
      final (PackTransfer transfer, _) = await connected(iris);
      final Map<String, Uint8List> held = <String, Uint8List>{};
      final List<(int, int)> steps = <(int, int)>[];
      final PackManifest manifest = await transfer.fetch(
        'pine-coast',
        held,
        progress: (int done, int of) => steps.add((done, of)),
      );
      expect(manifest.files, hasLength(files.length));
      files.forEach(
        (String path, Uint8List bytes) =>
            expect(held[manifest.files[path]!.sha], bytes, reason: path),
      );
      expect(steps.first, (0, files.length));
      expect(steps.last, (files.length, files.length));
    });

    test('that change meanwhile are read again', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      });
      bool changed = false;
      iris.before = (int _, ApiRequest request) {
        if (changed || !request.path.endsWith('/files')) return;
        changed = true;
        iris.packs['pine-coast']!
          ..['biomes/new.json'] = text('{"name":"new"}')
          ..remove(iris.packs['pine-coast']!.keys.last);
      };
      final (PackTransfer transfer, _) = await connected(iris);
      final Map<String, Uint8List> held = <String, Uint8List>{};
      final PackManifest manifest = await transfer.fetch('pine-coast', held);
      expect(manifest.revision, iris.revision('pine-coast'));
      expect(held.keys, containsAll(manifest.hashes.values));
    });

    test('go on where a break stopped them, after every request', () async {
      final Map<String, Uint8List> files = <String, Uint8List>{
        for (int i = 0; i < 12; i++) 'objects/a$i.iob': noise(3000, i),
        'objects/large.iob': noise(30000, 99),
      };
      int requests = 0;
      {
        final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
          'pine-coast': files,
        })..pieceBytes = 12000;
        final (PackTransfer transfer, _) = await connected(iris);
        await transfer.fetch('pine-coast', <String, Uint8List>{});
        requests = iris.answered;
      }
      expect(requests, greaterThan(5));
      for (int at = 0; at < requests; at++) {
        final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
          'pine-coast': files,
        })..pieceBytes = 12000;
        final (PackTransfer transfer, _) = await connected(iris);
        breakAt(
          iris,
          (int number, ApiRequest request) =>
              request.path != '/v1/hello' && number == at,
        );
        final Map<String, Uint8List> held = <String, Uint8List>{};
        final PackManifest manifest = await transfer.fetch('pine-coast', held);
        expect(held.keys, containsAll(manifest.hashes.values), reason: '$at');
      }
    });

    test('nobody waits for any more are not asked for', () async {
      bool wanted = true;
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      });
      final (PackTransfer transfer, _) = await connected(
        iris,
        wanted: () => wanted,
      );
      final PackManifest manifest = await transfer.manifest('pine-coast');
      wanted = false;
      await expectLater(
        transfer.fetch('pine-coast', <String, Uint8List>{}, known: manifest),
        throwsA(isA<NotWanted>()),
      );
      expect(iris.network.sentTo('/v1/packs/pine-coast/files'), isEmpty);
    });
  });

  group('parts', () {
    test('of the fixture make one document', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      final FakeHandler whole = iris.network.handler;
      iris.network.handler = (ApiRequest request) => switch (request.path) {
        '/v1/catalog' => ApiResponse(200, irisFixture('part-1')),
        final String path when path.startsWith('/v1/catalog?at=') =>
          ApiResponse(200, irisFixture('part-2')),
        _ => whole(request),
      };
      final (PackTransfer transfer, _) = await connected(iris);
      final ({String sha, Uint8List bytes}) part = (await transfer.part(
        '/v1/catalog',
      ))!;
      expect(part.sha, irisFixture('part-1')['sha256']);
      expect(part.bytes, hasLength(irisFixture('part-1')['bytes']! as int));
    });

    test('that are held are not sent again', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      iris.documents['catalog'] = <String, Object?>{'blocks': 3};
      final (PackTransfer transfer, _) = await connected(iris);
      final ({String sha, Map<String, Object?> document}) catalog =
          (await transfer.document('/v1/catalog'))!;
      expect(catalog.document, <String, Object?>{'blocks': 3});
      expect(await transfer.document('/v1/catalog', have: catalog.sha), isNull);
    });

    test('of another content start again', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{})
        ..pieceBytes = 1000
        ..archives['sails'] = noise(2500, 1);
      iris.before = (int _, ApiRequest request) {
        if (request.path.endsWith('at=1000')) {
          iris.archives['sails'] = noise(1800, 2);
        }
      };
      final (PackTransfer transfer, _) = await connected(iris);
      final ({String sha, Uint8List bytes}) part = (await transfer.part(
        '/v1/mods/sails',
      ))!;
      expect(part.bytes, noise(1800, 2));
    });
  });

  group('uploads', () {
    test('go up in archives and pieces, each content once', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      final (PackTransfer transfer, _) = await connected(iris);
      final Map<String, Uint8List> contents = <String, Uint8List>{
        for (int i = 0; i < 6; i++) hashOf(noise(300000, i)): noise(300000, i),
        hashOf(noise(1600000, 50)): noise(1600000, 50),
      };
      final Set<String> waiting = contents.keys.toSet();
      final List<int> steps = <int>[];
      await transfer.upload(
        waiting,
        (String sha) => contents[sha]!,
        progress: (int done, int _) => steps.add(done),
      );
      expect(waiting, isEmpty);
      expect(iris.uploads.keys.toSet(), contents.keys.toSet());
      expect(steps.last, contents.length);
      for (final (ConnectionPath _, ApiRequest request) in iris.network.sentTo(
        '/v1/uploads',
      )) {
        expect(
          utf8Length(jsonEncode(request.body)),
          lessThan(PackTransfer.applyBytes + 1),
        );
      }
    });

    test('go on after a break in each request', () async {
      final Map<String, Uint8List> contents = <String, Uint8List>{
        hashOf(noise(500000, 1)): noise(500000, 1),
        hashOf(noise(500000, 2)): noise(500000, 2),
        hashOf(noise(1600000, 3)): noise(1600000, 3),
      };
      for (int at = 0; at < 5; at++) {
        final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
        final (PackTransfer transfer, _) = await connected(iris);
        int uploads = 0;
        breakAt(
          iris,
          (int _, ApiRequest request) =>
              request.path == '/v1/uploads' && uploads++ == at,
        );
        await transfer.upload(
          contents.keys.toSet(),
          (String sha) => contents[sha]!,
        );
        expect(iris.uploads.keys.toSet(), contents.keys.toSet(), reason: '$at');
      }
    });
  });

  test('an upload starts again on a server that restarted', () async {
    final Uint8List large = noise(1600000, 3);
    final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
    int uploads = 0;
    iris.before = (int _, ApiRequest request) {
      if (request.path == '/v1/uploads' && uploads++ == 2) iris.forget();
    };
    final (PackTransfer transfer, _) = await connected(iris);
    await transfer.upload(<String>{hashOf(large)}, (String _) => large);
    expect(iris.uploads[hashOf(large)], large);
  });

  group('a change', () {
    late MemoryIris iris;
    late PackTransfer transfer;
    late Uint8List wanted;

    setUp(() async {
      iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': fixturePack(),
      });
      (transfer, _) = await connected(iris);
      wanted = text('{"name":"Plains"}\n');
    });

    PackChange change({String? path}) {
      final Map<String, String> hashes = <String, String>{
        for (final MapEntry<String, Uint8List> file
            in iris.packs['pine-coast']!.entries)
          file.key: hashOf(file.value),
      };
      return PackChange(
        pack: 'pine-coast',
        revision: packRevision(hashes),
        expected: packRevision(<String, String>{
          ...hashes,
          path ?? 'biomes/plains.json': hashOf(wanted),
        }),
        files: <String, String?>{path ?? 'biomes/plains.json': hashOf(wanted)},
      );
    }

    Future<void> send() =>
        transfer.upload(<String>{hashOf(wanted)}, (String _) => wanted);

    test('is written once and named with its steps', () async {
      await send();
      final PackChange asked = change();
      expect((await transfer.apply(asked)).state, ChangeState.waiting);
      expect((await transfer.apply(asked)).state, ChangeState.waiting);
      final List<ChangeState> steps = <ChangeState>[];
      final ChangeStatus status = (await transfer.follow(
        asked,
        state: steps.add,
      ))!;
      expect(status.state, ChangeState.done);
      expect(status.revision, asked.expected);
      expect(status.backup, isNotNull);
      expect(steps, <ChangeState>[
        ChangeState.checking,
        ChangeState.writing,
        ChangeState.reloading,
        ChangeState.done,
      ]);
      expect(iris.applied, 1);
      expect(iris.packs['pine-coast']!['biomes/plains.json'], wanted);
    });

    test('is written once when the answer to it gets lost', () async {
      await send();
      final PackChange asked = change();
      int applies = 0;
      breakAt(
        iris,
        (int _, ApiRequest request) =>
            request.path.endsWith('/apply') && applies++ == 0,
      );
      await transfer.apply(asked);
      expect((await transfer.follow(asked))!.state, ChangeState.done);
      expect(iris.applied, 1);
    });

    test('that the server forgot is unknown', () async {
      await send();
      final PackChange asked = change();
      await transfer.apply(asked);
      iris.forget();
      expect(await transfer.follow(asked), isNull);
    });

    test('names the contents the server lacks', () async {
      final PackChange asked = change();
      await transfer.apply(asked);
      final ChangeStatus status = (await transfer.follow(asked))!;
      expect(status.state, ChangeState.refused);
      expect(status.named('missing'), <String>[hashOf(wanted)]);
    });

    test('of another state of the pack is a conflict', () async {
      await send();
      final PackChange asked = change();
      iris.write('pine-coast', <String, Uint8List?>{
        'biomes/new.json': text('{}'),
      });
      await transfer.apply(asked);
      final ChangeStatus status = (await transfer.follow(asked))!;
      expect(status.problem!.code, 'conflict');
      expect(status.error['revision'], iris.revision('pine-coast'));
    });

    test('of too many files is not sent', () async {
      final PackChange large = PackChange(
        pack: 'pine-coast',
        revision: iris.revision('pine-coast'),
        expected: iris.revision('pine-coast'),
        files: <String, String?>{
          for (int i = 0; i < 12000; i++) 'objects/a$i.iob': hashOf(<int>[i]),
        },
      );
      await expectLater(
        transfer.apply(large),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            'Too many changed files. Export a ZIP.',
          ),
        ),
      );
      expect(iris.network.sentTo('/v1/packs/pine-coast/apply'), isEmpty);
    });

    test('reads every answer of the fixtures', () {
      ChangeStatus read(String name) => ChangeStatus.read(irisFixture(name));
      expect(read('change-waiting').state, ChangeState.waiting);
      expect(read('change-done').revision, hasLength(64));
      expect(read('change-refused-invalid').named('problems'), isNotEmpty);
    });

    test('survives being written down', () {
      final PackChange asked = change();
      final PackChange back = PackChange.read(
        jsonDecode(jsonEncode(asked.toJson())),
      )!;
      expect(back.id, asked.id);
      expect(back.files, asked.files);
      expect(back.expected, asked.expected);
    });
  });

  group('a pregeneration', () {
    test('is paused with the request of the fixture', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      final Map<String, Object?> asked = irisFixture('pregen-request');
      final Map<String, Object?> answer = irisFixture('pregen-answer');
      iris.pregen = <String, Object?>{
        ...answer['pregen']! as Map<String, Object?>,
        'paused': false,
      };
      final (PackTransfer transfer, _) = await connected(iris);
      final PregenStatus? now = await transfer.pregen(
        asked['job']! as String,
        PregenAction.pause,
      );
      final ApiRequest sent = iris.network.sentTo('/v1/pregen').single.$2;
      expect(sent.body, asked);
      expect(sent.headers['X-Iris-Counter'], isNotNull);
      expect(now!.paused, isTrue);
      expect(
        (now.generated, now.total, now.world),
        (5120, 160000, 'overworld'),
      );
    });

    test('that is over says so', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{});
      final (PackTransfer transfer, _) = await connected(iris);
      await expectLater(
        transfer.pregen('a1b2', PregenAction.cancel),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('the request of the fixture leads to its revision', () {
    final Map<String, String> hashes = <String, String>{
      for (final MapEntry<String, Uint8List> file in fixturePack().entries)
        file.key: hashOf(file.value),
    };
    final Map<String, Object?> request = irisFixture('apply-request');
    expect(packRevision(hashes), request['revision']);
    (request['files']! as Map<String, Object?>).forEach(
      (String path, Object? sha) =>
          sha is String ? hashes[path] = sha : hashes.remove(path),
    );
    expect(packRevision(hashes), irisFixture('change-done')['revision']);
  });
}
