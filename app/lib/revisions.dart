import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'file_record.dart';
import 'pack.dart';
import 'pack_commit.dart';

/// The versions of a draft as storage holds them. [index] lists them. Each
/// record holds what differs from another version, on a path that ends at the
/// current files.
class StoredHistory {
  final String index;
  final Map<int, Uint8List> records;
  const StoredHistory(this.index, this.records);
}

/// What has to change in storage. A null record is removed.
class HistoryChange {
  final String index;
  final Map<int, Uint8List?> records;

  /// The version each stored record refers to after the change.
  final Map<int, int> parents;
  const HistoryChange(this.index, this.records, this.parents);
}

/// Names, times and comparisons of the versions of one draft.
class RevisionJournal {
  final Map<Pack, String> named = <Pack, String>{};
  final Expando<String> _dates = Expando<String>();
  final Expando<int> _ids = Expando<int>();
  final Expando<Expando<List<String>>> _changes =
      Expando<Expando<List<String>>>();
  int _next = 1;
  final Map<Pack, PackCommit> _commits = <Pack, PackCommit>{};
  final Expando<Pack> _bases = Expando<Pack>();

  /// The commit of an official pack that [version] continues, or null.
  PackCommit? commitOf(Pack version) => _commits[_bases[version]];

  /// The files of that commit.
  Pack? baseOf(Pack version) => _bases[version];

  /// [version] continues [commit], which has the files of [base].
  void start(Pack version, Pack base, PackCommit commit) {
    _commits[base] = commit;
    _bases[version] = base;
  }

  /// New versions continue the same commit as the one before them.
  void trace(History history) {
    for (int i = 1; i < history.versions.length; i++) {
      _bases[history.versions[i]] ??= _bases[history.versions[i - 1]];
    }
  }

  /// What the records that [restore] has read refer to.
  Map<int, int> parents = const <int, int>{};

  String date(Pack version) =>
      _dates[version] ??= DateTime.now().toUtc().toIso8601String();
  String timestamp(Pack version) =>
      DateTime.parse(date(version)).toLocal().toString().substring(0, 19);
  int _id(Pack version) => _ids[version] ??= _next++;

  /// Gives the packs that stand for earlier versions their ids and dates. Named versions and
  /// commits keep their files, so they need records of their own.
  void carry(Map<Pack, Pack> moved) {
    moved.forEach((Pack from, Pack to) {
      _ids[to] = _id(from);
      _dates[to] = date(from);
      _bases[to] = _bases[from];
    });
    if (moved.isEmpty) return;
    for (final Pack version in <Pack>{...named.keys, ..._commits.keys}) {
      _ids[version] = _next++;
    }
  }

  /// The paths with different contents, in order.
  List<String> changed(Pack from, Pack to) {
    if (identical(from, to)) return const <String>[];
    final Expando<List<String>> cached =
        _changes[from] ??= Expando<List<String>>();
    return cached[to] ??= <String>[
      for (final String path in from.files.difference(to.files))
        if (!_same(from.files[path], to.files[path])) path,
    ]..sort();
  }

  static bool _same(Uint8List? a, Uint8List? b) {
    if (a == null || b == null || a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// [stored] names the version that each record in storage refers to. An
  /// edit or an undo moves one version away from the current files, so only
  /// that version needs a new record.
  HistoryChange save(
    History history,
    String token, [
    Map<int, int> stored = const <int, int>{},
  ]) {
    final List<Pack> versions = history.versions;
    final int head = _id(history.current);
    final Map<int, Pack> packs = <int, Pack>{head: history.current};
    final Map<int, int> parents = <int, int>{};
    void place(Pack version, int parent) {
      final int id = _id(version);
      if (packs.containsKey(id)) return;
      packs[id] = version;
      parents[id] = parent;
    }

    for (int i = history.index - 1; i >= 0; i--) {
      place(versions[i], _id(versions[i + 1]));
    }
    for (int i = history.index + 1; i < versions.length; i++) {
      place(versions[i], _id(versions[i - 1]));
    }
    trace(history);
    final Map<Pack, Pack> bases = <Pack, Pack>{
      for (final Pack version in <Pack>{...versions, ...named.keys}) version: ?baseOf(version),
    };
    final Set<Pack> commits = bases.values.toSet();
    final Set<int> listed = packs.keys.toSet();
    for (final Pack version in <Pack>{...named.keys, ...commits}) {
      final int? known = stored[_id(version)];
      place(version, known != null && listed.contains(known) ? known : head);
    }
    return HistoryChange(
      jsonEncode(<String, dynamic>{
        'token': token,
        'versions': versions.map(_id).toList(),
        'index': history.index,
        'dropped': history.dropped,
        'time': date(history.current),
        // A browser sorts the keys of an object that look like numbers.
        'names': <List<Object>>[
          for (final MapEntry<Pack, String> name in named.entries)
            <Object>[_id(name.key), name.value],
        ],
        if (commits.isNotEmpty) ...<String, dynamic>{
          'commits': <List<Object>>[
            for (final Pack base in commits)
              if (_commits[base] case final PackCommit commit) <Object>[_id(base), commit.pack.name, commit.sha],
          ],
          'bases': <List<int>>[
            for (final MapEntry<Pack, Pack> base in bases.entries) <int>[_id(base.key), _id(base.value)],
          ],
        },
      }),
      <int, Uint8List?>{
        for (final int id in stored.keys)
          if (!parents.containsKey(id)) id: null,
        for (final MapEntry<int, int> entry in parents.entries)
          if (stored[entry.key] != entry.value)
            entry.key: _record(packs[entry.key]!, packs[entry.value]!, entry.value),
      },
      parents,
    );
  }

  Uint8List _record(Pack version, Pack parent, int id) => FileRecord(
    <String, dynamic>{'parent': id, 'key': version.key, 'time': date(version)},
    <String, Uint8List?>{
      for (final String path in version.files.difference(parent.files))
        path: version.files[path],
    },
  ).encode();

  /// Throws when the records are damaged or belong to other files than the
  /// ones [token] stands for. The journal is unchanged then.
  History restore(Pack source, String token, StoredHistory? saved) {
    if (saved == null) {
      date(source);
      return History(source);
    }
    const FormatException mismatch = FormatException(
      'Saved revisions do not match this draft.',
    );
    final Object? doc = jsonDecode(saved.index);
    if (doc is! Json || doc['token'] != token) throw mismatch;
    final List<int> ids = List<int>.from(doc['versions'] as List<dynamic>);
    final int index = doc['index'] as int;
    if (index < 0 || index >= ids.length) throw mismatch;
    final Map<int, Pack> packs = <int, Pack>{ids[index]: source};
    final Map<int, String> dates = <int, String>{
      ids[index]: DateTime.parse(doc['time'] as String).toIso8601String(),
    };
    final Map<int, int> parents = <int, int>{};
    Pack version(int id) {
      if (packs[id] case final Pack known) return known;
      final Uint8List? bytes = saved.records[id];
      // A record that leads back to itself never reaches the current files.
      if (bytes == null || parents.containsKey(id)) throw mismatch;
      final FileRecord record = FileRecord.decode(bytes);
      final int parent = parents[id] = record.head['parent'] as int;
      final Pack pack = version(parent).edit(
        record.files,
        key: record.head['key'] as String,
      );
      if (!pack.files.containsKey(pack.dimension)) throw mismatch;
      dates[id] = DateTime.parse(record.head['time'] as String).toIso8601String();
      return packs[id] = pack;
    }

    // Start next to the current files, where each step has its parent ready.
    for (int i = index - 1; i >= 0; i--) {
      version(ids[i]);
    }
    for (int i = index + 1; i < ids.length; i++) {
      version(ids[i]);
    }
    final Map<Pack, String> names = <Pack, String>{
      for (final dynamic name in doc['names'] as List<dynamic>)
        version((name as List<dynamic>)[0] as int): name[1] as String,
    };
    final Map<int, PackCommit> commits = <int, PackCommit>{
      for (final dynamic commit in doc['commits'] as List<dynamic>? ?? const <dynamic>[])
        (commit as List<dynamic>)[0] as int: PackCommit(OfficialPack.values.byName(commit[1] as String), commit[2] as String),
    };
    commits.keys.forEach(version);
    final History history = History.of(
      ids.map(version).toList(),
      index,
      dropped: doc['dropped'] as int,
    );
    packs.forEach((int id, Pack pack) {
      _ids[pack] = id;
      _dates[pack] = dates[id];
      if (id >= _next) _next = id + 1;
    });
    for (final dynamic base in doc['bases'] as List<dynamic>? ?? const <dynamic>[]) {
      final [int id, int from] = List<int>.from(base as List<dynamic>);
      if (commits[from] case final PackCommit commit) start(version(id), version(from), commit);
    }
    this.parents = parents;
    named
      ..clear()
      ..addAll(names);
    return history;
  }
}
