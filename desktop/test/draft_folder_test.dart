import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio_desktop/draft_folder.dart';

import '../../app/test/draft_checks.dart';

/// Lets a number of changes to files through and then fails like [error]. A
/// write that fails has already written half of its bytes.
final class _Disk extends IOOverrides {
  int left;
  final FileSystemException error;
  _Disk(this.left, this.error);

  @override
  File createFile(String path) => _File(this, super.createFile(path));

  bool spend() => left-- > 0;
}

class _File implements File {
  final _Disk disk;
  final File file;
  _File(this.disk, this.file);

  @override
  String get path => file.path;
  @override
  Future<bool> exists() => file.exists();
  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      file.readAsString(encoding: encoding);
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      file.open(mode: mode);
  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) async {
    if (disk.spend()) return file.writeAsBytes(bytes, mode: mode, flush: flush);
    await file.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    throw disk.error;
  }

  @override
  Future<File> rename(String path) async =>
      disk.spend() ? file.rename(path) : throw disk.error;
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async =>
      disk.spend() ? file.delete(recursive: recursive) : throw disk.error;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

const FileSystemException _stopped = FileSystemException('Stopped');
final FileSystemException _full = FileSystemException(
  'Write failed',
  'segment',
  OSError('No space left on device', Platform.isWindows ? 112 : 28),
);

void main() {
  late Directory temp;
  setUp(() async => temp = await Directory.systemTemp.createTemp('drafts-'));
  tearDown(() => temp.delete(recursive: true));

  draftChecks.forEach((
    String name,
    Future<void> Function(DraftStore Function() open) check,
  ) {
    test('folder $name', () => check(() => DraftFolder(temp)));
  });

  test('listing several batches keeps save order and damaged drafts', () async {
    for (int i = 18; i >= 0; i--) {
      final folder = await Directory('${temp.path}/pack-$i').create();
      await File('${folder.path}/head').writeAsString(i == 0 ? '{' : jsonEncode({
        'token': 'save',
        'key': 'test',
        'label': 'Draft $i',
        'saved': i,
        'files': [['save.files', 128, 0]],
        'history': null,
        'records': {},
      }));
    }
    final labels = await DraftFolder(temp).list();
    expect(labels.keys, [for (int i = 0; i <= 18; i++) 'pack-$i']);
    expect(labels['pack-0'], 'Damaged draft');
    expect(labels['pack-18'], 'Draft 18');
  });

  Future<int> bytesIn(Directory folder) async {
    int size = 0;
    await for (final FileSystemEntity file in folder.list(recursive: true)) {
      if (file is File) size += await file.length();
    }
    return size;
  }

  test('a stop between any two writes leaves the old or the new draft', () async {
    final Directory before = Directory('${temp.path}/before');
    final Directory after = Directory('${temp.path}/after');
    Future<void> copy(Directory from, Directory to) async {
      if (await to.exists()) await to.delete(recursive: true);
      await to.create(recursive: true);
      if (!await from.exists()) return;
      await for (final FileSystemEntity file in from.list(recursive: true)) {
        final String path = '${to.path}${file.path.substring(from.path.length)}';
        if (file is Directory) await Directory(path).create(recursive: true);
        if (file is File) {
          await File(path).create(recursive: true);
          await file.copy(path);
        }
      }
    }

    final String id = DraftWriter.newId();
    final RevisionJournal journal = RevisionJournal();
    final History history = History(
      draftPack(4).write('objects/big.iob', Uint8List(20000)),
    );
    // The first save, an edit, the merge of the edits, an undo, a new base.
    const Set<int> tried = <int>{0, 1, 32, 33, 34, 35, 36, 37, 38};
    final List<int> segments = <int>[];
    int stops = 0;
    for (int turn = 0; turn <= 38; turn++) {
      final StoredDraft? old = await DraftFolder(after).load(id);
      await copy(after, before);
      final Pack previous = history.current;
      final List<Pack> versions = List<Pack>.of(history.versions);
      if (turn == 36) {
        history.undo();
      } else if (turn == 37) {
        history.edit(history.current.write('objects/new.iob', Uint8List(15000)));
      } else if (turn > 0) {
        history.edit(
          history.current.write('biomes/${turn % 6}.json', <String, int>{
            'turn': turn,
          }),
        );
      }
      final RevisionJournal stored = RevisionJournal();
      if (old != null) stored.restore(old.pack, old.token, old.history);
      Future<String> save(String label) => (old == null
              ? (DraftWriter(DraftFolder(after))..id = id)
              : DraftWriter.opened(
                  DraftFolder(after),
                  id,
                  StoredDraft(previous, old.token, old.history),
                  stored.parents,
                ))
          .save(history, journal, label);

      Future<void> holds(Pack pack, List<Pack> versions, String label) async {
        final DraftFolder fresh = DraftFolder(after);
        expect(await fresh.list(), <String, String>{id: label});
        final StoredDraft draft = (await fresh.load(id))!;
        expect(draft.pack.files, pack.files);
        final History read = RevisionJournal().restore(
          draft.pack,
          draft.token,
          draft.history,
        );
        expect(read.versions, hasLength(versions.length));
        for (int i = 0; i < versions.length; i++) {
          expect(read.versions[i].files, versions[i].files);
        }
      }

      if (!tried.contains(turn)) {
        await save('turn $turn');
        continue;
      }
      for (int stop = 0; ; stop++) {
        await copy(before, after);
        final _Disk disk = _Disk(stop, _stopped);
        try {
          await IOOverrides.runWithIOOverrides(() => save('turn $turn'), disk);
          await holds(history.current, history.versions, 'turn $turn');
          if (disk.left >= 0) break;
        } on FileSystemException {
          if (old == null) {
            expect(await DraftFolder(after).list(), isEmpty);
          } else {
            await holds(previous, versions, 'turn ${turn - 1}');
          }
          await save('again');
          await holds(history.current, history.versions, 'again');
        }
        stops++;
      }
      segments.add(
        await Directory('${after.path}/$id')
            .list()
            .where((FileSystemEntity file) => file.path.endsWith('.files'))
            .length,
      );
    }
    expect(stops, greaterThan(40));
    // The base and up to 32 edits.
    expect(segments, <int>[1, 2, 33, 2, 3, 4, 5, 1, 2]);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('two windows on one draft keep both versions', () async {
    final RevisionJournal journal = RevisionJournal();
    final History one = History(draftPack(20));
    final DraftWriter first = DraftWriter(DraftFolder(temp));
    await first.save(one, journal, 'first');
    final DraftFolder other = DraftFolder(temp);
    final StoredDraft seen = (await other.load(first.id))!;
    final RevisionJournal copy = RevisionJournal();
    final History two = copy.restore(seen.pack, seen.token, seen.history);
    final DraftWriter second = DraftWriter.opened(
      other,
      first.id,
      seen,
      copy.parents,
    );
    one.edit(one.current.remove('biomes/1.json'));
    two.edit(two.current.remove('biomes/2.json'));
    final List<String> messages = await Future.wait(<Future<String>>[
      first.save(one, journal, 'first'),
      second.save(two, copy, 'second'),
    ]);
    expect(messages.where((String text) => text.isEmpty), hasLength(1));
    expect(first.id, isNot(second.id));
    final DraftFolder fresh = DraftFolder(temp);
    expect((await fresh.list()).values.toSet(), <String>{'first', 'second'});
    expect((await fresh.load(first.id))!.pack.files, one.current.files);
    expect((await fresh.load(second.id))!.pack.files, two.current.files);
  });

  test('a full disk keeps the last draft and says so', () async {
    final RevisionJournal journal = RevisionJournal();
    final History history = History(draftPack(20));
    final DraftWriter writer = DraftWriter(DraftFolder(temp));
    await writer.save(history, journal, 'a');
    final Pack saved = history.current;
    history.edit(saved.write('biomes/1.json', <String, int>{'edit': 1}));
    await expectLater(
      IOOverrides.runWithIOOverrides(
        () => writer.save(history, journal, 'b'),
        _Disk(0, _full),
      ),
      throwsA(
        isA<StateError>().having(
          (StateError error) => error.message,
          'message',
          'There is no room for this draft.',
        ),
      ),
    );
    final DraftFolder fresh = DraftFolder(temp);
    expect(await fresh.list(), <String, String>{writer.id: 'a'});
    expect((await fresh.load(writer.id))!.pack.files, saved.files);
    expect(await writer.save(history, journal, 'b'), isEmpty);
    final StoredDraft stored = (await fresh.load(writer.id))!;
    expect(stored.pack.files, history.current.files);
    expect(
      RevisionJournal()
          .restore(stored.pack, stored.token, stored.history)
          .versions,
      hasLength(2),
    );
  });

  test('a denied folder is an error and not a silent loss', () async {
    final DraftFolder store = DraftFolder(Directory('${temp.path}/drafts'));
    final History history = History(draftPack(2));
    await Process.run('chmod', <String>['500', temp.path]);
    try {
      await expectLater(
        DraftWriter(store).save(history, RevisionJournal(), 'a'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await store.list(), isEmpty);
    } finally {
      await Process.run('chmod', <String>['700', temp.path]);
    }
  }, skip: Platform.isWindows);

  test('damage is found and leaves the other drafts usable', () async {
    final DraftFolder store = DraftFolder(temp);
    final DraftWriter good = DraftWriter(store);
    final List<String> ids = <String>[];
    for (int i = 0; i < 2; i++) {
      final DraftWriter writer = DraftWriter(store);
      ids.add(writer.id);
      await writer.save(History(draftPack(2)), RevisionJournal(), 'bad $i');
    }
    await good.save(History(draftPack(3)), RevisionJournal(), 'good');
    await for (final FileSystemEntity file in Directory(
      '${temp.path}/${ids.first}',
    ).list()) {
      if (file is! File || file.path.endsWith('head')) continue;
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      bytes[bytes.length - 3] ^= 1;
      await file.writeAsBytes(bytes);
    }
    await File('${temp.path}/${ids.last}/head').writeAsString('{');
    expect(await store.list(), <String, String>{
      ids.last: 'Damaged draft',
      ids.first: 'bad 0',
      good.id: 'good',
    });
    for (final String id in ids) {
      await expectLater(
        store.load(id),
        throwsA(isA<FormatException>()),
      );
    }
    expect(await store.load(good.id), isNotNull);
  });

  test('the size on disk stays close to the size of the pack', () async {
    final RevisionJournal journal = RevisionJournal();
    final History history = History(
      draftPack(4).write('objects/big.iob', Uint8List(400000)),
      maxBytes: 50000,
    );
    final DraftWriter writer = DraftWriter(DraftFolder(temp));
    await writer.save(history, journal, 'a');
    for (int turn = 0; turn < 100; turn++) {
      history.edit(
        history.current.write('objects/${turn % 3}.iob', Uint8List(10000 + turn)),
      );
      await writer.save(history, journal, 'a');
      expect(await bytesIn(temp), lessThan(2 * 430000));
      expect(
        await Directory('${temp.path}/${writer.id}').list().length,
        lessThan(45),
      );
    }
  });
}
