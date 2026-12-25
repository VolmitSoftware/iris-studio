import 'dart:convert';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/code_editor.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema_export.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio_desktop/studio_slots.dart';

import '../../app/test/folder_fake.dart';
import 'desk.dart';
import 'desktop_widgets.dart';
import 'repository_assets.dart';

class _Host extends DeskHost {
  @override
  FolderLinks? folders;

  /// What was opened, with the name of the editor.
  final List<(String, String)> opened = <(String, String)>[];
  List<String> programs = const <String>[];
  _Host(this.folders);

  @override
  Future<List<CodeEditor>> editors() async => <CodeEditor>[
    for (final String name in programs) _Editor(name, opened, workspace: name != 'Zed'),
  ];
}

class _Editor extends CodeEditor {
  final List<(String, String)> opened;
  const _Editor(super.name, this.opened, {required super.workspace});
  @override
  Future<void> open(String path) async => opened.add((name, path));
}

const String _biome = 'biomes/starter.json';
Uint8List _named(String name) => utf8.encode('{"name":"$name"}');

/// Studio at its first screen, with a pack in a folder.
class _Folder {
  final WidgetTester tester;
  final Pack start;
  final FakeFolders links;
  late final _Host host = _Host(links);
  late final Desk desk = Desk(tester, host: host);
  _Folder(this.tester, this.start, [Map<String, Uint8List>? files]) : links = FakeFolders(files ?? start.files);
  FakeFolder get disk => links.folder;

  static Pack starter() => (Creation(Foundation.blank)
        ..key = 'frost'
        ..name = 'Frost')
      .build()
      .write(_biome, _named('Starter'));

  Future<void> open({Size size = const Size(1500, 1000)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() async {
      final FontLoader font = FontLoader('Inter');
      for (final int weight in <int>[400, 500, 600, 700]) {
        font.addFont(rootBundle.load('packages/arcane_ui_flutter/lib/fonts/Inter-$weight.ttf'));
      }
      await font.load();
    });
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    await tester.pumpWidget(ArcaneApp(slots: studioSlots(), child: Studio(assets, host)));
    await desk.settle();
  }

  Future<void> link() async {
    await desk.press('Open folder');
    await until(() => desk.has('Linked folder'));
    await until(() => links.notes.isNotEmpty);
  }

  Future<void> until(bool Function() done) async {
    for (int i = 0; !done(); i++) {
      if (i > 400) fail('Waited too long');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await desk.settle();
  }

  /// Everything that has to happen after a change has time to.
  Future<void> rest() async {
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
  }

  /// The draft as other programs see it.
  Pack get pack => host.agent.draft!.current();
  Future<void> allowEdits() async {
    await desk.press('Agent access (MCP)');
    await desk.press('Edit draft');
    await desk.press('Close');
  }

  Future<void> edit(Pack Function(Pack) change) async {
    final Pack before = pack;
    final Future<String?> done = host.agent.draft!.edit!(before, change(before));
    await rest();
    expect(await done, isNull);
  }

  Future<void> close() async {
    await desk.close();
    await rest();
  }
}

void main() {
  testWidgets('an opened folder gets the edits of the draft', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    expect(app.pack.key, 'frost');
    expect(app.disk.writes, isEmpty);
    await app.edit((Pack pack) => pack.write(_biome, _named('Ice')).write('loot/a.json', _named('A')));
    expect(app.disk.disk, app.pack.files);
    expect(app.disk.writes.single.keys, unorderedEquals(<String>[_biome, 'loot/a.json']));
    expect(app.links.notes.values.single, app.pack.files);
    expect(app.desk.has('Saved'), isTrue);

    await app.desk.press('Undo');
    await app.rest();
    expect(app.disk.disk, app.start.files);
    await app.close();
    expect(app.disk.closed, isTrue);
  });

  testWidgets('outside changes arrive and undo leaves them alone', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    await app.edit((Pack pack) => pack.write(_biome, _named('Ice')));
    app.disk.change(<String, Uint8List?>{'loot/a.json': _named('A'), app.start.dimension: _named('Outside')});
    await app.rest();
    expect(app.pack.files['loot/a.json'], _named('A'));
    expect(app.pack.files[_biome], _named('Ice'));
    final int writes = app.disk.writes.length;
    await app.desk.press('Undo');
    await app.rest();
    expect(app.pack.files[_biome], _named('Starter'));
    expect(app.pack.files[app.start.dimension], _named('Outside'));
    expect(app.disk.writes.skip(writes).single.keys, <String>[_biome]);
    await app.close();
  });

  testWidgets('a hundred outside changes arrive at once', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    app.disk.change(<String, Uint8List?>{for (int i = 0; i < 100; i++) 'biomes/b$i.json': _named('B$i')});
    await app.until(() => app.pack.files.length == app.start.files.length + 100);
    expect(app.disk.writes, isEmpty);
    await app.close();
  });

  testWidgets('a change waits until an open panel is closed', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    await app.desk.press('Shortcuts');
    app.disk.change(<String, Uint8List?>{_biome: _named('Outside')});
    await app.rest();
    expect(app.pack.files[_biome], _named('Starter'));
    await app.desk.press('Close');
    await app.rest();
    expect(app.pack.files[_biome], _named('Outside'));
    await app.close();
  });

  testWidgets('files that changed on both sides are compared and chosen', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter().write('biomes/other.json', _named('Other')));
    await app.open();
    await app.link();
    await app.allowEdits();
    app.disk.refuse[_biome] = app.disk.refuse['biomes/other.json'] = 'No write permission';
    await app.edit((Pack pack) => pack.write(_biome, _named('Studio one')).write('biomes/other.json', _named('Studio two')));
    expect(app.desk.has('2 files not saved'), isTrue);
    await app.desk.press('2 files not saved');
    app.disk
      ..refuse.clear()
      ..change(<String, Uint8List?>{_biome: _named('Folder one'), 'biomes/other.json': _named('Folder two')});
    await app.rest();
    expect(app.disk.disk[_biome], _named('Folder one'));
    expect(app.pack.files[_biome], _named('Studio one'));
    expect(app.desk.has('2 conflicts'), isTrue);
    expect(app.desk.has('Keep Studio versions'), isTrue);
    expect(app.desk.has('Not saved   ·   2'), isFalse);
    await app.desk.press('Studio one');
    expect(app.desk.has('Import 1, keep 1'), isTrue);
    await app.desk.press('Import 1, keep 1');
    await app.rest();
    expect(app.disk.disk[_biome], _named('Folder one'));
    expect(app.disk.disk['biomes/other.json'], _named('Studio two'));
    expect(app.disk.disk, app.pack.files);
    expect(app.desk.has('2 conflicts'), isFalse);
    await app.close();
  });

  testWidgets('a refresh tries again what could not be written', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    app.disk.refuse[_biome] = 'No write permission';
    await app.edit((Pack pack) => pack.write(_biome, _named('Ice')));
    await app.desk.press('1 file not saved');
    expect(app.desk.has('No write permission'), isTrue);
    app.disk.refuse.clear();
    await app.desk.press('Refresh');
    await app.rest();
    expect(app.disk.disk[_biome], _named('Ice'));
    expect(app.desk.has('No write permission'), isFalse);
    await app.close();
  });

  testWidgets('a draft finds its folder again', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    await app.edit((Pack pack) => pack.write(_biome, _named('Ice')));
    await app.desk.press('Projects');
    await app.rest();
    expect(app.disk.closed, isTrue);
    app.disk.disk['loot/a.json'] = _named('A');
    final int opened = app.links.opened.length;
    await app.desk.press('Open folder');
    await app.until(() => app.links.opened.length > opened && app.desk.has('Linked folder'));
    await app.allowEdits();
    await app.rest();
    expect(app.links.notes, hasLength(1));
    expect(app.pack.files, app.disk.disk);
    expect(app.pack.files[_biome], _named('Ice'));
    expect(app.pack.files['loot/a.json'], _named('A'));
    await app.close();
  });

  testWidgets('a missing folder pauses everything and can be unlinked', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    app.disk.change(const <String, Uint8List?>{}, missing: true);
    await app.rest();
    await app.edit((Pack pack) => pack.write(_biome, _named('Ice')));
    expect(app.disk.writes, isEmpty);
    await app.desk.press('Folder not found');
    await app.desk.press('Unlink');
    await app.rest();
    expect(app.links.notes, isEmpty);
    expect(app.desk.has('Choose folder'), isTrue);
    expect(app.pack.files[_biome], _named('Ice'));
    await app.close();
  });

  testWidgets('a draft can be put into an empty folder', (WidgetTester tester) async {
    final Pack pack = _Folder.starter();
    final _Folder app = _Folder(tester, pack);
    await app.open();
    await app.link();
    await app.allowEdits();
    await app.desk.press('Linked folder');
    await app.desk.press('Unlink');
    await app.rest();
    app.disk.disk.clear();
    await app.desk.press('Choose folder');
    await app.rest();
    expect(app.disk.disk, pack.files);
    await app.close();
  });

  testWidgets('the project files know the name of the folder, and broken settings stay', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    app.disk
      ..path = '/packs/frost-work'
      ..project[zedFile] = utf8.encode('{ // mine\n}');
    await app.desk.press('Linked folder');
    await app.desk.press('VSCode and Zed files');
    final String workspace = workspaceFile('frost');
    await app.until(() => app.disk.project.containsKey(workspace));
    expect(utf8.decode(app.disk.project[zedFile]!), '{ // mine\n}');
    expect(utf8.decode(app.disk.project[workspace]!), contains('/frost-work/biomes/'));
    expect(find.textContaining('settings of Zed', findRichText: true), findsWidgets);
    expect(find.textContaining('settings of VSCode', findRichText: true), findsNothing);
    await app.close();
  });

  testWidgets('the project files keep up with the pack', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    await app.open();
    await app.link();
    await app.allowEdits();
    await app.edit((Pack pack) => pack.write('biomes/hard-frost.json', _named('Ice')));
    expect(app.disk.project, isEmpty);

    await app.desk.press('Linked folder');
    await app.desk.press('VSCode and Zed files');
    await app.until(() => app.disk.project.containsKey(editorLists));
    bool lists(String key) => utf8.decode(app.disk.project[editorLists]!).contains('"$key"');
    expect(lists('hard-frost'), isTrue);
    expect(lists('deep-frost'), isFalse);
    app.disk.projectWrites.clear();

    app.disk.change(<String, Uint8List?>{'biomes/deep-frost.json': _named('Snow')});
    await app.until(() => lists('deep-frost'));
    expect(app.disk.projectWrites.single, <String>{editorLists, zedFile});

    app.disk.projectWrites.clear();
    await app.edit((Pack pack) => pack.write('biomes/deep-frost.json', _named('Deep snow')));
    expect(app.disk.projectWrites, isEmpty);

    app.disk.project.clear();
    await app.edit((Pack pack) => pack.write('biomes/sand.json', _named('Sand')));
    expect(app.disk.project, isEmpty);
    await app.close();
  });

  testWidgets('editors open the folder with its project files', (WidgetTester tester) async {
    final _Folder app = _Folder(tester, _Folder.starter());
    app.host.programs = const <String>['VSCode', 'Zed'];
    await app.open();
    await app.link();
    await app.desk.press('Linked folder');
    await app.desk.press('Open in VSCode');
    await app.until(() => app.host.opened.isNotEmpty);
    expect(app.host.opened.single, ('VSCode', '/packs/frost/frost.code-workspace'));
    expect(app.disk.project.keys, containsAll(<String>[editorLists, 'frost.code-workspace', zedFile]));
    await app.desk.press('Open in Zed');
    await app.until(() => app.host.opened.length == 2);
    expect(app.host.opened.last, ('Zed', '/packs/frost'));
    await app.close();
  });

  testWidgets('a project without a folder gets one on the way to an editor', (WidgetTester tester) async {
    final Pack pack = _Folder.starter();
    final _Folder app = _Folder(tester, pack);
    app.host.programs = const <String>['VSCode'];
    await app.open();
    await app.link();
    await app.desk.press('Linked folder');
    await app.desk.press('Unlink');
    await app.rest();
    app.disk.disk.clear();
    await app.desk.press('Open in VSCode');
    await app.until(() => app.host.opened.isNotEmpty);
    await app.rest();
    expect(app.disk.disk, pack.files);
    expect(app.disk.project.keys, contains(editorLists));
    expect(app.desk.has('Unlink'), isTrue);
    await app.close();
  });

  testWidgets('without folders there is nothing to link', (WidgetTester tester) async {
    final _Host host = _Host(null);
    final Desk desk = Desk(tester, host: host);
    await desk.start(_Folder.starter());
    expect(desk.has('Linked folder'), isFalse);
    await desk.close();
  });
}
