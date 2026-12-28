import 'dart:async';
import 'dart:convert';

import 'package:iris_studio/server/direct_transport.dart';
import 'package:iris_studio/server/relay_transport.dart';
import 'package:iris_studio/server/server_connection.dart';
import 'package:iris_studio/server/text_socket.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

import 'server_fake.dart';

/// A WebSocket whose other end is the test.
class FakeSocket implements TextSocket {
  FakeSocket(this.url);

  final String url;
  final Completer<void> _opened = Completer<void>();
  final StreamController<String> _frames = StreamController<String>();
  final List<Map<String, Object?>> sent = <Map<String, Object?>>[];
  final StreamController<Map<String, Object?>> _sent =
      StreamController<Map<String, Object?>>.broadcast(sync: true);
  bool closed = false;

  Stream<Map<String, Object?>> get requests => _sent.stream;

  void open() => _opened.complete();
  void refuse() => _opened.completeError(StateError('refused'));

  void hear(Map<String, Object?> frame) => _frames.add(jsonEncode(frame));

  void end(int code, [String reason = '']) {
    closeCode = code;
    closeReason = reason;
    _frames.close();
  }

  @override
  int? closeCode;
  @override
  String? closeReason;
  @override
  Future<void> get opened => _opened.future;
  @override
  Stream<String> get frames => _frames.stream;

  @override
  void send(String text) {
    final Map<String, Object?> frame = jsonDecode(text) as Map<String, Object?>;
    sent.add(frame);
    _sent.add(frame);
  }

  @override
  void close() {
    closed = true;
    if (!_frames.isClosed) _frames.close();
  }
}

void main() {
  late FakeSocket socket;

  group('the relay', () {
    late Waits waits;
    late DateTime clock;

    Future<RelayTransport> open({bool online = true}) async {
      waits = Waits();
      clock = DateTime.utc(2026, 12, 27);
      final Future<RelayTransport> opening = RelayTransport.open(
        'wss://relay.example/',
        fakeFingerprint,
        (String url) => socket = FakeSocket(url),
        delay: waits.call,
        now: () => clock,
      );
      socket.open();
      await settle();
      expect(socket.url, 'wss://relay.example/app');
      expect(socket.sent.single, <String, Object?>{
        'type': 'subscribe',
        'protocol': 1,
        'fingerprint': fakeFingerprint,
      });
      socket.hear(<String, Object?>{
        'type': 'subscribed',
        'fingerprint': fakeFingerprint,
        'online': online,
      });
      final RelayTransport relay = await opening;
      waits.releaseAll();
      return relay;
    }

    test('should answer requests by their number', () async {
      final RelayTransport relay = await open();
      final Future<ApiResponse> first = relay.send(
        const ApiRequest(
          'GET',
          '/v1/packs',
          headers: <String, String>{'a': 'b'},
        ),
      );
      final Future<ApiResponse> second = relay.send(
        const ApiRequest('POST', '/v1/pregen', body: <String, Object?>{'x': 1}),
      );
      expect(socket.sent[1], <String, Object?>{
        'type': 'request',
        'id': 1,
        'method': 'GET',
        'path': '/v1/packs',
        'headers': <String, Object?>{'a': 'b'},
      });
      socket.hear(<String, Object?>{
        'type': 'response',
        'id': 2,
        'status': 429,
        'headers': <String, Object?>{'Retry-After': '2'},
        'body': null,
      });
      socket.hear(<String, Object?>{
        'type': 'response',
        'id': 1,
        'status': 200,
        'body': <String, Object?>{'packs': <Object?>[]},
      });
      expect((await second).retryAfter, const Duration(seconds: 2));
      expect((await first).body, <String, Object?>{'packs': <Object?>[]});
      expect((await first).path, ConnectionPath.relay);
    });

    test(
      'should carry the events of a pack until they are cancelled',
      () async {
        final RelayTransport relay = await open();
        final Future<EventSubscription> opening = relay.subscribe(
          liveToken,
          pack: 'pine-coast',
        );
        expect(socket.sent.last, <String, Object?>{
          'type': 'request',
          'id': 1,
          'method': 'GET',
          'path': '/v1/events?pack=pine-coast',
          'headers': <String, Object?>{'Authorization': 'Bearer $liveToken'},
        });
        socket.hear(<String, Object?>{
          'type': 'response',
          'id': 1,
          'status': 200,
        });
        final EventSubscription stream = await opening;
        final List<Map<String, Object?>> heard = <Map<String, Object?>>[];
        stream.events.listen(heard.add);
        socket.hear(<String, Object?>{
          'type': 'event',
          'id': 1,
          'event': <String, Object?>{'type': 'open'},
        });
        await settle();
        expect(heard.single, <String, Object?>{'type': 'open'});
        await stream.cancel();
        expect(socket.sent.last, <String, Object?>{'type': 'close', 'id': 1});
      },
    );

    test('should say why the server refused the events', () async {
      final RelayTransport relay = await open();
      final Future<EventSubscription> opening = relay.subscribe(liveToken);
      socket.hear(<String, Object?>{
        'type': 'response',
        'id': 1,
        'status': 401,
        'body': <String, Object?>{
          'error': <String, Object?>{'code': 'token-expired', 'message': ''},
        },
      });
      await expectLater(
        opening,
        throwsA(
          isA<StreamRefused>().having(
            (StreamRefused refused) => refused.code,
            'code',
            'token-expired',
          ),
        ),
      );
    });

    test(
      'should stay open while the server is away and tell when it is back',
      () async {
        final RelayTransport relay = await open();
        final Future<ApiResponse> asked = relay.send(
          const ApiRequest('GET', '/v1/packs'),
        );
        socket.hear(<String, Object?>{'type': 'status', 'online': false});
        await expectLater(
          asked,
          throwsA(
            isA<TransportFailure>().having(
              (TransportFailure failure) => failure.code,
              'code',
              'server-left',
            ),
          ),
        );
        expect((relay.serverOnline, relay.isClosed), (false, false));
        bool back = false;
        unawaited(relay.serverBack.then((void _) => back = true));
        await settle();
        expect(back, isFalse);
        socket.hear(<String, Object?>{'type': 'status', 'online': true});
        await settle();
        expect((back, relay.serverOnline), (true, true));
      },
    );

    test('should fail what is open when the socket closes', () async {
      final RelayTransport relay = await open();
      final Future<ApiResponse> asked = relay.send(
        const ApiRequest('GET', '/v1/packs'),
      );
      socket.end(1001);
      await expectLater(asked, throwsA(isA<TransportFailure>()));
      expect(relay.isClosed, isTrue);
      expect(
        () => relay.send(const ApiRequest('GET', '/v1/packs')),
        throwsA(isA<TransportFailure>()),
      );
    });

    test(
      'should give up a relay that is silent, but not one that still sends',
      () async {
        final RelayTransport relay = await open();
        final Future<ApiResponse> asked = relay.send(
          const ApiRequest('GET', '/v1/packs'),
        );
        Object? failed;
        unawaited(
          asked.then((ApiResponse _) {}, onError: (Object e) => failed = e),
        );
        clock = clock.add(relaySilence * .7);
        socket.hear(<String, Object?>{
          'type': 'event',
          'id': 9,
          'event': <String, Object?>{'type': 'monitor'},
        });
        await settle();
        clock = clock.add(relaySilence * .7);
        waits.releaseAll();
        await settle();
        expect(failed, isNull);
        clock = clock.add(relaySilence);
        waits.releaseAll();
        await settle();
        expect(
          failed,
          isA<TransportFailure>().having(
            (TransportFailure failure) => failure.code,
            'code',
            'dropped',
          ),
        );
        expect(relay.isClosed, isTrue);
      },
    );

    test('should not send a frame the relay would refuse', () async {
      final RelayTransport relay = await open();
      final ApiResponse answer = await relay.send(
        ApiRequest('POST', '/v1/uploads', body: 'x' * relayFrameBytes),
      );
      expect(answer.errorCode, 'too-large');
      expect(socket.sent, hasLength(1));
    });

    test('should name a relay that does not open', () async {
      final Future<RelayTransport> opening = RelayTransport.open(
        'wss://relay.example',
        fakeFingerprint,
        (String url) => socket = FakeSocket(url),
      );
      socket.refuse();
      await expectLater(
        opening,
        throwsA(
          isA<TransportFailure>().having(
            (TransportFailure failure) => failure.code,
            'code',
            'relay-unreachable',
          ),
        ),
      );
    });
  });

  group('the direct events', () {
    late DirectTransport direct;

    setUp(() {
      direct = DirectTransport(
        'https://play.example.net:9798/',
        _NoCalls(),
        (String url) => socket = FakeSocket(url),
      );
    });

    test('should send the token first and the pack in the address', () async {
      final Future<EventSubscription> opening = direct.subscribe(
        liveToken,
        pack: 'pine-coast',
      );
      expect(
        socket.url,
        'wss://play.example.net:9798/iris/v1/events?pack=pine-coast',
      );
      socket.open();
      final EventSubscription stream = await opening;
      expect(socket.sent.single, <String, Object?>{
        'type': 'auth',
        'token': liveToken,
      });
      final List<Map<String, Object?>> heard = <Map<String, Object?>>[];
      stream.events.listen(heard.add);
      socket.hear(<String, Object?>{'type': 'closing', 'reason': 'limit'});
      socket.end(1000);
      await settle();
      expect(heard.single['reason'], 'limit');
      expect(stream.closeReason, 'limit');
    });

    test('should keep the refusal of the server', () async {
      final Future<EventSubscription> opening = direct.subscribe(liveToken);
      socket.open();
      final EventSubscription stream = await opening;
      final Future<void> done = stream.events.drain<void>();
      socket.end(4401, 'token-revoked');
      await done;
      expect(stream.closeReason, '4401 token-revoked');
    });

    test('should fail when the address does not answer', () async {
      final Future<EventSubscription> opening = direct.subscribe(liveToken);
      socket.refuse();
      await expectLater(opening, throwsA(isA<TransportFailure>()));
    });

    test('should close its sockets', () async {
      final Future<EventSubscription> opening = direct.subscribe(liveToken);
      socket.open();
      await opening;
      await direct.close();
      expect(socket.closed, isTrue);
    });
  });

  test(
    'a connection asked after a pause notices a path that is dead',
    () async {
      final FakeNetwork network = FakeNetwork(serverHandler());
      final Waits waits = Waits();
      final ServerConnection connection = ServerConnection(
        profile: bothPaths,
        token: liveServerToken,
        open: network.open,
        delay: waits.call,
        handshakeTimeout: handshakeBudget,
      );
      addTearDown(connection.dispose);
      await connection.connect();
      network.gate = (ConnectionPath path, ApiRequest request) =>
          path == ConnectionPath.direct
          ? Completer<void>().future
          : Future<void>.value();
      unawaited(connection.check());
      await settle();
      expect(connection.status.online, isTrue);
      waits.expireBudgets();
      await settle();
      expect(connection.status.path, ConnectionPath.relay);
      network.gate = null;
      await connection.check();
      expect(connection.status.online, isTrue);
    },
  );
}

class _NoCalls implements DirectCalls {
  @override
  Future<ApiResponse> send(String base, ApiRequest request) =>
      throw UnimplementedError();

  @override
  void close() {}
}
