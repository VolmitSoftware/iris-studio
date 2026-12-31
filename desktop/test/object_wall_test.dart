import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Size;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_build.dart';
import 'package:iris_studio/object_import.dart' show NamedFile;
import 'package:iris_studio/object_jobs.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/zip.dart';

import '../../app/test/smooth_iris.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

Uint8List _object(String block, [int height = 1]) => encodeFixedObject(1, height, 1, <Voxel>[
  for (int y = 0; y < height; y++) (x: 0, y: y - height ~/ 2, z: 0, block: 'minecraft:$block'),
]);

/// Hands over builds and keeps what is saved.
class _Files extends DeskHost {
  List<NamedFile> next = <NamedFile>[];
  final Map<String, Uint8List> written = <String, Uint8List>{};
  void Function(bool held)? held;
  void Function(List<NamedFile> files)? drop;

  @override
  Future<List<NamedFile>> pickAll(List<String> extensions, {bool many = true}) async => many ? next : next.take(1).toList();
  @override
  void watchDrops({void Function(bool held)? over, void Function(List<NamedFile> files)? drop}) {
    held = over;
    this.drop = drop;
  }

  @override
  Future<bool> save(String name, Uint8List data) async {
    written[name] = data;
    return true;
  }
}

Pack _pack() => (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build()
    .edit(<String, Uint8List?>{
      'objects/bushes/fern.iob': _object('fern'),
      'objects/rocks/grey.iob': _object('stone', 3),
      'objects/rocks/red.iob': _object('granite'),
      'objects/trees/oak.iob': _object('oak_log', 5),
    })
    .write('procedural/tent.json', <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'variants': 3})
    .write('biomes/meadow.json', <String, dynamic>{
      'name': 'Meadow',
      'objects': <dynamic>[
        <String, dynamic>{'place': <String>['rocks/grey']},
      ],
    });

Future<(Desk, _Files)> _open(WidgetTester tester, {bool engine = false, Size size = const Size(1500, 1000)}) async {
  final _Files host = _Files();
  final Desk desk = Desk(tester, engine: engine, host: host);
  await desk.start(_pack(), size: size);
  return (desk, host);
}

extension on Desk {
  /// Selects objects by the list that they are on.
  Future<void> select(Map<String, List<String>> names) async {
    await show(names.keys.first);
    await press('Select');
    for (final MapEntry<String, List<String>> list in names.entries) {
      await show(list.key);
      for (final String name in list.value) {
        await press('Select $name');
      }
    }
  }

  Set<String> get objects => pack.files.keys.where((String path) => path.startsWith('objects/')).toSet();
}

void main() {
  // A load that one test begins does not end in the clock of the next.
  setUpAll(() async {
    final LocalSketches sketches = smoothSketches();
    final Uint8List object = _object('granite');
    await sketches.schematic(object).result;
    await sketches.build('red.iob', object, air: true).result;
  });

  testWidgets('each list shows its objects, by folder and by name', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    const Map<String, List<String>> lists = <String, List<String>>{
      'Trees': <String>['Oak', 'Tent #0', 'Tent #2', '1 × 5 × 1'],
      'Plants and rocks': <String>['Fern', 'Grey', 'Red', '1 × 3 × 1'],
    };
    for (final String place in lists.keys) {
      await desk.show(place);
      lists.forEach((String list, List<String> names) {
        for (final String name in names) {
          expect(desk.here(name), list == place, reason: '$name on $place');
        }
      });
    }
    await desk.press('All folders');
    await desk.press('objects/rocks');
    expect((desk.here('Grey'), desk.here('Red'), desk.here('Fern')), (true, true, false));
    await desk.fill('Filter plants and rocks', 'red');
    expect((desk.here('Grey'), desk.here('Red')), (false, true));
    // Another list starts without the search of the last one.
    await desk.show('Trees');
    expect((desk.here('Oak'), desk.here('Tent #0')), (true, true));
    await desk.close();
  });

  testWidgets('a card opens its object on the Design tab, at its variant', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.show('Trees');
    await desk.press('Tent #2');
    expect(desk.has('Graph'), isTrue);
    expect(find.textContaining('· #2'), findsOneWidget);
    await desk.close();
  });

  testWidgets('a phone shows the object alone with a way back', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester, size: const Size(390, 844));
    await desk.show('Plants and rocks');
    await desk.press('Grey');
    expect((desk.has('Replace object'), desk.has('Red')), (true, false));
    desk.host.onKey!('MOUSEBACK', false, false);
    await desk.settle();
    expect((desk.has('Replace object'), desk.has('Red')), (false, true));
    await desk.close();
  });

  testWidgets('deleting says what still uses the objects', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.select(<String, List<String>>{
      'Plants and rocks': <String>['Grey'],
      'Trees': <String>['Tent #1'],
    });
    expect(desk.has('2 selected'), isTrue);
    await desk.press('Delete');
    expect(desk.has('Delete 2 files'), isTrue);
    expect(desk.has('This will leave 1 broken reference.'), isTrue);
    expect(desk.has('Meadow'), isTrue);
    await desk.tap(desk.named('Delete'));
    expect(desk.objects, <String>{'objects/bushes/fern.iob', 'objects/rocks/red.iob', 'objects/trees/oak.iob'});
    expect(desk.pack.files.containsKey('procedural/tent.json'), isFalse);
    await desk.close();
  });

  testWidgets('selected objects go into one placement of a biome', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.select(<String, List<String>>{
      'Plants and rocks': <String>['Red'],
      'Trees': <String>['Tent #0', 'Tent #2'],
    });
    await desk.press('Place');
    await desk.press('Meadow');
    final List<dynamic> placements = desk.pack.read('biomes/meadow.json')['objects'] as List<dynamic>;
    expect(placements, hasLength(2));
    expect((placements.last as Map<String, dynamic>)['place'], <String>['rocks/red', 'procedural/tent#0', 'procedural/tent#2']);
    await desk.close();
  });

  testWidgets('dropped builds become objects of a folder', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    await desk.show('Trees');
    host.held!(true);
    await desk.settle();
    expect(desk.has('Drop to import'), isTrue);
    host.drop!(<NamedFile>[
      (name: 'Grey.schem', bytes: objectSchematic(_object('stone', 2))),
      (name: 'old.iob', bytes: _object('no_such_block')),
      (name: 'broken.nbt', bytes: Uint8List(3)),
    ]);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await desk.settle();
    expect(desk.has('Drop to import'), isFalse);
    expect(desk.has('minecraft:no_such_block'), isTrue);
    await desk.press('Choose folder');
    await desk.press('rocks');
    expect(desk.has('1 name in use'), isTrue);
    await desk.press('Import 2 objects');
    expect(desk.objects, containsAll(<String>['objects/rocks/grey-2.iob', 'objects/rocks/old.iob', 'objects/rocks/grey.iob']));
    expect(readBuild('a.iob', desk.pack.files['objects/rocks/grey-2.iob']!, air: true).states, <String, int>{'minecraft:stone': 2});
    expect((desk.has('2 selected'), desk.has('Deselect Grey 2')), (true, true));
    await desk.close();
  });

  testWidgets('an import goes to the folder of the grid, and the grid shows where it went', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    host.next = <NamedFile>[for (final String name in <String>['one', 'two']) (name: '$name.iob', bytes: _object('dirt', 4))];
    Future<void> bring() async {
      await desk.press('New object');
      await desk.press('Import');
      await desk.press('Import objects');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await desk.settle();
    }

    await bring();
    await desk.press('Choose folder');
    await desk.fill('Search choices', 'crates');
    await desk.press('Use crates');
    await desk.press('Import 2 objects');
    expect(desk.objects, containsAll(<String>['objects/crates/one.iob', 'objects/crates/two.iob']));
    await desk.press('Done');
    await bring();
    await desk.press('Import 2 objects');
    expect(desk.objects, containsAll(<String>['objects/crates/one-2.iob', 'objects/crates/two-2.iob']));

    // An object that was opened since then has another folder.
    await desk.press('Done');
    await desk.show('Trees');
    await desk.press('Oak');
    await bring();
    await desk.press('Choose folder');
    await desk.press('crates');
    await desk.press('Import 2 objects');
    expect((desk.has('2 selected'), desk.has('Deselect One 3')), (true, true));
    await desk.close();
  });

  testWidgets('an import can replace what has the name', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    await desk.show('Plants and rocks');
    host.next = <NamedFile>[(name: 'red.iob', bytes: _object('dirt', 4))];
    await desk.press('New plant or rock');
    await desk.press('Import');
    await desk.press('Import objects');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await desk.settle();
    await desk.press('Choose folder');
    await desk.press('rocks');
    await desk.press('Replace');
    await desk.press('Import 1 object');
    expect(desk.objects, hasLength(4));
    expect(desk.pack.files['objects/rocks/red.iob'], host.next.single.bytes);
    expect(desk.has('Replace object'), isTrue);
    await desk.close();
  });

  testWidgets('one object is saved as a file and several as a ZIP', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    Future<void> export(Map<String, List<String>> names, String button) async {
      await desk.select(names);
      await desk.press('Export');
      await desk.press(button);
      for (int turn = 0; turn < 100 && desk.has(button); turn++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await desk.settle();
      }
      expect(desk.has(button), isFalse, reason: 'the panel closes');
      await desk.press('Done');
    }

    await export(<String, List<String>>{'Plants and rocks': <String>['Red']}, 'Save file');
    expect(readBuild('red.schem', host.written['red.schem']!, air: true).states, <String, int>{'minecraft:granite': 1});
    await export(<String, List<String>>{'Plants and rocks': <String>['Red'], 'Trees': <String>['Oak', 'Tent #1']}, 'Save ZIP with 3 objects');
    expect(unzip(host.written['test-objects.zip']!).keys, <String>['rocks/red.schem', 'trees/oak.schem', 'tent-1-sketch.schem']);
    await desk.close();
  });
}
