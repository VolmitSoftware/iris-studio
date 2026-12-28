import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/server/direct_transport.dart';
import 'package:iris_studio/server/relay_transport.dart';
import 'package:iris_studio/server/text_socket.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:web/web.dart' as web;

/// Opens [path] at [url] in this browser.
Future<ServerTransport> openTransport(
  ConnectionPath path,
  String url,
  String fingerprint,
) async => switch (path) {
  ConnectionPath.direct => DirectTransport(
    url,
    _BrowserCalls(),
    _BrowserSocket.new,
  ),
  ConnectionPath.relay => await RelayTransport.open(
    url,
    fingerprint,
    _BrowserSocket.new,
  ),
};

class _BrowserSocket implements TextSocket {
  _BrowserSocket(String url) : _socket = web.WebSocket(url) {
    _socket
      ..onOpen.first.then((web.Event _) => _opened.complete()).ignore()
      ..onMessage.listen((web.MessageEvent event) {
        final JSAny? data = event.data;
        if (!_frames.isClosed && data != null && data.isA<JSString>()) {
          _frames.add((data as JSString).toDart);
        }
      })
      ..onClose.listen((web.CloseEvent event) {
        closeCode = event.code;
        closeReason = event.reason;
        if (!_opened.isCompleted) {
          _opened.completeError(StateError('close ${event.code}'));
        }
        _frames.close();
      });
    // It may be given up before anyone waits for it.
    _opened.future.ignore();
  }

  final web.WebSocket _socket;
  final Completer<void> _opened = Completer<void>();
  final StreamController<String> _frames = StreamController<String>();

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  Future<void> get opened => _opened.future;

  @override
  Stream<String> get frames => _frames.stream;

  @override
  void send(String text) => _socket.send(text.toJS);

  @override
  void close() {
    if (_socket.readyState <= web.WebSocket.OPEN) _socket.close(1000);
    _frames.close();
  }
}

/// Why the requests to each address failed. A connection opens a new transport
/// for every attempt, so this outlives them.
final Map<String, FailureReason> _reasons = <String, FailureReason>{};

/// How long the question after a failed request may take.
const Duration _probeTimeout = Duration(seconds: 3);

class _BrowserCalls implements DirectCalls {
  final Set<web.AbortController> _inFlight = <web.AbortController>{};
  bool _closed = false;

  @override
  Future<ApiResponse> send(String base, ApiRequest request) async {
    final FailureReason reason = _reasons[base] ??= FailureReason();
    final String? body = request.body == null ? null : jsonEncode(request.body);
    final web.Headers headers = web.Headers();
    request.headers.forEach(
      (String name, String value) => headers.set(name, value),
    );
    if (body != null) headers.set('Content-Type', 'application/json');
    try {
      final ApiResponse answer = await _fetch(
        '$base${request.path}',
        method: request.method,
        headers: headers,
        body: body,
        timeout: sendTimeout(body?.length ?? 0),
      );
      reason.answered();
      return answer;
    } on _Late {
      throw const TransportFailure(ConnectionPath.direct, 'timeout');
    } on Object catch (failure) {
      if (_closed) {
        throw const TransportFailure(ConnectionPath.direct, 'closed');
      }
      // A dropped connection, a dead server and a refused origin all fail
      // alike here; asking `hello` again tells them apart.
      final String code = await reason.ask(
        hello: () => _hello(base, 'cors'),
        answersWithoutCors: () async => await _hello(base, 'no-cors') != null,
      );
      throw TransportFailure(
        ConnectionPath.direct,
        code,
        '$failure',
        code == 'origin-not-allowed' ? web.window.origin : null,
      );
    }
  }

  /// `GET /v1/hello` after a failed request, or null when it got no answer. In
  /// `no-cors` mode the browser hides what the answer is, but a server that is
  /// down, or a call the browser blocks, fails there too.
  Future<ApiResponse?> _hello(String base, String mode) async {
    try {
      return await _fetch('$base/v1/hello', mode: mode, timeout: _probeTimeout);
    } on Object {
      return null;
    }
  }

  Future<ApiResponse> _fetch(
    String address, {
    required Duration timeout,
    String method = 'GET',
    String mode = 'cors',
    web.Headers? headers,
    String? body,
  }) async {
    final web.AbortController stop = web.AbortController();
    bool late = false;
    void giveUp() {
      late = true;
      stop.abort();
    }

    Timer timer = Timer(timeout, giveUp);
    _inFlight.add(stop);
    try {
      final web.Response response = await web.window
          .fetch(
            address.toJS,
            web.RequestInit(
              method: method,
              mode: mode,
              headers: headers ?? web.Headers(),
              body: body?.toJS,
              credentials: 'omit',
              cache: 'no-store',
              redirect: 'error',
              referrerPolicy: 'no-referrer',
              signal: stop.signal,
            ),
          )
          .toDart;
      final web.ReadableStreamDefaultReader? reader =
          response.body?.getReader() as web.ReadableStreamDefaultReader?;
      final BytesBuilder bytes = BytesBuilder(copy: false);
      while (reader != null) {
        timer.cancel();
        timer = Timer(answerTimeout, giveUp);
        final web.ReadableStreamReadResult part = await reader.read().toDart;
        if (part.done) break;
        bytes.add((part.value as JSUint8Array).toDart);
        if (bytes.length > relayFrameBytes) {
          stop.abort();
          return oversized;
        }
      }
      final String? wait = response.headers.get('Retry-After');
      return ApiResponse(
        response.status,
        jsonBody(bytes.takeBytes()),
        headers: <String, String>{'Retry-After': ?wait},
      );
    } on Object {
      if (late) throw const _Late();
      rethrow;
    } finally {
      timer.cancel();
      _inFlight.remove(stop);
    }
  }

  @override
  void close() {
    _closed = true;
    for (final web.AbortController request in _inFlight.toList()) {
      request.abort();
    }
  }
}

/// The time for an answer ran out.
class _Late implements Exception {
  const _Late();
}
