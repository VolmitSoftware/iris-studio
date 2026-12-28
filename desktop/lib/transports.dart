import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/preview_link.dart' show previewResponseLimit;
import 'package:iris_studio/server/direct_transport.dart';
import 'package:iris_studio/server/relay_transport.dart';
import 'package:iris_studio/server/text_socket.dart';
import 'package:iris_studio/server/transport.dart';

/// The relay takes no connection without the origin of a site that it knows.
const String _site = 'https://iris.volmitsoftware.com';

/// Opens [path] at [url] on this computer.
Future<ServerTransport> openTransport(ConnectionPath path, String url, String fingerprint) async => switch (path) {
  ConnectionPath.direct => DirectTransport(url, _Calls(), _Socket.new),
  ConnectionPath.relay => await RelayTransport.open(
    url,
    fingerprint,
    (String url) => _Socket(url, headers: const <String, String>{'Origin': _site}),
  ),
};

/// Asks Studio on this computer for its preview.
Future<(int, String)> askDesktop(Uri address, {String? body, String? bearer}) async {
  final HttpClient client = _client();
  try {
    final (int status, Uint8List bytes, _) = await _ask(
      client,
      body == null ? 'GET' : 'POST',
      address,
      headers: <String, String>{if (bearer != null) 'Authorization': 'Bearer $bearer'},
      body: body == null ? null : utf8.encode(body),
      patience: const Duration(seconds: 95),
      limit: previewResponseLimit,
    );
    return (status, utf8.decode(bytes));
  } finally {
    client.close(force: true);
  }
}

HttpClient _client() => HttpClient()
  ..findProxy = ((_) => 'DIRECT')
  ..userAgent = 'iris-studio'
  ..connectionTimeout = answerTimeout
  // The server drops an idle connection after 15 seconds.
  ..idleTimeout = const Duration(seconds: 10);

/// An answer larger than its limit.
class _TooLarge implements Exception {
  const _TooLarge();
}

/// The connection broke after the request left.
class _Dropped implements Exception {
  final Object reason;
  const _Dropped(this.reason);
  @override
  String toString() => '$reason';
}

/// One request. A redirect is an answer like any other. [patience] is for the answer to begin, and
/// each piece of it has [answerTimeout].
Future<(int, Uint8List, HttpHeaders)> _ask(
  HttpClient client,
  String method,
  Uri address, {
  required Map<String, String> headers,
  required Uint8List? body,
  required Duration patience,
  required int limit,
}) async {
  final HttpClientRequest request = await client.openUrl(method, address).timeout(answerTimeout);
  try {
    request.followRedirects = false;
    headers.forEach(request.headers.set);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.contentLength = body.length;
      request.add(body);
    }
    final HttpClientResponse response = await request.close().timeout(patience);
    // The length may be missing, and a small answer can unpack to a large one.
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await for (final List<int> part in response.timeout(answerTimeout)) {
      bytes.add(part);
      if (bytes.length > limit) throw const _TooLarge();
    }
    return (response.statusCode, bytes.takeBytes(), response.headers);
  } on Object catch (failure) {
    request.abort();
    if (failure is TimeoutException || failure is _TooLarge) rethrow;
    throw _Dropped(failure);
  }
}

class _Calls implements DirectCalls {
  final HttpClient _http = _client();
  bool _closed = false;

  @override
  Future<ApiResponse> send(String base, ApiRequest request) async {
    final Uint8List? body = request.body == null ? null : utf8.encode(jsonEncode(request.body));
    try {
      final (int status, Uint8List bytes, HttpHeaders headers) = await _ask(
        _http,
        request.method,
        Uri.parse('$base${request.path}'),
        headers: request.headers,
        body: body,
        patience: sendTimeout(body?.length ?? 0),
        limit: relayFrameBytes,
      );
      return ApiResponse(status, jsonBody(bytes), headers: <String, String>{'Retry-After': ?headers.value('Retry-After')});
    } on _TooLarge {
      return oversized;
    } on Object catch (failure) {
      throw TransportFailure(
        ConnectionPath.direct,
        _closed
            ? 'closed'
            : switch (failure) {
                TimeoutException() => 'timeout',
                _Dropped() => 'dropped',
                _ => 'unreachable',
              },
        '$failure',
      );
    }
  }

  @override
  void close() {
    _closed = true;
    _http.close(force: true);
  }
}

class _Socket implements TextSocket {
  _Socket(String url, {Map<String, String> headers = const <String, String>{}}) {
    // It may be given up before anyone waits for it.
    _opened.future.ignore();
    unawaited(_open(url, headers));
  }

  final HttpClient _http = _client();
  final Completer<void> _opened = Completer<void>();
  final StreamController<String> _frames = StreamController<String>();
  WebSocket? _socket;
  bool _closed = false;

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  Future<void> get opened => _opened.future;

  @override
  Stream<String> get frames => _frames.stream;

  Future<void> _open(String url, Map<String, String> headers) async {
    final WebSocket socket;
    try {
      socket = await WebSocket.connect(url, headers: headers, customClient: _http);
    } on Object catch (failure) {
      _opened.completeError(failure);
      _end();
      return;
    }
    if (_closed) return unawaited(socket.close(WebSocketStatus.normalClosure));
    _socket = socket
      // A line that died without a word shows by the missing answer.
      ..pingInterval = const Duration(seconds: 20)
      ..listen((Object? data) {
        if (data is String && !_frames.isClosed) _frames.add(data);
      }, onError: (Object _) {}, onDone: () {
        closeCode = socket.closeCode;
        closeReason = socket.closeReason;
        _end();
      });
    _opened.complete();
  }

  void _end() {
    _http.close(force: true);
    unawaited(_frames.close());
  }

  @override
  void send(String text) {
    if (_socket case final WebSocket socket? when socket.readyState == WebSocket.open) socket.add(text);
  }

  @override
  void close() {
    _closed = true;
    if (_socket case final WebSocket socket?) unawaited(socket.close(WebSocketStatus.normalClosure));
    _end();
  }
}
