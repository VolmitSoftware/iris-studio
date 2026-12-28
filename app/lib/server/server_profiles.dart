import 'dart:async';
import 'dart:convert';

import 'pairing.dart';

/// Where servers and tokens are kept: localStorage and sessionStorage in the
/// browser, a file in the desktop app, a map in tests.
abstract class KeyValueStore {
  String? read(String key);

  /// Stores [value], for as long as this page when nothing else takes it.
  void write(String key, String value);

  void remove(String key);

  /// Keys another tab changed (null: everything may have changed).
  Stream<String?> get changes;
}

/// A token from `POST /v1/pair`.
class ServerToken {
  const ServerToken({
    required this.token,
    required this.tokenId,
    required this.scopes,
    required this.expiresAt,
    this.packs,
    this.lifetime,
    this.counter = 0,
  });

  final String token;
  final String tokenId;
  final List<String> scopes;

  /// The packs the token reaches, `folders` on the wire; null for every pack.
  final List<String>? packs;

  /// When the pairing ends unless used; each use moves it.
  final DateTime expiresAt;

  /// How long the pairing lasts after its last use.
  final Duration? lifetime;

  /// The last accepted `X-Iris-Counter`.
  final int counter;

  bool has(String scope) => scopes.contains(scope);

  ServerToken copyWith({
    DateTime? expiresAt,
    List<String>? scopes,
    int? counter,
  }) => ServerToken(
    token: token,
    tokenId: tokenId,
    scopes: scopes ?? this.scopes,
    expiresAt: expiresAt ?? this.expiresAt,
    packs: packs,
    lifetime: lifetime,
    counter: counter ?? this.counter,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'token': token,
    'tokenId': tokenId,
    'scopes': scopes,
    'folders': ?packs,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    if (lifetime != null) 'lifetimeSeconds': lifetime!.inSeconds,
    'counter': counter,
  };

  static ServerToken? fromJson(Object? json) {
    if (json is! Map<String, Object?> ||
        json['token'] is! String ||
        json['tokenId'] is! String) {
      return null;
    }
    final DateTime? expires = DateTime.tryParse('${json['expiresAt']}');
    if (expires == null) return null;
    final Object? lifetime = json['lifetimeSeconds'];
    final Object? counter = json['counter'];
    return ServerToken(
      token: json['token']! as String,
      tokenId: json['tokenId']! as String,
      scopes: _names(json['scopes']) ?? const <String>[],
      packs: _names(json['folders']),
      expiresAt: expires.toUtc(),
      lifetime: lifetime is num ? Duration(seconds: lifetime.toInt()) : null,
      counter: counter is num ? counter.toInt() : 0,
    );
  }
}

List<String>? _names(Object? json) => json is List<Object?>
    ? <String>[
        for (final Object? name in json)
          if (name is String) name,
      ]
    : null;

/// A paired server: where to reach it and the pinned key. The token is kept
/// apart, past this tab only when [remember] is set. What the pairing allowed
/// stays here, so that the next one can ask for the same.
class ServerProfile {
  const ServerProfile({
    required this.fingerprint,
    required this.serverKey,
    required this.name,
    this.directUrl,
    this.relayUrl,
    this.label,
    this.client,
    this.remember = false,
    this.scopes = const <String>[],
    this.reach,
    this.packs = const <String>[],
  });

  final String fingerprint;
  final String serverKey;
  final String name;
  final String? directUrl;
  final String? relayUrl;

  /// The link name the pairing was made with (`label=`).
  final String? label;

  /// How this browser is listed on the server.
  final String? client;
  final bool remember;

  final List<String> scopes;

  /// The packs the pairing reaches; null for every pack.
  final List<String>? reach;

  /// The packs last seen on the server, by name.
  final List<String> packs;

  String get id => serverIdOf(fingerprint);

  ServerProfile copyWith({
    String? name,
    bool? remember,
    List<String>? scopes,
    List<String>? packs,
  }) => ServerProfile(
    fingerprint: fingerprint,
    serverKey: serverKey,
    name: name ?? this.name,
    directUrl: directUrl,
    relayUrl: relayUrl,
    label: label,
    client: client,
    remember: remember ?? this.remember,
    scopes: scopes ?? this.scopes,
    reach: reach,
    packs: packs ?? this.packs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'fingerprint': fingerprint,
    'serverKey': serverKey,
    'name': name,
    'directUrl': ?directUrl,
    'relayUrl': ?relayUrl,
    'label': ?label,
    'client': ?client,
    'remember': remember,
    'scopes': scopes,
    'reach': ?reach,
    'packs': packs,
  };

  static ServerProfile? fromJson(Object? json) {
    if (json is! Map<String, Object?> ||
        json['fingerprint'] is! String ||
        json['serverKey'] is! String) {
      return null;
    }
    final String fingerprint = json['fingerprint']! as String;
    // The pin is the point: a stored profile whose key does not hash to its
    // fingerprint was tampered with and is dropped.
    try {
      if (!RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(fingerprint) ||
          fingerprintOf(json['serverKey']! as String) != fingerprint) {
        return null;
      }
    } on FormatException {
      return null;
    }
    return ServerProfile(
      fingerprint: fingerprint,
      serverKey: json['serverKey']! as String,
      name: json['name'] is String
          ? json['name']! as String
          : serverIdOf(fingerprint),
      directUrl: json['directUrl'] as String?,
      relayUrl: json['relayUrl'] as String?,
      label: json['label'] as String?,
      client: json['client'] as String?,
      remember: json['remember'] == true,
      scopes: _names(json['scopes']) ?? const <String>[],
      reach: _names(json['reach']),
      packs: _names(json['packs']) ?? const <String>[],
    );
  }
}

/// Saved servers in [local]; each token in [local] when it should be
/// remembered, otherwise in [session] for this tab.
class ServerProfileStore {
  ServerProfileStore({required this.local, required this.session});

  final KeyValueStore local;
  final KeyValueStore session;

  static const String profilesKey = 'iris.servers';
  static const String _tokenPrefix = 'iris.token.';
  static String tokenKey(String serverId) => '$_tokenPrefix$serverId';

  List<ServerProfile> load() {
    final String? text = local.read(profilesKey);
    if (text == null) return const <ServerProfile>[];
    try {
      final Object? json = jsonDecode(text);
      if (json is! List<Object?>) return const <ServerProfile>[];
      return <ServerProfile>[
        for (final Object? entry in json)
          if (ServerProfile.fromJson(entry) case final ServerProfile profile)
            profile,
      ];
    } on FormatException {
      return const <ServerProfile>[];
    }
  }

  void save(List<ServerProfile> profiles) => local.write(
    profilesKey,
    jsonEncode(<Map<String, Object?>>[
      for (final ServerProfile profile in profiles) profile.toJson(),
    ]),
  );

  /// Another tab changed the saved servers.
  Stream<void> get changes =>
      local.changes.where((String? key) => key == null || key == profilesKey);

  /// Another tab changed a server's token (paired again, or forgot it).
  Stream<String?> get tokenChanges => local.changes.where(
    (String? key) => key == null || key.startsWith(_tokenPrefix),
  );

  ServerToken? token(ServerProfile profile) =>
      _read(session, profile) ?? _read(local, profile);

  static ServerToken? _read(KeyValueStore store, ServerProfile profile) {
    final String? text = store.read(tokenKey(profile.id));
    if (text == null) return null;
    try {
      return ServerToken.fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  void saveToken(ServerProfile profile, ServerToken token) {
    final (KeyValueStore keep, KeyValueStore other) = profile.remember
        ? (local, session)
        : (session, local);
    keep.write(tokenKey(profile.id), jsonEncode(token.toJson()));
    other.remove(tokenKey(profile.id));
  }

  /// Removes the token of [profile], or only the one named [tokenId].
  void forgetToken(ServerProfile profile, [String? tokenId]) {
    for (final KeyValueStore store in <KeyValueStore>[session, local]) {
      if (tokenId == null || _read(store, profile)?.tokenId == tokenId) {
        store.remove(tokenKey(profile.id));
      }
    }
  }
}
