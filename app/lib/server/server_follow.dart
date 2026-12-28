import 'dart:async';
import 'dart:typed_data';

import '../folder_sync.dart';
import '../iris_release.dart';
import '../pack_files.dart';
import '../problem.dart';
import '../zip.dart';
import 'error_copy.dart';
import 'pack_transfer.dart';
import 'pairing.dart';
import 'server_connection.dart';
import 'server_draft.dart';
import 'server_hub.dart';
import 'transport.dart';

/// The draft as it is open in Studio.
abstract interface class DraftSide {
  PackFiles get files;

  /// Whether a change of the files would pull the ground from under something
  /// the user is doing.
  bool get midway;

  /// Puts files of the server into the draft as one step that can be undone. A
  /// null deletes a file. False when the draft changed meanwhile.
  Future<bool> take(Map<String, Uint8List?> files);

  /// Stores [link] with the draft. False while the draft itself is not stored:
  /// a link must never be newer than its draft.
  Future<bool> keep(ServerLink link);

  /// Something on screen may say something else now.
  void changed();
}

/// One press of Apply, or one of an earlier session whose end is not known.
class ServerApply {
  ServerApply(this.change);

  PackChange change;

  /// How many contents the server has, before it starts.
  (int, int)? sent;
  ChangeState state = ChangeState.waiting;

  /// How it ended, when the server still knows it.
  ChangeStatus? status;

  /// Why it did not end well, in words.
  String problem = '';
  bool over = false;

  /// Whether the user has seen how it ended.
  bool seen = false;

  bool get done => over && problem.isEmpty;
}

/// Keeps a draft and the pack of its server together for as long as the draft
/// is open: takes in what only the server changed, says what both changed, and
/// applies. The connection comes and goes without anybody's help.
class ServerFollow {
  ServerFollow({
    required this.hub,
    required this.draft,
    required this.side,
    this.read = _unzip,
    this.rest = const Duration(milliseconds: 600),
  });

  final ServerHub hub;
  final ServerDraft draft;
  final DraftSide side;
  final ArchiveReader read;

  /// The wait after an edit, and before another try while the user is busy.
  final Duration rest;

  late final String id = serverIdOf(draft.server);
  ServerConnection? _connection;
  final List<StreamSubscription<Object?>> _listening =
      <StreamSubscription<Object?>>[];
  bool _open = true;

  /// Whether the manifest has to be read before anything is said.
  bool _stale = true;

  /// Counts the news of the pack, to notice one that came during a read.
  int _heard = 0;
  Timer? _next;
  bool _running = false, _again = false;
  Object? _kept;
  final Set<String> _wanted = <String>{};

  /// Why the server does not follow the pack: it is gone, or the pairing does
  /// not reach it.
  ErrorCopy? gone;

  /// Why the changes of the server did not come in.
  String problem = '';

  /// How many changed files came, and of how many.
  (int, int)? fetching;

  /// The last Apply.
  ServerApply? applied;

  static Future<Map<String, Uint8List>> _unzip(Uint8List bytes) async =>
      unzip(bytes);

  ServerPlan get plan => draft.plan;

  bool get online => _connection?.status.online ?? false;

  bool get applying => applied != null && !applied!.over;

  /// The version of Iris on the server, null until it has answered.
  String? get iris => switch (_connection?.status.hello?['iris']) {
    final String version => version,
    _ => null,
  };

  /// Another version may read the same files in another way.
  bool get sameVersion => iris == irisVersion;

  /// Whether Apply can be pressed.
  bool get ready =>
      online &&
      !applying &&
      gone == null &&
      !_stale &&
      draft.revision != null &&
      draft.knows(side.files) &&
      sameVersion &&
      hub.allows(id, 'apply') &&
      !plan.paused &&
      plan.incoming.isEmpty &&
      plan.conflicts.isEmpty &&
      plan.outgoing.isNotEmpty;

  void start() {
    hub.addListener(_meet);
    _meet();
    follow(Duration.zero);
  }

  /// Ends the work. What both sides agree on by now is stored with the draft.
  Future<void> stop() async {
    _open = false;
    _next?.cancel();
    hub.removeListener(_meet);
    _leave();
    _connection?.watch(null);
    await _keep();
  }

  void _leave() {
    for (final StreamSubscription<Object?> subscription in _listening) {
      unawaited(subscription.cancel());
    }
    _listening.clear();
  }

  /// The server may have been forgotten or paired again.
  void _meet() {
    if (!_open) return;
    final ServerConnection? now = hub.server(id) == null
        ? null
        : hub.connection(id);
    if (identical(now, _connection)) return;
    _leave();
    _connection = now;
    _stale = true;
    gone = null;
    if (now == null) return;
    _listening
      ..add(now.events.listen(_hear))
      ..add(
        now.packRefusals.listen(((String, ErrorCopy) refused) {
          if (refused.$1 != draft.pack) return;
          gone = refused.$2;
          side.changed();
        }),
      );
    now.watch(draft.pack);
    unawaited(now.connect());
  }

  void _hear(Map<String, Object?> event) {
    switch (event['type']) {
      case 'open':
        if (_connection?.pack == draft.pack) gone = null;
        if (event['revision'] != draft.revision || draft.revision == null) {
          _stale = true;
        }
      case 'pack' when event['pack'] == draft.pack:
        _heard++;
        if (!draft.hear(event)) _stale = true;
      case 'packs' when gone != null:
        // It may be back.
        _connection?.watch(draft.pack);
        return;
      default:
        return;
    }
    follow(Duration.zero);
  }

  /// Brings the draft and the server together again after [wait].
  void follow([Duration? wait]) {
    if (!_open) return;
    _next?.cancel();
    _next = Timer(wait ?? rest, () => unawaited(_run()));
  }

  Future<void> _run() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      await _exchange();
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        follow(Duration.zero);
      }
    }
  }

  /// Reads for as long as the server answers. After a break the next `open`
  /// event starts again, with everything that came before.
  PackTransfer get _reader => _transfer(() => _open && online);

  /// What goes to the server waits through a break.
  PackTransfer get _sender => _transfer(() => _open);

  PackTransfer _transfer(bool Function() wanted) =>
      PackTransfer(_connection!, read: read, wanted: wanted);

  Future<void> _exchange() async {
    await draft.look(side.files);
    if (!_open) return;
    if (online && gone == null) {
      try {
        if (_stale) await _readManifest(_reader);
        final PackChange? sent = draft.change;
        if (sent != null && !applying) {
          final ServerApply run = applied = ServerApply(sent);
          unawaited(_carry(run, () => _finish(run)));
        }
        await _takeIn();
        problem = '';
      } on Object catch (error) {
        if (!_open) return;
        // The connection says itself that it is lost.
        if (!_lost(error)) problem = problemText(error);
      }
      fetching = null;
    }
    if (!_open) return;
    draft.agree(plan.same);
    await _keep();
    if (_open) side.changed();
  }

  static bool _lost(Object error) =>
      error is NotWanted || error is NotConnected || error is TransportFailure;

  Future<void> _readManifest(PackTransfer transfer) async {
    final int heard = _heard;
    _stale = false;
    try {
      final PackManifest manifest = await transfer.manifest(draft.pack);
      if (!_open) return;
      draft.receive(manifest);
    } on Object {
      _stale = true;
      rethrow;
    }
    // The news may be newer than the manifest.
    if (heard == _heard) return;
    _stale = _again = true;
  }

  /// Puts what only the server changed into the draft.
  Future<void> _takeIn() async {
    if (plan.incoming.isEmpty) return;
    if (side.midway) return follow();
    if (!await _fetch(plan.incoming.keys)) return;
    if (!draft.knows(side.files) || side.midway) {
      _again = true;
      return;
    }
    final Map<String, String?> files = plan.incoming;
    if (files.isEmpty || draft.missing(files.keys).isNotEmpty) {
      _again = files.isNotEmpty;
      return;
    }
    final bool taken = await side.take(<String, Uint8List?>{
      for (final String path in files.keys) path: draft.there(path),
    });
    if (!_open) return;
    taken ? await draft.look(side.files) : _again = true;
  }

  /// Reads the contents that the server has at [paths]. False when it has other
  /// ones by now.
  Future<bool> _fetch(Iterable<String> paths) async {
    final Map<String, ({String sha, int bytes})> missing = draft.missing(paths);
    if (missing.isEmpty) return true;
    final bool whole = await _reader.contents(
      draft.pack,
      missing,
      draft.held,
      progress: (int done, int of) {
        fetching = (done, of);
        side.changed();
      },
    );
    if (!whole) _stale = _again = true;
    return whole && _open;
  }

  /// Reads the content that the server has at [path], to be compared.
  void need(String path) {
    if (!online ||
        draft.missing(<String>[path]).isEmpty ||
        !_wanted.add(path)) {
      return;
    }
    unawaited(() async {
      try {
        await _fetch(<String>[path]);
      } on Object catch (error) {
        if (_open && !_lost(error)) problem = problemText(error);
      } finally {
        _wanted.remove(path);
        fetching = null;
      }
      if (_open) side.changed();
    }());
  }

  /// Takes the server's version of [conflicts] whose path is in [chosen], and
  /// keeps Studio's version of the others. False when either side changed since
  /// [revision] was on screen.
  Future<bool> settle(
    List<FolderConflict> conflicts,
    Set<String> chosen,
    String? revision,
  ) async {
    final PackFiles files = side.files;
    bool same() =>
        _open &&
        draft.revision == revision &&
        identical(files, side.files) &&
        draft.knows(files);
    if (!same()) return false;
    final List<FolderConflict> theirs = conflicts
        .where((FolderConflict file) => chosen.contains(file.path))
        .toList();
    if (theirs.isNotEmpty) {
      if (!await _fetch(<String>[
        for (final FolderConflict file in theirs) ?file.theirs,
      ])) {
        return false;
      }
      fetching = null;
      if (!same()) return false;
      final bool taken = await side.take(<String, Uint8List?>{
        for (final FolderConflict file in theirs) ...<String, Uint8List?>{
          ?file.mine: null,
          if (file.theirs case final String path) path: draft.there(path),
        },
      });
      if (!taken || draft.revision != revision) return false;
    }
    draft.agree(<String>[
      for (final FolderConflict file in conflicts) ...file.paths,
    ]);
    follow(Duration.zero);
    return true;
  }

  Future<void> _keep() async {
    final Object linked = draft.linked;
    if (linked != _kept && await side.keep(draft.link)) _kept = linked;
  }

  /// Sends what the draft has and the server lacks.
  Future<void> apply() async {
    if (!ready) return;
    final PackChange change = draft.prepare();
    final Map<String, Uint8List> contents = <String, Uint8List>{
      for (final String hash in change.files.values.nonNulls)
        hash: draft.held[hash]!,
    };
    final ServerApply run = applied = ServerApply(change);
    draft.change = change;
    side.changed();
    await _keep();
    await _carry(run, () => _send(run, contents));
  }

  Future<void> _carry(ServerApply run, Future<void> Function() work) async {
    try {
      await work();
    } on NotWanted {
      return;
    } on NotConnected catch (error) {
      // Whether it was applied shows once the server is paired again.
      run
        ..over = true
        ..problem = error.status.message ?? 'Connection closed.';
      side.changed();
      return;
    } on Object catch (error) {
      if (!_open) return;
      run.problem = problemText(error);
    }
    if (!_open) return;
    run.over = true;
    draft.change = null;
    follow(Duration.zero);
    side.changed();
  }

  Future<void> _send(ServerApply run, Map<String, Uint8List> contents) async {
    final PackTransfer sender = _sender;
    for (bool again = false; ; again = true) {
      await sender.upload(
        contents.keys.toSet(),
        (String hash) => contents[hash]!,
        progress: (int done, int of) {
          run.sent = (done, of);
          side.changed();
        },
      );
      run.sent = null;
      await sender.apply(run.change);
      await _finish(run);
      final ChangeStatus? status = run.status;
      if (again || status == null || status.named('missing').isEmpty) return;
      // The server dropped its uploads before it could use them.
      final PackChange old = run.change;
      draft.change = run.change = PackChange(
        pack: old.pack,
        revision: old.revision,
        expected: old.expected,
        files: old.files,
      );
      run.problem = '';
    }
  }

  Future<void> _finish(ServerApply run) async {
    final PackChange change = run.change;
    final ChangeStatus? status = run.status = await _sender.follow(
      change,
      state: (ChangeState state) {
        run.state = state;
        side.changed();
      },
    );
    if (!_open) return;
    if (status == null) {
      // The server has restarted since. The pack itself tells.
      await _readManifest(_sender);
      if (draft.revision == change.expected) return;
      run.problem = draft.revision == change.revision
          ? 'Nothing was written. Apply again.'
          : serverCopy('conflict').text;
    } else if (status.state == ChangeState.done) {
      if (!draft.applied(change, status.revision)) _stale = true;
    } else {
      run.problem = status.problem!.text;
      if (status.problem!.code == 'conflict') _stale = true;
    }
  }
}
