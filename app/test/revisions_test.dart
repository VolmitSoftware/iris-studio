import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

/// Keeps the records the way a store would.
class _Shelf {
  String index = '';
  final Map<int, Uint8List> records = <int, Uint8List>{};
  Map<int, int> parents = <int, int>{};
  int written = 0;

  void save(RevisionJournal journal, History history) {
    final HistoryChange change = journal.save(history, 'token', parents);
    index = change.index;
    parents = change.parents;
    written = 0;
    change.records.forEach((int id, Uint8List? bytes) {
      written += bytes?.length ?? 0;
      bytes == null ? records.remove(id) : records[id] = bytes;
    });
    expect(records.keys, unorderedEquals(parents.keys));
  }

  History open(RevisionJournal journal, Pack source, [String token = 'token']) =>
      journal.restore(source, token, StoredHistory(index, records));
}

void main() {
  const String file = 'dimensions/frost.json';
  const String asset = 'objects/cabin.iob';
  final Pack initial = Pack('frost', <String, Uint8List>{
    file: utf8.encode('{ "title": "Ice" }\n'),
    asset: Uint8List.fromList(<int>[0, 255, 4, 8]),
  });
  final Pack edited = initial.write(file, <String, String>{'title': 'Winter'});
  final Pack changed = edited.remove(asset).write('credits.txt', utf8.encode('A'));

  test('restores exact bytes, additions, removals and undo cursor', () {
    final History timeline = History(initial)
      ..edit(edited)
      ..edit(changed)
      ..undo();
    final RevisionJournal journal = RevisionJournal();
    journal.named[initial] = 'Original';
    final _Shelf shelf = _Shelf()..save(journal, timeline);
    for (final Uint8List record in shelf.records.values) {
      expect(latin1.decode(record), isNot(contains('\x00\xff\x04\x08')));
    }
    final RevisionJournal copy = RevisionJournal();
    final History history = shelf.open(copy, Pack.unzip(edited.zip()));
    expect(history.index, 1);
    expect(history.canRedo && history.canUndo, isTrue);
    expect(copy.named[history.versions.first], 'Original');
    expect(copy.date(history.versions.first), journal.date(initial));
    history.undo();
    expect(history.current.files, initial.files);
    history.redo();
    history.redo();
    expect(history.current.files, changed.files);
    shelf.save(copy, history);
    expect(
      shelf.open(RevisionJournal(), changed).versions.first.files,
      initial.files,
    );
  });

  test('only named revisions survive on a discarded branch', () {
    final History history = History(initial)
      ..edit(edited)
      ..edit(changed);
    final RevisionJournal journal = RevisionJournal();
    journal.named[changed] = 'Launch';
    final _Shelf shelf = _Shelf()..save(journal, history);
    history
      ..undo()
      ..undo()
      ..edit(initial.write(file, <String, String>{'title': 'Snow'}));
    shelf.save(journal, history);
    expect(shelf.records, hasLength(2));
    final RevisionJournal copy = RevisionJournal();
    final History result = shelf.open(copy, history.current);
    expect(result.versions.length, 2);
    expect(result.canRedo, isFalse);
    expect(copy.named.values.single, 'Launch');
    expect(copy.named.keys.single.files, changed.files);
    expect(result.versions.contains(copy.named.keys.single), isFalse);
  });

  test('rejects stale and damaged records before adopting labels', () {
    final RevisionJournal journal = RevisionJournal();
    journal.named[initial] = 'Test';
    final _Shelf shelf = _Shelf()
      ..save(journal, History(initial)..edit(edited));
    final RevisionJournal copy = RevisionJournal();
    expect(() => shelf.open(copy, initial, 'other'), throwsFormatException);
    final int id = shelf.records.keys.single;
    final Uint8List record = shelf.records[id]!;
    for (final Uint8List damaged in <Uint8List>[
      Uint8List(0),
      Uint8List.sublistView(record, 0, record.length - 1),
      Uint8List.fromList(<int>[...record, 0]),
      Uint8List.fromList(record)..[0] = 255,
    ]) {
      shelf.records[id] = damaged;
      expect(() => shelf.open(copy, edited), throwsFormatException);
    }
    shelf.records.clear();
    expect(() => shelf.open(copy, edited), throwsFormatException);
    expect(copy.named, isEmpty);
  });

  test('a dimension rename and repeated binary edits round trip', () {
    final Pack renamed = Pack('ice', <String, Uint8List>{
      'dimensions/ice.json': initial.files[file]!,
      asset: initial.files[asset]!,
    });
    final History history = History(initial)
      ..edit(renamed)
      ..edit(renamed.write(asset, Uint8List(8)))
      ..edit(renamed);
    final _Shelf shelf = _Shelf()..save(RevisionJournal(), history);
    final History copy = shelf.open(RevisionJournal(), renamed);
    expect(copy.versions.first.key, 'frost');
    expect(copy.versions[2].files[asset], Uint8List(8));
    expect(copy.versions[1].files[asset], same(copy.current.files[asset]));
    expect(copy.versions.first.files, initial.files);
  });

  test('random edits, undo, names and reopening keep every version', () {
    final Random random = Random(9);
    RevisionJournal journal = RevisionJournal();
    History history = History(initial);
    final _Shelf shelf = _Shelf()..save(journal, history);
    for (int turn = 0; turn < 400; turn++) {
      for (int step = random.nextInt(3); step >= 0; step--) {
        switch (random.nextInt(6)) {
          case 0:
            history.undo();
          case 1:
            history.redo();
          case 2:
            final List<Pack> versions = history.versions;
            journal.named[versions[random.nextInt(versions.length)]] = 'V$turn';
          case 3 when journal.named.length > 3:
            journal.named.remove(journal.named.keys.first);
          default:
            final String path = 'biomes/${random.nextInt(9)}.json';
            history.edit(
              random.nextInt(4) == 0
                  ? history.current.remove(path)
                  : history.current.write(path, <String, int>{'n': turn}),
            );
        }
      }
      shelf.save(journal, history);
      if (turn % 7 != 0) continue;
      final RevisionJournal copy = RevisionJournal();
      final History opened = shelf.open(copy, history.current);
      expect(opened.index, history.index);
      expect(opened.dropped, history.dropped);
      expect(opened.versions.length, history.versions.length);
      for (int i = 0; i < opened.versions.length; i++) {
        expect(opened.versions[i].files, history.versions[i].files);
        expect(
          copy.date(opened.versions[i]),
          journal.date(history.versions[i]),
        );
      }
      expect(
        <(String, Map<String, Uint8List>)>[
          for (final MapEntry<Pack, String> name in copy.named.entries)
            (name.value, name.key.files),
        ].map((e) => e.$1),
        journal.named.values,
      );
      // Go on from what storage returned, like a reopened draft.
      if (turn % 21 == 0) {
        journal = copy;
        history = opened;
      }
    }
  });

  test('a commit costs the edit and not the length of the history', () {
    final Pack large = initial.write('objects/big.iob', Uint8List(1 << 20));
    final RevisionJournal journal = RevisionJournal();
    final History history = History(large);
    final _Shelf shelf = _Shelf();
    final List<int> costs = <int>[];
    for (int i = 0; i < 150; i++) {
      history.edit(
        history.current.write(file, <String, String>{'title': 'v${1000 + i}'}),
      );
      shelf.save(journal, history);
      costs.add(shelf.written);
    }
    // Longer ids and a clock with or without microseconds differ by a few bytes.
    final List<int> later = costs.sublist(1);
    expect(later.reduce(max) - later.reduce(min), lessThan(8));
    expect(costs.last, lessThan(300));
    expect(shelf.index.length, lessThan(1200));
  });

  test('history keeps the newest steps within its limits', () {
    final History many = History(initial);
    for (int i = 0; i < 500; i++) {
      many.edit(many.current.write(file, <String, int>{'n': i}));
    }
    expect(many.versions, hasLength(History.maxVersions));
    expect(many.dropped, 501 - History.maxVersions);
    expect(many.index, History.maxVersions - 1);

    final History heavy = History(initial, maxBytes: 1000);
    for (int i = 0; i < 9; i++) {
      heavy.edit(heavy.current.write(asset, Uint8List(400 + i)));
      expect(heavy.canUndo, isTrue);
    }
    expect(heavy.versions, hasLength(3));
    expect(heavy.dropped, 7);
    heavy.edit(heavy.current.write(asset, Uint8List(5000)));
    heavy.edit(heavy.current.write(asset, Uint8List(1)));
    expect(heavy.versions, hasLength(2));
    heavy.undo();
    expect(heavy.current.files[asset], hasLength(5000));
    expect(heavy.canUndo, isFalse);

    final Pack first = heavy.current;
    heavy.redo();
    final RevisionJournal journal = RevisionJournal()..named[first] = 'Kept';
    heavy
      ..edit(heavy.current.write(asset, Uint8List(2)))
      ..edit(heavy.current.write(asset, Uint8List(3)));
    final _Shelf shelf = _Shelf()..save(journal, heavy);
    final RevisionJournal copy = RevisionJournal();
    expect(shelf.open(copy, heavy.current).dropped, heavy.dropped);
    expect(copy.named.keys.single.files[asset], hasLength(5000));
  });
}
