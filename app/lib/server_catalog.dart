import 'dart:async';

import 'direct.dart';
import 'iris_data.dart';

/// Reads the ids of the connected server in the background. The app has ids of
/// its own, so a read that fails changes nothing and is not reported.
class ServerCatalog {
  final void Function(LiveCatalog? catalog) _use;
  DirectSession? _session;
  Timer? _end;
  String? _digest;
  // Reads are numbered. An answer counts unless a later one came first.
  int _asked = 0, _answered = 0;
  ServerCatalog(this._use);

  // A browser timer cannot wait longer than 24 days.
  static const Duration _longest = Duration(days: 1);

  /// The link of the open project, or null once there is none.
  void follow(DirectSession? session) {
    if (identical(session, _session)) return;
    _end?.cancel();
    _session = session;
    _drop();
    if (session == null) return;
    _watch(session);
    unawaited(refresh());
  }

  void _drop() {
    _answered = _asked;
    if (_digest == null) return;
    _digest = null;
    _use(null);
  }

  void _watch(DirectSession session) {
    final Duration left = session.expires.difference(DateTime.now());
    if (left <= Duration.zero) {
      follow(null);
    } else {
      _end = Timer(left < _longest ? left : _longest, () => _watch(session));
    }
  }

  Future<void> refresh() async {
    final DirectSession? session = _session;
    if (session == null) return;
    final int read = ++_asked;
    try {
      final LiveCatalog catalog = await session.catalog();
      if (read <= _answered) return;
      _answered = read;
      if (catalog.digest == _digest) return;
      _digest = catalog.digest;
      _use(catalog);
    } on LinkExpired {
      if (read > _answered) _drop();
    } on FormatException {
      return;
    }
  }
}
