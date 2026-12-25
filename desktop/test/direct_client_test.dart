import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/direct_client.dart';
import 'package:iris_studio_desktop/public_client.dart';

/// The server's end of a connection, without a port.
class _Wire extends Stream<Uint8List> implements Socket {
  final List<int> answer;
  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  final Completer<void> _done = Completer<void>();
  final BytesBuilder _sent = BytesBuilder();
  _Wire(this.answer);

  String get request => latin1.decode(_sent.toBytes());

  @override
  void add(List<int> data) {
    _sent.add(data);
    final int end = request.indexOf('\r\n\r\n');
    if (end < 0) return;
    final int length = int.parse(RegExp(r'content-length: (\d+)').firstMatch(request)?.group(1) ?? '0');
    if (request.length == end + 4 + length) _in.add(Uint8List.fromList(answer));
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.forEach(add);
  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _in.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  bool setOption(SocketOption option, bool enabled) => true;
  @override
  InternetAddress get address => InternetAddress.loopbackIPv4;
  @override
  InternetAddress get remoteAddress => InternetAddress.loopbackIPv4;
  @override
  int get port => 1;
  @override
  int get remotePort => 1234;
  @override
  Future<void> flush() async {}
  @override
  Future<void> get done => _done.future;
  @override
  Future<void> close() async => destroy();
  @override
  void destroy() {
    if (_done.isCompleted) return;
    _done.complete();
    unawaited(_in.close());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Overrides extends HttpOverrides {
  final _Wire wire;
  _Overrides(this.wire);
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      expect(proxyHost, isNull);
      return ConnectionTask.fromSocket(Future<Socket>.value(wire), () {});
    };
}

List<int> _http(String status, List<int> body, [List<String> headers = const <String>[]]) => <int>[
  ...latin1.encode(<String>['HTTP/1.1 $status', 'Content-Length: ${body.length}', ...headers, '', ''].join('\r\n')),
  ...body,
];

void main() {
  final Uri server = Uri.parse('http://127.0.0.1:1234');

  Future<(int, String)> send(_Wire wire, String path, {String? body}) => HttpOverrides.runWithHttpOverrides(
    () => sendDirect(server.resolve(path), body: body, bearer: 'token'),
    _Overrides(wire),
  );

  test('a compressed catalog is unpacked', () async {
    final String catalog = '{"registries":"${'minecraft:stone ' * 20000}"}';
    final _Wire wire = _Wire(
      _http('200 OK', gzip.encode(utf8.encode(catalog)), <String>['Content-Encoding: gzip']),
    );
    expect(await send(wire, '/iris/v1/catalog'), (200, catalog));
    expect(wire.request, startsWith('GET /iris/v1/catalog HTTP/1.1\r\n'));
    expect(wire.request.toLowerCase(), contains('accept-encoding: gzip\r\n'));
    expect(wire.request.toLowerCase(), contains('authorization: bearer token\r\n'));
  });

  test('a plain answer stays as it is', () async {
    final _Wire wire = _Wire(_http('503 Service Unavailable', utf8.encode('{"error":"é"}')));
    expect(await send(wire, '/iris/v1/pair', body: '{}'), (503, '{"error":"é"}'));
    expect(wire.request, startsWith('POST /iris/v1/pair HTTP/1.1\r\n'));
    expect(wire.request, endsWith('\r\n\r\n{}'));
  });

  test('the size limit counts unpacked bytes', () async {
    final List<int> packed = gzip.encode(Uint8List(1 << 20));
    expect(packed.length, lessThan(16384));
    await expectLater(
      send(_Wire(_http('200 OK', packed, <String>['Content-Encoding: gzip'])), '/iris/v1/status'),
      throwsFormatException,
    );
  });

  test('a redirect is not followed', () async {
    final _Wire wire = _Wire(_http('302 Found', <int>[], <String>['Location: http://example.org/']));
    expect(await send(wire, '/iris/v1/status'), (302, ''));
  });

  test('a public site hears nothing but the address', () async {
    final _Wire wire = _Wire(_http('200 OK', utf8.encode('7a4c9b4')));
    final List<int> sizes = <int>[];
    final (int status, Uint8List body) = await HttpOverrides.runWithHttpOverrides(
      () => askSite(Uri.parse('http://example.org/commits/master'), accept: 'text/plain', limit: 100, report: sizes.add),
      _Overrides(wire),
    );
    expect((status, utf8.decode(body), sizes.last), (200, '7a4c9b4', 7));
    final List<String> lines = wire.request.trim().toLowerCase().split('\r\n');
    expect(lines, unorderedEquals(<String>[
      'get /commits/master http/1.1', 'host: example.org', 'user-agent: iris-studio', 'accept: text/plain', 'accept-encoding: gzip', //
    ]));
  });

  test('a public site cannot send more than was asked for', () async {
    await expectLater(
      HttpOverrides.runWithHttpOverrides(
        () => askSite(Uri.parse('http://example.org/pack.zip'), limit: 10),
        _Overrides(_Wire(_http('200 OK', Uint8List(11)))),
      ),
      throwsA(isA<HttpException>()),
    );
  });
}
