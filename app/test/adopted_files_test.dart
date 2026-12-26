import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

/// Undo after another program changed files of the draft.
void main() {
  const String main = 'dimensions/frost.json', biome = 'biomes/snow.json', tree = 'objects/pine.iob';
  Uint8List text(String value) => utf8.encode(value);
  final Pack start = Pack('frost', <String, Uint8List>{main: text('{}'), biome: text('snow'), tree: text('tree')});

  History edited() => History(start)
    ..edit(start.write(biome, text('ice')))
    ..edit(start.write(biome, text('hail')));

  History take(History history, Map<String, Uint8List?> files, [RevisionJournal? journal]) {
    final (History steps, Map<Pack, Pack> moved) = history.adopt(files);
    journal?.carry(moved);
    return steps;
  }

  test('undo only takes back the edits of the draft', () {
    final History history = take(edited(), <String, Uint8List?>{tree: text('fir'), 'loot/a.json': text('{}')});
    expect((history.versions.length, history.index), (3, 2));
    expect(history.current.files[biome], text('hail'));
    for (int step = 0; step < 3; step++) {
      expect(history.current.files[tree], text('fir'));
      expect(history.current.files['loot/a.json'], text('{}'));
      history.undo();
    }
    expect(history.current.files[biome], text('snow'));
    history
      ..redo()
      ..redo();
    expect(history.current.files[biome], text('hail'));
  });

  test('a file that the draft had changed gets a step of its own', () {
    final History history = take(edited(), <String, Uint8List?>{biome: text('sleet'), tree: null});
    expect((history.versions.length, history.index), (4, 3));
    expect(history.current.files, <String, Uint8List>{main: text('{}'), biome: text('sleet')});
    history.undo();
    expect(history.current.files, <String, Uint8List>{main: text('{}'), biome: text('hail')});
  });

  test('what was undone can be done again after the change', () {
    final History history = take(edited()..undo(), <String, Uint8List?>{tree: text('fir')});
    expect(history.canRedo, isTrue);
    history.redo();
    expect(history.current.files, <String, Uint8List>{main: text('{}'), biome: text('hail'), tree: text('fir')});
  });

  test('a change of case fits every version', () {
    final History history = take(edited(), <String, Uint8List?>{tree: null, 'objects/Pine.iob': text('tree')});
    for (final Pack version in history.versions) {
      expect(version.files.keys, unorderedEquals(<String>[main, biome, 'objects/Pine.iob']));
    }
    final History renamed = History(start)..edit(start.edit(<String, Uint8List?>{tree: null, 'objects/Pine.iob': text('tree')}));
    final History back = take(renamed, <String, Uint8List?>{'objects/Pine.iob': null, tree: text('tree')});
    expect(back.versions, hasLength(3));
    expect(back.current.files.keys, contains(tree));
  });

  test('new land from other dimensions reaches every version and changes no file', () {
    final History history = edited()..undo();
    final (History next, Map<Pack, Pack> moved) = history.reland(7);
    expect((next.versions.length, next.index, next.dropped), (3, 1, 0));
    for (final (int i, Pack version) in history.versions.indexed) {
      expect((version.lands, next.versions[i].lands), (0, 7));
      expect(moved[version], same(next.versions[i]));
      expect(next.versions[i].files, same(version.files));
    }
    expect(next.current.write(biome, text('fog')).edit(const <String, Uint8List?>{}, key: 'other').lands, 7);
  });

  test('the old history stays as it was', () {
    final History history = edited();
    final List<Pack> versions = List<Pack>.of(history.versions);
    history.adopt(<String, Uint8List?>{tree: text('fir'), biome: text('sleet')});
    expect(history.versions, versions);
    expect(history.index, 2);
  });

  test('dates stay and the records of unchanged steps are not written again', () {
    final RevisionJournal journal = RevisionJournal();
    final History history = edited();
    final List<String> dates = history.versions.map(journal.date).toList();
    final HistoryChange first = journal.save(history, 'a');
    final History after = take(history, <String, Uint8List?>{tree: text('fir')}, journal);
    expect(after.versions.map(journal.date), dates);
    final HistoryChange second = journal.save(after, 'b', first.parents);
    expect(second.records, isEmpty);
    final Map<int, Uint8List> records = first.records.cast<int, Uint8List>();
    final History stored = RevisionJournal().restore(after.current, 'b', StoredHistory(second.index, records));
    expect(<Map<String, Uint8List>>[for (final Pack version in stored.versions) version.files],
        <Map<String, Uint8List>>[for (final Pack version in after.versions) version.files]);
  });

  test('a named version keeps its exact files', () {
    final RevisionJournal journal = RevisionJournal();
    final History history = edited();
    final Pack named = history.versions[1];
    journal.named[named] = 'Before the storm';
    final HistoryChange first = journal.save(history, 'a');
    final Map<int, Uint8List?> records = <int, Uint8List?>{...first.records};
    final History after = take(history, <String, Uint8List?>{tree: text('fir')}, journal);
    expect(journal.named, <Pack, String>{named: 'Before the storm'});
    final HistoryChange second = journal.save(after, 'b', first.parents);
    records
      ..addAll(second.records)
      ..removeWhere((int _, Uint8List? record) => record == null);
    final RevisionJournal copy = RevisionJournal();
    final History stored = copy.restore(after.current, 'b', StoredHistory(second.index, records.cast<int, Uint8List>()));
    expect(copy.named.keys.single.files, named.files);
    expect(stored.versions[1].files[tree], text('fir'));
  });
}
