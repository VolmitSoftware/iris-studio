part of 'server_connection.dart';

enum ConnectionPhase {
  /// Not connected and not trying.
  offline,

  /// Trying the paths.
  connecting,

  /// Requests and the event stream work.
  online,

  /// Lost or never reached; waiting to try again.
  reconnecting,

  /// The token is missing, expired or revoked: pair again.
  needsPairing,

  /// Every path answered with another server's fingerprint or another protocol.
  /// Nothing more is tried until the user acts.
  refused,
}

class ConnectionStatus {
  const ConnectionStatus(
    this.phase, {
    this.path,
    this.attempt = 0,
    this.retryAt,
    this.problem,
    this.hello,
  });

  final ConnectionPhase phase;
  final ConnectionPath? path;

  /// Failed attempts since the last time the connection was online.
  final int attempt;
  final DateTime? retryAt;

  /// Why the connection is not online, in plain words.
  final ErrorCopy? problem;

  String? get message => problem?.text;

  /// The last `hello` answer from the server.
  final Map<String, Object?>? hello;

  bool get online => phase == ConnectionPhase.online;
}

/// The request needs a connection that is not online.
class NotConnected implements Exception {
  const NotConnected(this.status);

  final ConnectionStatus status;

  @override
  String toString() => 'Not connected: ${status.message ?? status.phase.name}';
}

/// Nobody waits for the answer any more.
class NotWanted implements Exception {
  const NotWanted();
}

typedef Delay = Future<void> Function(Duration duration);

Future<void> realDelay(Duration duration) => Future<void>.delayed(duration);

/// Wait before retry [attempt] (1-based) when the server has been gone for
/// [away]: 1 to 5 s through the first minute, so a restart is caught within
/// seconds, then doubling from 5 s to 30 s. While the page is [visible] the
/// late waits stay at 5 s. Within [fastWindow] of a `server-stopping` close
/// the direct path is asked every 250 ms instead.
Duration reconnectDelay(
  int attempt, {
  Duration away = Duration.zero,
  bool visible = false,
  bool stopping = false,
}) {
  if (stopping) return fastRetry;
  const List<int> early = <int>[1, 1, 2, 2, 3, 3, 4, 5];
  if (away < const Duration(minutes: 1)) {
    return Duration(seconds: early[math.min(attempt, early.length) - 1]);
  }
  final int late = (away.inSeconds - 60) ~/ 30;
  return Duration(
    seconds: math.min(visible ? 5 : 30, 5 << math.min(late + 1, 3)),
  );
}

/// The bounds of the wait before the first try after a lost relay connection.
/// A relay that restarts loses all pages in one moment; chance spreads them.
const (Duration, Duration) relayPause = (
  Duration(milliseconds: 200),
  Duration(seconds: 1),
);

/// The retry step right after the server said it is stopping.
const Duration fastRetry = Duration(milliseconds: 250);

/// How long after a `server-stopping` close the retries stay at [fastRetry].
const Duration fastWindow = Duration(seconds: 30);

/// The tab is in front, by [PageActivity].
bool pageVisible() => !PageActivity.hidden;

/// How many times an answer that only says "not now" is asked for again.
const int retryLimit = 8;

/// The wait before a request goes again that the server is still working on.
const Duration askAgain = Duration(seconds: 1);

/// Authorized requests one connection keeps in flight. The server allows 8
/// per token and answers the ninth `429`; two stay free for the direct-path
/// probe.
const int maxRequestsInFlight = 6;

/// Waits between direct-path probes while on the relay: the last one repeats.
const List<Duration> defaultProbeIntervals = <Duration>[
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(seconds: 60),
];
