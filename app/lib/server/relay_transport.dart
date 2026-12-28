import 'dart:async';
import 'dart:convert';

import 'direct_transport.dart' show frameOf;
import 'error_copy.dart';
import 'server_connection.dart' show Delay, realDelay;
import 'text_socket.dart';
import 'transport.dart';

/// The relay answers for a silent server after 10 seconds. One that sends
/// nothing at all for this long, with a request open, is not there any more.
/// A long answer on a slow line has the rest of the time.
const Duration relaySilence = Duration(seconds: 45);

/// One WebSocket to `<relayUrl>/app`, subscribed to the server's fingerprint.
/// Requests and event streams are frames on it. The socket stays open while
/// the server is away from the relay: requests and streams in flight fail, and
/// [serverBack] completes when the relay says it is back.
class RelayTransport implements ServerTransport, RelayLink {
  RelayTransport._(this._socket, this._delay, this._now) {
    _heard = _now();
    _socket.frames.listen(
      (String text) {
        _heard = _now();
        if (frameOf(text) case final Map<String, Object?> frame) _take(frame);
      },
      onDone: () => _fail(
        _subscribed.isCompleted ? 'dropped' : 'relay-unreachable',
        'close ${_socket.closeCode}',
      ),
    );
  }

  static Future<RelayTransport> open(
    String url,
    String fingerprint,
    SocketFactory connect, {
    Delay delay = realDelay,
    DateTime Function() now = DateTime.now,
  }) async {
    final RelayTransport relay = RelayTransport._(
      connect('${withoutSlash(url)}/app'),
      delay,
      now,
    );
    relay._socket.opened.then(
      (void _) => relay._socket.send(
        jsonEncode(<String, Object?>{
          'type': 'subscribe',
          'protocol': 1,
          'fingerprint': fingerprint,
        }),
      ),
      onError: (Object failure) => relay._fail('relay-unreachable', '$failure'),
    );
    await Future.any(<Future<void>>[
      relay._subscribed.future,
      delay(socketTimeout).then(
        (void _) => relay._subscribed.isCompleted
            ? null
            : relay._fail('relay-unreachable', 'no subscribed frame'),
      ),
    ]);
    // After the wait it is one or the other.
    await relay._subscribed.future;
    return relay;
  }

  final TextSocket _socket;
  final Delay _delay;
  final DateTime Function() _now;
  final Completer<void> _subscribed = Completer<void>();
  final Map<int, Completer<ApiResponse>> _pending =
      <int, Completer<ApiResponse>>{};
  final Map<int, _RelayEvents> _streams = <int, _RelayEvents>{};
  late DateTime _heard;
  int _nextId = 1;
  bool _closed = false, _online = false, _watching = false;
  Completer<void> _back = Completer<void>();

  @override
  ConnectionPath get path => ConnectionPath.relay;

  @override
  bool get serverOnline => _online && !_closed;

  @override
  bool get isClosed => _closed;

  @override
  Future<void> get serverBack => _back.future;

  void _take(Map<String, Object?> frame) {
    final Object? id = frame['id'];
    switch (frame['type']) {
      case 'subscribed':
        _online = frame['online'] == true;
        if (!_subscribed.isCompleted) _subscribed.complete();
      case 'status':
        final bool online = frame['online'] == true;
        if (online == _online) return;
        _online = online;
        if (!online) {
          _back = Completer<void>();
          _failAll('server-left');
        } else {
          _back.complete();
        }
      case 'response':
        final Object? headers = frame['headers'];
        _pending
            .remove(id)
            ?.complete(
              ApiResponse(
                frame['status']! as int,
                frame['body'],
                headers: <String, String>{
                  if (headers is Map<String, Object?>)
                    for (final MapEntry<String, Object?> header
                        in headers.entries)
                      if (header.value case final String value)
                        header.key: value,
                },
                path: ConnectionPath.relay,
              ),
            );
      case 'event':
        if (frame['event'] case final Map<String, Object?> event) {
          _streams[id]?.add(event);
        }
      case 'close':
        _streams.remove(id)?.finish(null);
        _pending
            .remove(id)
            ?.completeError(
              const TransportFailure(
                ConnectionPath.relay,
                'dropped',
                'the relay closed the request',
              ),
            );
      case 'error':
        final String code = '${frame['code']}';
        _fail(
          knownRelayCopy(code) == null ? 'dropped' : code,
          '$code: ${frame['message']}',
        );
    }
  }

  /// Fails what is in flight.
  void _failAll(String code, [String? detail]) {
    final TransportFailure failure = TransportFailure(
      ConnectionPath.relay,
      code,
      detail,
    );
    final List<Completer<ApiResponse>> waiting = _pending.values.toList();
    final List<_RelayEvents> streams = _streams.values.toList();
    _pending.clear();
    _streams.clear();
    for (final Completer<ApiResponse> request in waiting) {
      request.completeError(failure);
    }
    for (final _RelayEvents stream in streams) {
      stream.finish(code);
    }
  }

  void _fail(String code, [String? detail]) {
    if (_closed) return;
    _closed = true;
    if (!_subscribed.isCompleted) {
      _subscribed.completeError(
        TransportFailure(ConnectionPath.relay, code, detail),
      );
    }
    _failAll(code, detail);
    if (!_back.isCompleted) _back.complete();
    _socket.close();
  }

  String _frame(int id, ApiRequest request) => jsonEncode(<String, Object?>{
    'type': 'request',
    'id': id,
    'method': request.method,
    'path': request.path,
    if (request.headers.isNotEmpty) 'headers': request.headers,
    if (request.body != null) 'body': request.body,
  });

  @override
  Future<ApiResponse> send(ApiRequest request) {
    if (_closed) throw const TransportFailure(ConnectionPath.relay, 'closed');
    final int id = _nextId++;
    final String frame = _frame(id, request);
    if (relayRefusal(frame) case final ApiResponse refused) {
      return Future<ApiResponse>.value(refused);
    }
    if (_pending.isEmpty) _heard = _now();
    final Completer<ApiResponse> answer = _pending[id] =
        Completer<ApiResponse>();
    _socket.send(frame);
    unawaited(_watch());
    return answer.future;
  }

  /// Closes the socket when nothing comes while requests wait.
  Future<void> _watch() async {
    if (_watching) return;
    _watching = true;
    while (_pending.isNotEmpty) {
      final Duration left = relaySilence - _now().difference(_heard);
      if (left <= Duration.zero) {
        _fail('dropped', 'nothing heard for $relaySilence');
        break;
      }
      await _delay(left);
    }
    _watching = false;
  }

  @override
  Future<EventSubscription> subscribe(String token, {String? pack}) async {
    final int id = _nextId;
    final _RelayEvents stream = _streams[id] = _RelayEvents(() {
      if (_streams.remove(id) == null || _closed) return;
      _socket.send(jsonEncode(<String, Object?>{'type': 'close', 'id': id}));
    });
    final ApiResponse response;
    try {
      response = await send(
        ApiRequest(
          'GET',
          eventsPath(pack),
          headers: <String, String>{'Authorization': 'Bearer $token'},
        ),
      );
    } on TransportFailure {
      _streams.remove(id);
      rethrow;
    }
    if (response.ok) return stream;
    _streams.remove(id);
    throw StreamRefused(
      response.status,
      response.errorCode ?? 'refused',
      retryAfter: response.retryAfter,
    );
  }

  @override
  Future<void> close() async => _fail('closed');
}

class _RelayEvents implements EventSubscription {
  _RelayEvents(this._cancel);

  final void Function() _cancel;
  final StreamController<Map<String, Object?>> _controller =
      StreamController<Map<String, Object?>>();

  @override
  String? closeReason;

  @override
  Stream<Map<String, Object?>> get events => _controller.stream;

  void add(Map<String, Object?> event) {
    if (event['type'] == 'closing') closeReason = event['reason'] as String?;
    if (!_controller.isClosed) _controller.add(event);
  }

  /// The stream is over, by the relay's own [reason] when the server named
  /// none.
  void finish(String? reason) {
    closeReason ??= reason;
    if (!_controller.isClosed) _controller.close();
  }

  @override
  Future<void> cancel() async {
    _cancel();
    finish(null);
  }
}
