import 'error_copy.dart';
import 'local_network.dart';
import 'server_connection.dart';

/// What the pairing page says when a link gave no pairing.
class PairProblem {
  const PairProblem(
    this.title, {
    this.next = '',
    this.newLink = false,
    this.wait,
  });

  final String title;

  /// What to do about it, when [title] does not say it.
  final String next;

  /// The link cannot work again.
  final bool newLink;

  /// How long the server takes no other attempt.
  final Duration? wait;

  @override
  String toString() => next.isEmpty ? title : '$title $next';
}

const PairProblem notALink = PairProblem(
  'This is not a pairing link.',
  newLink: true,
);

const PairProblem _blocked = PairProblem(
  'The browser blocked the connection to your server.',
  next: 'Allow local network access for this site.',
);

const PairProblem _silent = PairProblem('The server did not answer.');

/// The problem behind a refused pairing. [pageOrigin] is this page's origin,
/// [directUrl] the address the link names.
PairProblem pairProblem(
  PairingRefused refused, {
  String? pageOrigin,
  String? directUrl,
}) {
  final PairProblem unanswered =
      directUrl != null && browserMayBlock(pageOrigin, directUrl)
      ? _blocked
      : _silent;
  return switch (refused.failure) {
    PairingFailure.used => const PairProblem(
      'This link was already used.',
      newLink: true,
    ),
    PairingFailure.expired => const PairProblem(
      'This link expired.',
      newLink: true,
    ),
    PairingFailure.originNotAllowed => PairProblem(
      originCopy(pageOrigin).cause,
      next: originCopy(pageOrigin).next,
    ),
    PairingFailure.localNetworkBlocked => _blocked,
    PairingFailure.relayUnavailable => const PairProblem(
      'The server is not connected to the relay.',
    ),
    PairingFailure.relayUnreachable => const PairProblem(
      'The relay did not answer.',
    ),
    PairingFailure.unreachable => unanswered,
    PairingFailure.wrongServer => const PairProblem(
      'A different server answered.',
      newLink: true,
    ),
    PairingFailure.other => switch (refused.code) {
      'no-answer' ||
      'timeout' ||
      'relay-unreachable' ||
      'server-offline' ||
      'dropped' ||
      'closed' => unanswered,
      'rate-limited' when refused.retryAfter != null => pairingLimit(
        refused.retryAfter!,
      ),
      _ => PairProblem(
        refused.copy.cause.isEmpty
            ? 'The server refused the link.'
            : refused.copy.cause,
        next: refused.copy.next,
      ),
    },
  };
}

/// The pairing limit with [left] of its wait to go.
PairProblem pairingLimit(Duration left) => PairProblem(
  'Too many pairing attempts.',
  next: 'Try again in ${(left.inMilliseconds / 1000).ceil()} s.',
  wait: left,
);

/// How a browser is listed on the server, from what it says about itself:
/// "Chrome on macOS".
String browserName(String userAgent) {
  final String browser = switch (userAgent) {
    final String agent when agent.contains('Edg/') => 'Edge',
    final String agent when agent.contains('OPR/') => 'Opera',
    final String agent when agent.contains('Firefox/') => 'Firefox',
    final String agent when agent.contains('Chrome/') => 'Chrome',
    final String agent when agent.contains('Safari/') => 'Safari',
    _ => 'Browser',
  };
  final String system = switch (userAgent) {
    final String agent
        when agent.contains('iPhone') || agent.contains('iPad') =>
      'iOS',
    final String agent when agent.contains('Android') => 'Android',
    final String agent
        when agent.contains('Mac OS X') || agent.contains('Macintosh') =>
      'macOS',
    final String agent when agent.contains('Windows') => 'Windows',
    final String agent when agent.contains('Linux') => 'Linux',
    _ => '',
  };
  return system.isEmpty ? browser : '$browser on $system';
}
