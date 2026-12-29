import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio_desktop/folder_access.dart';
import 'package:iris_studio_desktop/folder_look.dart';
import 'package:iris_studio_desktop/pack_folder.dart';

const String world = 'dimensions/frost.json', snow = 'biomes/snow.json', pine = 'objects/trees/pine.iob';
const String draft = 'pack-1';

Uint8List text(String value) => utf8.encode(value);

final Map<String, Uint8List> start = <String, Uint8List>{
  world: text('{"name":"Frost"}'),
  snow: text('{"name":"Snow"}'),
  pine: text('pine'),
};

/// One draft with its folder, the way the app keeps them the same.
class Follower {
  final FolderSync sync;
  final RevisionJournal journal = RevisionJournal();
  Pack pack;
  final List<FolderNews> news = <FolderNews>[];
  Follower(this.sync, this.pack) {
    sync.folder.onNews = (FolderNews found) {
      news.add(found);
      sync.receive(found);
    };
  }

  FolderPlan get plan => sync.plan(journal, pack);

  Future<void> exchange() async {
    FolderPlan now = plan;
    sync.agree(now.same);
    if (now.incoming.isNotEmpty) {
      pack = pack.edit(now.incoming);
      sync.agree(now.incoming.keys);
      now = plan;
    }
    if (now.outgoing.isNotEmpty) await sync.write(now.outgoing);
  }

  /// The draft was stored, and then the link was.
  Future<void> remember() => sync.folder.remember(draft);
}

/// Follows a folder that the system moved.
class MovedAccess implements FolderAccess {
  String? now;
  final List<String> left = <String>[];
  @override
  Future<String?> keep(String path) async => 'mark of $path';
  @override
  Future<(String, String)?> enter(String bookmark) async => now == null ? null : (now!, 'mark of $now');
  @override
  Future<void> leave(String path) async => left.add(path);
}

void main() {
  late Directory work, root;
  late PackFolders folders;
  final List<Follower> open = <Follower>[];

  setUp(() {
    work = Directory(Directory.systemTemp.createTempSync('iris-link-').resolveSymbolicLinksSync());
    root = Directory('${work.path}/frost')..createSync();
    folders = PackFolders(Directory('${work.path}/links'), choose: () async => root.path);
  });
  tearDown(() async {
    for (final Follower link in open) {
      link.sync.folder.close();
    }
    open.clear();
    // Windows can keep the directory open briefly after the watcher is cancelled.
    for (int attempt = 0; ; attempt++) {
      try {
        await work.delete(recursive: true);
        break;
      } on FileSystemException catch (error) {
        if (!Platform.isWindows || error.osError?.errorCode != 32 || attempt >= 10) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  File at(String path) => File('${root.path}/$path');
  void put(String path, String content) => at(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  void symlink(String path, String target) => Link('${root.path}/$path').createSync(target);
  void fill() => start.forEach((String path, Uint8List bytes) => at(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes));
  Map<String, String> onDisk() => <String, String>{
    for (final FileSystemEntity item in root.listSync(recursive: true, followLinks: false))
      if (item is File) item.path.substring(root.path.length + 1).replaceAll(r'\', '/'): item.readAsStringSync(),
  };
  Map<String, String> texts(Map<String, Uint8List> files) =>
      files.map((String path, Uint8List bytes) => MapEntry<String, String>(path, utf8.decode(bytes)));

  Future<Follower> link() async {
    final (LinkedFolder folder, PackFiles files) = await folders.open(root.path);
    final Pack pack = Pack('frost', files);
    final Follower link = Follower(await FolderSync.first(folder, pack.files, files), pack);
    open.add(link);
    await link.remember();
    return link;
  }

  Future<Follower> reopen(Pack pack, {String? path}) async {
    final ReopenedFolder last = (await folders.reopen(draft, pack.files, path: path))!;
    final Follower link = Follower(FolderSync.again(last)..receive(last.news), pack);
    open.add(link);
    return link;
  }

  Future<void> until(bool Function() done, [String what = 'the change']) async {
    final Stopwatch watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > const Duration(seconds: 15)) fail('Waited too long for $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  /// Long enough for the watcher to report what it saw.
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 1500));

  test('only a pack folder or an empty one opens', () async {
    expect((await folders.open(root.path)).$2, isEmpty);
    put('notes.txt', 'x');
    await expectLater(folders.open(root.path), throwsFormatException);
    root.deleteSync(recursive: true);
    root.createSync();
    fill();
    put('.git/HEAD', 'ref');
    put('.vscode/settings.json', '{}');
    put('frost.code-workspace', '{}');
    expect(texts((await folders.open(root.path)).$2), texts(start));
  });

  test('saving writes only what changed and leaves other files alone', () async {
    fill();
    put('.git/HEAD', 'ref');
    put('.vscode/settings.json', '{"mine":1}');
    final Follower one = await link();
    final DateTime before = at(world).lastModifiedSync();
    one.pack = one.pack.write(snow, text('{"name":"Ice"}')).remove(pine).write('loot/a/b.json', text('{}'));
    await one.exchange();
    expect(onDisk(), <String, String>{
      world: '{"name":"Frost"}',
      snow: '{"name":"Ice"}',
      'loot/a/b.json': '{}',
      '.git/HEAD': 'ref',
      '.vscode/settings.json': '{"mine":1}',
    });
    expect(at(world).lastModifiedSync(), before);
    expect(Directory('${root.path}/objects').existsSync(), isFalse);
    await settle();
    expect(one.news, isEmpty, reason: 'Studio must know its own writes');
  });

  test('takes in edits, new files and deletions of another program', () async {
    fill();
    final Follower one = await link();
    put(snow, '{"name":"Hail"}');
    put('loot/new/a.json', '{}');
    at(pine).deleteSync();
    await until(() => one.plan.incoming.length == 3);
    await one.exchange();
    expect(texts(one.pack.files), onDisk());
    expect(one.plan.conflicts, isEmpty);
  });

  test('takes in a file that an editor saves through a rename', () async {
    fill();
    final Follower one = await link();
    put('biomes/.snow.json.swp', 'x');
    put('biomes/snow.json~', '{"name":"Snow"}');
    File('${root.path}/biomes/4913').writeAsStringSync('{"name":"Hail"}');
    File('${root.path}/biomes/4913').renameSync(at(snow).path);
    await until(() => one.plan.incoming.isNotEmpty);
    expect(texts(one.plan.incoming.cast<String, Uint8List>()), <String, String>{snow: '{"name":"Hail"}'});
  });

  test('a file replaced twice at once arrives once with its last content', () async {
    fill();
    final Follower one = await link();
    await settle();
    put(snow, '{"name":"Hail"}');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    put(snow, '{"name":"Sleet"}');
    await until(() => one.news.isNotEmpty);
    await settle();
    expect(one.news, hasLength(1));
    expect(one.plan.incoming[snow], text('{"name":"Sleet"}'));
  });

  test('the times of a file that was just written do not stand for its content', () {
    put('loot/a.json', '{}');
    final FileStat now = at('loot/a.json').statSync();
    expect(FileMark.of(now, 'hash').fits(now), isFalse);
  });

  test('half-written JSON waits, and Studio does not write over it', () async {
    fill();
    final Follower one = await link();
    put(snow, '{\n"name":');
    await until(() => one.sync.unread.isNotEmpty);
    expect(one.sync.unread, <String, String>{snow: 'Not valid JSON, line 2'});
    expect(one.pack.files[snow], start[snow]);
    one.pack = one.pack.write(snow, text('{"name":"Ice"}'));
    await one.exchange();
    expect(at(snow).readAsStringSync(), '{\n"name":');

    put(snow, '{\n"name":"Hail"}');
    await until(() => one.sync.unread.isEmpty);
    expect(one.plan.conflicts.single.path, snow);
    await one.exchange();
    expect(at(snow).readAsStringSync(), '{\n"name":"Hail"}');
    expect(utf8.decode(one.pack.files[snow]!), '{"name":"Ice"}');
  });

  test('a write stops when the file changed a moment ago', () async {
    fill();
    final Follower one = await link();
    one.sync.folder.onNews = null;
    one.pack = one.pack.write(snow, text('{"name":"Ice"}')).remove(pine);
    put(snow, '{"name":"Hail"}');
    put(pine, 'fir');
    await one.exchange();
    expect(at(snow).readAsStringSync(), '{"name":"Hail"}');
    expect(at(pine).readAsStringSync(), 'fir');
    expect(one.sync.unsaved(one.plan), isEmpty);
    one.sync.folder.onNews = one.sync.receive;
    await until(() => one.plan.conflicts.length == 2);
  });

  test('a branch switch with hundreds of files comes in as a whole', () async {
    fill();
    for (int i = 0; i < 700; i++) {
      put('objects/many/$i.iob', 'a$i');
    }
    final Follower one = await link();
    for (int i = 0; i < 700; i++) {
      if (i.isEven) {
        at('objects/many/$i.iob').deleteSync();
      } else {
        put('objects/many/$i.iob', 'b$i');
      }
      if (i % 100 == 0) put('biomes/branch$i.json', '{}');
    }
    await until(() => one.plan.incoming.length == 707, '707 changes, got ${one.plan.incoming.length}');
    await one.exchange();
    expect(texts(one.pack.files), onDisk());
  });

  test('a whole folder moved in or out is seen', () async {
    fill();
    final Follower one = await link();
    final Directory outside = Directory('${work.path}/outside/deep')..createSync(recursive: true);
    File('${outside.path}/a.iob').writeAsStringSync('a');
    outside.parent.renameSync('${root.path}/objects/moved');
    Directory('${root.path}/objects/trees').renameSync('${work.path}/trees');
    await until(() => one.plan.incoming.length == 2);
    expect(one.plan.incoming, <String, Uint8List?>{'objects/moved/deep/a.iob': text('a'), pine: null});
  });

  test('a deleted folder pauses the link until it is back', () async {
    fill();
    final Follower one = await link();
    root.renameSync('${work.path}/gone');
    await until(() => one.sync.missing, 'the folder to be missed');
    expect(one.plan.paused, isTrue);
    one.pack = one.pack.write(snow, text('{"name":"Ice"}'));
    await one.exchange();
    expect(root.existsSync(), isFalse);

    Directory('${work.path}/gone').renameSync(root.path);
    put('loot/a.json', '{}');
    await until(() => !one.sync.missing, 'the folder to be found');
    await one.exchange();
    expect(onDisk(), <String, String>{...texts(start), snow: '{"name":"Ice"}', 'loot/a.json': '{}'});
    expect(texts(one.pack.files), onDisk());
    put('loot/b.json', '{}');
    await until(() => one.plan.incoming.isNotEmpty, 'a change after the folder is back');
  });

  test('an emptied folder does not empty the draft', () async {
    fill();
    final Follower one = await link();
    for (final FileSystemEntity item in root.listSync()) {
      item.deleteSync(recursive: true);
    }
    await until(() => one.plan.paused);
    await one.exchange();
    expect(texts(one.pack.files), texts(start));
    expect(onDisk(), isEmpty);
  });

  test('links are not followed, neither for reading nor for writing', () async {
    fill();
    final Directory outside = Directory('${work.path}/outside')..createSync();
    File('${outside.path}/secret.iob').writeAsStringSync('secret');
    final Follower one = await link();
    symlink('objects/shared', outside.path);
    symlink('loot.json', '${outside.path}/secret.iob');
    await until(() => one.sync.unread.length == 2);
    expect(one.plan.incoming, isEmpty);
    one.pack = one.pack.write('objects/shared/new.iob', text('mine')).write('loot.json', text('{}'));
    await one.exchange();
    expect(outside.listSync(), hasLength(1));
    expect(File('${outside.path}/secret.iob').readAsStringSync(), 'secret');
    expect(one.sync.unsaved(one.plan)['objects/shared/new.iob'], 'Linked files are not supported');

    // A folder of the pack that turns into a link keeps its files in the draft.
    Directory('${root.path}/objects/trees').renameSync('${outside.path}/trees');
    symlink('objects/trees', '${outside.path}/trees');
    await until(() => one.sync.unread.containsKey(pine));
    one.pack = one.pack.write(pine, text('fir'));
    await one.exchange();
    expect(File('${outside.path}/trees/pine.iob').readAsStringSync(), 'pine');
    expect(one.pack.files.containsKey(pine), isTrue);
    await expectLater(folders.open(root.path), throwsFormatException);
  }, skip: Platform.isWindows);

  test('renames that only change case go both ways', () async {
    fill();
    final Follower one = await link();
    at(pine).renameSync('${root.path}/objects/trees/Pine.iob');
    await until(() => one.plan.incoming.isNotEmpty);
    await one.exchange();
    expect(one.pack.files.keys, unorderedEquals(<String>[world, snow, 'objects/trees/Pine.iob']));

    one.pack = one.pack.edit(<String, Uint8List?>{
      'objects/trees/Pine.iob': null, 'objects/Trees/PINE.iob': text('taller'),
      snow: null, 'biomes/Snow.json': one.pack.files[snow],
    });
    await one.exchange();
    expect(one.sync.unsaved(one.plan), isEmpty);
    expect(onDisk(), <String, String>{
      world: '{"name":"Frost"}', 'biomes/Snow.json': '{"name":"Snow"}', 'objects/Trees/PINE.iob': 'taller',
    });
    await settle();
    expect(one.plan.incoming.isEmpty && one.plan.outgoing.isEmpty, isTrue);
  });

  test('a file without write permission stays, is reported and is tried again', () async {
    fill();
    final Follower one = await link();
    Process.runSync('chmod', <String>['444', at(snow).path]);
    one.pack = one.pack.write(snow, text('{"name":"Ice"}')).write('loot/a.json', text('{}'));
    await one.exchange();
    expect(one.sync.unsaved(one.plan), <String, String>{snow: 'No write permission'});
    expect(at(snow).readAsStringSync(), '{"name":"Snow"}');
    expect(at('loot/a.json').readAsStringSync(), '{}');
    Process.runSync('chmod', <String>['640', at(snow).path]);
    await settle();
    final int heard = one.news.length;
    one.sync.folder.look();
    await until(() => one.news.length > heard, 'an answer without changes');
    await one.exchange();
    expect(one.sync.unsaved(one.plan), isEmpty);
    expect(at(snow).readAsStringSync(), '{"name":"Ice"}');
    expect(at(snow).statSync().mode & 0x1ff, 0x1a0, reason: 'The new file keeps the permissions');
  }, skip: Platform.isWindows);

  test('a full stop between two writes is finished after the restart', () async {
    fill();
    final Follower one = await link();
    final Pack pack = one.pack = one.pack
        .write(snow, text('{"name":"Ice"}'))
        .write(pine, text('fir'))
        .write('loot/a.json', text('{}'));
    // The notes of the write are there, but only the first file arrived.
    await one.exchange();
    one.sync.folder.close();
    at(pine).writeAsStringSync('pine');
    at('loot/a.json').deleteSync();
    put('biomes/.studio-0badcafe.tmp', '{"na');
    at('biomes/.studio-0badcafe.tmp').setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));

    final Follower two = await reopen(pack);
    expect(two.plan.conflicts, isEmpty);
    expect(two.plan.incoming, isEmpty);
    await two.exchange();
    expect(texts(pack.files), onDisk());
  });

  test('an edit after a write that was not noted is no conflict', () async {
    fill();
    final Follower one = await link();
    one.pack = one.pack.write(snow, text('{"name":"Ice"}'));
    await one.exchange();
    one.sync.folder.close();
    final Follower two = await reopen(one.pack.write(snow, text('{"name":"Sleet"}')));
    expect(two.plan.conflicts, isEmpty);
    await two.exchange();
    expect(at(snow).readAsStringSync(), '{"name":"Sleet"}');
  });

  test('changes on both sides while Studio was closed are compared', () async {
    fill();
    final Follower one = await link();
    await one.remember();
    one.sync.folder.close();
    put(snow, '{"name":"Hail"}');
    put('loot/a.json', '{}');
    final Follower two = await reopen(one.pack.write(snow, text('{"name":"Ice"}')).remove(pine));
    expect(two.plan.conflicts.single.path, snow);
    await two.exchange();
    expect(onDisk(), <String, String>{world: '{"name":"Frost"}', snow: '{"name":"Hail"}', 'loot/a.json': '{}'});
    expect(utf8.decode(two.pack.files[snow]!), '{"name":"Ice"}');
  });

  test('a link finds its folder again after it moved', () async {
    final MovedAccess access = MovedAccess();
    folders = PackFolders(Directory('${work.path}/links'), choose: () async => null, access: access);
    fill();
    final Follower one = await link();
    one.sync.folder.close();
    root = root.renameSync('${work.path}/elsewhere');
    access.now = root.path;
    final Follower two = await reopen(one.pack.write(snow, text('{"name":"Ice"}')));
    expect(two.sync.folder.path, root.path);
    await two.exchange();
    expect(at(snow).readAsStringSync(), '{"name":"Ice"}');
    two.sync.folder.close();
    await until(() => access.left.length == 1);
    expect(access.left, <String>[root.path]);
  });

  test('a folder that is not there can be chosen again', () async {
    fill();
    final Follower one = await link();
    one.sync.folder.close();
    root = root.renameSync('${work.path}/elsewhere');
    final Pack pack = one.pack.write(snow, text('{"name":"Ice"}'));
    final Follower lost = await reopen(pack);
    expect(lost.sync.missing && lost.plan.paused, isTrue);
    lost.sync.folder.close();
    final Follower two = await reopen(pack, path: root.path);
    await two.exchange();
    expect(at(snow).readAsStringSync(), '{"name":"Ice"}');
    await two.remember();
    expect(await folders.draftOf(root.path), draft);
  });

  test('a folder belongs to the draft that was linked last', () async {
    fill();
    expect(await folders.draftOf(root.path), isNull);
    final Follower one = await link();
    expect(await folders.draftOf('${root.path}/.'), draft);
    await one.sync.folder.remember('pack-2');
    expect(await folders.draftOf(root.path), 'pack-2');
    expect(await folders.reopen(draft, one.pack.files), isNull);
    await folders.forget('pack-2');
    expect(await folders.draftOf(root.path), isNull);
  });

  test('the place of every linked draft is known without opening one', () async {
    expect(await folders.places(), isEmpty);
    fill();
    await link();
    Directory('${work.path}/links/pack-2').createSync(recursive: true);
    File('${work.path}/links/pack-2/folder.json').writeAsStringSync('{');
    expect(await folders.places(), <String, String>{draft: root.path});
    await folders.forget(draft);
    expect(await folders.places(), isEmpty);
  });

  test('editor files are written beside the pack and are not news', () async {
    fill();
    put('.zed/settings.json', '{"mine":1}');
    put('.iris/schema/biome.json', '{"v":1}');
    final Follower one = await link();
    final LinkedFolder folder = one.sync.folder;
    final Map<String, Uint8List> present = await folder.readProject(<String>['.zed/settings.json', 'frost.code-workspace']);
    expect(texts(present), <String, String>{'.zed/settings.json': '{"mine":1}'});
    final Map<String, Uint8List> files = <String, Uint8List>{
      '.zed/settings.json': text('{"mine":1,"a":1}'),
      '.iris/schema/biome.json': text('{"v":2}'),
      'frost.code-workspace': text('{}'),
    };
    await folder.writeProject(files, present);
    expect(onDisk(), <String, String>{...texts(start), ...texts(files)});
    put('.zed/settings.json', '{"mine":2}');
    await expectLater(folder.writeProject(files, present), throwsFormatException);
    expect(at('.zed/settings.json').readAsStringSync(), '{"mine":2}');
    await settle();
    expect(one.news, isEmpty);
  });
}
