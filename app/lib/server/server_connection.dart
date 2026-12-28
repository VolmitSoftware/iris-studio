import 'dart:async';
import 'dart:math' as math;

import 'error_copy.dart';
import 'event_overlap.dart';
import 'local_network.dart';
import 'page_activity.dart';
import 'pairing.dart';
import 'request_pacer.dart';
import 'server_profiles.dart';
import 'server_proof.dart';
import 'transport.dart';

part 'connection_rounds.dart';
part 'connection_session.dart';
part 'connection_status.dart';
part 'handshake.dart';
part 'pair_server.dart';

/// One server's connection. Tries every path of the profile at the same time
/// and keeps the first that proves the server, pins the fingerprint on every
/// `hello`, keeps the event stream open, and reconnects with backoff. While
/// online over the relay with a direct path paired, it probes the direct path
/// every [probeIntervals] and moves back to it without going offline.
class ServerConnection {
  ServerConnection({
    required this._profile,
    required this.open,
    this.token,
    this.delay = realDelay,
    this.handshakeTimeout = const Duration(seconds: 5),
    this.visible = pageVisible,
    this.probeIntervals = defaultProbeIntervals,
    this.overlap = const Duration(seconds: 2),
    this.pageOrigin,
    double Function()? chance,
    DateTime Function()? now,
  }) : assert(probeIntervals.isNotEmpty),
       _chance = chance ?? math.Random().nextDouble,
       _now = now ?? DateTime.now;

  final TransportFactory open;
  final Delay delay;

  /// How long one path gets to open and answer hello, and again to open the
  /// event stream (its `open` frame), before it is closed.
  final Duration handshakeTimeout;

  /// Whether the page is in front, read before each reconnect wait.
  final bool Function() visible;

  /// Waits before each direct-path probe while on the relay; the last repeats.
  final List<Duration> probeIntervals;

  /// How long a recovered direct event stream runs beside the relay stream
  /// before the switch commits.
  final Duration overlap;

  /// This page's origin, named when the server refuses it.
  final String? pageOrigin;

  /// Between 0 and 1: where in [relayPause] the first try falls.
  final double Function() _chance;
  final DateTime Function() _now;
  ServerToken? token;

  /// The id of the token the server took no longer.
  String? endedToken;

  ServerProfile _profile;
  ServerTransport? _transport;
  EventSubscription? _subscription;
  ConnectionStatus _status = const ConnectionStatus(ConnectionPhase.offline);
  Map<String, Object?>? _hello;
  Map<String, Object?>? _opened;
  bool _running = false;

  /// Bumped by every connect and disconnect: a loop or handshake started
  /// under an older value never goes online, opens a stream or speaks.
  int _generation = 0;
  Completer<void>? _lost;
  Completer<void>? _wake;

  /// The paths that are trying now.
  _Race? _race;
  ConnectionPath? _lostPath;
  int _counter = 0;

  /// When the server last said it was stopping; the direct path is then
  /// asked every [fastRetry] for [fastWindow].
  DateTime? _stoppingAt;

  /// The relay path kept open while the server is away from it, so the
  /// reconnect starts the moment the relay says it is back.
  ServerTransport? _parked;

  /// When the connection was last online; null before it ever was.
  DateTime? _lastOnline;

  /// Paces authorized requests to the server's per-token rate.
  final RequestPacer _pacer = RequestPacer();

  /// The pack whose changes the event stream carries.
  String? _pack;

  /// The pack [_subscription] was opened with.
  String? _streamPack;

  /// A stream for another pack is opening.
  bool _restreaming = false;

  /// Keeps at most [maxRequestsInFlight] authorized requests in flight.
  final RequestSlots _slots = RequestSlots(maxRequestsInFlight);

  /// The server closed the stream it had just opened (4000 + status): a
  /// refusal, so the next attempt waits instead of going at once.
  bool _streamRefused = false;

  /// Set by [dispose]: nothing more is said on the streams.
  bool _silent = false;

  /// The server's wait from a refused event stream, used for the next retry.
  Duration? _refusedWait;

  /// Bumped whenever the online path changes or is lost; a probe that sees
  /// another value than it started with gives up.
  int _session = 0;
  Completer<void>? _probeWake;

  /// Ends a probe's overlap early; only the session ending completes it.
  Completer<void>? _overlapEnds;
  EventOverlap? _overlap;

  /// Requests still waiting for an answer, per transport.
  final Map<ServerTransport, int> _inFlight = <ServerTransport, int>{};

  /// Transports replaced by a switch, closed once their requests answered.
  final Set<ServerTransport> _retired = <ServerTransport>{};

  final StreamController<ConnectionStatus> _statuses =
      StreamController<ConnectionStatus>.broadcast(sync: true);
  final StreamController<Map<String, Object?>> _events =
      StreamController<Map<String, Object?>>.broadcast(sync: true);
  final StreamController<ServerToken> _tokens =
      StreamController<ServerToken>.broadcast(sync: true);
  final StreamController<(String, ErrorCopy)> _packRefusals =
      StreamController<(String, ErrorCopy)>.broadcast(sync: true);

  ServerProfile get profile => _profile;

  /// The saved server after pairing again: new addresses or name.
  void updateProfile(ServerProfile next) {
    if (next.fingerprint == _profile.fingerprint) _profile = next;
  }

  ConnectionStatus get status => _status;
  Stream<ConnectionStatus> get statuses => _statuses.stream;

  /// Server events while online, the stream's `open` frame first.
  Stream<Map<String, Object?>> get events => _events.stream;

  /// The token after the server moved its expiry or scopes (`open` frame).
  Stream<ServerToken> get tokenChanges => _tokens.stream;

  /// A pack the server does not follow, and why: it is gone, or the pairing
  /// does not reach it. The connection goes on without it.
  Stream<(String, ErrorCopy)> get packRefusals => _packRefusals.stream;

  String? get pack => _pack;

  /// Follows the changes of [pack] from now on, or of none.
  void watch(String? pack) {
    if (_pack == pack) return;
    _pack = pack;
    _followPack();
  }

  Map<String, Object?>? get hello => _hello;

  /// The last `open` frame of the event stream.
  Map<String, Object?>? get opened => _opened;

  void _emit(ConnectionStatus status) {
    _status = status;
    if (!_silent) _statuses.add(status);
  }

  /// Starts connecting; returns once the first attempt round ended.
  Future<void> connect() {
    if (_running) {
      retryNow();
      return Future<void>.value();
    }
    if (token == null) {
      _emit(
        ConnectionStatus(
          ConnectionPhase.needsPairing,
          problem: transportCopy('no-token'),
        ),
      );
      return Future<void>.value();
    }
    _running = true;
    final int generation = ++_generation;
    final Completer<void> firstRound = Completer<void>();
    unawaited(
      _loop(generation, firstRound).catchError((Object error) {
        if (!firstRound.isCompleted) firstRound.complete();
        if (generation != _generation) return;
        // The loop itself failed: say so, and start it again after a wait.
        _running = false;
        final Duration wait = reconnectDelay(1);
        _emit(
          ConnectionStatus(
            ConnectionPhase.reconnecting,
            retryAt: _now().add(wait),
            problem: transportCopy('dropped'),
            hello: _hello,
          ),
        );
        unawaited(
          delay(wait).then((void _) {
            if (!_running &&
                token != null &&
                _status.phase == ConnectionPhase.reconnecting) {
              unawaited(connect());
            }
          }),
        );
      }),
    );
    return firstRound.future;
  }

  /// Connects again with the current [token] and [profile], after pairing
  /// again: an online session ends and the next one opens at once, without
  /// going offline; a connection waiting to retry tries now, and a stopped one
  /// connects.
  Future<void> reconnect() {
    if (!_running) return connect();
    final ServerTransport? transport = _transport;
    final Completer<void>? lost = _lost;
    if (transport == null || lost == null || lost.isCompleted) {
      retryNow();
      return Future<void>.value();
    }
    _lastOnline = _now();
    unawaited(_drop());
    _emit(
      ConnectionStatus(
        ConnectionPhase.reconnecting,
        path: transport.path,
        hello: _hello,
      ),
    );
    lost.complete();
    return Future<void>.value();
  }

  /// Skips the wait before the next attempt.
  void retryNow() {
    final Completer<void>? wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  /// Skips the wait before the next direct-path probe (the browser came back
  /// online or the tab became visible). Does nothing unless on the relay.
  void probeNow() {
    final Completer<void>? wake = _probeWake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  /// Asks an online server for a sign of life. A computer that slept or
  /// changed its network can hold a path that is dead without a word.
  Future<void> check() async {
    final ServerTransport? transport = _transport;
    if (transport == null || !_status.online) return;
    try {
      await Future.any(<Future<void>>[
        transport.send(const ApiRequest('GET', '/v1/hello')),
        delay(
          handshakeTimeout,
        ).then((void _) => throw TransportFailure(transport.path, 'timeout')),
      ]);
    } on TransportFailure catch (failure) {
      if (identical(_transport, transport)) {
        _connectionLost(transport.path, failure.copy);
      }
    }
  }

  void _endSession() {
    _session++;
    _overlap = null;
    probeNow();
    final Completer<void>? overlapEnds = _overlapEnds;
    if (overlapEnds != null && !overlapEnds.isCompleted) overlapEnds.complete();
  }

  Future<void> disconnect() async {
    _running = false;
    _generation++;
    _lastOnline = null;
    _race?.end();
    retryNow();
    final Completer<void>? lost = _lost;
    if (lost != null && !lost.isCompleted) lost.complete();
    await _drop();
    await _unpark();
    _emit(const ConnectionStatus(ConnectionPhase.offline));
  }

  /// Ends the online session. A relay path whose server just left stays
  /// open, parked for the reconnect.
  Future<void> _drop() async {
    final EventSubscription? subscription = _subscription;
    ServerTransport? closing = _transport;
    _subscription = null;
    _transport = null;
    _endSession();
    if (closing case final RelayLink relay
        when !relay.isClosed && !relay.serverOnline && _running) {
      final ServerTransport? parked = _parked;
      _parked = closing;
      closing = parked;
    }
    await subscription?.cancel();
    await closing?.close();
  }

  Future<void> _unpark() async {
    final ServerTransport? parked = _parked;
    _parked = null;
    await parked?.close();
  }

  /// The parked relay path when it is still open, taken for an attempt.
  ServerTransport? _takeParked(ConnectionPath path) {
    final ServerTransport? parked = _parked;
    if (parked == null || parked.path != path) return null;
    _parked = null;
    if ((parked as RelayLink).isClosed) {
      unawaited(parked.close());
      return null;
    }
    return parked;
  }

  /// The words for a path no server answered on: once the connection has
  /// been online, the first minute of silence is a restart.
  ErrorCopy _silence(ErrorCopy problem) {
    final DateTime? online = _lastOnline;
    // A relay that does not open is the relay's fault, whatever the server
    // does (a relay-only pairing).
    if (problem.code == 'relay-unreachable') return problem;
    if (online == null ||
        _now().difference(online) >= const Duration(minutes: 1)) {
      return problem;
    }
    return transportCopy('restarting');
  }

  bool get _stopping {
    final DateTime? at = _stoppingAt;
    return at != null && _now().difference(at) < fastWindow;
  }

  bool _live(int generation) => _running && generation == _generation;

  /// Relay close reasons that refuse the stream rather than lose the path.
  static const Set<String> _relayRefusals = <String>{
    'rate-limited',
    'capacity',
  };

  /// Sends an authorized request on the open path. A path failure starts a
  /// reconnect and is rethrown. A counted request refused as replayed takes
  /// the server's counter and goes again once.
  Future<ApiResponse> request(ApiRequest request) async {
    if (_transport == null ||
        _status.phase != ConnectionPhase.online ||
        token == null) {
      throw NotConnected(_status);
    }
    await _slots.take();
    try {
      await _pacer.take();
      final ApiResponse response = await _send(request);
      if (request.counted && response.errorCode == 'counter-replayed') {
        final Object? seen = response.error?['counter'];
        if (seen is num) _counter = math.max(_counter, seen.toInt());
        return await _send(request);
      }
      return response;
    } finally {
      _slots.release();
    }
  }

  /// Sends a request that may be repeated until it has its answer: a second
  /// later while the server is still [working] on it, after the wait of a busy
  /// server, and after a break as soon as the connection is back. Throws
  /// [NotConnected] when the pairing ends meanwhile, [NotWanted] once [wanted]
  /// says no.
  Future<ApiResponse> ask(
    ApiRequest request, {
    void Function(int done, int of)? working,
    bool Function()? wanted,
  }) async {
    int refused = 0;
    int lost = 0;
    while (true) {
      await _whenOnline(wanted);
      final ApiResponse response;
      try {
        response = await this.request(request);
      } on TransportFailure {
        // Something about this very request may be what ends the connection.
        if (++lost == retryLimit) rethrow;
        continue;
      } on NotConnected {
        continue;
      }
      if (response.working) {
        final Map<String, Object?> body =
            response.body! as Map<String, Object?>;
        final Object? done = body['done'];
        final Object? of = body['of'];
        if (done is int && of is int) working?.call(done, of);
        refused = 0;
        lost = 0;
        await delay(askAgain);
        continue;
      }
      final Duration? wait = _again(response);
      if (wait == null || refused == retryLimit) return response;
      refused++;
      await delay(wait * refused);
    }
  }

  /// How long after [response] the same request may do better, null when it
  /// is the answer.
  static Duration? _again(ApiResponse response) => switch (response.errorCode) {
    'rate-limited' || 'busy' => response.retryAfter ?? askAgain,
    'timeout' || 'server-offline' || 'queue-full' => askAgain,
    _ => null,
  };

  /// Returns once online. A connection that is not trying never gets there.
  Future<void> _whenOnline(bool Function()? wanted) async {
    while (true) {
      if (wanted != null && !wanted()) throw const NotWanted();
      switch (_status.phase) {
        case ConnectionPhase.online:
          return;
        case ConnectionPhase.connecting || ConnectionPhase.reconnecting:
          try {
            await _statuses.stream.first;
          } on StateError {
            // Disposed meanwhile.
            throw NotConnected(_status);
          }
        case ConnectionPhase.offline ||
            ConnectionPhase.needsPairing ||
            ConnectionPhase.refused:
          throw NotConnected(_status);
      }
    }
  }

  /// Stops reconnecting and closes everything; says nothing more after.
  Future<void> dispose() async {
    await disconnect();
    _silent = true;
    await _statuses.close();
    await _events.close();
    await _tokens.close();
    await _packRefusals.close();
  }
}
