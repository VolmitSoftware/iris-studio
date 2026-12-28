import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// The server's end of a connection, without a port.
class Wire extends Stream<Uint8List> implements Socket {
  /// Answers each request on this connection, null for none.
  final List<int>? Function(String request) answer;
  final StreamController<Uint8List> _in = StreamController<Uint8List>();
  final Completer<void> _done = Completer<void>();
  final List<String> requests = <String>[];
  final List<int> _sent = <int>[];
  bool _raw = false;
  Wire(this.answer);

  String get request => requests.last;
  bool get closed => _done.isCompleted;

  void hear(List<int> data) => _in.add(Uint8List.fromList(data));

  /// Text frames that arrived after the connection became a WebSocket.
  final List<String> texts = <String>[];

  @override
  void add(List<int> data) {
    _sent.addAll(data);
    if (_raw) return _frames();
    final String text = latin1.decode(_sent);
    final int end = text.indexOf('\r\n\r\n');
    if (end < 0) return;
    final int length = int.parse(RegExp(r'content-length: (\d+)').firstMatch(text.toLowerCase())?.group(1) ?? '0');
    if (text.length < end + 4 + length) return;
    requests.add(text);
    _sent.clear();
    if (answer(text) case final List<int> bytes) {
      _raw = latin1.decode(bytes, allowInvalid: true).startsWith('HTTP/1.1 101');
      hear(bytes);
    }
  }

  void _frames() {
    while (_sent.length > 1) {
      int length = _sent[1] & 0x7f, at = 2;
      if (length == 126) {
        length = _sent[2] << 8 | _sent[3];
        at = 4;
      }
      if (_sent.length < at + 4 + length) return;
      final List<int> mask = _sent.sublist(at, at + 4), body = _sent.sublist(at + 4, at + 4 + length);
      if (_sent.first & 0xf == 1) {
        texts.add(utf8.decode(<int>[for (final (int i, int byte) in body.indexed) byte ^ mask[i % 4]]));
      }
      _sent.removeRange(0, at + 4 + length);
    }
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

/// Every connection of [run] is a new [Wire], in [wires].
class WireRoom extends HttpOverrides {
  final List<int>? Function(String request) answer;
  final List<Wire> wires = <Wire>[];
  final List<Uri> addresses = <Uri>[];
  final bool refuses;
  WireRoom(this.answer, {this.refuses = false});

  Wire get wire => wires.last;

  T run<T>(T Function() body) => HttpOverrides.runWithHttpOverrides(body, this);

  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context)
    ..connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      expect(proxyHost, isNull);
      addresses.add(uri);
      if (refuses) throw const SocketException('Connection refused');
      wires.add(Wire(answer));
      return ConnectionTask.fromSocket(Future<Socket>.value(wire), () {});
    };
}

List<int> httpAnswer(String status, List<int> body, [List<String> headers = const <String>[]]) => <int>[
  ...latin1.encode(<String>['HTTP/1.1 $status', 'Content-Length: ${body.length}', ...headers, '', ''].join('\r\n')),
  ...body,
];

/// Turns the connection of [request] into a WebSocket.
List<int> upgradeAnswer(String request) {
  final String key = RegExp('sec-websocket-key: (.+)\r', caseSensitive: false).firstMatch(request)!.group(1)!;
  final String accept = base64.encode(sha1.convert(utf8.encode('${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11')).bytes);
  return latin1.encode('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: $accept\r\n\r\n');
}

/// A text frame of the server.
List<int> textFrame(String text) {
  final List<int> bytes = utf8.encode(text);
  return <int>[0x81, if (bytes.length < 126) bytes.length else ...<int>[126, bytes.length >> 8, bytes.length & 255], ...bytes];
}

List<int> closeFrame(int code, String reason) => <int>[0x88, 2 + reason.length, code >> 8, code & 255, ...latin1.encode(reason)];
