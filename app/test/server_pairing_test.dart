import 'dart:async';
import 'dart:convert';

import 'package:iris_studio/server/pair_problem.dart';
import 'package:iris_studio/server/error_copy.dart';
import 'package:iris_studio/server/pairing.dart';
import 'package:iris_studio/server/server_connection.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/server_proof.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

import 'server_fake.dart';

const String httpsPage = 'https://iris.volmitsoftware.com';

Map<String, Object?> validPayload() => <String, Object?>{
  'v': 1,
  'directUrl': 'http://127.0.0.1:9799',
  'relayUrl': 'wss://gloss-relay-437930007071.us-central1.run.app',
  'fingerprint': fakeFingerprint,
  'serverKey': fakeServerKey,
  'tokenId': 'tok_Ab3dEf6hIj9kLm2n',
  'secret': pairSecret,
  'expiresAt': '2026-11-13T10:10:00Z',
  'label': 'laptop',
  'serverName': 'Twin Peaks',
  'scopes': <Object?>['read', 'apply'],
  'folders': <Object?>['pine-coast'],
};

void main() {
  group('pairing code', () {
    test('should decode a code made like the server makes it', () {
      final PairingPayload payload = decodePairingCode(
        fakeCode(label: 'laptop'),
      );
      expect(payload.fingerprint, fakeFingerprint);
      expect(payload.serverKey, fakeServerKey);
      expect(payload.tokenId, liveTokenId);
      expect(payload.secret, pairSecret);
      expect(payload.directUrl, 'http://127.0.0.1:9799');
      expect(payload.relayUrl, 'ws://127.0.0.1:9797');
      expect(payload.expiresAt, DateTime.utc(2030));
      expect(payload.label, 'laptop');
      expect(payload.serverName, 'Twin Peaks');
      expect(payload.scopes, <String>['read', 'monitor', 'pregen', 'apply']);
      expect(payload.packs, <String>['pine-coast']);
      expect(payload.serverId, fakeFingerprint.substring(7, 23));
    });

    test('should read a link without scopes or folders as no scopes and every pack', () {
      final PairingPayload payload = decodePairingCode(
        codeOf(
          <String, Object?>{...validPayload()}
            ..remove('scopes')
            ..remove('folders')
            ..['label'] = '  ',
        ),
      );
      expect(payload.scopes, isEmpty);
      expect(payload.packs, isNull);
      expect(payload.label, isNull, reason: 'a blank label is no label');
    });

    test('should refuse every malformed code with its reason', () {
      final Map<String, String> cases = <String, String>{
        'ANM1.${codeOf(validPayload()).substring(5)}': 'prefix',
        'IRS1.${'A' * 4100}': 'prefix',
        'IRS1.': 'base64',
        'IRS1.not+base64': 'base64',
        'IRS1.${base64UrlNoPadding(utf8.encode('not json'))}': 'json',
        'IRS1.${base64UrlNoPadding(utf8.encode('[1]'))}': 'version',
        codeOf(<String, Object?>{...validPayload(), 'v': 2}): 'version',
        codeOf(<String, Object?>{
          ...validPayload(),
          'fingerprint': 'sha256:${'0' * 64}',
        }): 'fingerprint',
        codeOf(<String, Object?>{
          ...validPayload(),
          'fingerprint': fakeFingerprint.toUpperCase(),
        }): 'fields',
        codeOf(<String, Object?>{...validPayload(), 'tokenId': 'abc'}):
            'fields',
        codeOf(<String, Object?>{
          ...validPayload(),
          'secret': pairSecret.substring(1),
        }): 'fields',
        codeOf(<String, Object?>{...validPayload(), 'expiresAt': 'soon'}):
            'expiry',
        codeOf(
          <String, Object?>{...validPayload()}
            ..remove('directUrl')
            ..remove('relayUrl'),
        ): 'no-path',
        codeOf(<String, Object?>{
          ...validPayload(),
          'directUrl': 'http://192.168.1.5:9799',
        }): 'address',
        codeOf(<String, Object?>{
          ...validPayload(),
          'relayUrl': 'ws://relay.example.net',
        }): 'address',
        codeOf(<String, Object?>{
          ...validPayload(),
          'directUrl': 'ftp://127.0.0.1',
        }): 'address',
        codeOf(<String, Object?>{...validPayload(), 'scopes': 'read'}): 'list',
        codeOf(<String, Object?>{
          ...validPayload(),
          'folders': <Object?>[1],
        }): 'list',
      };
      cases.forEach((String code, String reason) {
        expect(
          () => decodePairingCode(code),
          throwsA(
            isA<PairingCodeError>().having(
              (PairingCodeError error) => error.message,
              'message',
              reason,
            ),
          ),
          reason: reason,
        );
      });
    });

    test('should accept plain http and ws only on this computer', () {
      final PairingPayload loopback = decodePairingCode(
        codeOf(<String, Object?>{
          ...validPayload(),
          'directUrl': 'http://localhost:9799',
          'relayUrl': 'ws://127.0.0.1:9797',
        }),
      );
      expect(loopback.directUrl, 'http://localhost:9799');
      expect(loopback.relayUrl, 'ws://127.0.0.1:9797');
      final PairingPayload secure = decodePairingCode(
        codeOf(<String, Object?>{
          ...validPayload(),
          'directUrl': 'https://play.example.net:9799',
        }),
      );
      expect(secure.directUrl, 'https://play.example.net:9799');
    });

    test('should take the code out of a pasted link', () {
      expect(
        extractPairingCode(
          '  https://iris.volmitsoftware.com/#/pair/IRS1.abc  ',
        ),
        'IRS1.abc',
      );
      expect(
        extractPairingCode(
          'https://iris.volmitsoftware.com/#/pair/IRS1.abc?x=1',
        ),
        'IRS1.abc',
      );
      expect(extractPairingCode('IRS1.abc'), 'IRS1.abc');
    });

    test('should make the link for Studio desktop and read it', () {
      final String link = desktopLink(
        'https://iris.volmitsoftware.com/#/pair/IRS1.abc?pack=pine-coast',
      );
      expect(link, 'iris-studio://pair/IRS1.abc?pack=pine-coast');
      expect(extractPairingCode(link), 'IRS1.abc');
      expect(pairingPack(link), 'pine-coast');
      expect(desktopLink('IRS1.abc'), 'iris-studio://pair/IRS1.abc');
    });

    test('should read the link and the pack of the fixture', () {
      final Map<String, Object?> fixture = irisFixture('link');
      final String link = fixture['link']! as String;
      final Map<String, Object?> code =
          fixture['code']! as Map<String, Object?>;
      final PairingPayload payload = decodePairingCode(
        extractPairingCode(link),
      );
      expect(pairingPack(link), fixture['pack']);
      expect(payload.fingerprint, code['fingerprint']);
      expect(payload.secret, code['secret']);
      expect(payload.relayUrl, code['relayUrl']);
      expect(payload.scopes, code['scopes']);
      expect(payload.packs, code['folders']);
    });

    test('should take only a pack name out of a link', () {
      expect(pairingPack('IRS1.abc?pack=pine-coast&x=1'), 'pine-coast');
      expect(pairingPack('IRS1.abc'), isNull);
      expect(pairingPack('IRS1.abc?pack=../world'), isNull);
      expect(pairingPack('IRS1.abc?pack=%'), isNull);
    });
  });

  group('pair', () {
    late FakeNetwork network;

    setUp(() => network = FakeNetwork(pairingServer()));

    List<(ConnectionPath, ApiRequest)> pairs() => network.sentTo('/v1/pair');

    Future<PairingRefused> refused(
      PairingPayload payload, {
      String? pageOrigin,
      Duration? pathTimeout,
    }) async {
      try {
        await pairServer(
          payload,
          network.open,
          pageOrigin: pageOrigin,
          pathTimeout: pathTimeout ?? const Duration(seconds: 8),
        );
      } on PairingRefused catch (refusal) {
        return refusal;
      }
      fail('paired');
    }

    final PairingPayload both = fakePayload(
      directUrl: 'http://127.0.0.1:9799',
      relayUrl: 'ws://127.0.0.1:9797',
    );

    test('should exchange the secret for a token', () async {
      final (ServerToken token, String? name) = await pairServer(
        both,
        network.open,
        client: 'Chrome on macOS',
      );
      expect(pairs().single.$1, ConnectionPath.direct);
      expect(token.token, liveToken);
      expect(token.tokenId, liveTokenId);
      expect(token.scopes, <String>['read', 'monitor', 'pregen', 'apply']);
      expect(token.packs, <String>['pine-coast']);
      expect(token.lifetime, const Duration(days: 7));
      expect(name, isNull);
      expect(pairs().single.$2.body, <String, Object?>{
        'tokenId': liveTokenId,
        'secret': pairSecret,
        'client': 'Chrome on macOS',
      });
    });

    test('should pair over the relay with a proven server when the direct path is unreachable', () async {
      network.down.add(ConnectionPath.direct);
      await pairServer(both, network.open);
      final ApiRequest hello = network.sentTo('/v1/hello').single.$2;
      expect(hello.headers[challengeHeader], hasLength(43));
      expect(pairs().single.$1, ConnectionPath.relay);
    });

    test('should send at most 128 characters of the browser name and none when it is empty', () async {
      await pairServer(both, network.open, client: 'x' * 200);
      expect(
        (pairs().last.$2.body! as Map<String, Object?>)['client'],
        'x' * 128,
      );
      await pairServer(both, network.open, client: '');
      expect(
        (pairs().last.$2.body! as Map<String, Object?>).containsKey('client'),
        isFalse,
      );
    });

    test(
      'should take the server name from the pair answer, else from hello',
      () async {
        network.handler = pairingServer(
          serverName: 'Hello Name',
          answer: () => pairAnswer(serverName: '  Pair Name  '),
        );
        expect((await pairServer(both, network.open)).$2, 'Pair Name');
        network.handler = pairingServer(serverName: 'Hello Name');
        expect((await pairServer(both, network.open)).$2, 'Hello Name');
      },
    );

    test('should never send the secret to a direct path that answers as another server', () async {
      network.pathHandlers[ConnectionPath.direct] = serverHandler(
        fingerprint: 'sha256:${'0' * 64}',
      );
      await pairServer(both, network.open);
      expect(
        pairs().map(((ConnectionPath, ApiRequest) sent) => sent.$1),
        <ConnectionPath>[ConnectionPath.relay],
      );
    });

    test(
      'should refuse a relay without a valid proof and send no secret anywhere',
      () async {
        for (final FakeHandler relay in <FakeHandler>[
          serverHandler(prove: false),
          serverHandler(seed: otherSeed),
          tamperedProof(pairingServer()),
          serverHandler(prefix: 'iris-relay/1 '),
        ]) {
          network = FakeNetwork(relay);
          final PairingRefused refusal = await refused(
            fakePayload(relayUrl: 'ws://127.0.0.1:9797'),
          );
          expect(refusal.failure, PairingFailure.wrongServer);
          expect(pairs(), isEmpty);
          expect(
            network.sent.any(
              ((ConnectionPath, ApiRequest) sent) =>
                  jsonEncode(sent.$2.body).contains(pairSecret),
            ),
            isFalse,
          );
        }
      },
    );

    test('should refuse a token answered for another fingerprint', () async {
      network.handler = pairingServer(
        answer: () => pairAnswer(fingerprint: 'sha256:${'0' * 64}'),
      );
      final PairingRefused refusal = await refused(
        fakePayload(directUrl: 'http://127.0.0.1:9799'),
      );
      expect(refusal.failure, PairingFailure.wrongServer);
    });

    group('which refusal is reported', () {
      test('should put the server refusing the secret first', () async {
        network.pathHandlers[ConnectionPath.direct] = serverHandler(
          fingerprint: 'sha256:${'0' * 64}',
        );
        network.pathHandlers[ConnectionPath.relay] = serverHandler(
          rest: (ApiRequest request) => refusal(401, 'pairing-invalid'),
        );
        final PairingRefused outcome = await refused(both);
        expect(outcome.code, 'pairing-invalid');
        expect(outcome.failure, PairingFailure.used);
        expect(outcome.copy, serverCopy('pairing-invalid'));
      });

      test('should put a path that answered without pairing ahead of a blocked direct path', () async {
        network.down.add(ConnectionPath.direct);
        network.pathHandlers[ConnectionPath.relay] = (ApiRequest request) =>
            refusal(503, 'busy');
        final PairingRefused outcome = await refused(
          both,
          pageOrigin: httpsPage,
        );
        expect(outcome.code, 'busy');
        expect(outcome.copy, serverCopy('busy'));
      });

      test('should carry the wait the pairing limit names', () async {
        network.handler = pairingServer(
          answer: () => refusal(
            429,
            'rate-limited',
            extra: <String, Object?>{'retryAfterMillis': 40500},
          ),
        );
        final PairingRefused outcome = await refused(
          fakePayload(directUrl: 'http://127.0.0.1:9799'),
        );
        expect(outcome.code, 'rate-limited');
        expect(outcome.retryAfter, const Duration(milliseconds: 40500));
      });

      test('should word the origin a direct path refuses', () async {
        network.pathHandlers[ConnectionPath.direct] = (ApiRequest request) =>
            refusal(403, 'origin-not-allowed');
        network.down.add(ConnectionPath.relay);
        final PairingRefused outcome = await refused(
          both,
          pageOrigin: httpsPage,
        );
        expect(outcome.failure, PairingFailure.originNotAllowed);
        expect(outcome.copy.next, contains(httpsPage));
      });

      test('should word the origin when the server refused it without CORS headers', () async {
        // The browser cannot read the refusal; a no-cors probe of the same
        // address got an answer, so the transport says origin-not-allowed.
        network.down.add(ConnectionPath.direct);
        network.failWith[ConnectionPath.direct] = const TransportFailure(
          ConnectionPath.direct,
          'origin-not-allowed',
          'probe answered',
          httpsPage,
        );
        network.serverOnRelay = false;
        final PairingRefused outcome = await refused(
          both,
          pageOrigin: httpsPage,
        );
        expect(outcome.failure, PairingFailure.originNotAllowed);
        final PairProblem problem = pairProblem(
          outcome,
          pageOrigin: httpsPage,
          directUrl: both.directUrl,
        );
        expect(
          problem.title,
          'The server does not accept this editor\'s address.',
        );
        expect(problem.next, contains('editor.allowedOrigins in iris.json'));
        expect(problem.next, contains(httpsPage));
        network.down.add(ConnectionPath.relay);
        expect(
          (await refused(both, pageOrigin: httpsPage)).failure,
          PairingFailure.originNotAllowed,
          reason: 'a dead relay does not hide a server that answered',
        );
      });

      test('should put the browser blocking a local address ahead of a relay without the server', () async {
        network.down.add(ConnectionPath.direct);
        network.serverOnRelay = false;
        expect(
          (await refused(both, pageOrigin: httpsPage)).failure,
          PairingFailure.localNetworkBlocked,
        );
      });

      test(
        'should say the server did not answer when neither path reached it',
        () async {
          network.down.add(ConnectionPath.direct);
          network.serverOnRelay = false;
          expect((await refused(both)).failure, PairingFailure.unreachable);
          expect(
            (await refused(
              fakePayload(directUrl: null, relayUrl: 'ws://127.0.0.1:9797'),
            )).failure,
            PairingFailure.relayUnavailable,
            reason: 'a link with only the relay names the relay',
          );
          network.serverOnRelay = true;
          network.down.add(ConnectionPath.relay);
          expect(
            (await refused(both)).failure,
            PairingFailure.relayUnreachable,
          );
        },
      );

      test('should say nothing answered when no path did', () async {
        network.down.add(ConnectionPath.direct);
        expect(
          (await refused(fakePayload(directUrl: 'http://127.0.0.1:9799')))
              .failure,
          PairingFailure.unreachable,
        );
        network.gate = (ConnectionPath path, ApiRequest request) =>
            Completer<void>().future;
        network.down.clear();
        final PairingRefused silent = await refused(
          fakePayload(
            directUrl: 'https://play.example.net:9799',
            relayUrl: 'ws://127.0.0.1:9797',
          ),
          pageOrigin: httpsPage,
          pathTimeout: const Duration(milliseconds: 30),
        );
        expect(
          silent.failure,
          PairingFailure.unreachable,
          reason: 'an https address is not blocked as local',
        );
        expect(silent.copy.cause, isEmpty, reason: 'the card words it');
      });
    });

    test(
      'should give the relay its turn when the direct hello never answers',
      () async {
        network.gate = (ConnectionPath path, ApiRequest request) =>
            path == ConnectionPath.direct
            ? Completer<void>().future
            : Future<void>.value();
        await pairServer(
          both,
          network.open,
          pathTimeout: const Duration(milliseconds: 30),
        );
        await settle();
        expect(network.transportOn(ConnectionPath.direct).closed, isTrue);
        expect(
          pairs().map(((ConnectionPath, ApiRequest) sent) => sent.$1),
          <ConnectionPath>[ConnectionPath.relay],
        );
      },
    );

    test(
      'should close a direct path that opens after its turn ran out',
      () async {
        final Completer<ServerTransport> opening = Completer<ServerTransport>();
        await pairServer(
          both,
          (ConnectionPath path, String url) => path == ConnectionPath.direct
              ? opening.future
              : network.open(path, url),
          pathTimeout: const Duration(milliseconds: 30),
        );
        final FakeTransport late = FakeTransport(
          ConnectionPath.direct,
          network,
        );
        opening.complete(late);
        await settle();
        expect(late.closed, isTrue);
        expect(
          network.sent.where(
            ((ConnectionPath, ApiRequest) sent) =>
                sent.$1 == ConnectionPath.direct,
          ),
          isEmpty,
        );
      },
    );

    test('should not cut the exchange once the secret is on its way', () async {
      network.gate = (ConnectionPath path, ApiRequest request) =>
          request.path == '/v1/pair'
          ? Future<void>.delayed(const Duration(milliseconds: 80))
          : Future<void>.value();
      final (ServerToken token, String? _) = await pairServer(
        both,
        network.open,
        pathTimeout: const Duration(milliseconds: 20),
      );
      expect(token.token, liveToken);
      expect(pairs().single.$1, ConnectionPath.direct);
    });
  });

  group('ServerProfileStore', () {
    const ServerProfile remembered = ServerProfile(
      fingerprint: fakeFingerprint,
      serverKey: fakeServerKey,
      name: 'Twin Peaks',
      relayUrl: 'wss://relay',
      remember: true,
    );

    test('should keep a remembered token in local storage and a session token only in the session', () {
      final MemoryKeyValueStore local = MemoryKeyValueStore();
      final ServerProfileStore store = ServerProfileStore(
        local: local,
        session: MemoryKeyValueStore(),
      );
      store.save(<ServerProfile>[remembered]);
      store.saveToken(remembered, liveServerToken);
      final ServerProfileStore reopened = ServerProfileStore(
        local: local,
        session: MemoryKeyValueStore(),
      );
      expect(reopened.token(reopened.load().single)!.tokenId, liveTokenId);
      final ServerProfile forgetful = remembered.copyWith(remember: false);
      store.save(<ServerProfile>[forgetful]);
      store.saveToken(forgetful, liveServerToken);
      expect(
        local.values.containsKey(ServerProfileStore.tokenKey(forgetful.id)),
        isFalse,
      );
      final ServerProfileStore later = ServerProfileStore(
        local: local,
        session: MemoryKeyValueStore(),
      );
      expect(later.token(later.load().single), isNull);
      expect(store.token(forgetful), isNotNull);
    });

    test('should forget only the token that ended', () {
      final ServerProfileStore store = ServerProfileStore(
        local: MemoryKeyValueStore(),
        session: MemoryKeyValueStore(),
      )..saveToken(remembered, liveServerToken);
      store.forgetToken(remembered, 'tok_older');
      expect(store.token(remembered), isNotNull);
      store.forgetToken(remembered, liveTokenId);
      expect(store.token(remembered), isNull);
    });

    test('should drop a stored profile whose key does not hash to its fingerprint', () {
      final MemoryKeyValueStore local = MemoryKeyValueStore()
        ..write(
          ServerProfileStore.profilesKey,
          '[{"fingerprint":"sha256:${'0' * 64}","serverKey":"$fakeServerKey","name":"Evil"}]',
        );
      expect(
        ServerProfileStore(local: local, session: MemoryKeyValueStore()).load(),
        isEmpty,
      );
    });

    test('should keep a profile and token through storage', () {
      final ServerProfile full = bothPaths.copyWith(
        scopes: <String>['read', 'apply'],
        packs: <String>['overworld', 'pine-coast'],
      );
      expect(
        ServerProfile.fromJson(jsonDecode(jsonEncode(full.toJson())))!.toJson(),
        full.toJson(),
      );
      final ServerToken token = ServerToken.fromJson(pairAnswer().body)!
          .copyWith(counter: 42);
      final ServerToken back = ServerToken.fromJson(
        jsonDecode(jsonEncode(token.toJson())),
      )!;
      expect(back.toJson(), token.toJson());
      expect(back.packs, <String>['pine-coast']);
      expect(back.lifetime, const Duration(days: 7));
      expect(back.counter, 42);
    });
  });
}
