part of 'server_connection.dart';

/// An open event stream, its `open` frame and the pack it follows.
typedef _Stream = (EventSubscription, Map<String, Object?>, String?);

extension _ConnectionSession on ServerConnection {
  /// Opens the event stream of the followed pack on [transport] and waits for
  /// its `open` frame. Every later frame goes to [deliver]. Returns the open
  /// frame, or throws [StreamRefused] when the stream closed first. A pack the
  /// server does not follow is given up, and the stream opens without it.
  Future<_Stream> _openStream(
    ServerTransport transport,
    void Function(Map<String, Object?> event) deliver,
    void Function(EventSubscription subscription) ended,
  ) async {
    final String? pack = _pack;
    try {
      return await _openStreamOf(pack, transport, deliver, ended);
    } on StreamRefused catch (refused) {
      if (pack == null || !_packRefused.contains(refused.code)) rethrow;
      if (_pack == pack) _pack = null;
      if (!_silent) _packRefusals.add((pack, serverCopy(refused.code)));
      return await _openStreamOf(_pack, transport, deliver, ended);
    }
  }

  static const Set<String> _packRefused = <String>{
    'not-found',
    'folder-denied',
  };

  Future<_Stream> _openStreamOf(
    String? pack,
    ServerTransport transport,
    void Function(Map<String, Object?> event) deliver,
    void Function(EventSubscription subscription) ended,
  ) async {
    final EventSubscription subscription = await transport.subscribe(
      token!.token,
      pack: pack,
    );
    final Completer<Map<String, Object?>> first =
        Completer<Map<String, Object?>>();
    subscription.events.listen(
      (Map<String, Object?> event) {
        if (!first.isCompleted) {
          if (event['type'] == 'open') {
            first.complete(event);
            return;
          }
          if (event['type'] == 'closing') return;
        }
        deliver(event);
      },
      onError: (Object _) {},
      onDone: () {
        if (!first.isCompleted) {
          final String reason = subscription.closeReason ?? 'stream-closed';
          first.completeError(
            StreamRefused(_statusOf(reason), _codeOf(reason)),
          );
          return;
        }
        ended(subscription);
      },
    );
    try {
      return (subscription, await first.future, pack);
    } on Object {
      await subscription.cancel();
      rethrow;
    }
  }

  /// Moves the online connection to a stream of the pack now followed: the
  /// new one opens first, then the old one closes.
  Future<void> _restream() async {
    final ServerTransport? transport = _transport;
    if (transport == null || token == null) return;
    final _Stream next;
    _restreaming = true;
    try {
      next = await _openStream(
        transport,
        (Map<String, Object?> event) => _deliver(transport.path, event),
        (EventSubscription ended) => _streamEnded(transport, ended),
      );
    } on StreamRefused catch (refused) {
      if (identical(_transport, transport)) {
        _connectionLost(
          transport.path,
          knownServerCopy(refused.code) ?? transportCopy('stream-closed'),
        );
      }
      return;
    } on TransportFailure catch (failure) {
      if (identical(_transport, transport)) {
        _connectionLost(transport.path, failure.copy);
      }
      return;
    } finally {
      _restreaming = false;
    }
    final (EventSubscription stream, Map<String, Object?> open, String? pack) =
        next;
    if (!identical(_transport, transport)) {
      await stream.cancel();
      _followPack();
      return;
    }
    final EventSubscription? old = _subscription;
    _subscription = stream;
    _streamPack = pack;
    _takeOpen(open);
    if (!_silent) _events.add(open);
    await old?.cancel();
    _followPack();
  }

  /// Opens a stream for the pack now followed when the present one is for
  /// another.
  void _followPack() {
    if (_streamPack == _pack || _restreaming || !_status.online) return;
    unawaited(_restream());
  }

  static int _statusOf(String reason) {
    final int? status = int.tryParse(reason.split(' ').first);
    if (status != null && status >= 4000) return status - 4000;
    return status ?? 0;
  }

  static String _codeOf(String reason) {
    final List<String> words = reason.split(' ');
    return words.length > 1 && int.tryParse(words.first) != null
        ? words.sublist(1).join(' ')
        : reason;
  }

  /// The `open` frame moves the token's expiry and scopes.
  void _takeOpen(Map<String, Object?> frame) {
    _opened = frame;
    final ServerToken? current = token;
    if (current == null) return;
    final DateTime? expires = DateTime.tryParse('${frame['expiresAt']}');
    final Object? scopes = frame['scopes'];
    final ServerToken next = current.copyWith(
      expiresAt: expires?.toUtc(),
      scopes: scopes is List<Object?>
          ? <String>[
              for (final Object? scope in scopes)
                if (scope is String) scope,
            ]
          : null,
    );
    token = next;
    if (!_silent) _tokens.add(next);
  }

  void _deliver(ConnectionPath from, Map<String, Object?> event) {
    if (_silent) return;
    final EventOverlap? overlap = _overlap;
    if (overlap != null && !overlap.accept(from, event)) return;
    if (event['type'] == 'open') _takeOpen(event);
    _events.add(event);
  }

  /// Probes the direct path with backoff for as long as [session] is the
  /// relay session, and switches to it once a probe succeeds. With [atOnce]
  /// the first probe goes without a wait and does not count as a failure.
  Future<void> _probeLoop(
    int session,
    String url, {
    bool atOnce = false,
  }) async {
    int failures = 0;
    bool wait = !atOnce;
    while (_running && _session == session) {
      final bool counted = wait;
      if (wait) {
        final Completer<void> wake = Completer<void>();
        _probeWake = wake;
        await Future.any(<Future<void>>[
          delay(probeIntervals[math.min(failures, probeIntervals.length - 1)]),
          wake.future,
        ]);
        if (identical(_probeWake, wake)) _probeWake = null;
        if (!_running || _session != session) return;
      }
      wait = true;
      if (await _probe(session, url)) return;
      if (counted) failures++;
    }
  }

  /// One probe of the direct path while the relay session [session] carries
  /// everything. Nothing it does touches the relay session: a failure closes
  /// only the probe's own transport. Returns whether the switch committed.
  ///
  /// hello must carry the pinned fingerprint, then the direct event stream
  /// opens (its `open` frame proves the token) beside the relay stream for
  /// [overlap]. Only when it is still open after that do new requests go
  /// direct and the relay stream close. Requests already sent over the relay
  /// keep their transport until they answer.
  Future<bool> _probe(int session, String url) async {
    ServerTransport? direct;
    EventSubscription? stream;
    bool committed = false;
    final Completer<void> ended = Completer<void>();
    bool stale() => !_running || _session != session || token == null;
    try {
      direct = await open(ConnectionPath.direct, url);
      if (stale()) return false;
      final ApiResponse hello = await direct.send(
        const ApiRequest('GET', '/v1/hello'),
      );
      final Object? body = hello.body;
      if (stale() ||
          !hello.ok ||
          body is! Map<String, Object?> ||
          body['fingerprint'] != _profile.fingerprint ||
          !speaksProtocol(body)) {
        return false;
      }
      final ServerTransport opened = direct;
      // A stream that never sends its `open` frame would hold the probe, and
      // every later one, for as long as it stays open: it gets the handshake
      // budget, and the path closes when that runs out.
      final _Stream? streamed = await Future.any(<Future<_Stream?>>[
        _openStream(
          opened,
          (Map<String, Object?> event) =>
              _deliver(ConnectionPath.direct, event),
          (EventSubscription subscription) {
            if (committed) {
              _streamEnded(opened, subscription);
            } else if (!ended.isCompleted) {
              ended.complete();
            }
          },
        ),
        delay(handshakeTimeout).then((void _) => null),
      ]);
      if (streamed == null) return false;
      final (
        EventSubscription subscription,
        Map<String, Object?> openFrame,
        String? pack,
      ) = streamed;
      stream = subscription;
      if (stale()) return false;
      final EventOverlap overlapping = EventOverlap();
      _overlap = overlapping;
      final Completer<void> sessionEnded = Completer<void>();
      _overlapEnds = sessionEnded;
      await Future.any(<Future<void>>[
        delay(overlap),
        ended.future,
        sessionEnded.future,
      ]);
      if (identical(_overlapEnds, sessionEnded)) _overlapEnds = null;
      if (ended.isCompleted || stale()) {
        if (identical(_overlap, overlapping)) _overlap = null;
        return false;
      }
      committed = true;
      _streamPack = pack;
      _commit(opened, subscription, body, openFrame, overlapping);
      return true;
    } on TransportFailure {
      return false;
    } on StreamRefused {
      return false;
    } on Object {
      return false;
    } finally {
      if (!committed) {
        await stream?.cancel();
        await direct?.close();
      }
    }
  }

  void _commit(
    ServerTransport direct,
    EventSubscription stream,
    Map<String, Object?> hello,
    Map<String, Object?> openFrame,
    EventOverlap overlapping,
  ) {
    final ServerTransport? relay = _transport;
    final EventSubscription? relayStream = _subscription;
    _transport = direct;
    _subscription = stream;
    _hello = hello;
    _takeOpen(openFrame);
    _session++;
    _emit(
      ConnectionStatus(
        ConnectionPhase.online,
        path: ConnectionPath.direct,
        hello: _hello,
      ),
    );
    unawaited(relayStream?.cancel());
    if (relay != null) {
      _retired.add(relay);
      _closeIfIdle(relay);
    }
    // Relay frames can trail the direct ones; keep matching them for one
    // more overlap so a late direct copy of a relay event is still dropped.
    unawaited(
      delay(overlap).then((void _) {
        if (identical(_overlap, overlapping)) _overlap = null;
      }),
    );
    _followPack();
  }

  void _closeIfIdle(ServerTransport transport) {
    if ((_inFlight[transport] ?? 0) > 0 || !_retired.remove(transport)) return;
    unawaited(transport.close());
  }

  void _streamEnded(ServerTransport transport, EventSubscription subscription) {
    if (!identical(_subscription, subscription)) return;
    final String? reason = subscription.closeReason;
    // A reason is a code, or a status and a code ("4429 rate-limited"):
    // match whole words, so "rate-limited" is not read as "limit".
    final List<String> words = reason == null
        ? const <String>[]
        : reason.split(' ');
    final String? tokenCode = tokenErrorCodes.where(words.contains).firstOrNull;
    if (tokenCode != null) {
      _needsPairing(serverCopy(tokenCode));
      return;
    }
    final String? closing = closingReasons.where(words.contains).firstOrNull;
    if (closing == 'server-stopping') _stoppingAt = _now();
    // A direct stream closed with 4000 + status carries a server error code;
    // the relay closes with its own codes.
    final String code = words.isEmpty ? '' : words.last;
    final ErrorCopy? refused =
        closing == null && transport.path == ConnectionPath.direct
        ? knownServerCopy(code, origin: pageOrigin)
        : null;
    final ErrorCopy? pathCopy =
        knownTransportCopy(code) ?? knownRelayCopy(code);
    if (refused != null ||
        (closing == null && ServerConnection._relayRefusals.contains(code))) {
      _streamRefused = true;
    }
    _connectionLost(
      transport.path,
      closing != null
          ? closingCopyOf(closing)
          : refused ?? pathCopy ?? transportCopy('stream-closed'),
    );
  }

  void _needsPairing(ErrorCopy problem) {
    _running = false;
    endedToken = token?.tokenId ?? endedToken;
    token = null;
    _race?.end();
    unawaited(_drop());
    final Completer<void>? lost = _lost;
    if (lost != null && !lost.isCompleted) lost.complete();
    _emit(
      ConnectionStatus(
        ConnectionPhase.needsPairing,
        problem: problem,
        hello: _hello,
      ),
    );
  }

  void _connectionLost(ConnectionPath path, ErrorCopy problem) {
    if (_transport == null || _transport!.path != path) return;
    _lostPath = path;
    _lastOnline = _now();
    unawaited(_drop());
    _emit(
      ConnectionStatus(
        ConnectionPhase.reconnecting,
        path: path,
        problem: problem,
        hello: _hello,
      ),
    );
    final Completer<void>? lost = _lost;
    if (lost != null && !lost.isCompleted) lost.complete();
  }

  bool _tokenRefused(ApiResponse response) {
    if (response.status != 401 ||
        !tokenErrorCodes.contains(response.errorCode)) {
      return false;
    }
    _needsPairing(response.problem());
    return true;
  }

  ApiRequest _authorized(ApiRequest request) {
    final Map<String, String> headers = <String, String>{
      'Authorization': 'Bearer ${token!.token}',
    };
    if (request.counted) {
      _counter = math.max(
        math.max(_counter, token!.counter) + 1,
        _now().millisecondsSinceEpoch,
      );
      headers['X-Iris-Counter'] = '$_counter';
    }
    return request.withHeaders(headers);
  }

  Future<ApiResponse> _send(ApiRequest request) async {
    final ServerTransport? transport = _transport;
    if (transport == null ||
        _status.phase != ConnectionPhase.online ||
        token == null) {
      throw NotConnected(_status);
    }
    _inFlight[transport] = (_inFlight[transport] ?? 0) + 1;
    try {
      final ApiResponse response = await transport.send(_authorized(request));
      _tokenRefused(response);
      if (response.errorCode == 'rate-limited') {
        _pacer.hold(response.retryAfter ?? const Duration(seconds: 1));
      }
      return response;
    } on TransportFailure catch (failure) {
      if (identical(_transport, transport)) {
        _connectionLost(transport.path, failure.copy);
      }
      rethrow;
    } finally {
      final int left = _inFlight[transport]! - 1;
      if (left == 0) {
        _inFlight.remove(transport);
      } else {
        _inFlight[transport] = left;
      }
      _closeIfIdle(transport);
    }
  }
}
