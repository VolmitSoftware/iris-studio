import 'dart:async';

import 'pairing.dart';
import 'server_connection.dart';
import 'server_profiles.dart';
import 'server_state.dart';
import 'transport.dart';

/// Opens a path for a server fingerprint.
typedef HubTransportFactory = Future<ServerTransport> Function(
  ConnectionPath path,
  String url,
  String fingerprint,
);

/// How a server stands, in the words of the list.
enum ServerState {
  online('Online'),
  checking('Checking'),
  unreachable('Not reachable'),
  ended('Pairing ended'),
  refused('Refused');

  const ServerState(this.word);
  final String word;
}

/// A server that was forgotten here, for as long as that can be undone.
class ForgottenServer {
  const ForgottenServer(this.profile, this.token);

  final ServerProfile profile;
  final ServerToken? token;
}

/// Paired servers and their connections. The saved list is shared by every
/// tab: each change reads it again before writing, and another tab's change
/// loads it here.
class ServerHub {
  ServerHub({
    required this.profiles,
    required this.open,
    this.delay = realDelay,
    this.pageOrigin,
    this.handshakeTimeout = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _servers = profiles.load();
    _listening.add(profiles.changes.listen((void _) => reload()));
    _listening.add(profiles.tokenChanges.listen((String? _) => _tokensMoved()));
  }

  /// How long a server that was online keeps that word while its dropped
  /// connection opens again: a break shorter than this changes nothing on
  /// screen. A failed attempt says Not reachable at once, and that
  /// word stays through every retry.
  static const Duration settle = Duration(seconds: 3);

  final ServerProfileStore profiles;
  final HubTransportFactory open;
  final Delay delay;
  final Duration handshakeTimeout;

  /// This page's origin, null in the desktop app: a page served over https
  /// may be kept from a plain http server on the local network.
  final String? pageOrigin;
  final DateTime Function() _now;
  final List<StreamSubscription<Object?>> _listening =
      <StreamSubscription<Object?>>[];

  List<ServerProfile> _servers = const <ServerProfile>[];
  final Map<String, ServerConnection> _connections =
      <String, ServerConnection>{};
  final List<void Function()> _listeners = <void Function()>[];

  /// The online status a dropped connection keeps showing until [settle]
  /// passed, by id.
  final Map<String, ConnectionStatus> _held = <String, ConnectionStatus>{};
  final Map<String, List<ServerPack>> _packs = <String, List<ServerPack>>{};
  final Map<String, ServerMonitor> _monitors = <String, ServerMonitor>{};

  List<ServerProfile> get servers => _servers;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _changed() {
    for (final void Function() listener in _listeners.toList()) {
      listener();
    }
  }

  ServerProfile? server(String id) {
    for (final ServerProfile profile in _servers) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  /// The packs of [id] as the server last named them; before it did, what is
  /// remembered of them.
  List<ServerPack> packs(String id) =>
      _packs[id] ??
      <ServerPack>[
        for (final String pack in server(id)?.packs ?? const <String>[])
          ServerPack(pack),
      ];

  /// The packs as the server named them since it was paired, null before.
  List<ServerPack>? named(String id) => _packs[id];

  /// What the server does, null while nothing is known or allowed.
  ServerMonitor? monitor(String id) => _monitors[id];

  /// The connection for a saved server, made on first use.
  ServerConnection connection(String id) {
    final ServerConnection? existing = _connections[id];
    if (existing != null) return existing;
    final ServerProfile profile = server(id)!;
    final ServerConnection connection = ServerConnection(
      profile: profile,
      token: profiles.token(profile),
      open: (ConnectionPath path, String url) =>
          open(path, url, profile.fingerprint),
      delay: delay,
      handshakeTimeout: handshakeTimeout,
      pageOrigin: pageOrigin,
      now: _now,
    );
    ConnectionStatus? before;
    connection.statuses.listen((ConnectionStatus status) {
      final ConnectionStatus? previous = before;
      before = status;
      if (status.phase == ConnectionPhase.needsPairing) {
        _ended(connection);
      }
      if (status.online) {
        _held.remove(id);
        if (status.hello?['serverName'] case final String name) {
          _rename(id, name);
        }
      } else {
        _monitors.remove(id);
        if (_firstRound(status) &&
            (_held.containsKey(id) || (previous?.online ?? false))) {
          // The word stays until the first round after a drop fails or
          // [settle] passes.
          if (!_held.containsKey(id)) {
            _held[id] = previous!;
            unawaited(
              delay(settle).then((void _) {
                if (_held.remove(id) != null) _changed();
              }),
            );
          }
        } else {
          _held.remove(id);
        }
      }
      _changed();
    });
    connection.tokenChanges.listen((ServerToken token) {
      final ServerProfile? saved = server(id);
      if (saved == null) return;
      // Another tab may have paired again meanwhile. Its token is the newer.
      final String? kept = profiles.token(saved)?.tokenId;
      if (kept == null || kept == token.tokenId) {
        profiles.saveToken(saved, token);
      }
      if (!_same(saved.scopes, token.scopes)) {
        _store(saved.copyWith(scopes: token.scopes));
      }
      _changed();
    });
    connection.events.listen((Map<String, Object?> event) => _heard(id, event));
    _connections[id] = connection;
    return connection;
  }

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length && a.every(b.contains);

  void _heard(String id, Map<String, Object?> event) {
    switch (event['type']) {
      case 'open':
        _takePacks(id, event['packs']);
        _takeMonitor(id, event['monitor']);
      case 'packs':
        _takePacks(id, event['packs']);
      case 'monitor':
        _takeMonitor(id, event);
      default:
        return;
    }
    _changed();
  }

  void _takePacks(String id, Object? json) {
    final List<ServerPack>? packs = ServerPack.list(json);
    final ServerProfile? saved = server(id);
    if (packs == null || saved == null) return;
    _packs[id] = packs;
    final List<String> names = <String>[
      for (final ServerPack pack in packs) pack.pack,
    ];
    if (!_same(saved.packs, names)) _store(saved.copyWith(packs: names));
  }

  void _takeMonitor(String id, Object? json) {
    if (ServerMonitor.read(json) case final ServerMonitor monitor) {
      _monitors[id] = monitor;
    }
  }

  /// The pregeneration of [id] as the server answered a control.
  void takePregen(String id, PregenStatus? pregen) {
    final ServerMonitor? monitor = _monitors[id];
    if (monitor == null) return;
    _monitors[id] = monitor.withPregen(pregen);
    _changed();
  }

  /// The server takes the token of [connection] no longer. A newer one that
  /// another tab has paired since carries on.
  void _ended(ServerConnection connection) {
    final ServerProfile? saved = server(connection.profile.id);
    if (saved == null) return;
    if (connection.endedToken case final String ended) {
      profiles.forgetToken(saved, ended);
    }
    if (profiles.token(saved) == null) return;
    scheduleMicrotask(() => _resume(connection));
  }

  void _resume(ServerConnection connection) {
    if (connection.token != null ||
        !identical(_connections[connection.profile.id], connection)) {
      return;
    }
    final ServerToken? next = profiles.token(connection.profile);
    if (next == null) return;
    connection.token = next;
    unawaited(connection.connect());
  }

  /// Gives a saved server the name it reports.
  void _rename(String id, String name) {
    final ServerProfile? profile = server(id);
    final String trimmed = name.trim();
    if (profile == null || trimmed.isEmpty || profile.name == trimmed) return;
    _store(profile.copyWith(name: trimmed));
  }

  /// The computer came back online or the page became visible: a connection on
  /// the relay tries the direct path now, one waiting to reconnect tries again
  /// now instead of waiting out its backoff, and one that seems online has to
  /// show it.
  void wake() {
    for (final ServerConnection connection in _connections.values) {
      connection.probeNow();
      unawaited(connection.check());
      if (connection.status.phase == ConnectionPhase.reconnecting) {
        connection.retryNow();
      }
    }
  }

  /// Keeps the connections of [wanted] open, and no other.
  void keep(Set<String> wanted) {
    for (final String id in _connections.keys.toList()) {
      if (!wanted.contains(id)) unawaited(release(id));
    }
    for (final String id in wanted) {
      if (server(id) == null) continue;
      final ServerConnection connection = this.connection(id);
      if (connection.status.phase == ConnectionPhase.offline) {
        unawaited(connection.connect());
      }
    }
  }

  /// Where a saved server stands: its connection, or for [settle] what it was
  /// before a drop.
  ConnectionStatus status(String id) {
    final ConnectionStatus? live = _connections[id]?.status;
    if (live != null && live.phase != ConnectionPhase.offline) {
      return live.online ? live : (_held[id] ?? live);
    }
    return ConnectionStatus(
      token(id) == null
          ? ConnectionPhase.needsPairing
          : ConnectionPhase.connecting,
    );
  }

  ServerState state(String id) {
    final ConnectionStatus status = this.status(id);
    return switch (status.phase) {
      ConnectionPhase.online => ServerState.online,
      ConnectionPhase.needsPairing => ServerState.ended,
      ConnectionPhase.refused => ServerState.refused,
      ConnectionPhase.connecting when status.attempt == 0 =>
        ServerState.checking,
      _ => ServerState.unreachable,
    };
  }

  /// The round right after a loss while online: no attempt failed yet and
  /// no retry is scheduled.
  static bool _firstRound(ConnectionStatus status) =>
      (status.phase == ConnectionPhase.connecting ||
          status.phase == ConnectionPhase.reconnecting) &&
      status.attempt == 0 &&
      status.retryAt == null;

  /// The token this tab holds for [id], if any.
  ServerToken? token(String id) {
    final ServerProfile? profile = server(id);
    if (profile == null) return null;
    final ServerConnection? connection = _connections[id];
    return connection == null ? profiles.token(profile) : connection.token;
  }

  bool allows(String id, String scope) => token(id)?.has(scope) ?? false;

  /// Another tab saved or forgot a server.
  void reload() {
    _servers = profiles.load();
    for (final String id in _connections.keys.toList()) {
      if (server(id) == null) unawaited(release(id));
    }
    _changed();
  }

  /// Another tab paired a server again: a connection waiting for a token
  /// takes the new one.
  void _tokensMoved() {
    for (final ServerConnection connection in _connections.values.toList()) {
      _resume(connection);
    }
    _changed();
  }

  void _store(ServerProfile profile) {
    _save(<ServerProfile>[
      for (final ServerProfile existing in profiles.load())
        if (existing.id != profile.id) existing,
      profile,
    ]);
  }

  void _save(List<ServerProfile> servers) {
    _servers = servers
      ..sort((ServerProfile a, ServerProfile b) => a.name.compareTo(b.name));
    profiles.save(_servers);
    _changed();
  }

  /// Pairs with a link, saves the server and its token and returns the server
  /// id. Throws [PairingRefused] or [PairingCodeError]. The server alone
  /// judges whether the link still works: the clock here may be wrong.
  Future<String> pair(
    String link, {
    required bool remember,
    String? client,
  }) async {
    final PairingPayload payload = decodePairingCode(extractPairingCode(link));
    final (ServerToken token, String? named) = await pairServer(
      payload,
      (ConnectionPath path, String url) => open(path, url, payload.fingerprint),
      client: client,
      pageOrigin: pageOrigin,
    );
    final ServerProfile? known = server(payload.serverId);
    final ServerProfile profile = ServerProfile(
      fingerprint: payload.fingerprint,
      serverKey: payload.serverKey,
      name:
          named ??
          payload.serverName ??
          known?.name ??
          payload.label ??
          'Server ${payload.serverId.substring(0, 8)}',
      directUrl: payload.directUrl,
      relayUrl: payload.relayUrl,
      label: payload.label,
      client: client,
      remember: remember,
      scopes: token.scopes,
      reach: token.packs,
      packs: known?.packs ?? const <String>[],
    );
    final ServerToken? replaced = this.token(profile.id);
    profiles.saveToken(profile, token);
    // Another pairing can reach other packs.
    _packs.remove(profile.id);
    _store(profile);
    // A pack open on this server keeps its connection: it takes the new token
    // and addresses and connects again.
    final ServerConnection? existing = _connections[profile.id];
    if (existing != null) {
      existing.updateProfile(profile);
      existing.token = token;
      unawaited(existing.reconnect());
    }
    if (replaced != null && replaced.tokenId != token.tokenId) {
      unawaited(_end(profile, replaced));
    }
    return profile.id;
  }

  /// Closes [id]'s connection until it is used again.
  Future<void> release(String id) async {
    final ServerConnection? connection = _connections.remove(id);
    _held.remove(id);
    _monitors.remove(id);
    await connection?.dispose();
  }

  /// Forgets a server here. Until [end] the pairing still stands on the
  /// server, and [restore] brings it back.
  ForgottenServer? forget(String id) {
    final ServerProfile? profile = server(id);
    if (profile == null) return null;
    final ForgottenServer forgotten = ForgottenServer(profile, token(id));
    unawaited(release(id));
    profiles.forgetToken(profile);
    _packs.remove(id);
    _save(<ServerProfile>[
      for (final ServerProfile existing in profiles.load())
        if (existing.id != id) existing,
    ]);
    return forgotten;
  }

  /// Takes a [forget] back.
  void restore(ForgottenServer forgotten) {
    // Paired again meanwhile: the new pairing stands.
    if (server(forgotten.profile.id) != null) return;
    if (forgotten.token case final ServerToken token) {
      profiles.saveToken(forgotten.profile, token);
    }
    _store(forgotten.profile);
  }

  /// Ends the pairing of a forgotten server on the server too.
  Future<void> end(ForgottenServer forgotten) async {
    if (forgotten.token case final ServerToken token) {
      await _end(forgotten.profile, token);
    }
  }

  /// How long a server that does not answer is asked to drop a token. After
  /// that the token ends by itself, as unused.
  static const Duration _farewell = Duration(seconds: 30);

  Future<void> _end(ServerProfile profile, ServerToken token) async {
    final ServerConnection connection = ServerConnection(
      profile: profile,
      token: token,
      open: (ConnectionPath path, String url) =>
          open(path, url, profile.fingerprint),
      delay: delay,
      handshakeTimeout: handshakeTimeout,
      now: _now,
    );
    try {
      final Future<void> asked = connection
          .connect()
          .then(
            (void _) => connection.ask(const ApiRequest('DELETE', '/v1/token')),
          )
          .then((ApiResponse _) {}, onError: (Object _) {});
      await Future.any(<Future<void>>[asked, delay(_farewell)]);
    } finally {
      await connection.dispose();
    }
  }

  void dispose() {
    for (final StreamSubscription<Object?> subscription in _listening) {
      unawaited(subscription.cancel());
    }
    for (final ServerConnection connection in _connections.values) {
      unawaited(connection.dispose());
    }
    _connections.clear();
    _listeners.clear();
  }
}
