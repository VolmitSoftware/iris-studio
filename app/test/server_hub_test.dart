import 'dart:convert';

import 'package:iris_studio/server/page_activity.dart';
import 'package:iris_studio/server/pairing.dart';
import 'package:iris_studio/server/server_connection.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/server_state.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

import 'server_fake.dart';

void main() {
  late FakeNetwork network;
  late Waits waits;
  late DateTime clock;
  late MemoryKeyValueStore local;
  late MemoryKeyValueStore session;
  final List<ServerHub> made = <ServerHub>[];

  ServerHub hub(ServerProfileStore profiles) {
    final ServerHub servers = ServerHub(
      profiles: profiles,
      open: (ConnectionPath path, String url, String fingerprint) =>
          network.open(path, url),
      delay: waits.call,
      pageOrigin: 'https://iris.volmitsoftware.com',
      handshakeTimeout: handshakeBudget,
      now: () => clock,
    );
    made.add(servers);
    return servers;
  }

  ServerProfileStore store() =>
      ServerProfileStore(local: local, session: session);

  /// A store holding [bothPaths] and, when [withToken], its token.
  ServerProfileStore saved({
    bool withToken = true,
    bool remember = false,
    ServerToken? token,
  }) {
    final ServerProfileStore profiles = store();
    final ServerProfile profile = bothPaths.copyWith(remember: remember);
    profiles.save(<ServerProfile>[profile]);
    if (withToken) profiles.saveToken(profile, token ?? liveServerToken);
    return profiles;
  }

  final String id = bothPaths.id;
  final ServerToken oldToken = ServerToken(
    token: 'irs_tok_old.c2VjcmV0',
    tokenId: 'tok_old',
    scopes: const <String>['read'],
    expiresAt: DateTime.utc(2030),
  );

  Future<void> connect(ServerHub servers) async {
    servers.keep(<String>{id});
    await settle();
  }

  setUp(() {
    network = FakeNetwork(pairingServer());
    waits = Waits();
    clock = DateTime.utc(2026, 11, 4, 12);
    local = MemoryKeyValueStore();
    session = MemoryKeyValueStore();
  });

  tearDown(() {
    for (final ServerHub servers in made) {
      servers.dispose();
    }
    made.clear();
    PageActivity.hidden = false;
  });

  group('pairing', () {
    test('should keep a remembered token for every tab', () async {
      final ServerHub servers = hub(store());
      final String paired = await servers.pair(
        fakeCode(),
        remember: true,
        client: 'Chrome on macOS',
      );
      expect(paired, id);
      final ServerProfile profile = servers.server(id)!;
      expect(profile.remember, isTrue);
      expect(profile.name, 'Twin Peaks');
      expect(profile.client, 'Chrome on macOS');
      expect(profile.scopes, <String>['read', 'monitor', 'pregen', 'apply']);
      expect(profile.reach, <String>['pine-coast']);
      final ServerProfileStore otherTab = ServerProfileStore(
        local: local,
        session: MemoryKeyValueStore(),
      );
      expect(otherTab.token(otherTab.load().single)!.token, liveToken);
    });

    test('should keep a token in this tab only when not remembered', () async {
      final ServerHub servers = hub(store());
      await servers.pair(fakeCode(), remember: false);
      expect(
        local.values.containsKey(ServerProfileStore.tokenKey(id)),
        isFalse,
      );
      expect(servers.token(id)!.token, liveToken);
      final ServerProfileStore otherTab = ServerProfileStore(
        local: local,
        session: MemoryKeyValueStore(),
      );
      expect(otherTab.load().single.id, id);
      expect(otherTab.token(otherTab.load().single), isNull);
    });

    test('should leave it to the server whether a link expired', () async {
      final ServerHub servers = hub(store());
      await servers.pair(
        fakeCode(expiresAt: clock.subtract(const Duration(days: 1))),
        remember: true,
      );
      expect(servers.servers, hasLength(1));
    });

    test('should refuse text that is not a pairing link', () async {
      final ServerHub servers = hub(store());
      await expectLater(
        servers.pair('https://example.net/', remember: true),
        throwsA(isA<PairingCodeError>()),
      );
      expect(network.opened, isEmpty);
    });

    test(
      'should move an open connection to the new pairing and end the old one',
      () async {
        const String freshToken = 'irs_tok_0002EfGh.bmV3';
        final ServerProfileStore profiles = saved(remember: true);
        final ServerHub servers = hub(profiles);
        await connect(servers);
        final ServerConnection before = servers.connection(id);
        final FakeSubscription oldStream = network.lastStream;
        network.handler = pairingServer(
          answer: () => pairAnswer(token: freshToken, tokenId: 'tok_0002EfGh'),
        );
        network.tokens.add(freshToken);
        final List<ConnectionPhase> phases = <ConnectionPhase>[];
        before.statuses.listen(
          (ConnectionStatus status) => phases.add(status.phase),
        );
        await servers.pair(fakeCode(tokenId: 'tok_0002EfGh'), remember: true);
        await settle();
        expect(servers.connection(id), same(before));
        expect(before.token!.token, freshToken);
        expect(before.status.phase, ConnectionPhase.online);
        expect(oldStream.isOpen, isFalse);
        expect(phases, isNot(contains(ConnectionPhase.offline)));
        expect(profiles.token(servers.server(id)!)!.token, freshToken);
        final (ConnectionPath _, ApiRequest ended) = network
            .sentTo('/v1/token')
            .single;
        expect(ended.method, 'DELETE');
        expect(ended.headers['Authorization'], 'Bearer $liveToken');
      },
    );

    test(
      'should connect a connection whose pairing ended once paired again',
      () async {
        final ServerHub servers = hub(saved(token: oldToken));
        await connect(servers);
        expect(servers.state(id), ServerState.ended);
        await servers.pair(fakeCode(), remember: false);
        await settle();
        expect(servers.state(id), ServerState.online);
      },
    );
  });

  group('tokens', () {
    test(
      'should save the expiry and the scopes the open frame names',
      () async {
        network.openExpiresAt = DateTime.utc(2026, 11, 11, 12);
        final ServerProfileStore profiles = saved();
        final ServerHub servers = hub(profiles);
        await connect(servers);
        expect(
          profiles.token(servers.server(id)!)!.expiresAt,
          DateTime.utc(2026, 11, 11, 12),
        );
        expect(servers.allows(id, 'apply'), isTrue);
        expect(servers.allows(id, 'pregen'), isFalse);
        expect(servers.server(id)!.scopes, <String>['read', 'apply']);
      },
    );

    test('should forget a token the server refused', () async {
      final ServerProfileStore profiles = saved(token: oldToken);
      final ServerHub servers = hub(profiles);
      await connect(servers);
      expect(servers.state(id), ServerState.ended);
      expect(profiles.token(servers.server(id)!), isNull);
      expect(servers.token(id), isNull);
    });

    test(
      'should take a token another tab paired and connect with it',
      () async {
        final ServerProfileStore profiles = saved(
          token: oldToken,
          remember: true,
        );
        final ServerHub servers = hub(profiles);
        await connect(servers);
        expect(servers.state(id), ServerState.ended);
        local.writeFromOtherTab(
          ServerProfileStore.tokenKey(id),
          jsonEncode(liveServerToken.toJson()),
        );
        await settle();
        expect(servers.state(id), ServerState.online);
      },
    );

    test(
      'should go on with the newer token of another tab when its own ends',
      () async {
        final ServerProfileStore profiles = saved(remember: true);
        final ServerHub servers = hub(profiles);
        await connect(servers);
        const String freshToken = 'irs_tok_0002EfGh.bmV3';
        network.tokens.add(freshToken);
        local.writeFromOtherTab(
          ServerProfileStore.tokenKey(id),
          jsonEncode(
            ServerToken(
              token: freshToken,
              tokenId: 'tok_0002EfGh',
              scopes: const <String>['read'],
              expiresAt: DateTime.utc(2030),
            ).toJson(),
          ),
        );
        await network.lastStream.closing('token-revoked');
        await settle();
        expect(servers.state(id), ServerState.online);
        expect(network.lastStream.token, freshToken);
        expect(profiles.token(servers.server(id)!)!.token, freshToken);
      },
    );
  });

  group('forgetting a server', () {
    test('should end the pairing on the server only when told to', () async {
      final ServerProfileStore profiles = saved(remember: true);
      final ServerHub servers = hub(profiles);
      await connect(servers);
      final FakeSubscription stream = network.lastStream;
      final ForgottenServer forgotten = servers.forget(id)!;
      await settle();
      expect(servers.servers, isEmpty);
      expect(profiles.load(), isEmpty);
      expect(profiles.token(bothPaths.copyWith(remember: true)), isNull);
      expect(stream.isOpen, isFalse);
      expect(network.sentTo('/v1/token'), isEmpty);
      network.handler = serverHandler(
        rest: (ApiRequest request) => const ApiResponse(204, null),
      );
      await servers.end(forgotten);
      final (ConnectionPath _, ApiRequest ended) = network
          .sentTo('/v1/token')
          .single;
      expect(ended.method, 'DELETE');
      expect(
        network.streams.every(
          ((ConnectionPath, FakeSubscription) entry) => !entry.$2.isOpen,
        ),
        isTrue,
      );
    });

    test('should bring the server and its pairing back', () async {
      final ServerProfileStore profiles = saved(remember: true);
      final ServerHub servers = hub(profiles);
      await connect(servers);
      final ForgottenServer forgotten = servers.forget(id)!;
      servers.restore(forgotten);
      await connect(servers);
      expect(servers.state(id), ServerState.online);
      expect(profiles.token(servers.server(id)!)!.token, liveToken);
    });
  });

  test('should follow what another tab does with the list', () async {
    final ServerHub servers = hub(saved());
    await connect(servers);
    final FakeSubscription stream = network.lastStream;
    int changes = 0;
    servers.addListener(() => changes++);
    local.writeFromOtherTab(ServerProfileStore.profilesKey, '[]');
    await settle();
    expect(changes, greaterThan(0));
    expect(servers.servers, isEmpty);
    expect(stream.isOpen, isFalse);
  });

  group('what the stream says', () {
    test(
      'should take packs and monitor from the frames and remember the packs',
      () async {
        final Map<String, Object?> open = irisFixture('event-open');
        network.opening = (String? pack) => <String, Object?>{
          'packs': open['packs'],
          'monitor': open['monitor'],
        };
        final ServerProfileStore profiles = saved();
        final ServerHub servers = hub(profiles);
        expect(servers.packs(id), isEmpty);
        await connect(servers);
        expect(servers.packs(id).single.pack, 'pine-coast');
        expect(servers.packs(id).single.studio, isTrue);
        expect(servers.packs(id).single.warnings, 2);
        expect(servers.monitor(id)!.pregen, isNull);
        network.lastStream
          ..emit(irisFixture('event-monitor'))
          ..emit(<String, Object?>{
            'type': 'packs',
            'packs': irisFixture('packs')['packs'],
          });
        final PregenStatus pregen = servers.monitor(id)!.pregen!;
        expect(pregen.job, 'a1b2');
        expect(pregen.rate, 412.5);
        expect(servers.packs(id).map((ServerPack pack) => pack.pack), <String>[
          'overworld',
          'pine-coast',
        ]);
        final ServerHub later = hub(profiles);
        expect(later.packs(id).map((ServerPack pack) => pack.pack), <String>[
          'overworld',
          'pine-coast',
        ]);
      },
    );

    test(
      'should not know the packs of a new pairing before the server names them',
      () async {
        network.opening = (String? _) => <String, Object?>{
          'packs': <Object?>[
            <String, Object?>{'pack': 'pine-coast'},
          ],
        };
        final ServerHub servers = hub(saved());
        expect(servers.named(id), isNull);
        await connect(servers);
        expect(servers.named(id)!.single.pack, 'pine-coast');
        network.withholdOpen = true;
        await servers.pair(fakeCode(), remember: true);
        expect(servers.named(id), isNull);
        expect(servers.packs(id).single.pack, 'pine-coast');
      },
    );

    test('should take the name the server reports', () async {
      network.handler = serverHandler(serverName: 'Harbor Town');
      final ServerHub servers = hub(saved());
      await connect(servers);
      expect(servers.server(id)!.name, 'Harbor Town');
    });
  });

  group('state', () {
    test(
      'should be ended without a token and checking before the first answer',
      () {
        final ServerHub servers = hub(saved(withToken: false));
        expect(servers.state(id), ServerState.ended);
        final ServerHub paired = hub(saved());
        expect(paired.state(id), ServerState.checking);
      },
    );

    test('should keep one word while a lost server is retried', () async {
      final ServerHub servers = hub(saved());
      await connect(servers);
      final List<ServerState> words = <ServerState>[servers.state(id)];
      servers.addListener(() {
        if (words.last != servers.state(id)) words.add(servers.state(id));
      });
      await network.serverLeaves();
      await settle();
      for (int round = 0; round < 4; round++) {
        waits.releaseAll();
        await settle();
      }
      expect(words, <ServerState>[ServerState.online, ServerState.unreachable]);
      network.serverReturns();
      waits.releaseAll();
      await settle();
      expect(words.last, ServerState.online);
      expect(words, hasLength(3));
    });

    test(
      'should stay online while a dropped path moves to the other one',
      () async {
        final ServerHub servers = hub(saved());
        await connect(servers);
        final Set<ServerState> words = <ServerState>{};
        servers.addListener(() => words.add(servers.state(id)));
        network.down.add(ConnectionPath.direct);
        await network.lastStream.end();
        await settle();
        expect(servers.status(id).path, ConnectionPath.relay);
        expect(words, <ServerState>{ServerState.online});
      },
    );

    test('should close the connections nobody wants', () async {
      final ServerHub servers = hub(saved());
      await connect(servers);
      servers.keep(<String>{});
      await settle();
      expect(network.lastStream.isOpen, isFalse);
      expect(servers.servers, hasLength(1));
    });

    test('should reconnect at once when the page wakes', () async {
      PageActivity.hidden = true;
      network.down.addAll(ConnectionPath.values);
      final ServerHub servers = hub(saved());
      await connect(servers);
      clock = clock.add(const Duration(minutes: 2));
      expect(waits.release(const Duration(seconds: 1)), 1);
      await settle();
      expect(servers.state(id), ServerState.unreachable);
      expect(waits.durations, contains(const Duration(seconds: 30)));
      network.down.clear();
      PageActivity.hidden = false;
      servers.wake();
      await settle();
      expect(servers.state(id), ServerState.online);
    });
  });
}
