import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'pack.dart';
import 'pack_files.dart';
import 'revisions.dart';

enum DraftResult {
  saved,

  /// The draft was saved elsewhere since [DraftCommit.base].
  changed,
  missing,

  /// There is no room. The store holds what it held before.
  full,
}

/// One save. A store applies all of it or none of it.
class DraftCommit {
  final String id, label, token;

  /// The token the stored draft must still have, or null to replace it whole.
  final String? base;
  final Pack pack;

  /// The files to write. A null removes one.
  final Map<String, Uint8List?> files;

  /// Null drops the stored history.
  final HistoryChange? history;
  const DraftCommit({
    required this.id,
    required this.label,
    required this.token,
    required this.base,
    required this.pack,
    required this.files,
    required this.history,
  });
}

/// The name of each draft by its id. Later drafts of the same pack get a number.
Map<String, String> draftNames(Map<String, String> labels) {
  final Map<String, int> drafts = <String, int>{};
  final Map<String, String> names = <String, String>{};
  for (final String id in labels.keys.toList()..sort()) {
    final String key = labels[id]!.split('  ·  ').first;
    final int count = drafts.update(key, (int count) => count + 1, ifAbsent: () => 1);
    names[id] = count == 1 ? key : '$key ($count)';
  }
  return names;
}

class StoredDraft {
  final Pack pack;
  final String token;
  final StoredHistory? history;
  const StoredDraft(this.pack, this.token, this.history);
}

abstract interface class DraftStore {
  /// The label of each draft by its id, oldest first.
  Future<Map<String, String>> list();
  Future<StoredDraft?> load(String id);

  /// Throws when the store fails for another reason than the given results.
  Future<DraftResult> commit(DraftCommit commit);

  /// Removes a draft with its history.
  Future<void> delete(String id);
}

class MemoryDrafts implements DraftStore {
  final LinkedHashMap<String, (String, StoredDraft)> _drafts =
      LinkedHashMap<String, (String, StoredDraft)>();

  @override
  Future<Map<String, String>> list() async => <String, String>{
    for (final MapEntry<String, (String, StoredDraft)> draft in _drafts.entries)
      draft.key: draft.value.$1,
  };

  @override
  Future<StoredDraft?> load(String id) async => _drafts[id]?.$2;

  @override
  Future<void> delete(String id) async => _drafts.remove(id);

  @override
  Future<DraftResult> commit(DraftCommit commit) async {
    final StoredDraft? old = _drafts[commit.id]?.$2;
    if (commit.base != null && old?.token != commit.base) {
      return old == null ? DraftResult.missing : DraftResult.changed;
    }
    final Map<int, Uint8List> records = <int, Uint8List>{
      if (commit.base != null) ...?old?.history?.records,
    };
    commit.history?.records.forEach((int id, Uint8List? bytes) {
      bytes == null ? records.remove(id) : records[id] = bytes;
    });
    final Pack pack = commit.base == null
        ? Pack(commit.pack.key, commit.files.cast<String, Uint8List>())
        : old!.pack.edit(commit.files, key: commit.pack.key);
    _drafts.remove(commit.id);
    _drafts[commit.id] = (
      commit.label,
      StoredDraft(
        pack,
        commit.token,
        commit.history == null
            ? null
            : StoredHistory(commit.history!.index, records),
      ),
    );
    return DraftResult.saved;
  }
}

/// Saves one draft again and again, each time only what changed since the
/// last save that the store confirmed.
class DraftWriter {
  final DraftStore _store;
  String id;
  String? _token;
  PackFiles? _files;
  Map<int, int> _records = const <int, int>{};
  DraftWriter(this._store) : id = newId();

  /// Continues a draft from storage. Its records are written again when
  /// [parents] does not say what they refer to.
  DraftWriter.opened(
    this._store,
    this.id,
    StoredDraft draft, [
    Map<int, int>? parents,
  ]) : _token = draft.token,
       _files = draft.pack.files,
       _records =
           parents ??
           <int, int>{
             for (final int id in draft.history?.records.keys ?? const <int>[])
               id: -1,
           };

  static final Random _random = Random.secure();
  // A browser clock counts whole milliseconds, which two windows can share.
  static String newId() =>
      'pack-${DateTime.now().microsecondsSinceEpoch}'
      '${_random.nextInt(1000).toString().padLeft(3, '0')}';

  static String _newToken() => List<String>.generate(
    4,
    (_) => _random.nextInt(0x10000).toRadixString(16).padLeft(4, '0'),
  ).join();

  /// Returns what the user has to know, or an empty text.
  Future<String> save(
    History history,
    RevisionJournal journal,
    String label,
  ) async {
    // The user can edit while the store works.
    final History steps = history.copy();
    final Pack pack = steps.current;
    String message = '';
    bool versions = true;
    while (true) {
      final String token = _newToken();
      final PackFiles? files = _files;
      final HistoryChange? change = versions
          ? journal.save(steps, token, _records)
          : null;
      final DraftResult result = await _store.commit(
        DraftCommit(
          id: id,
          label: label,
          token: token,
          base: _token,
          pack: pack,
          files: files == null
              ? pack.files
              : <String, Uint8List?>{
                  for (final String path in pack.files.difference(files))
                    path: pack.files[path],
                },
          history: change,
        ),
      );
      switch (result) {
        case DraftResult.saved:
          _token = token;
          _files = pack.files;
          _records = change?.parents ?? const <int, int>{};
          return message;
        case DraftResult.full:
          if (!versions) throw StateError('There is no room for this draft.');
          versions = false;
          message =
              'The draft was saved, but its history could not be stored.';
        case DraftResult.changed || DraftResult.missing:
          if (result == DraftResult.changed) {
            id = newId();
            message = 'Another window changed this draft. '
                'Your version was saved as a separate draft.';
          }
          _token = _files = null;
          _records = const <int, int>{};
      }
    }
  }
}
