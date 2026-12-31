import 'dart:convert';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/zip.dart';
import 'package:iris_studio_desktop/studio_slots.dart';

import '../../app/test/folder_fake.dart';
import '../../app/test/github_zip.dart';
import 'desk.dart';
import 'desktop_widgets.dart';
import 'repository_assets.dart';

const String _thirdSha = '1111111111111111111111111111111111111111';
const String _biome = 'biomes/starter.json', _new = 'biomes/new.json';
Uint8List _named(String name) => utf8.encode('{"name":"$name"}');

/// GitHub as it answers now. [commit] and [files] are its newest state.
class _GitHub extends DeskHost {
  String commit = firstSha;
  Map<String, Uint8List> files = (Creation(Foundation.blank)
        ..key = 'overworld'
        ..name = 'Overworld')
      .build()
      .write(_biome, <String, String>{'name': 'Starter'})
      .files;
  bool online = true;
  final List<Uri> requests = <Uri>[];
  @override
  bool readsArchives;
  @override
  FolderLinks? folders;
  _GitHub({this.readsArchives = true, this.folders});

  Uint8List get zip => githubZip(files, comment: commit);
  void push(Map<String, Uint8List> changed) {
    commit = secondSha;
    files = <String, Uint8List>{...files, ...changed};
  }

  @override
  Future<(int, Uint8List)> fetch(Uri address, {String? accept, required int limit, void Function(int bytes)? report}) async {
    requests.add(address);
    if (!online) throw Exception('No route to host');
    return (200, address.host == 'api.github.com' ? utf8.encode(commit) : zip);
  }

  /// The file that the user picks, when it is not the newest.
  Uint8List? chosen;
  @override
  Future<Uint8List?> pick(String extension) async => chosen ?? zip;
  @override
  Future<Map<String, Uint8List>> readArchive(Uint8List bytes) async => unzip(bytes);
  @override
  Future<void> erase(String key) async => saved.remove(key);
}

/// Studio at its first screen.
class _Start extends Desk {
  final _GitHub github;
  _Start(super.tester, this.github) : super(host: github);

  Future<void> begin({Size size = const Size(1500, 1000)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    await tester.pumpWidget(ArcaneApp(slots: studioSlots(), child: Studio(assets, github)));
    await settle();
  }

  Future<void> until(bool Function() done) async {
    for (int i = 0; !done(); i++) {
      if (i > 400) fail('Waited too long');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle();
  }

  /// Everything that has to happen after a change has time to.
  Future<void> rest() async {
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  Future<void> edit(Pack Function(Pack) change) async {
    final Pack before = pack;
    final Future<String?> done = host.agent.draft!.edit!(before, change(before));
    await rest();
    expect(await done, isNull);
  }

  /// Waits for the project, and shows the page with its [commit].
  Future<void> overview(String commit) async {
    await until(() => has('Map'));
    await place('Overview');
    expect(has(commit), isTrue);
  }

  /// Leaves the project and opens it again.
  Future<void> again() async {
    await until(() => has('Draft saved') || has('Saved'));
    await press('Projects');
    await until(() => has('Recent projects'));
  }

  String biome(String file) => (jsonDecode(utf8.decode(pack.files[file]!)) as Map<String, dynamic>)['name'] as String;
}

void main() {
  testWidgets('an official pack opens from GitHub and keeps its commit', (WidgetTester tester) async {
    final _Start app = _Start(tester, _GitHub());
    await app.begin();
    expect(<String>['Official packs', 'Overworld', 'Underworld', 'End'].every(app.has), isTrue);
    expect(app.github.requests, isEmpty);
    await app.press('Open Overworld from GitHub');
    await app.overview('Overworld 7a4c9b4');
    expect(app.github.requests.single.path, '/IrisDimensions/overworld/zip/refs/heads/master');
    await app.access();
    expect(app.pack.files.keys, unorderedEquals(app.github.files.keys));
    await app.place('History');
    expect(find.textContaining('Overworld 7a4c9b4', findRichText: true), findsOneWidget);
    await app.place('Overview');

    await app.again();
    expect(app.text('Overworld 7a4c9b4'), findsOneWidget);
    await app.press('overworld');
    await app.until(() => app.has('Draft saved'));
    expect(app.has('Overworld 7a4c9b4'), isTrue);
    // The project asks once what is new, and says so when it is asked again.
    expect(app.github.requests.last.host, 'api.github.com');
    await app.press('Overworld 7a4c9b4');
    await app.rest();
    expect(app.has('Overworld 7a4c9b4 is the newest commit.'), isTrue);
    await app.close();
  });

  testWidgets('a newer commit is one step for a project without own changes', (WidgetTester tester) async {
    final _Start app = _Start(tester, _GitHub());
    await app.begin();
    await app.press('Open Overworld from GitHub');
    await app.overview('Overworld 7a4c9b4');
    await app.again();
    app.github.push(<String, Uint8List>{_new: _named('New')});
    await app.press('overworld');
    await app.until(() => app.has('Update Overworld to c8aa75e'));
    await app.access();
    expect(app.pack.files.containsKey(_new), isFalse);
    await app.press('Update Overworld to c8aa75e');
    await app.until(() => app.has('Overworld c8aa75e'));
    expect((app.has('Cancel'), app.biome(_new)), (false, 'New'));
    await app.press('Undo');
    await app.rest();
    expect(app.pack.files.containsKey(_new), isFalse);
    expect(app.has('Update Overworld to c8aa75e'), isTrue);
    await app.press('Redo');
    await app.rest();
    expect(app.has('Overworld c8aa75e'), isTrue);
    await app.again();
    expect(app.has('Overworld c8aa75e'), isTrue);
    await app.close();
  });

  testWidgets('own changes are asked for and kept, or not', (WidgetTester tester) async {
    final _Start app = _Start(tester, _GitHub());
    await app.begin();
    await app.press('Open Overworld from GitHub');
    await app.overview('Overworld 7a4c9b4');
    await app.access();
    await app.edit((Pack pack) => pack.write(_biome, _named('Mine')).write('biomes/mine.json', _named('Mine too')));
    app.github.push(<String, Uint8List>{_new: _named('New'), _biome: _named('Theirs')});
    await app.press('Overworld 7a4c9b4');
    await app.until(() => app.has('Update Overworld to c8aa75e'));
    final Pack before = app.pack;

    await app.press('Update Overworld to c8aa75e');
    await app.until(() => app.has('Keep my changes'));
    expect((app.has('2 own changes'), app.has('Changed in both'), app.has('Added')), (true, true, true));
    await app.press('Cancel');
    expect(app.pack, before);

    await app.press('Update Overworld to c8aa75e');
    await app.until(() => app.has('Keep my changes'));
    await app.press('Keep my changes');
    await app.rest();
    expect((app.biome(_biome), app.biome('biomes/mine.json'), app.biome(_new)), ('Mine', 'Mine too', 'New'));
    expect(app.has('Overworld c8aa75e'), isTrue);

    await app.press('Undo');
    await app.press('Update Overworld to c8aa75e');
    await app.until(() => app.has('Discard my changes'));
    await app.press('Discard my changes');
    await app.rest();
    expect((app.biome(_biome), app.pack.files.containsKey('biomes/mine.json')), ('Theirs', false));
    await app.press('Undo');
    await app.rest();
    expect(app.biome(_biome), 'Mine');
    await app.close();
  });

  testWidgets('no network leaves the start page and an open project as they are', (WidgetTester tester) async {
    final _Start app = _Start(tester, _GitHub()..online = false);
    await app.begin();
    await app.press('Open Underworld from GitHub');
    await app.rest();
    expect((app.has('Could not reach GitHub.'), app.has('Official packs')), (true, true));
    app.github.online = true;
    await app.press('Open Overworld from GitHub');
    await app.overview('Overworld 7a4c9b4');
    await app.again();
    app.github.online = false;
    await app.press('overworld');
    await app.until(() => app.has('Draft saved'));
    await app.rest();
    expect((app.has('Overworld 7a4c9b4'), app.has('Could not reach GitHub.')), (true, false));
    await app.press('Overworld 7a4c9b4');
    await app.rest();
    expect(app.has('Could not reach GitHub.'), isTrue);
    await app.close();
  });

  testWidgets('a page that may not read the archive takes the downloaded ZIP', (WidgetTester tester) async {
    final _Start app = _Start(tester, _GitHub(readsArchives: false));
    await app.begin();
    await app.press('Open Overworld from GitHub');
    expect(app.has('Download ZIP'), isTrue);
    expect(app.github.requests, isEmpty);
    final Uint8List first = app.github.zip;
    app.github.files = <String, Uint8List>{'dimensions/underworld.json': _named('Underworld')};
    await tester.tap(app.named('Open ZIP').last);
    await app.rest();
    expect(app.has('This is not the ZIP of Overworld from GitHub.'), isTrue);
    app.github.files = unzip(first).map((String file, Uint8List bytes) => MapEntry<String, Uint8List>(file.substring(17), bytes));
    await tester.tap(app.named('Open ZIP').last);
    await app.overview('Overworld 7a4c9b4');
    expect(app.has('Download ZIP'), isFalse);

    app.github.push(<String, Uint8List>{_new: _named('New')});
    await app.press('Overworld 7a4c9b4');
    await app.until(() => app.has('Update Overworld to c8aa75e'));
    await app.press('Update Overworld to c8aa75e');
    expect(app.has('Download ZIP'), isTrue);
    // The ZIP of the last time changes nothing.
    final Uint8List newer = app.github.zip, latest = githubZip(app.github.files, comment: _thirdSha);
    app.github.chosen = first;
    await tester.tap(app.named('Open ZIP').last);
    await app.rest();
    expect(app.has('The project is at Overworld 7a4c9b4 already.'), isTrue);
    expect(app.has('Update Overworld to c8aa75e'), isTrue);
    app.github.chosen = newer;
    await app.press('Update Overworld to c8aa75e');
    await tester.tap(app.named('Open ZIP').last);
    await app.until(() => app.has('Overworld c8aa75e'));
    await app.access();
    expect(app.biome(_new), 'New');

    // GitHub got one more commit between the question and the download.
    await app.press('Undo');
    await app.until(() => app.has('Update Overworld to c8aa75e'));
    app.github
      ..commit = _thirdSha
      ..chosen = latest;
    await app.press('Update Overworld to c8aa75e');
    await tester.tap(app.named('Open ZIP').last);
    await app.until(() => app.has('Overworld 1111111'));
    await app.rest();
    expect(app.has('Update Overworld to c8aa75e'), isFalse);
    await app.press('Overworld 1111111');
    await app.rest();
    expect(app.has('Overworld 1111111 is the newest commit.'), isTrue);

    // Without an answer no commit is offered that may be older.
    await app.again();
    app.github
      ..online = false
      ..chosen = newer;
    await app.press('Open Overworld from GitHub');
    await tester.tap(app.named('Open ZIP').last);
    await app.overview('Overworld c8aa75e');
    await app.rest();
    expect(app.has('Update Overworld to 1111111'), isFalse);
    app.github.online = true;
    await app.press('Overworld c8aa75e');
    await app.until(() => app.has('Update Overworld to 1111111'));
    await app.close();
  });

  testWidgets('a project is removed after a question and its folder stays', (WidgetTester tester) async {
    final Pack frost = (Creation(Foundation.blank)
          ..key = 'frost'
          ..name = 'Frost')
        .build();
    final FakeFolders links = FakeFolders(frost.files);
    final _Start app = _Start(tester, _GitHub(folders: links));
    await app.begin();
    await app.press('Open folder');
    await app.until(() => app.has('Map'));
    await app.until(() => links.notes.isNotEmpty);
    await app.again();
    await app.until(() => app.has('packs/frost'));
    await app.press('Duplicate frost');
    await app.until(() => app.has('Draft saved'));
    await app.again();
    expect((app.has('frost'), app.has('frost (2)')), (true, true));
    expect(app.text('packs/frost'), findsOneWidget);
    expect(app.github.saved.keys.where((String key) => key.startsWith('workspace-')), hasLength(2));

    await app.press('Remove frost');
    expect((app.has('Remove project'), app.has('The folder stays: /packs/frost')), (true, true));
    await app.press('Cancel');
    expect(app.has('frost (2)'), isTrue);
    await app.press('Remove frost');
    await app.press('Remove');
    await app.rest();
    expect((app.has('frost'), app.has('frost (2)'), app.has('packs/frost')), (true, false, false));
    expect(links.notes, isEmpty);
    expect(links.disk, frost.files);
    expect(await app.github.drafts.list(), hasLength(1));
    expect(app.github.saved.keys.where((String key) => key.startsWith('workspace-')), hasLength(1));
    await app.close();
  });
}
