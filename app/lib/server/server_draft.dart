import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../folder_sync.dart';
import '../pack.dart';
import '../pack_files.dart';
import '../pack_paths.dart' show isResource;
import '../revisions.dart';
import '../turn.dart';
import 'pack_transfer.dart';

/// What a draft and the pack of a server had in common last, as it is stored
/// with the draft.
class ServerLink {
  const ServerLink({
    required this.server,
    required this.pack,
    required this.base,
    this.change,
  });

  /// The fingerprint of the server.
  final String server;
  final String pack;

  /// The hash of each file.
  final Map<String, String> base;

  /// What was sent to the server and is not known to be over.
  final PackChange? change;

  String encode() => jsonEncode(<String, Object?>{
    'server': server,
    'pack': pack,
    'revision': packRevision(base),
    'base': base,
    'change': ?change?.toJson(),
  });

  /// Null for a text that is missing or damaged.
  static ServerLink? read(String? text) {
    if (text == null) return null;
    try {
      if (jsonDecode(text)
          case {
                'server': final String server,
                'pack': final String pack,
                'revision': final String revision,
                'base': final Map<String, Object?> files,
              } &&
              final Map<String, Object?> link) {
        final Map<String, String> base = files.cast<String, String>();
        if (packRevision(base) != revision) return null;
        return ServerLink(
          server: server,
          pack: pack,
          base: base,
          change: PackChange.read(link['change']),
        );
      }
    } on Object {
      return null;
    }
    return null;
  }
}

/// What has to happen so that a draft and the pack of its server have the same
/// files. A null deletes a file, a text is the hash of its content.
class ServerPlan {
  const ServerPlan({
    this.incoming = const <String, String?>{},
    this.outgoing = const <String, String?>{},
    this.conflicts = const <FolderConflict>[],
    this.same = const <String>[],
    this.paused = false,
  });

  final Map<String, String?> incoming, outgoing;
  final List<FolderConflict> conflicts;

  /// The files that changed on both sides in the same way.
  final List<String> same;

  /// Without its dimension the server does not have the pack.
  final bool paused;
}

/// Compares a draft with the pack of its server by the hashes of the files. A
/// content that Studio does not hold is read only once somebody needs it.
class ServerDraft {
  ServerDraft(ServerLink link, {Map<String, Uint8List>? held})
    : held = held ?? <String, Uint8List>{},
      server = link.server,
      pack = link.pack,
      _base = PackFiles(const <String, Uint8List>{}),
      _there = PackFiles(const <String, Uint8List>{}),
      _local = PackFiles(const <String, Uint8List>{}),
      _seen = PackFiles(const <String, Uint8List>{}),
      _change = link.change {
    _base = _marked(link.base);
  }

  final String server, pack;

  /// The contents that were seen in this session, by their hash.
  final Map<String, Uint8List> held;
  final Expando<String> _hashes = Expando<String>();
  final Map<String, Uint8List> _marks = <String, Uint8List>{};
  final RevisionJournal _journal = RevisionJournal();

  /// The common state, the pack on the server and the draft. In place of its
  /// content each file has a mark of its hash.
  PackFiles _base, _there, _local;

  /// The files of the draft that [_local] stands for.
  PackFiles _seen;
  final Map<String, int> _sizes = <String, int>{};
  String? _revision;
  PackChange? _change;
  ServerPlan? _plan;
  (Object, Object, bool)? _edited;

  /// The state of the pack on the server, null until it was read.
  String? get revision => _revision;

  /// What was sent to the server and is not known to be over.
  PackChange? get change => _change;
  set change(PackChange? change) {
    _change = change;
    _settleOwn();
  }

  /// Another object once [link] says something else.
  Object get linked => (_base, _change);

  ServerLink get link => ServerLink(
    server: server,
    pack: pack,
    base: _hashesOf(_base),
    change: _change,
  );

  Uint8List _mark(String hash) => _marks[hash] ??= utf8.encode(hash);

  PackFiles _marked(Map<String, String> hashes) =>
      PackFiles(<String, Uint8List>{
        for (final MapEntry<String, String> file in hashes.entries)
          file.key: _mark(file.value),
      });

  static String? _hash(Uint8List? mark) =>
      mark == null ? null : utf8.decode(mark);

  static Map<String, String> _hashesOf(PackFiles marks) => <String, String>{
    for (final MapEntry<String, Uint8List> file in marks.entries)
      file.key: utf8.decode(file.value),
  };

  String _hashOf(Uint8List bytes) {
    final String hash = _hashes[bytes] ??= sha256.convert(bytes).toString();
    held[hash] = bytes;
    return hash;
  }

  /// Whether the [plan] is about [files].
  bool knows(PackFiles files) => identical(files, _seen);

  /// Learns the files of the draft. Only new contents take time.
  Future<void> look(PackFiles files) async {
    if (knows(files)) return;
    held.forEach((String hash, Uint8List bytes) => _hashes[bytes] = hash);
    final Map<String, Uint8List?> changes = <String, Uint8List?>{};
    final Stopwatch turn = Stopwatch()..start();
    for (final String path in files.difference(_seen)) {
      final Uint8List? bytes = files[path];
      changes[path] = bytes == null ? null : _mark(_hashOf(bytes));
      if (turn.elapsedMilliseconds < 8) continue;
      await nextTurn();
      turn.reset();
    }
    _local = _local.change(changes);
    _seen = files;
    _plan = null;
    _tidy();
  }

  /// Lets go of contents that neither side has any more.
  void _tidy() {
    if (held.length <= 512 + 2 * (_local.length + _there.length)) return;
    final Set<String> used = <String>{
      for (final PackFiles files in <PackFiles>[_local, _there, _base])
        for (final Uint8List mark in files.values) utf8.decode(mark),
      ...?_change?.files.values.nonNulls,
    };
    held.removeWhere((String hash, Uint8List _) => !used.contains(hash));
    _marks.removeWhere((String hash, Uint8List _) => !used.contains(hash));
  }

  /// The pack on the server as it is now.
  void receive(PackManifest manifest) {
    final Map<String, Uint8List?> changes = <String, Uint8List?>{
      for (final String path in _there.keys)
        if (!manifest.files.containsKey(path)) path: null,
    };
    _sizes.clear();
    manifest.files.forEach((String path, ({String sha, int bytes}) file) {
      changes[path] = _mark(file.sha);
      _sizes[path] = file.bytes;
    });
    _moveTo(manifest.revision, changes);
  }

  /// Takes in what a `pack` event says. False when the manifest has to be read:
  /// the event does not name the files, or something was missed before it.
  bool hear(Map<String, Object?> event) {
    final Object? revision = event['revision'];
    if (revision == _revision) return true;
    final Object? files = event['files'];
    if (revision is! String ||
        _revision == null ||
        event['from'] != _revision ||
        files is! Map<String, Object?>) {
      return false;
    }
    final Map<String, Uint8List?> changes = <String, Uint8List?>{};
    final Map<String, int> sizes = <String, int>{};
    for (final MapEntry<String, Object?> file in files.entries) {
      switch (file.value) {
        case null:
          changes[file.key] = null;
        case [final String hash, final int bytes]:
          changes[file.key] = _mark(hash);
          sizes[file.key] = bytes;
        default:
          return false;
      }
    }
    if (packRevision(_hashesOf(_there.change(changes))) != revision) {
      return false;
    }
    _sizes.addAll(sizes);
    _moveTo(revision, changes);
    return true;
  }

  void _moveTo(String revision, Map<String, Uint8List?> changes) {
    _there = _there.change(changes);
    _revision = revision;
    _plan = null;
    _settleOwn();
  }

  /// What the server has of the open change is not news.
  void _settleOwn() {
    final PackChange? sent = _change;
    if (sent == null || _revision == null) return;
    agree(<String>[
      for (final MapEntry<String, String?> file in sent.files.entries)
        if (_hash(_there[file.key]) == file.value) file.key,
    ]);
  }

  ServerPlan get plan => _plan ??= _compare();

  ServerPlan _compare() {
    if (_revision == null || _seen.isEmpty) return const ServerPlan();
    final String main = 'dimensions/$pack.json';
    if (_base.containsKey(main) && !_there.containsKey(main)) {
      return const ServerPlan(paused: true);
    }
    final FolderPlan plan = FolderPlan.between(
      _journal,
      Pack(pack, _base),
      Pack(pack, _local),
      Pack(pack, _there),
    );
    Map<String, String?> hashes(Map<String, Uint8List?> files) =>
        <String, String?>{
          for (final MapEntry<String, Uint8List?> file in files.entries)
            file.key: _hash(file.value),
        };
    return ServerPlan(
      incoming: hashes(plan.incoming),
      // A folder on this computer can hold more than Iris reads.
      outgoing: hashes(plan.outgoing)
        ..removeWhere(
          (String path, String? _) =>
              !isResource(path) && !_there.containsKey(path),
        ),
      conflicts: plan.conflicts,
      same: plan.same,
    );
  }

  /// Whether the draft has something that was not on the server when both were
  /// compared last.
  bool get edited {
    final (Object, Object, bool)? known = _edited;
    if (known != null &&
        identical(known.$1, _base) &&
        identical(known.$2, _local)) {
      return known.$3;
    }
    final bool found =
        _seen.isNotEmpty &&
        _base
            .difference(_local)
            .any(
              (String path) =>
                  (isResource(path) || _base.containsKey(path)) &&
                  _hash(_base[path]) != _hash(_local[path]),
            );
    _edited = (_base, _local, found);
    return found;
  }

  /// What the server has at [paths] was taken in or refused. Names that differ
  /// only in case count as one.
  void agree(Iterable<String> paths) {
    final Set<String> names = <String>{
      for (final String path in paths) path.toLowerCase(),
    };
    if (names.isEmpty) return;
    bool named(String path) => names.contains(path.toLowerCase());
    _base = _base.change(<String, Uint8List?>{
      for (final String path in _base.keys.where(named)) path: null,
      for (final String path in _there.keys.where(named)) path: _there[path],
    });
    _plan = null;
  }

  /// The content of [path] on the server, null when there is none or when it
  /// has to be read first.
  Uint8List? there(String path) => held[_hash(_there[path])];

  /// Whether the server has a file at [path].
  bool has(String path) => _there.containsKey(path);

  /// The files at [paths] whose content on the server has to be read first.
  Map<String, ({String sha, int bytes})> missing(Iterable<String> paths) =>
      <String, ({String sha, int bytes})>{
        for (final String path in paths)
          if (_hash(_there[path]) case final String hash
              when !held.containsKey(hash))
            path: (sha: hash, bytes: _sizes[path] ?? 0),
      };

  /// The change that brings everything of the draft that the server lacks.
  PackChange prepare() {
    final Map<String, String?> files = plan.outgoing;
    final Map<String, String> next = _hashesOf(_there);
    files.forEach((String path, String? hash) {
      hash == null ? next.remove(path) : next[path] = hash;
    });
    return PackChange(
      pack: pack,
      revision: _revision!,
      expected: packRevision(next),
      files: files,
    );
  }

  /// The server has applied [change] and is at [revision] now. False when its
  /// manifest has to be read.
  bool applied(PackChange change, String? revision) {
    if (revision == _revision) return true;
    if (_revision != change.revision || revision != change.expected) {
      return false;
    }
    _moveTo(revision!, <String, Uint8List?>{
      for (final MapEntry<String, String?> file in change.files.entries)
        file.key: file.value == null ? null : _mark(file.value!),
    });
    for (final MapEntry<String, String?> file in change.files.entries) {
      if (held[file.value] case final Uint8List bytes) {
        _sizes[file.key] = bytes.length;
      }
    }
    return true;
  }
}
