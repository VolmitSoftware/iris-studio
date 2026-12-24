import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/problem.dart';
import 'package:iris_studio/sketches.dart' show SketchStopped;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

import 'draft_checks.dart';

/// Stops at a chosen commit, before or after the store has applied it.
class _Failing extends MemoryDrafts {
  int commits = 0, stopAt = -1;
  bool applied = false;
  int room = 1 << 30;
  final List<DraftCommit> seen = <DraftCommit>[];

  @override
  Future<DraftResult> commit(DraftCommit commit) async {
    seen.add(commit);
    final bool stop = ++commits == stopAt;
    if (stop && !applied) throw StateError('Stopped');
    int size = 0;
    for (final Uint8List? data in <Uint8List?>[
      ...commit.files.values,
      ...?commit.history?.records.values,
    ]) {
      size += data?.length ?? 0;
    }
    if (size > room) return DraftResult.full;
    final DraftResult result = await super.commit(commit);
    if (stop) throw StateError('Stopped');
    return result;
  }
}

void main() {
  test('drafts of one project are numbered by age', () {
    expect(
      draftNames(<String, String>{
        'pack-30': 'amber-hills  ·  2026-12-24 02:00',
        'pack-20': 'caves  ·  2026-12-24 04:00',
        'pack-10': 'amber-hills  ·  2026-12-24 03:00',
      }),
      <String, String>{'pack-10': 'amber-hills', 'pack-20': 'caves', 'pack-30': 'amber-hills (2)'},
    );
  });

  test('a failure reads as a sentence', () {
    expect(problemText(StateError('The browser is full.')), 'The browser is full.');
    expect(problemText(const FormatException('Invalid pack identifier')), 'Invalid pack identifier');
    expect(problemText(const SketchStopped()), 'The sketch stopped. Change a setting or reload the page.');
  });

  draftChecks.forEach((
    String name,
    Future<void> Function(DraftStore Function() open) check,
  ) {
    test('memory $name', () async {
      final MemoryDrafts store = MemoryDrafts();
      await check(() => store);
    });
  });

  final Pack start = draftPack(40);
  Pack edit(Pack pack, int n) =>
      pack.write('biomes/${n % 40}.json', <String, int>{'edit': n});

  test('a commit holds the edited files and nothing else', () async {
    final _Failing store = _Failing();
    final DraftWriter writer = DraftWriter(store);
    final RevisionJournal journal = RevisionJournal();
    final History history = History(start);
    await writer.save(history, journal, 'a');
    expect(store.seen.last.files, hasLength(start.files.length));
    for (int n = 0; n < 30; n++) {
      history.edit(edit(history.current, n));
      await writer.save(history, journal, 'a');
      expect(store.seen.last.files.keys, <String>['biomes/$n.json']);
      expect(store.seen.last.history!.records, hasLength(1));
    }
    history.undo();
    await writer.save(history, journal, 'a');
    expect(store.seen.last.files.keys, <String>['biomes/29.json']);
  });

  test('a save that stops leaves a whole draft and the next one catches up', () async {
    for (final bool applied in <bool>[false, true]) {
      for (int stop = 1; stop <= 8; stop++) {
        final _Failing store = _Failing()
          ..stopAt = stop
          ..applied = applied;
        final DraftWriter writer = DraftWriter(store);
        final RevisionJournal journal = RevisionJournal();
        final History history = History(start);
        final List<Pack> packs = <Pack>[];
        for (int n = 0; n < 8; n++) {
          if (n > 0) history.edit(edit(history.current, n * 3));
          packs.add(history.current);
          bool failed = false;
          try {
            await writer.save(history, journal, 'n$n');
          } on StateError {
            failed = true;
          }
          expect(failed, n + 1 == stop);
          final Map<String, String> drafts = await store.list();
          if (n == 0 && failed && !applied) {
            expect(drafts, isEmpty);
            continue;
          }
          final StoredDraft stored = (await store.load(drafts.keys.last))!;
          final int whole = failed && !applied ? n - 1 : n;
          expect(stored.pack.files, packs[whole].files);
          final History restored = RevisionJournal().restore(
            stored.pack,
            stored.token,
            stored.history,
          );
          expect(restored.versions, hasLength(whole + 1));
        }
        final Map<String, String> drafts = await store.list();
        // An unheard success looks like a change by someone else.
        expect(drafts, hasLength(applied && stop > 1 && stop < 8 ? 2 : 1));
        final StoredDraft last = (await store.load(drafts.keys.last))!;
        expect(last.pack.files, stop == 8 && !applied ? packs[6].files : packs[7].files);
      }
    }
  });

  test('two windows never overwrite each other', () async {
    final MemoryDrafts store = MemoryDrafts();
    final DraftWriter first = DraftWriter(store);
    final History one = History(start);
    final RevisionJournal journal = RevisionJournal();
    await first.save(one, journal, 'a');

    final StoredDraft seen = (await store.load(first.id))!;
    final RevisionJournal other = RevisionJournal();
    final History two = other.restore(seen.pack, seen.token, seen.history);
    final DraftWriter second = DraftWriter.opened(
      store,
      first.id,
      seen,
      const <int, int>{},
    );
    one.edit(edit(one.current, 1));
    expect(await first.save(one, journal, 'a'), isEmpty);
    two.edit(edit(two.current, 2));
    expect(await second.save(two, other, 'b'), contains('separate draft'));
    expect(second.id, isNot(first.id));
    two.edit(edit(two.current, 3));
    expect(await second.save(two, other, 'b'), isEmpty);
    one.edit(edit(one.current, 4));
    expect(await first.save(one, journal, 'a'), isEmpty);

    expect((await store.list()).values, <String>['b', 'a']);
    expect((await store.load(first.id))!.pack.files, one.current.files);
    final StoredDraft copy = (await store.load(second.id))!;
    expect(copy.pack.files, two.current.files);
    expect(
      RevisionJournal().restore(copy.pack, copy.token, copy.history).versions,
      hasLength(3),
    );
  });

  test('an edit during a save stays out of it', () async {
    for (final String token in <String>['current', 'stale']) {
      final _Failing store = _Failing();
      final DraftWriter first = DraftWriter(store);
      final RevisionJournal journal = RevisionJournal();
      final History history = History(start);
      await first.save(history, journal, 'a');
      final StoredDraft seen = (await store.load(first.id))!;
      final DraftWriter writer = DraftWriter.opened(
        store,
        first.id,
        token == 'stale' ? StoredDraft(start, token, null) : seen,
      );
      final Pack saved = edit(start, 1);
      history.edit(saved);
      final Future<String> save = writer.save(history, journal, 'a');
      history.edit(edit(saved, 2));
      await save;
      final StoredDraft stored = (await store.load(writer.id))!;
      final History opened = RevisionJournal().restore(
        stored.pack,
        stored.token,
        stored.history,
      );
      expect(stored.pack.files, saved.files);
      expect(opened.versions, hasLength(2), reason: token);
      expect(opened.versions.first.files, start.files);
      expect(await writer.save(history, journal, 'a'), isEmpty);
      final StoredDraft last = (await store.load(writer.id))!;
      expect(last.pack.files, history.current.files);
      expect(
        RevisionJournal().restore(last.pack, last.token, last.history).versions,
        hasLength(3),
      );
    }
  });

  test('a full store keeps the draft without its history', () async {
    final _Failing store = _Failing();
    final DraftWriter writer = DraftWriter(store);
    final RevisionJournal journal = RevisionJournal();
    final History history = History(start);
    await writer.save(history, journal, 'a');
    history.edit(history.current.write('objects/a.iob', Uint8List(900)));
    await writer.save(history, journal, 'a');
    store.room = 1000;
    history.edit(history.current.write('objects/a.iob', Uint8List(901)));
    expect(await writer.save(history, journal, 'a'), contains('history'));
    StoredDraft stored = (await store.load(writer.id))!;
    expect(stored.pack.files, history.current.files);
    expect(stored.history, isNull);

    history.edit(history.current.write('objects/b.iob', Uint8List(2000)));
    await expectLater(writer.save(history, journal, 'a'), throwsStateError);
    expect((await store.load(writer.id))!.token, stored.token);

    store.room = 1 << 30;
    expect(await writer.save(history, journal, 'a'), isEmpty);
    stored = (await store.load(writer.id))!;
    expect(stored.pack.files, history.current.files);
    expect(
      RevisionJournal()
          .restore(stored.pack, stored.token, stored.history)
          .versions,
      hasLength(4),
    );
  });

  test('a removed draft is written whole again', () async {
    final MemoryDrafts store = MemoryDrafts();
    final DraftWriter writer = DraftWriter(MemoryDrafts());
    final History history = History(start);
    final RevisionJournal journal = RevisionJournal();
    await writer.save(history, journal, 'a');
    final StoredDraft stale = StoredDraft(start, 'gone', null);
    final DraftWriter opened = DraftWriter.opened(store, 'pack-7', stale);
    history.edit(edit(start, Random(1).nextInt(40)));
    expect(await opened.save(history, journal, 'a'), isEmpty);
    expect(opened.id, 'pack-7');
    expect((await store.load('pack-7'))!.pack.files, history.current.files);
  });
}
