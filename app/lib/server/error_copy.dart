import 'scope_words.dart';

/// Plain words for a failure of a server, of the relay or of the browser's own
/// connection. [code] is the error, transport or closing code they stand for.
class ErrorCopy {
  const ErrorCopy(this.code, this.cause, [this.next = '']);

  final String code;

  /// What happened, one sentence.
  final String cause;

  /// What to do next, when [cause] does not say it.
  final String next;

  String get text => next.isEmpty ? cause : '$cause $next';

  @override
  bool operator ==(Object other) =>
      other is ErrorCopy &&
      other.code == code &&
      other.cause == cause &&
      other.next == next;

  @override
  int get hashCode => Object.hash(code, cause, next);

  @override
  String toString() => text;
}

/// Error codes after which the token is no use.
const Set<String> tokenErrorCodes = <String>{
  'unauthorized',
  'token-expired',
  'token-revoked',
};

/// Every `error.code` of the server. [origin] is this page's origin, [error]
/// the whole error object.
ErrorCopy? knownServerCopy(
  String? code, {
  String? origin,
  Map<String, Object?>? error,
}) {
  final Object? message = error?['message'];
  final Object? scope = error?['scope'];
  return switch (code) {
    'pairing-invalid' ||
    'pairing-used' ||
    'pairing-revoked' => ErrorCopy(code!, 'This link was already used.'),
    'pairing-expired' => ErrorCopy(code!, 'This link expired.'),
    'origin-not-allowed' => originCopy(origin),
    'unauthorized' ||
    'token-expired' ||
    'token-revoked' => ErrorCopy(code!, 'Pairing ended.'),
    'scope-missing' => ErrorCopy(
      code!,
      scope is String
          ? 'Not in this pairing: ${scopeWord(scope)}.'
          : 'Not in this pairing.',
    ),
    'folder-denied' => ErrorCopy(
      code!,
      'This pairing does not reach this pack.',
    ),
    'counter-replayed' => ErrorCopy(
      code!,
      'The server saw a newer request.',
      'Try again.',
    ),
    'too-large' => ErrorCopy(code!, 'This is too large to send.'),
    'rate-limited' ||
    'busy' => ErrorCopy(code!, 'The server is busy.', 'Try again.'),
    'timeout' => ErrorCopy(code!, 'The server did not answer in time.'),
    'invalid-request' => ErrorCopy(
      code!,
      message is String && message.isNotEmpty
          ? 'The server refused the request: ${_stopped(message)}'
          : 'The server refused the request.',
    ),
    'unsupported-protocol' => ErrorCopy(code!, 'Update Iris on the server.'),
    'not-found' => ErrorCopy(code!, 'This is no longer on the server.'),
    'finished' => ErrorCopy(code!, 'This pregeneration is over.'),
    'invalid-pack' => ErrorCopy(code!, 'The pack does not load.'),
    'pack-active' => ErrorCopy(code!, 'A running world uses this pack.'),
    'conflict' => ErrorCopy(code!, 'The pack changed on the server.'),
    'server-offline' => ErrorCopy(
      code!,
      'The server is not connected to the relay.',
    ),
    'internal' => ErrorCopy(
      code!,
      'The server could not do this.',
      'See its log.',
    ),
    _ => null,
  };
}

String _stopped(String message) =>
    message.endsWith('.') ? message : '$message.';

/// The server answered and refused this page's [origin].
ErrorCopy originCopy(String? origin) => ErrorCopy(
  'origin-not-allowed',
  "The server does not accept this editor's address.",
  'Add ${origin ?? 'it'} to editor.allowedOrigins in iris.json.',
);

/// The code an answer without an error body stands for.
String codeForStatus(int status) => switch (status) {
  401 => 'unauthorized',
  403 => 'scope-missing',
  404 => 'not-found',
  409 => 'counter-replayed',
  410 => 'pairing-expired',
  413 => 'too-large',
  429 => 'rate-limited',
  503 => 'busy',
  504 => 'timeout',
  >= 500 => 'internal',
  _ => 'invalid-request',
};

/// The words for a server `error.code`, or for [status] when the answer had
/// none.
ErrorCopy serverCopy(
  String? code, {
  int? status,
  String? origin,
  Map<String, Object?>? error,
}) =>
    knownServerCopy(code, origin: origin, error: error) ??
    (status == null
        ? null
        : knownServerCopy(
            codeForStatus(status),
            origin: origin,
            error: error,
          )) ??
    ErrorCopy(code ?? 'refused', 'The server refused the request.');

/// The relay's own error codes.
ErrorCopy? knownRelayCopy(String? code) => switch (code) {
  'invalid-frame' => ErrorCopy(code!, 'The relay could not read a message.'),
  'too-large' => ErrorCopy(code!, 'This is too large to send.'),
  'rate-limited' => ErrorCopy(code!, 'The relay limits this address.'),
  'handshake-failed' => ErrorCopy(
    code!,
    'The server could not sign in to the relay.',
  ),
  'replaced' => ErrorCopy(code!, 'Another tab took over this connection.'),
  'capacity' => ErrorCopy(code!, 'The relay is full.'),
  'queue-full' => ErrorCopy(
    code!,
    'Too many requests are waiting at the relay.',
  ),
  _ => null,
};

/// Why the path itself failed. [origin] is this page's origin.
ErrorCopy? knownTransportCopy(String code, {String? origin}) => switch (code) {
  'origin-not-allowed' => originCopy(origin),
  'unreachable' || 'no-answer' => ErrorCopy(code, 'The server did not answer.'),
  'timeout' => ErrorCopy(code, 'The server did not answer in time.'),
  'dropped' => ErrorCopy(code, 'Connection dropped.'),
  'closed' => ErrorCopy(code, 'Connection closed.'),
  'stream-closed' => ErrorCopy(code, 'Connection closed.'),
  'server-offline' => ErrorCopy(
    code,
    'The server is not connected to the relay.',
  ),
  'server-left' || 'restarting' => ErrorCopy(code, 'Server restarting.'),
  'relay-unreachable' => ErrorCopy(code, 'The relay did not answer.'),
  'wrong-server' => ErrorCopy(code, 'A different server answered.'),
  'no-token' => ErrorCopy(code, 'Pairing ended.'),
  _ => null,
};

ErrorCopy transportCopy(String code, {String? origin}) =>
    knownTransportCopy(code, origin: origin) ??
    knownRelayCopy(code) ??
    knownTransportCopy('dropped')!;

/// The closing reasons the contract names.
const Set<String> closingReasons = <String>{
  'token-revoked',
  'token-expired',
  'server-stopping',
  'limit',
};

/// Why the server closed the event stream.
ErrorCopy closingCopyOf(String? reason) => switch (reason) {
  'token-revoked' || 'token-expired' => ErrorCopy(reason!, 'Pairing ended.'),
  'server-stopping' => ErrorCopy(reason!, 'Server restarting.'),
  _ => ErrorCopy(reason ?? 'closed', 'Connection closed.'),
};

/// Why pairing gave no token, in the cases the pairing card words apart.
enum PairingFailure {
  /// The link ran out before it was used.
  expired('pairing-expired'),

  /// The server does not know the link: used, revoked or never made there.
  used('pairing-invalid'),

  /// The server refuses requests from this page's address.
  originNotAllowed('origin-not-allowed'),

  /// No path answered.
  unreachable('unreachable'),

  /// The browser held or refused this https page's call to the server's
  /// plain http address on the local network.
  localNetworkBlocked('local-network-blocked'),

  /// The relay refused, or the server is not on it.
  relayUnavailable('relay-unavailable'),

  /// The relay itself does not answer.
  relayUnreachable('relay-down'),

  /// A server with another key answered, so the secret was not sent.
  wrongServer('wrong-server'),

  /// The server refused for another reason, worded by its own code.
  other('refused');

  const PairingFailure(this.code);

  final String code;

  /// The failure a refusal [code] stands for: [other] for any code not listed.
  static PairingFailure of(String code) => switch (code) {
    'pairing-used' || 'pairing-revoked' => used,
    _ => values.firstWhere(
      (PairingFailure failure) => failure.code == code,
      orElse: () => other,
    ),
  };
}
