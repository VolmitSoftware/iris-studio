import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'text_socket.dart';
import 'transport.dart';

/// The requests of the direct path, as the browser or the desktop app sends
/// them.
abstract class DirectCalls {
  /// Sends [request] below [base]. Throws [TransportFailure] when no answer
  /// comes.
  Future<ApiResponse> send(String base, ApiRequest request);

  /// Fails everything that still waits for an answer.
  void close();
}

/// How long a direct request may take to have an answer begin, and each piece
/// of the answer after that. A long body adds what a slow line needs for it.
const Duration answerTimeout = Duration(seconds: 15);
Duration sendTimeout(int bodyBytes) =>
    answerTimeout + Duration(seconds: bodyBytes ~/ (32 * 1024));

/// An answer that no server of this protocol gives.
const ApiResponse oversized = ApiResponse(502, <String, Object?>{
  'error': <String, Object?>{
    'code': 'too-large',
    'message': 'The answer is larger than a server may send.',
  },
});

/// The JSON in the [bytes] of an answer, null when there is none.
Object? jsonBody(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return null;
  }
}

/// The server's own listener: requests over HTTP, events over a WebSocket
/// whose first frame is the token.
class DirectTransport implements ServerTransport {
  DirectTransport(String url, this._calls, this._connect)
    : _base = '${withoutSlash(url)}/iris';

  final String _base;
  final DirectCalls _calls;
  final SocketFactory _connect;
  final Set<_DirectEvents> _open = <_DirectEvents>{};
  bool _closed = false;

  @override
  ConnectionPath get path => ConnectionPath.direct;

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (_closed) throw const TransportFailure(ConnectionPath.direct, 'closed');
    return _calls.send(_base, request);
  }

  @override
  Future<EventSubscription> subscribe(String token, {String? pack}) async {
    if (_closed) throw const TransportFailure(ConnectionPath.direct, 'closed');
    final TextSocket socket = _connect(
      '${_base.replaceFirst('http', 'ws')}${eventsPath(pack)}',
    );
    final _DirectEvents events = _DirectEvents(socket, _open.remove);
    _open.add(events);
    try {
      await socket.opened.timeout(socketTimeout);
    } on Object catch (failure) {
      await events.cancel();
      throw TransportFailure(
        ConnectionPath.direct,
        failure is TimeoutException ? 'timeout' : 'unreachable',
        '$failure',
      );
    }
    socket.send(jsonEncode(<String, Object?>{'type': 'auth', 'token': token}));
    return events;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _calls.close();
    for (final _DirectEvents events in _open.toList()) {
      await events.cancel();
    }
  }
}

class _DirectEvents implements EventSubscription {
  _DirectEvents(this._socket, this._over) {
    _socket.frames.listen((String text) {
      final Map<String, Object?>? frame = frameOf(text);
      if (frame == null || _controller.isClosed) return;
      if (frame['type'] == 'closing') closeReason = frame['reason'] as String?;
      _controller.add(frame);
    }, onDone: _finish);
  }

  final TextSocket _socket;
  final void Function(_DirectEvents events) _over;
  final StreamController<Map<String, Object?>> _controller =
      StreamController<Map<String, Object?>>();

  @override
  String? closeReason;

  @override
  Stream<Map<String, Object?>> get events => _controller.stream;

  void _finish() {
    if (_controller.isClosed) return;
    final int code = _socket.closeCode ?? 0;
    if (code >= 4000) {
      final String reason = _socket.closeReason ?? '';
      closeReason ??= '$code ${reason.isEmpty ? 'closed' : reason}';
    }
    _controller.close();
    _over(this);
  }

  @override
  Future<void> cancel() async {
    _socket.close();
    _finish();
  }
}

/// A frame of the other side, null when it is none.
Map<String, Object?>? frameOf(String text) {
  try {
    final Object? frame = jsonDecode(text);
    return frame is Map<String, Object?> ? frame : null;
  } on FormatException {
    return null;
  }
}
