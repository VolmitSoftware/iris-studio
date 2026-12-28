import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'folder_link.dart';
import 'pack.dart';
import 'pack_files.dart';
import 'revisions.dart';
import 'turn.dart';

String contentHash(Uint8List bytes) => sha256.convert(bytes).toString();

/// Whether [path] can be part of a pack in a folder. The hidden folders belong to Git and editors.
bool inFolder(String path) =>
    !path.startsWith('.') && !path.contains('/.') && !path.endsWith('.code-workspace') && !path.endsWith('~');

/// One file that the draft and the folder changed in different ways. Its names differ when one
/// side changed their case.
class FolderConflict {
  /// Null on the side that deleted the file.
  final String? mine, theirs;
  const FolderConflict(this.mine, this.theirs);
  String get path => mine ?? theirs!;
  Set<String> get paths => <String>{?mine, ?theirs};
}

/// What has to happen so that the draft and its folder have the same files.
class FolderPlan {
  /// The changes that only the folder or only the draft has. A null deletes a file.
  final Map<String, Uint8List?> incoming, outgoing;
  final List<FolderConflict> conflicts;

  /// The files that changed on both sides in the same way.
  final List<String> same;

  /// The files of the draft that wait until the folder can be read.
  final List<String> waiting;

  /// Without its dimension a folder is not the pack. It may be moving or in the middle of a checkout.
  final bool paused;
  const FolderPlan._(this.incoming, this.outgoing, this.conflicts, this.same, this.waiting, {this.paused = false});
  static const FolderPlan none = FolderPlan._(
    <String, Uint8List?>{}, <String, Uint8List?>{}, <FolderConflict>[], <String>[], <String>[],
    paused: true,
  );

  /// [base] is what [local] and the other place, [disk], had in common last.
  factory FolderPlan.between(
    RevisionJournal journal,
    Pack base,
    Pack local,
    Pack disk, [
    Iterable<String> unread = const <String>[],
  ]) {
    final Set<String> apart = journal.changed(local, disk).toSet();
    final List<String> fresh = journal.changed(base, disk).where(apart.contains).toList();
    Set<String> names(Iterable<String> paths) => <String>{for (final String path in paths) path.toLowerCase()};
    final Set<String> stuck = names(unread);
    final Set<String> mine = names(journal.changed(base, local).where(inFolder));
    final Set<String> theirs = names(fresh);
    final Map<String, (String?, String?)> both = <String, (String?, String?)>{};
    void note(PackFiles files, {required bool draft}) {
      for (final String path in files.keys) {
        final String name = path.toLowerCase();
        if (both[name] case final (String?, String?) known) both[name] = draft ? (path, known.$2) : (known.$1, path);
      }
    }

    for (final String path in fresh) {
      final String name = path.toLowerCase();
      if (mine.contains(name) && !stuck.contains(name)) both[name] = (null, null);
    }
    if (both.isNotEmpty) {
      note(local.files, draft: true);
      note(disk.files, draft: false);
    }
    final List<String> own = <String>[
      for (final String path in journal.changed(disk, local))
        if (inFolder(path) && !theirs.contains(path.toLowerCase())) path,
    ];
    return FolderPlan._(
      <String, Uint8List?>{
        for (final String path in fresh)
          if (!mine.contains(path.toLowerCase()) && !stuck.contains(path.toLowerCase())) path: disk.files[path],
      },
      <String, Uint8List?>{
        for (final String path in own)
          if (!stuck.contains(path.toLowerCase())) path: local.files[path],
      },
      <FolderConflict>[for (final (String?, String?) file in both.values) FolderConflict(file.$1, file.$2)],
      <String>[
        for (final String path in journal.changed(base, disk))
          if (!theirs.contains(path.toLowerCase())) path,
      ],
      <String>[
        for (final String path in own)
          if (stuck.contains(path.toLowerCase())) path,
      ],
    );
  }
}

/// Keeps track of what a draft and its folder had in common last.
class FolderSync {
  final LinkedFolder folder;

  /// [_base] is the common state, [_disk] what the folder holds as far as it was read.
  PackFiles _base, _disk;
  Map<String, String> unread = const <String, String>{}, _failed = const <String, String>{};
  bool missing = false;

  /// How many news there were, to notice one that came while something was decided.
  int heard = 0;
  FolderSync(this.folder, {required this._base, required this._disk});

  /// Links [local] to a folder for the first time.
  static Future<FolderSync> first(LinkedFolder folder, PackFiles local, PackFiles disk) async {
    final PackFiles base = await commonFiles(local, disk);
    folder.agree(base.keys);
    return FolderSync(folder, base: base, disk: disk.change(base));
  }

  FolderSync.again(ReopenedFolder last) : this(last.folder, base: last.agreed, disk: last.agreed);

  Uint8List? onDisk(String path) => _disk[path];
  bool get empty => _disk.isEmpty;

  void receive(FolderNews news) {
    heard++;
    _disk = _disk.change(news.files);
    unread = news.unread;
    missing = news.missing;
  }

  FolderPlan plan(RevisionJournal journal, Pack local) {
    final String main = local.dimension;
    if (missing || _base.containsKey(main) && !_disk.containsKey(main)) return FolderPlan.none;
    return FolderPlan.between(journal, Pack(local.key, _base), local, Pack(local.key, _disk), unread.keys);
  }

  /// The files of [plan] that could not be written last time, with the reason.
  Map<String, String> unsaved(FolderPlan plan) => <String, String>{
    for (final MapEntry<String, String> file in _failed.entries)
      if (plan.outgoing.containsKey(file.key)) file.key: file.value,
  };

  /// The edits that bring the folder's version of [conflicts] into the draft.
  Map<String, Uint8List?> taken(Iterable<FolderConflict> conflicts) => <String, Uint8List?>{
    for (final FolderConflict file in conflicts) ...<String, Uint8List?>{
      ?file.mine: null,
      if (file.theirs case final String theirs) theirs: _disk[theirs],
    },
  };

  /// What the folder holds at [paths] was taken in or refused. Names that differ only in case count as one.
  void agree(Iterable<String> paths) {
    final Set<String> names = <String>{for (final String path in paths) path.toLowerCase()};
    if (names.isEmpty) return;
    bool named(String path) => names.contains(path.toLowerCase());
    final Map<String, Uint8List?> changes = <String, Uint8List?>{
      for (final String path in _base.keys.where(named)) path: null,
      for (final String path in _disk.keys.where(named)) path: _disk[path],
    };
    _base = _base.change(changes);
    folder.agree(changes.keys);
  }

  Future<void> write(Map<String, Uint8List?> files) async {
    final FolderWrite result = await folder.write(files);
    _failed = result.failed;
    final Map<String, Uint8List?> done = <String, Uint8List?>{
      for (final MapEntry<String, Uint8List?> file in files.entries)
        if (!_failed.containsKey(file.key) && !result.stale.contains(file.key)) file.key: file.value,
    };
    _disk = _disk.change(done);
    _base = _base.change(done);
  }
}

/// The pack whose [files] are in the folder at [path]. Its main dimension is the one that is
/// called like the folder, or the first.
Pack packIn(PackFiles files, String path) {
  final String folder = path.split(RegExp(r'[/\\]')).lastWhere((String part) => part.isNotEmpty, orElse: () => '');
  final List<String> dimensions = <String>[
    for (final String file in files.keys)
      if (RegExp(r'^dimensions/([a-z0-9_-]{1,64})\.json$').firstMatch(file)?[1] case final String key) key,
  ]..sort();
  if (dimensions.isEmpty) throw const FormatException('Choose a pack folder with dimensions/<key>.json');
  return Pack(dimensions.contains(folder) ? folder : dimensions.first, files);
}

/// The files with the same content on both sides, with the bytes of [local].
Future<PackFiles> commonFiles(PackFiles local, PackFiles disk) async {
  if (identical(local, disk)) return local;
  final Map<String, Uint8List> common = <String, Uint8List>{};
  final Stopwatch turn = Stopwatch()..start();
  for (final MapEntry<String, Uint8List> file in local.entries) {
    if (disk[file.key] case final Uint8List other when sameBytes(other, file.value)) common[file.key] = file.value;
    if (turn.elapsedMilliseconds < 8) continue;
    await nextTurn();
    turn.reset();
  }
  return PackFiles(common);
}

bool sameBytes(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The hashes that a draft and its folder had in common. [last] is from the last session. A write
/// that a crash cut short left what [writing] says in the folder, which counts when the draft is
/// not older. A null stands for a deleted file.
Map<String, String> agreedHashes({
  required Map<String, String> mine,
  required Map<String, String> last,
  required Map<String, String?> writing,
  required Map<String, String?> disk,
}) {
  final Map<String, String> agreed = Map<String, String>.of(last);
  writing.forEach((String path, String? hash) {
    if (disk[path] != hash || mine[path] == last[path]) return;
    hash == null ? agreed.remove(path) : agreed[path] = hash;
  });
  return agreed;
}

/// The files that [agreed] stands for. Only a hash is left of those that [local] has no more.
PackFiles agreedFiles(PackFiles local, Map<String, String> mine, Map<String, String> agreed) => PackFiles(
  <String, Uint8List>{
    for (final MapEntry<String, String> file in agreed.entries)
      file.key: mine[file.key] == file.value ? local[file.key]! : utf8.encode(file.value),
  },
);
