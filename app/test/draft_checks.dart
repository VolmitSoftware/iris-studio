import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';

Pack draftPack(int biomes) => Pack('valley', <String, Uint8List>{
  'dimensions/valley.json': utf8.encode('{"name":"Valley"}'),
  for (int i = 0; i < biomes; i++)
    'biomes/$i.json': encodeDocument(<String, int>{'index': i}),
});

bool _same(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
    a.length == b.length &&
        a.keys.every((Object? key) => b.containsKey(key) && _same(a[key], b[key])),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        Iterable<int>.generate(a.length).every((int i) => _same(a[i], b[i])),
  _ => a == b,
};

void _check(String what, Object? actual, Object? wanted) {
  if (!_same(actual, wanted)) throw StateError('$what: $actual, not $wanted');
}

/// What every draft store has to do. `open` has to return a fresh view of the
/// same drafts, like a restarted app. The browser, Flutter and Dart run these,
/// so they use no test package.
final Map<String, Future<void> Function(DraftStore Function() open)>
draftChecks = <String, Future<void> Function(DraftStore Function() open)>{
  'survives random edits and restarts': _randomEdits,
  'keeps drafts apart and reports a stale writer': _staleWriter,
  'removes a draft and nothing else': _removal,
};

Future<void> _randomEdits(DraftStore Function() open) async {
  final Random random = Random(3);
  DraftStore store = open();
  DraftWriter writer = DraftWriter(store);
  final String id = writer.id;
  RevisionJournal journal = RevisionJournal();
  History history = History(draftPack(30));
  for (int turn = 0; turn < 120; turn++) {
    if (turn > 0) {
      final Pack pack = history.current;
      final String path = 'biomes/${random.nextInt(40)}.json';
      switch (random.nextInt(8)) {
        case 0:
          history.undo();
        case 1:
          history.redo();
        case 2:
          history.edit(pack.remove(path));
        case 3:
          journal.named[pack] = 'Version $turn';
        case 4:
          history.edit(
            Pack('cove$turn', pack.files).edit(<String, Uint8List?>{
              pack.dimension: null,
              'dimensions/cove$turn.json': pack.files[pack.dimension],
            }),
          );
        default:
          history.edit(pack.write(path, <String, int>{'turn': turn}));
      }
    }
    _check('message', await writer.save(history, journal, 'Label $turn'), '');
    if (turn % 9 != 0) continue;

    store = open();
    _check('list', await store.list(), <String, String>{id: 'Label $turn'});
    final StoredDraft stored = (await store.load(id))!;
    _check('key', stored.pack.key, history.current.key);
    _check('files', stored.pack.files, history.current.files);
    final RevisionJournal copy = RevisionJournal();
    final History opened = copy.restore(
      stored.pack,
      stored.token,
      stored.history,
    );
    _check('position', opened.index, history.index);
    _check('versions', opened.versions.length, history.versions.length);
    for (int i = 0; i < history.versions.length; i++) {
      final Pack a = opened.versions[i], b = history.versions[i];
      _check('version $i', a.files, b.files);
      _check('key of version $i', a.key, b.key);
    }
    _check(
      'names',
      copy.named.values.toList(),
      journal.named.values.toList(),
    );
    writer = DraftWriter.opened(store, id, stored, copy.parents);
    journal = copy;
    history = opened;
  }
}

Future<void> _staleWriter(DraftStore Function() open) async {
  final DraftStore store = open();
  final DraftWriter a = DraftWriter(store);
  final DraftWriter b = DraftWriter(store)..id = '${a.id}1';
  final History one = History(draftPack(3)), two = History(draftPack(5));
  await a.save(one, RevisionJournal(), 'a');
  await b.save(two, RevisionJournal(), 'b');
  one.edit(one.current.remove('biomes/1.json'));
  await a.save(one, RevisionJournal(), 'a');
  Future<void> listed(List<String> labels) async => _check(
    'labels',
    (await open().list()).values.toList(),
    labels,
  );
  await listed(<String>['b', 'a']);
  _check('b', (await store.load(b.id))!.pack.files, two.current.files);
  _check('a', (await store.load(a.id))!.pack.files, one.current.files);
  _check('unknown draft', await store.load('pack-1'), null);
  DraftCommit commit(String id, String base) => DraftCommit(
    id: id,
    label: 'c',
    token: 'c',
    base: base,
    pack: one.current,
    files: const <String, Uint8List?>{},
    history: null,
  );
  _check('stale', await store.commit(commit(a.id, 'x')), DraftResult.changed);
  _check('gone', await store.commit(commit('pack-1', 'x')), DraftResult.missing);
  await listed(<String>['b', 'a']);
  await DraftWriter(store).save(two, RevisionJournal(), 'c');
  await listed(<String>['b', 'a', 'c']);
}

Future<void> _removal(DraftStore Function() open) async {
  final DraftStore store = open();
  final DraftWriter a = DraftWriter(store);
  final DraftWriter b = DraftWriter(store)..id = '${a.id}1';
  final RevisionJournal journal = RevisionJournal();
  final History one = History(draftPack(3)), two = History(draftPack(5));
  await a.save(one, journal, 'a');
  one.edit(one.current.write('biomes/1.json', <String, int>{'turn': 1}));
  await a.save(one, journal, 'a');
  await b.save(two, RevisionJournal(), 'b');
  await store.delete(a.id);
  await store.delete('pack-1');
  _check('list', await open().list(), <String, String>{b.id: 'b'});
  _check('gone', await open().load(a.id), null);
  _check('other', (await open().load(b.id))!.pack.files, two.current.files);
  // A window that still has the draft open saves it whole again.
  one.edit(one.current.write('biomes/2.json', <String, int>{'turn': 2}));
  _check('message', await a.save(one, journal, 'again'), '');
  final StoredDraft again = (await open().load(a.id))!;
  _check('files', again.pack.files, one.current.files);
  _check('versions', RevisionJournal().restore(again.pack, again.token, again.history).versions.length, 3);
}
