import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

import 'folder_fake.dart';

void main() {
  const String main = 'dimensions/frost.json', biome = 'biomes/snow.json', tree = 'objects/pine.iob';
  final RevisionJournal journal = RevisionJournal();
  Uint8List text(String value) => utf8.encode(value);
  final Pack start = Pack('frost', <String, Uint8List>{
    main: text('{"name":"Frost"}'),
    biome: text('{"name":"Snow"}'),
    tree: text('tree'),
  });

  FolderSync link(Pack local) => FolderSync(FakeFolder(local.files), base: local.files, disk: local.files);

  test('changes on one side go to the other', () {
    final FolderSync sync = link(start);
    final Pack local = start.write(biome, text('{"name":"Ice"}')).write('biomes/new.json', text('{}'));
    sync.receive(FolderNews(<String, Uint8List?>{tree: text('fir'), 'loot/a.json': text('{}')}));
    final FolderPlan plan = sync.plan(journal, local);
    expect(plan.incoming, <String, Uint8List?>{tree: text('fir'), 'loot/a.json': text('{}')});
    expect(plan.outgoing, <String, Uint8List?>{biome: local.files[biome], 'biomes/new.json': text('{}')});
    expect(plan.conflicts, isEmpty);
  });

  test('deletions go to the other side', () {
    final FolderSync sync = link(start);
    sync.receive(const FolderNews(<String, Uint8List?>{tree: null}));
    final FolderPlan plan = sync.plan(journal, start.remove(biome));
    expect(plan.incoming, <String, Uint8List?>{tree: null});
    expect(plan.outgoing, <String, Uint8List?>{biome: null});
  });

  test('a file changed on both sides waits for a choice and is not written', () {
    final FolderSync sync = link(start);
    final Pack local = start.write(biome, text('{"name":"Ice"}'));
    sync.receive(FolderNews(<String, Uint8List?>{biome: text('{"name":"Hail"}')}));
    FolderPlan plan = sync.plan(journal, local);
    expect(plan.incoming, isEmpty);
    expect(plan.outgoing, isEmpty);
    expect(plan.conflicts.single.path, biome);

    expect(sync.taken(plan.conflicts), <String, Uint8List?>{biome: text('{"name":"Hail"}')});
    sync.agree(<String>[biome]);
    plan = sync.plan(journal, local);
    expect(plan.conflicts, isEmpty);
    expect(plan.outgoing, <String, Uint8List?>{biome: local.files[biome]});
  });

  test('a file deleted on one side and changed on the other is a conflict', () {
    final FolderSync gone = link(start)..receive(const FolderNews(<String, Uint8List?>{biome: null}));
    final FolderPlan kept = gone.plan(journal, start.write(biome, text('{"name":"Ice"}')));
    expect(kept.conflicts.single.theirs, isNull);
    expect(kept.incoming.isEmpty && kept.outgoing.isEmpty, isTrue);

    final FolderSync changed = link(start)
      ..receive(FolderNews(<String, Uint8List?>{biome: text('{"name":"Hail"}')}));
    final FolderPlan removed = changed.plan(journal, start.remove(biome));
    expect(removed.conflicts.single.mine, isNull);
    expect(removed.incoming.isEmpty && removed.outgoing.isEmpty, isTrue);
  });

  test('the same edit on both sides needs nothing', () {
    final FolderSync sync = link(start)
      ..receive(FolderNews(<String, Uint8List?>{biome: text('{"name":"Ice"}')}));
    final FolderPlan plan = sync.plan(journal, start.write(biome, text('{"name":"Ice"}')));
    expect(plan.conflicts.isEmpty && plan.incoming.isEmpty && plan.outgoing.isEmpty, isTrue);
    expect(plan.same, <String>[biome]);
  });

  test('a rename that only changes case is one conflict when the other side edited the file', () {
    final FolderSync sync = link(start)
      ..receive(FolderNews(<String, Uint8List?>{tree: null, 'objects/Pine.iob': text('tree')}));
    expect(sync.plan(journal, start).incoming.keys, unorderedEquals(<String>[tree, 'objects/Pine.iob']));

    final Pack local = start.write(tree, text('fir'));
    FolderPlan plan = sync.plan(journal, local);
    final FolderConflict both = plan.conflicts.single;
    expect((both.mine, both.theirs), (tree, 'objects/Pine.iob'));
    expect(plan.incoming.isEmpty && plan.outgoing.isEmpty, isTrue);
    expect(local.edit(sync.taken(plan.conflicts)).files, <String, Uint8List>{
      ...start.remove(tree).files,
      'objects/Pine.iob': text('tree'),
    });

    sync.agree(both.paths);
    plan = sync.plan(journal, local);
    expect(plan.outgoing, <String, Uint8List?>{tree: text('fir'), 'objects/Pine.iob': null});
  });

  test('two new files whose names differ only in case are a conflict', () {
    final FolderSync sync = link(start)..receive(FolderNews(<String, Uint8List?>{'loot/Chest.json': text('{"a":1}')}));
    final FolderPlan plan = sync.plan(journal, start.write('loot/chest.json', text('{"b":2}')));
    expect(plan.conflicts.single.paths, <String>{'loot/chest.json', 'loot/Chest.json'});
    expect(plan.incoming.isEmpty && plan.outgoing.isEmpty, isTrue);
  });

  test('a file that cannot be read is never overwritten', () {
    final FolderSync sync = link(start)
      ..receive(const FolderNews(<String, Uint8List?>{}, unread: <String, String>{biome: 'Not valid JSON'}));
    final Pack local = start.write(biome, text('{"name":"Ice"}'));
    expect(sync.plan(journal, local).outgoing, isEmpty);
    expect(sync.plan(journal, local).waiting, <String>[biome]);

    sync.receive(FolderNews(<String, Uint8List?>{biome: text('{"name":"Hail"}')}));
    expect(sync.plan(journal, local).conflicts.single.path, biome);
  });

  test('nothing moves while the folder or its dimension is missing', () {
    final FolderSync sync = link(start)
      ..receive(const FolderNews(<String, Uint8List?>{main: null, biome: null, tree: null}));
    FolderPlan plan = sync.plan(journal, start.write('biomes/new.json', text('{}')));
    expect(plan.paused, isTrue);
    expect(plan.incoming.isEmpty && plan.outgoing.isEmpty && plan.conflicts.isEmpty, isTrue);
    sync.receive(FolderNews(start.files));
    expect(sync.plan(journal, start).paused, isFalse);
    sync.receive(const FolderNews(<String, Uint8List?>{}, missing: true));
    plan = sync.plan(journal, start.write(biome, text('{}')));
    expect(plan.paused, isTrue);
    expect(plan.outgoing, isEmpty);
  });

  test('hidden files and editor files of the draft stay out of the folder', () {
    final FolderSync sync = link(start);
    final Pack local = start.edit(<String, Uint8List?>{
      '.gitignore': text('x'),
      '.vscode/settings.json': text('{}'),
      'objects/.trash/a.iob': text('x'),
      'frost.code-workspace': text('{}'),
      'README.md': text('Frost'),
    });
    expect(sync.plan(journal, local).outgoing.keys, <String>['README.md']);
  });

  test('written files become the common state', () async {
    final FakeFolder folder = FakeFolder(start.files);
    final FolderSync sync = FolderSync(folder, base: start.files, disk: start.files);
    final Pack local = start.write(biome, text('{"name":"Ice"}')).remove(tree).write('loot/a.json', text('{}'));
    folder.refuse['loot/a.json'] = 'No write permission';
    await sync.write(sync.plan(journal, local).outgoing);
    expect(folder.disk, <String, Uint8List>{main: start.files[main]!, biome: local.files[biome]!});
    expect(sync.unsaved(sync.plan(journal, local)), <String, String>{'loot/a.json': 'No write permission'});
    expect(sync.plan(journal, local).outgoing.keys, <String>['loot/a.json']);

    folder.refuse.clear();
    await sync.write(sync.plan(journal, local).outgoing);
    expect(sync.unsaved(sync.plan(journal, local)), isEmpty);
    expect(sync.plan(journal, local).outgoing, isEmpty);
  });

  test('a refused file is no longer unsaved once the folder has the same or another version', () async {
    final FakeFolder folder = FakeFolder(start.files)..refuse[biome] = 'No write permission';
    final FolderSync sync = FolderSync(folder, base: start.files, disk: start.files);
    final Pack local = start.write(biome, text('{"name":"Ice"}'));
    await sync.write(sync.plan(journal, local).outgoing);
    expect(sync.unsaved(sync.plan(journal, local)), <String, String>{biome: 'No write permission'});
    sync.receive(FolderNews(<String, Uint8List?>{biome: text('{"name":"Hail"}')}));
    expect(sync.plan(journal, local).conflicts, hasLength(1));
    expect(sync.unsaved(sync.plan(journal, local)), isEmpty);
    sync.receive(FolderNews(<String, Uint8List?>{biome: local.files[biome]}));
    expect(sync.unsaved(sync.plan(journal, local)), isEmpty);
  });

  test('the main dimension of a folder has its name, or comes first', () {
    PackFiles files(List<String> names) =>
        PackFiles(<String, Uint8List>{for (final String name in names) 'dimensions/$name.json': text('{}')});
    expect(packIn(files(<String>['alpine', 'frost']), '/packs/frost/').key, 'frost');
    expect(packIn(files(<String>['frost', 'alpine']), r'C:\packs\work').key, 'alpine');
    expect(() => packIn(files(<String>[]), '/packs/frost'), throwsFormatException);
  });

  group('a link that is opened again', () {
    String hash(String value) => contentHash(text(value));
    final Map<String, String> last = <String, String>{
      main: contentHash(start.files[main]!),
      biome: contentHash(start.files[biome]!),
      tree: contentHash(start.files[tree]!),
    };
    FolderPlan reopen(
      Pack local,
      Map<String, Uint8List?> found, {
      Map<String, String?> writing = const <String, String?>{},
    }) {
      final Map<String, String> mine = <String, String>{
        for (final MapEntry<String, Uint8List> file in local.files.entries) file.key: contentHash(file.value),
      };
      final Map<String, String?> disk = <String, String?>{
        ...last,
        for (final MapEntry<String, Uint8List?> file in found.entries)
          file.key: file.value == null ? null : contentHash(file.value!),
      };
      final Map<String, String> agreed = agreedHashes(mine: mine, last: last, writing: writing, disk: disk);
      final PackFiles base = agreedFiles(local.files, mine, agreed);
      // The folder only reports what is different from the agreed content.
      found.removeWhere((String path, Uint8List? _) => disk[path] == agreed[path]);
      return (FolderSync(FakeFolder(const <String, Uint8List>{}), base: base, disk: base)..receive(FolderNews(found)))
          .plan(journal, local);
    }

    test('writes what Studio changed and takes in what the folder changed', () {
      final Pack local = start.write(biome, text('{"name":"Ice"}')).remove(tree);
      final FolderPlan plan = reopen(local, <String, Uint8List?>{'loot/a.json': text('{}')});
      expect(plan.outgoing, <String, Uint8List?>{biome: local.files[biome], tree: null});
      expect(plan.incoming.keys, <String>['loot/a.json']);
      expect(plan.conflicts, isEmpty);
    });

    test('finds files that both changed while Studio was closed', () {
      final Pack local = start.write(biome, text('{"name":"Ice"}'));
      final FolderPlan plan = reopen(local, <String, Uint8List?>{biome: text('{"name":"Hail"}')});
      expect(plan.conflicts.single.path, biome);
      expect(plan.outgoing, isEmpty);
    });

    test('knows its own write from before a crash', () {
      final Pack local = start.write(biome, text('{"name":"Sleet"}'));
      final Map<String, String?> writing = <String, String?>{biome: hash('{"name":"Ice"}')};
      final FolderPlan plan = reopen(local, <String, Uint8List?>{biome: text('{"name":"Ice"}')}, writing: writing);
      expect(plan.conflicts, isEmpty);
      expect(plan.outgoing, <String, Uint8List?>{biome: local.files[biome]});
    });

    test('takes its own write in when the draft is older than it', () {
      final FolderPlan plan = reopen(start, <String, Uint8List?>{biome: text('{"name":"Ice"}')},
          writing: <String, String?>{biome: hash('{"name":"Ice"}')});
      expect(plan.incoming, <String, Uint8List?>{biome: text('{"name":"Ice"}')});
    });

    test('continues a deletion that a crash cut short', () {
      final FolderPlan plan = reopen(start.remove(tree).remove(biome), <String, Uint8List?>{tree: null},
          writing: const <String, String?>{tree: null, biome: null});
      expect(plan.outgoing, <String, Uint8List?>{biome: null});
      expect(plan.conflicts.isEmpty && plan.incoming.isEmpty, isTrue);
    });
  });

  test('a first link compares both sides and keeps every difference', () async {
    final Pack folder = start.write(biome, text('{"name":"Hail"}')).remove(tree).write('loot/a.json', text('{}'));
    final Pack local = Pack.unzip(start.zip());
    final FolderPlan plan = (await FolderSync.first(FakeFolder(folder.files), local.files, folder.files)).plan(journal, local);
    expect(plan.conflicts.single.path, biome);
    expect(plan.incoming.keys, <String>['loot/a.json']);
    expect(plan.outgoing.keys, <String>[tree]);
  });

  test('a first link to an empty folder writes everything', () async {
    final PackFiles none = PackFiles(const <String, Uint8List>{});
    final FolderPlan plan = (await FolderSync.first(FakeFolder(none), start.files, none)).plan(journal, start);
    expect(plan.paused, isFalse);
    expect(plan.outgoing, start.files);
  });
}
