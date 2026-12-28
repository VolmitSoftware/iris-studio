import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:iris_studio_desktop/transports.dart';

import 'wire.dart';

const String _fingerprint = 'sha256:00';

Matcher _fails(String code) => throwsA(isA<TransportFailure>().having((TransportFailure failure) => failure.code, 'code', code));

Future<void> _until(bool Function() done) async {
  for (int i = 0; i < 500 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(done(), isTrue);
}

void main() {
  group('the server itself', () {
    Future<ServerTransport> direct(WireRoom room) =>
        room.run(() => openTransport(ConnectionPath.direct, 'http://10.0.0.2:9798/', _fingerprint));

    test('a request goes out as it is and without an origin', () async {
      final WireRoom room = WireRoom((_) => httpAnswer('200 OK', utf8.encode('{"name":"é"}')));
      final ServerTransport server = await direct(room);
      final ApiResponse answer = await room.run(() => server.send(const ApiRequest(
        'POST', '/v1/pair', headers: <String, String>{'Authorization': 'Bearer token'}, body: <String, Object?>{'client': 'é'},
      )));
      expect(answer.status, 200);
      expect(answer.body, <String, Object?>{'name': 'é'});
      expect('${room.addresses.single}', 'http://10.0.0.2:9798/iris/v1/pair');
      final String request = room.wire.request.toLowerCase();
      expect(request, startsWith('post /iris/v1/pair http/1.1\r\n'));
      expect(request, contains('authorization: bearer token\r\n'));
      expect(request, contains('content-type: application/json'));
      expect(request, contains('user-agent: iris-studio\r\n'));
      expect(request, isNot(contains('origin:')));
      expect(utf8.decode(latin1.encode(room.wire.request)), endsWith('{"client":"é"}'));
      await server.close();
    });

    test('a packed answer is unpacked, and its limit counts what comes out', () async {
      final String catalog = '{"registries":"${'minecraft:stone ' * 20000}"}';
      List<int> body = utf8.encode(catalog);
      final WireRoom room = WireRoom((_) => httpAnswer('200 OK', gzip.encode(body), <String>['Content-Encoding: gzip']));
      final ServerTransport server = await direct(room);
      const ApiRequest ask = ApiRequest('GET', '/v1/catalog');
      expect((await room.run(() => server.send(ask))).body, jsonDecode(catalog));
      body = Uint8List(relayFrameBytes + 1);
      final ApiResponse large = await room.run(() => server.send(ask));
      expect((large.status, large.errorCode), (502, 'too-large'));
      await server.close();
    });

    test('a refusal, a redirect and the wait it names come back as an answer', () async {
      String status = '429 Too Many Requests';
      final WireRoom room = WireRoom((_) => httpAnswer(status, utf8.encode('{"error":{"code":"busy"}}'), <String>[
        'Retry-After: 7', 'Location: http://example.org/', //
      ]));
      final ServerTransport server = await direct(room);
      const ApiRequest ask = ApiRequest('GET', '/v1/hello');
      final ApiResponse busy = await room.run(() => server.send(ask));
      expect((busy.status, busy.errorCode, busy.retryAfter), (429, 'busy', const Duration(seconds: 7)));
      status = '302 Found';
      expect((await room.run(() => server.send(ask))).status, 302);
      expect(room.addresses.map((Uri address) => address.host).toSet(), <String>{'10.0.0.2'});
      await server.close();
    });

    test('a server that hangs up dropped the request, and closing ends what waits', () async {
      late final WireRoom room;
      room = WireRoom((_) {
        room.wire.destroy();
        return null;
      });
      final ServerTransport server = await direct(room);
      const ApiRequest ask = ApiRequest('GET', '/v1/hello');
      await expectLater(room.run(() => server.send(ask)), _fails('dropped'));

      final ServerTransport away = await direct(WireRoom((_) => null, refuses: true));
      await expectLater(away.send(ask), _fails('unreachable'));

      final WireRoom silent = WireRoom((_) => null);
      final ServerTransport other = await direct(silent);
      final Future<ApiResponse> waiting = silent.run(() => other.send(ask));
      final Future<void> ended = expectLater(waiting, _fails('closed'));
      await _until(() => silent.wires.isNotEmpty && silent.wire.requests.isNotEmpty);
      await other.close();
      await ended;
      await expectLater(() => other.send(ask), _fails('closed'));
    });

    test('events come over a socket whose first frame is the token', () async {
      final WireRoom room = WireRoom(upgradeAnswer);
      final ServerTransport server = await direct(room);
      final EventSubscription events = await room.run(() => server.subscribe('token', pack: 'over world'));
      expect(room.wire.request, startsWith('GET /iris/v1/events?pack=over%20world HTTP/1.1\r\n'));
      expect(room.wire.request.toLowerCase(), isNot(contains('origin:')));
      expect(room.wire.request, isNot(contains('token')));
      await _until(() => room.wire.texts.isNotEmpty);
      expect(jsonDecode(room.wire.texts.single), <String, Object?>{'type': 'auth', 'token': 'token'});
      final List<Map<String, Object?>> heard = <Map<String, Object?>>[];
      final Future<void> over = events.events.forEach(heard.add);
      room.wire
        ..hear(textFrame('{"type":"open","name":"é"}'))
        ..hear(closeFrame(4401, 'token-revoked'));
      await over;
      expect(heard, <Object>[<String, Object?>{'type': 'open', 'name': 'é'}]);
      expect(events.closeReason, '4401 token-revoked');
      await server.close();
    });

    test('a refused event socket is unreachable', () async {
      final WireRoom room = WireRoom((_) => httpAnswer('403 Forbidden', <int>[]));
      final ServerTransport server = await direct(room);
      await expectLater(room.run(() => server.subscribe('token')), _fails('unreachable'));
      await server.close();
    });
  });

  test('the relay hears the origin of the site', () async {
    final WireRoom room = WireRoom(upgradeAnswer);
    final Future<ServerTransport> opening = room.run(
      () => openTransport(ConnectionPath.relay, 'wss://relay.example', _fingerprint),
    );
    await _until(() => room.wires.isNotEmpty && room.wire.texts.isNotEmpty);
    expect('${room.addresses.single.replace(scheme: 'wss')}', startsWith('wss://relay.example'));
    expect(room.wire.request, startsWith('GET /app HTTP/1.1\r\n'));
    expect(room.wire.request.toLowerCase(), contains('origin: https://iris.volmitsoftware.com\r\n'));
    expect(jsonDecode(room.wire.texts.single), containsPair('fingerprint', _fingerprint));
    room.wire.hear(textFrame('{"type":"subscribed","online":true}'));
    final ServerTransport relay = await opening;
    final Future<ApiResponse> answer = relay.send(const ApiRequest('GET', '/v1/hello'));
    await _until(() => room.wire.texts.length > 1);
    final Map<String, Object?> frame = jsonDecode(room.wire.texts.last) as Map<String, Object?>;
    room.wire.hear(textFrame(jsonEncode(<String, Object?>{'type': 'response', 'id': frame['id'], 'status': 200, 'body': <String, Object?>{}})));
    expect((await answer).status, 200);
    await relay.close();
    await _until(() => room.wire.closed);
  });

  test('Studio on this computer is asked on its own', () async {
    final WireRoom room = WireRoom((_) => httpAnswer('200 OK', utf8.encode('{"é":1}')));
    expect(
      await room.run(() => askDesktop(Uri.parse('http://127.0.0.1:1234/iris/v1/preview'), body: '{}', bearer: 'token')),
      (200, '{"é":1}'),
    );
    expect(room.wire.request.toLowerCase(), contains('authorization: bearer token\r\n'));
    expect(room.wire.request, endsWith('\r\n\r\n{}'));
  });
}
