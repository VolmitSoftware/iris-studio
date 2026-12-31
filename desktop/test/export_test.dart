import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Size, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_options.dart' show exportTargets;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/schema_export.dart';

import 'desk.dart';

/// Keeps what Studio exports, and answers like Iris.
class _Exports extends DeskHost {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<(ExportRequest, Pack)> requests = <(ExportRequest, Pack)>[];
  Json report = <String, dynamic>{'errors': <String>[], 'warnings': <String>[], 'entries': 7};
  Completer<void>? wait;
  Object? failure;

  @override
  Future<bool> save(String name, Uint8List data) async {
    files[name] = data;
    return true;
  }

  @override
  Future<ExportResult> prepareExport(Pack source, ExportRequest request, {Report? report}) async {
    requests.add((request, source));
    await wait?.future;
    if (failure case final Object failure?) throw failure;
    return ExportResult(this.report, request.kind.writes ? Uint8List(2048) : null);
  }

  @override
  bool get canExportFolder => true;
}

Json _limit(String? topic, String text, [List<(String, String)> places = const <(String, String)>[]]) => <String, dynamic>{
  'id': text,
  'topic': ?topic,
  'text': text,
  'places': <Json>[
    for (final (String resource, String message) in places) <String, dynamic>{'resource': resource, 'message': message},
  ],
};

void main() {
  final Pack hills =
      (Creation(Foundation.standard)
            ..key = 'hills'
            ..name = 'Stone hills')
          .build();
  final String biome = hills.files.keys.firstWhere((String path) => path.startsWith('biomes/')).replaceFirst('.json', '');
  final Pack pack = hills
      .write('biomes/spare.json', <String, dynamic>{'name': 'Spare', 'derivative': 'minecraft:plains'})
      .write('objects/old/rock.iob', Uint8List(1500));

  /// Sets a switch whose name is on screen.
  Future<void> turn(Desk desk, String name, bool value) {
    final Finder whole = find.ancestor(of: desk.text(name), matching: find.byWidgetPredicate((Widget it) => '${it.runtimeType}' == 'StudioSwitch'));
    return desk.tap(find.descendant(of: whole.first, matching: desk.text(value ? 'True' : 'False')));
  }

  Future<(Desk, _Exports)> open(WidgetTester tester, {Pack? of, Size size = const Size(1500, 1000)}) async {
    final _Exports host = _Exports();
    final Desk desk = Desk(tester, host: host);
    await desk.start(of ?? pack, size: size);
    await desk.show('Export');
    return (desk, host);
  }

  testWidgets('unused files are listed with their size and left out of the ZIP', (WidgetTester tester) async {
    final (Desk desk, _Exports host) = await open(tester);
    expect(desk.text('Remove unused files'), findsOneWidget);
    expect(desk.has('Unused files'), isFalse);
    await tester.runAsync(() async {
      await desk.press('Save ZIP');
    });
    await desk.settle();
    expect(Pack.unzip(host.files['hills.zip']!).files.keys, contains('objects/old/rock.iob'));

    await turn(desk, 'Remove unused files', true);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await desk.settle();
    expect(find.textContaining('2 files'), findsOneWidget);
    expect(find.textContaining('KB'), findsOneWidget);
    await desk.press('Unused files');
    expect(find.textContaining('Spare'), findsWidgets);
    await tester.runAsync(() async {
      await desk.press('Save ZIP');
    });
    await desk.settle();
    expect(Pack.unzip(host.files['hills.zip']!).files.keys, unorderedEquals(hills.files.keys));
    await desk.close();
  });

  testWidgets('Overview lists an object that nothing names beside the other unused files', (WidgetTester tester) async {
    final (Desk desk, _) = await open(tester);
    await desk.show('Overview');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await desk.settle();
    await desk.press('Unused files   2');
    expect(find.text('Rock'), findsWidgets);
    expect(find.text('Spare'), findsWidgets);
    await desk.close();
  });

  testWidgets('the ZIP holds the project files of VSCode and Zed when asked', (WidgetTester tester) async {
    final (Desk desk, _Exports host) = await open(tester);
    await turn(desk, 'VSCode and Zed files', true);
    await tester.runAsync(() async {
      await desk.press('Save ZIP');
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await desk.settle();
    expect(Pack.unzip(host.files['hills.zip']!).files.keys, containsAll(<String>[workspaceFile('hills'), zedFile]));
    await desk.close();
  });

  testWidgets('the datapack panel shows by topic what will differ', (WidgetTester tester) async {
    final (Desk desk, _Exports host) = await open(tester);
    host.report = <String, dynamic>{
      'errors': <String>[],
      'warnings': <String>[],
      'limits': <Json>[
        _limit('RIVERS', 'Rivers cross instead of joining', <(String, String)>[('dimensions/hills/hydrology', 'Tributaries cross')]),
        _limit('SURFACE', 'Some blocks are replaced', <(String, String)>[
          for (int block = 1; block <= 6; block++) (biome, 'Block $block becomes stone'),
          ('dimensions/hills', 'The bedrock is flat'),
          ('minecraft:stronghold', 'Strongholds keep their stone'),
          ('', 'Two files were left out'),
        ]),
        _limit(null, 'Something that only a newer Iris knows'),
      ],
    };
    host.wait = Completer<void>();
    await desk.press('Minecraft datapack');
    expect(host.requests.single.$1.kind, ExportKind.limits);
    expect(desk.has('Rivers'), isFalse);
    host.wait!.complete();
    await desk.settle();
    for (final String shown in <String>['Rivers', 'Rivers cross instead of joining', 'Surface', 'Other', 'Something that only a newer Iris knows']) {
      expect(desk.text(shown), findsOneWidget, reason: shown);
    }
    // Without a place there is no list to open.
    expect(desk.text('1 file'), findsOneWidget);
    expect(desk.has('Details of Something that only a newer Iris knows'), isFalse);
    expect(desk.text('2 files  ·  9 messages'), findsOneWidget);
    await desk.press('Details of Some blocks are replaced');
    final String name = (jsonDecode(utf8.decode(pack.files['$biome.json']!)) as Json)['name'] as String;
    expect(find.textContaining(name), findsWidgets);
    for (final String said in <String>['Block 4 becomes stone', 'The bedrock is flat', 'minecraft:stronghold', 'Strongholds keep their stone', 'Two files were left out']) {
      expect(desk.text(said), findsOneWidget, reason: said);
    }
    expect(desk.text('Block 5 becomes stone'), findsNothing);
    await desk.press('Show 2 more');
    expect(desk.text('Block 6 becomes stone'), findsOneWidget);

    // Closing and opening asks nothing again, another version does.
    await desk.press('Cancel');
    await desk.press('Minecraft datapack');
    expect(host.requests, hasLength(1));
    expect(desk.has('Rivers'), isTrue);
    await desk.press(exportTargets.first);
    expect(host.requests, hasLength(2));
    await desk.close();
  });

  testWidgets('a failed check says why and can run again', (WidgetTester tester) async {
    final (Desk desk, _Exports host) = await open(tester);
    host.failure = StateError('Iris stopped');
    await desk.press('Minecraft datapack');
    expect(find.textContaining('Iris stopped'), findsWidgets);
    host
      ..failure = null
      ..report = <String, dynamic>{'errors': <String>[], 'warnings': <String>[], 'limits': <Json>[]};
    await desk.press('Check again');
    expect(desk.text('None'), findsOneWidget);
    await desk.close();
  });

  testWidgets('all formats share their options', (WidgetTester tester) async {
    final (Desk desk, _Exports host) = await open(tester);
    await turn(desk, 'Remove unused files', true);
    await desk.press('Compile .iris');
    await turn(desk, 'Minify JSON', false);
    await tester.runAsync(() async {
      await desk.press('Build and review');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await desk.settle();
    final (ExportRequest request, Pack source) = host.requests.single;
    expect(request.arguments, <String>['package', 'false']);
    expect(source.files.keys, unorderedEquals(hills.files.keys));
    expect(desk.has('Save hills.iris'), isTrue);
    await desk.press('Close');
    await desk.press('Compile .iris');
    expect(find.textContaining('2 files'), findsWidgets);
    await desk.close();
  });

  testWidgets('only the compiled pack hides the names of the objects', (WidgetTester tester) async {
    final Pack grown = hills
        .write('objects/ruin/old-hall.iob', encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]))
        .write('$biome.json', <String, dynamic>{
      ...hills.read('$biome.json'),
      'objects': <Object>[<String, Object>{'place': <String>['ruin/old-hall']}],
    });
    final (Desk desk, _Exports host) = await open(tester, of: grown);
    Future<Pack> build(String format) async {
      await desk.press(format);
      await tester.runAsync(() async {
        await desk.press('Build and review');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await desk.settle();
      await desk.press('Close');
      return host.requests.last.$2;
    }

    bool named(Pack pack) =>
        pack.files.containsKey('objects/ruin/old-hall.iob') && utf8.decode(pack.files['$biome.json']!).contains('ruin/old-hall');
    expect(named(await build('Compile .iris')), isTrue);
    await desk.press('Compile .iris');
    await turn(desk, 'Hide object names', true);
    await desk.press('Cancel');
    final Pack hidden = await build('Compile .iris');
    expect(named(hidden), isFalse);
    expect(hidden.files.keys.where((String path) => path.endsWith('.iob')), hasLength(1));
    expect(utf8.decode(hidden.files['$biome.json']!), isNot(contains('old-hall')));
    expect(named(await build('Minecraft datapack')), isTrue);
    expect(named(desk.pack), isTrue);
    await tester.runAsync(() async {
      await desk.press('Save ZIP');
    });
    await desk.settle();
    expect(named(Pack.unzip(host.files['hills.zip']!)), isTrue);
    await desk.close();
  });
}
