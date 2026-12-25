import 'dart:typed_data';

import 'package:flutter/widgets.dart' show EditableText, Size;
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
  Future<void> wall() async {
    host.agent.draft!.reveal('', 'Objects');
    await settle();
  }

  Future<void> packWall() async {
    await wall();
    await press('Edit in Pack');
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

  testWidgets('the view shows every object, by folder and by name', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.wall();
    for (final String name in <String>['Grey', 'Red', 'Oak', 'Tent #0', 'Tent #2', '1 × 3 × 1', '1 × 5 × 1']) {
      expect(desk.has(name), isTrue, reason: name);
    }
    await desk.press('objects/rocks');
    expect((desk.has('Grey'), desk.has('Oak'), desk.has('Tent #0')), (true, false, false));
    await tester.enterText(find.byType(EditableText).first, 'red');
    await desk.settle();
    expect((desk.has('Grey'), desk.has('Red')), (false, true));
    await desk.close();
  });

  testWidgets('an object opens beside the wall, and its variant opens in Pack', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.wall();
    await desk.press('Tent #2');
    expect((desk.has('Close'), desk.has('Grey')), (true, true));
    expect(desk.text('#2'), findsWidgets);
    await desk.press('Edit in Pack');
    expect(desk.has('Hierarchy'), isTrue);
    expect(find.textContaining('· #2'), findsOneWidget);
    await desk.close();
  });

  testWidgets('a phone shows the object alone with a way back', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester, size: const Size(390, 844));
    await desk.wall();
    await desk.press('Grey');
    expect((desk.has('Back to Objects'), desk.has('Red')), (true, false));
    await desk.press('Back to Objects');
    expect(desk.has('Red'), isTrue);
    await desk.close();
  });

  testWidgets('deleting says what still uses the objects', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.packWall();
    await desk.press('Select');
    await desk.press('Select Grey');
    await desk.press('Select Tent #1');
    expect(desk.has('2 selected'), isTrue);
    await desk.press('Delete');
    expect(desk.has('1 object and 1 recipe with all variants'), isTrue);
    expect(desk.has('This will leave 1 broken reference.'), isTrue);
    expect(desk.has('Meadow'), isTrue);
    await desk.tap(desk.named('Delete'));
    expect(desk.objects, <String>{'objects/rocks/red.iob', 'objects/trees/oak.iob'});
    expect(desk.pack.files.containsKey('procedural/tent.json'), isFalse);
    await desk.close();
  });

  testWidgets('selected objects go into one placement of a biome', (WidgetTester tester) async {
    final (Desk desk, _) = await _open(tester);
    await desk.packWall();
    await desk.press('Select');
    for (final String name in <String>['Red', 'Tent #0', 'Tent #2']) {
      await desk.press('Select $name');
    }
    await desk.press('Place');
    await desk.press('Meadow');
    final List<dynamic> placements = desk.pack.read('biomes/meadow.json')['objects'] as List<dynamic>;
    expect(placements, hasLength(2));
    expect((placements.last as Map<String, dynamic>)['place'], <String>['rocks/red', 'procedural/tent#0', 'procedural/tent#2']);
    await desk.close();
  });

  testWidgets('dropped builds become objects of a folder', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    await desk.wall();
    host.held!(true);
    await desk.settle();
    expect(desk.has('Drop to import objects'), isTrue);
    host.drop!(<NamedFile>[
      (name: 'Grey.schem', bytes: objectSchematic(_object('stone', 2))),
      (name: 'old.iob', bytes: _object('no_such_block')),
      (name: 'broken.nbt', bytes: Uint8List(3)),
    ]);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await desk.settle();
    expect(desk.has('Drop to import objects'), isFalse);
    expect(desk.has('minecraft:no_such_block'), isTrue);
    await desk.press('Choose folder');
    await desk.press('rocks');
    expect(desk.has('1 name in use'), isTrue);
    await desk.press('Import 2 objects');
    expect(desk.objects, containsAll(<String>['objects/rocks/grey-2.iob', 'objects/rocks/old.iob', 'objects/rocks/grey.iob']));
    expect(readBuild('a.iob', desk.pack.files['objects/rocks/grey-2.iob']!, air: true).states, <String, int>{'minecraft:stone': 2});
    expect((desk.has('2 selected'), desk.has('Deselect Old')), (true, true));
    await desk.close();
  });

  testWidgets('an import can replace what has the name', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    await desk.packWall();
    await desk.press('objects/rocks');
    host.next = <NamedFile>[(name: 'red.iob', bytes: _object('dirt', 4))];
    await desk.press('Import');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await desk.settle();
    await desk.press('Replace');
    await desk.press('Import 1 object');
    expect(desk.objects, hasLength(3));
    expect(desk.pack.files['objects/rocks/red.iob'], host.next.single.bytes);
    expect(desk.has('Replace object'), isTrue);
    await desk.close();
  });

  testWidgets('one object is saved as a file and several as a ZIP', (WidgetTester tester) async {
    final (Desk desk, _Files host) = await _open(tester);
    Future<void> export(List<String> names, String button) async {
      await desk.wall();
      await desk.press('Select');
      for (final String name in names) {
        await desk.press('Select $name');
      }
      await desk.press('Export');
      await desk.press(button);
      for (int turn = 0; turn < 100 && desk.has(button); turn++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await desk.settle();
      }
      expect(desk.has(button), isFalse, reason: 'the panel closes');
      await desk.press('Done');
    }

    await export(<String>['Red'], 'Save file');
    expect(readBuild('red.schem', host.written['red.schem']!, air: true).states, <String, int>{'minecraft:granite': 1});
    await export(<String>['Red', 'Oak', 'Tent #1'], 'Save ZIP with 3 objects');
    expect(unzip(host.written['test-objects.zip']!).keys, <String>['rocks/red.schem', 'trees/oak.schem', 'tent-1-sketch.schem']);
    await desk.close();
  });
}
