import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'file_tree.dart';
import 'pack.dart';
import 'sketch_codec.dart' show Parcel;

final RegExp _separator = RegExp(r'[\s._/\-›:#]+');
final RegExp _extension = RegExp(r'\.[^.]+$');

typedef SettingMatch = ({String file, SettingHit hit, int rank});

/// Indexes the settings a pack contains, apart from the optional schema
/// properties. A few thousand different keys and values make up more than a
/// hundred thousand settings, so a query is compared with each text once.
class ProjectSearch {
  final _Texts _keys = _Texts(), _values = _Texts();
  final Expando<_Rows> _rows = Expando<_Rows>();
  final Expando<_Paths> _paths = Expando<_Paths>();
  _Table? _table;

  static String normalize(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('-') && num.tryParse(trimmed) != null) {
      return trimmed;
    }
    return trimmed.toLowerCase().replaceAll(_separator, '');
  }

  static int rank(String field, String query) => _rank(normalize(field), query);
  static int _rank(String key, String query) {
    if (key == query) return 0;
    if (key.startsWith(query)) return 1;
    return key.contains(query) ? 2 : -1;
  }

  /// Keeps the settings of a document that was decoded for another purpose.
  void add(Uint8List bytes, Object? document) {
    _rows[bytes] ??= _Rows.read(document, _keys, _values);
  }

  void forget(Uint8List bytes) => _rows[bytes] = null;

  bool knows(Uint8List bytes) => _rows[bytes] != null;

  /// The settings of [documents] for [adopt] on another thread.
  (List<List<Object>> texts, List<TypedData> arrays) hand(List<Uint8List> documents) {
    final List<_Rows> rows = <_Rows>[for (final Uint8List bytes in documents) _rows[bytes]!];
    final Int32List starts = Int32List(rows.length + 1);
    for (int i = 0; i < rows.length; i++) {
      starts[i + 1] = starts[i] + rows[i].keys.length;
    }
    Int32List join(Int32List Function(_Rows rows) part) {
      final Int32List all = Int32List(starts.last);
      for (int i = 0; i < rows.length; i++) {
        all.setAll(starts[i], part(rows[i]));
      }
      return all;
    }

    return (
      <List<Object>>[_keys.steps, _keys.folded, _values.steps, _values.folded],
      <TypedData>[
        starts,
        join((_Rows rows) => rows.keys),
        join((_Rows rows) => rows.values),
        join((_Rows rows) => rows.parents),
      ],
    );
  }

  void adopt(List<Uint8List> documents, Parcel parcel) {
    final [Int32List starts, Int32List keys, Int32List values, Int32List parents, ...] =
        parcel.arrays.cast<Int32List>();
    _keys.merge(parcel.list<Object>(0), parcel.list<String>(1), keys);
    _values.merge(parcel.list<Object>(2), parcel.list<String>(3), values);
    for (int i = 0; i < documents.length; i++) {
      Int32List part(Int32List all) => Int32List.sublistView(all, starts[i], starts[i + 1]);
      _rows[documents[i]] = _Rows(part(keys), part(values), part(parents));
    }
  }

  _Rows _settings(Uint8List bytes) {
    final _Rows? known = _rows[bytes];
    if (known != null) return known;
    Object? document;
    try {
      document = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      // An unreadable document is still a file result.
    }
    return _rows[bytes] = _Rows.read(document, _keys, _values);
  }

  /// The visible files whose name or path matches a normalized query, as
  /// positions in the tree. The list at 3 holds matches in the folder only.
  List<List<int>> files(FileTree tree, String query) {
    final _Paths paths = _paths[tree] ??= _Paths(tree.visible);
    final List<List<int>> ranked = List<List<int>>.generate(4, (_) => <int>[]);
    for (int i = 0; i < paths.names.length; i++) {
      final int score = _rank(paths.names[i], query);
      if (score >= 0) {
        ranked[score].add(i);
      } else if (paths.full[i].contains(query)) {
        ranked[3].add(i);
      }
    }
    return ranked;
  }

  /// The settings that match, best first and in file order within a rank.
  SettingHits find(Pack source, Iterable<String> files, String text) {
    final String query = normalize(text);
    _Table? table = _table;
    if (table == null ||
        !identical(table.source, source) ||
        !identical(table.files, files)) {
      table = _table = _Table(this, source, files);
    }
    return SettingHits._(this, table, query);
  }
}

class _Paths {
  final List<String> names, full;
  _Paths(List<String> paths)
    : full = paths.map(ProjectSearch.normalize).toList(),
      names = <String>[
        for (final String path in paths)
          ProjectSearch.normalize(
            path.substring(path.lastIndexOf('/') + 1).replaceFirst(_extension, ''),
          ),
      ];
}

/// The different texts of a pack, by the order they were first seen.
class _Texts {
  final Map<Object, int> _ids = <Object, int>{};
  final List<Object> steps = <Object>[];
  final List<String> labels = <String>[], folded = <String>[];

  int id(Object step) => _ids[step] ?? _add(step);

  int _add(Object step, [String? fold]) {
    final String label = step is int ? '#${step + 1}' : '$step';
    steps.add(step);
    labels.add(label);
    folded.add(fold ?? ProjectSearch.normalize(label));
    return _ids[step] = steps.length - 1;
  }

  /// Makes [ids], which count the texts of another thread, count these.
  void merge(List<Object> other, List<String> folds, Int32List ids) {
    final Int32List here = Int32List(other.length);
    bool same = true;
    for (int i = 0; i < other.length; i++) {
      here[i] = _ids[other[i]] ?? _add(other[i], folds[i]);
      same = same && here[i] == i;
    }
    if (same) return;
    for (int i = 0; i < ids.length; i++) {
      if (ids[i] >= 0) ids[i] = here[ids[i]];
    }
  }
}

/// The settings of one document in reading order. Each has a key, a value
/// and the row of the object or list that contains it, or -1.
class _Rows {
  final Int32List keys, values, parents;
  _Rows(this.keys, this.values, this.parents);

  factory _Rows.read(Object? document, _Texts texts, _Texts data) {
    final List<int> keys = <int>[], values = <int>[], parents = <int>[];
    late final void Function(Object? node, int row) children;
    void add(Object step, Object? node, int parent) {
      final int row = keys.length;
      final bool nested = node is! String && (node is Map || node is List);
      keys.add(texts.id(step));
      values.add(nested ? -1 : data.id('$node'));
      parents.add(parent);
      if (nested) children(node, row);
    }

    children = (Object? node, int row) {
      if (node is Map) {
        node.forEach((Object? key, Object? value) => add(key!, value, row));
      } else if (node is List) {
        for (int i = 0; i < node.length; i++) {
          add(i, node[i], row);
        }
      }
    };
    children(document, -1);
    return _Rows(
      Int32List.fromList(keys),
      Int32List.fromList(values),
      Int32List.fromList(parents),
    );
  }
}

/// The rows of a whole pack in one block, so that a query is a single loop.
class _Table {
  final Pack source;
  final Iterable<String> files;
  final List<String> _names = <String>[];
  final List<_Rows> _documents = <_Rows>[];
  late final Int32List starts, keys, values;

  _Table(ProjectSearch search, this.source, this.files) {
    int total = 0;
    final List<int> starts = <int>[];
    for (final String file in files) {
      if (!file.endsWith('.json')) continue;
      final Uint8List? bytes = source.files[file];
      if (bytes == null) continue;
      final _Rows rows = search._settings(bytes);
      if (rows.keys.isEmpty) continue;
      _names.add(file);
      _documents.add(rows);
      starts.add(total);
      total += rows.keys.length;
    }
    this.starts = Int32List.fromList(starts);
    keys = Int32List(total);
    values = Int32List(total);
    for (int i = 0; i < _documents.length; i++) {
      keys.setAll(starts[i], _documents[i].keys);
      values.setAll(starts[i], _documents[i].values);
    }
  }

  (String, _Rows, int) row(int at) {
    int low = 0, high = starts.length - 1;
    while (low < high) {
      final int middle = (low + high + 1) >> 1;
      starts[middle] <= at ? low = middle : high = middle - 1;
    }
    return (_names[low], _documents[low], at - starts[low]);
  }
}

/// Matches for one query. A match is only spelled out when it is shown.
class SettingHits extends ListBase<SettingMatch> {
  static const int ranks = 5;
  static const int _none = 9;
  final ProjectSearch _search;
  final _Table _table;
  final List<Int32List> _ranked;

  SettingHits._(this._search, this._table, String query)
    : _ranked = query.isEmpty
          ? List<Int32List>.filled(ranks, Int32List(0))
          : _find(_search, _table, query);

  static List<Int32List> _find(
    ProjectSearch search,
    _Table table,
    String query,
  ) {
    final List<String> names = search._keys.folded;
    final Uint8List ofKey = Uint8List(names.length);
    for (int i = 0; i < names.length; i++) {
      final String key = names[i];
      ofKey[i] = key == query
          ? 0
          : key.startsWith(query)
          ? 2
          : key.contains(query)
          ? 3
          : key.isNotEmpty && query.endsWith(key)
          ? 4
          : _none;
    }
    final List<String> texts = search._values.folded;
    // The last entry stands for an object or a list.
    final Uint8List ofValue = Uint8List(texts.length + 1)..last = _none;
    for (int i = 0; i < texts.length; i++) {
      final String value = texts[i];
      ofValue[i] = value == query
          ? 1
          : value.contains(query)
          ? 3
          : _none;
    }
    final Int32List keys = table.keys, values = table.values;
    final int count = keys.length, container = texts.length;
    final Uint8List scores = Uint8List(count);
    final Int32List counts = Int32List(_none + 1);
    for (int i = 0; i < count; i++) {
      final int value = values[i];
      int score = ofKey[keys[i]];
      final int other = ofValue[value < 0 ? container : value];
      if (other < score) score = other;
      if (score == 4 && !_ends(search, table, i, query)) score = _none;
      scores[i] = score;
      counts[score]++;
    }
    final List<Int32List> ranked = <Int32List>[
      for (int rank = 0; rank < ranks; rank++) Int32List(counts[rank]),
    ];
    final Int32List filled = Int32List(ranks);
    if (counts[_none] < count) {
      for (int i = 0; i < count; i++) {
        final int score = scores[i];
        if (score < ranks) ranked[score][filled[score]++] = i;
      }
    }
    return ranked;
  }

  // Whether the keys above this row spell out the rest of the query.
  static bool _ends(ProjectSearch search, _Table table, int at, String query) {
    final (_, _Rows rows, int start) = table.row(at);
    String rest = query;
    for (int row = start; row >= 0; row = rows.parents[row]) {
      final String key = search._keys.folded[rows.keys[row]];
      if (key.endsWith(rest)) return true;
      if (!rest.endsWith(key)) return false;
      rest = rest.substring(0, rest.length - key.length);
    }
    return false;
  }

  int count(int rank) => _ranked[rank].length;
  SettingMatch match(int rank, int i) {
    final (String file, _Rows rows, int row) = _table.row(_ranked[rank][i]);
    return (file: file, hit: SettingHit._(_search, rows, row), rank: rank);
  }

  @override
  int get length =>
      _ranked.fold(0, (int sum, Int32List rows) => sum + rows.length);
  @override
  set length(int value) => throw UnsupportedError('Search results');
  @override
  SettingMatch operator [](int index) {
    int rank = 0, at = index;
    while (at >= _ranked[rank].length) {
      at -= _ranked[rank++].length;
    }
    return match(rank, at);
  }

  @override
  void operator []=(int index, SettingMatch value) =>
      throw UnsupportedError('Search results');
}

class SettingHit {
  final ProjectSearch _search;
  final _Rows _rows;
  final int _row;
  const SettingHit._(this._search, this._rows, this._row);

  List<int> get _path {
    final List<int> path = <int>[];
    for (int row = _row; row >= 0; row = _rows.parents[row]) {
      path.add(_rows.keys[row]);
    }
    return path.reversed.toList();
  }

  List<dynamic> get steps => <dynamic>[
    for (final int key in _path) _search._keys.steps[key],
  ];
  String get label =>
      _path.map((int key) => _search._keys.labels[key]).join(' › ');
  String get value {
    final int value = _rows.values[_row];
    return value < 0 ? '' : _search._values.labels[value];
  }

  @override
  bool operator ==(Object other) =>
      other is SettingHit && identical(_rows, other._rows) && _row == other._row;
  @override
  int get hashCode => Object.hash(identityHashCode(_rows), _row);
}
