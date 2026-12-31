import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';

import 'editing.dart';

class _Host extends EditingHost {
  final Map<String, String> files = <String, String>{};
  @override
  Future<bool> save(String name, Uint8List data) async {
    files[name] = utf8.decode(data);
    return true;
  }
}

Uint8List _object(int width, int height, int depth) =>
    encodeFixedObject(width, height, depth, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]);

/// Each biome places two objects and its region a recipe.
Pack _pack() {
  Pack pack = (Creation(Foundation.overworld)
        ..key = 'test'
        ..name = 'Test')
      .build()
      .write('objects/rock/small.iob', _object(3, 2, 3))
      .write('objects/rock/tall.iob', _object(4, 20, 4))
      .write('procedural/oak.json', recipeTemplate(recipeTemplates.first));
  Pack place(Pack pack, String file, List<Json> rows) => pack.write(file, <String, dynamic>{...pack.read(file), 'objects': rows});
  for (final String file in pack.files.keys.toList()) {
    if (file.startsWith('biomes/')) {
      pack = place(pack, file, <Json>[
        <String, dynamic>{'place': <String>['rock/small'], 'chance': .5, 'density': 3},
        <String, dynamic>{'place': <String>['rock/tall', 'rock/gone'], 'chance': .0625, 'density': 1},
      ]);
    } else if (file.startsWith('regions/')) {
      pack = place(pack, file, <Json>[
        <String, dynamic>{'place': <String>['procedural/oak'], 'chance': .25, 'density': 2},
      ]);
    }
  }
  return pack;
}

void main() {
  Future<(EditingDesk, _Host)> map(WidgetTester tester, Size size) async {
    final _Host host = _Host();
    final EditingDesk desk = EditingDesk(tester, engine: false, host: host);
    await desk.start(_pack(), size: size);
    await desk.show('Map');
    for (int i = 0; i < 40 && !desk.has('Objects in view'); i++) {
      await desk.settle();
    }
    await desk.pressHere('Objects in view');
    for (int i = 0; i < 40 && !desk.has('50.0%'); i++) {
      await desk.settle();
    }
    return (desk, host);
  }

  double top(EditingDesk desk, String name) => desk.tester.getTopLeft(desk.named(name).first).dy;

  testWidgets('the objects of the area are beside the map with their placement', (WidgetTester tester) async {
    final (EditingDesk desk, _Host _) = await map(tester, const Size(1500, 1000));
    expect(desk.has('Small'), isTrue);
    expect(desk.has('3 × 2 × 3'), isTrue);
    expect(desk.has('50.0%'), isTrue);
    expect(desk.has('Oak'), isTrue);
    expect(desk.has('Missing'), isTrue);
    expect(desk.has('Edit Objects 2'), isTrue);
    // A long name of a biome is cut off in the row.
    expect(tester.widgetList<Semantics>(find.byType(Semantics)).map((Semantics it) => it.properties.tooltip), contains(endsWith('  ·  Objects 2')));

    expect(top(desk, 'Small'), lessThan(top(desk, 'Tall')));
    await desk.pressHere('Size');
    expect(top(desk, 'Tall'), lessThan(top(desk, 'Small')));
    await desk.close();
  });

  testWidgets('a click opens the object, and another one its placement', (WidgetTester tester) async {
    final (EditingDesk desk, _Host _) = await map(tester, const Size(1500, 1000));
    await desk.pressHere('Tall');
    expect(desk.host.agent.draft!.selection()['path'], 'objects/rock/tall.iob');
    expect(desk.has('Save list'), isFalse);
    // The list is still open.
    await desk.show('Map');
    for (int i = 0; i < 40 && !desk.has('Edit Objects 2'); i++) {
      await desk.settle();
    }
    await desk.pressHere('Edit Objects 2');
    expect(desk.has('Objects 2'), isTrue);
    await desk.close();
  });

  testWidgets('the list can be searched and saved with every size', (WidgetTester tester) async {
    final (EditingDesk desk, _Host host) = await map(tester, const Size(1500, 1000));
    await desk.fill('Search objects', 'oak');
    expect(desk.has('Small'), isFalse);
    expect(desk.has('Oak'), isTrue);
    await desk.pressHere('Save list');
    for (int i = 0; i < 40 && host.files.isEmpty; i++) {
      await desk.settle();
    }
    final List<String> lines = const LineSplitter().convert(host.files['test-objects.csv']!);
    expect(lines.first, startsWith('Object,Name,Width,Height,Depth,'));
    expect(lines[1], startsWith('procedural/oak.json,Oak,'));
    expect(int.parse(lines[1].split(',')[3]), greaterThan(1));
    expect(lines[1], contains(',Objects 1,0.25,2,'));
    await desk.close();
  });

  testWidgets('another layer and an edit keep the list true', (WidgetTester tester) async {
    final (EditingDesk desk, _Host _) = await map(tester, const Size(1500, 1000));
    await desk.pressHere('Regions');
    await desk.settle();
    expect(desk.has('Small'), isTrue);
    expect(desk.has('Oak'), isTrue);
    Pack edited = desk.pack;
    for (final String file in edited.files.keys.where((String file) => file.startsWith('regions/')).toList()) {
      edited = edited.write(file, <String, dynamic>{...edited.read(file)}..remove('objects'));
    }
    desk.host.agent.draft!.edit!(desk.pack, edited);
    for (int i = 0; i < 40 && desk.has('Oak'); i++) {
      await desk.settle();
    }
    expect(desk.has('Oak'), isFalse);
    expect(desk.has('Small'), isTrue);
    await desk.close();
  });

  testWidgets('the legend and the list take turns', (WidgetTester tester) async {
    final (EditingDesk desk, _Host _) = await map(tester, const Size(1500, 1000));
    expect(desk.has('Drag to measure   ·   Middle-drag to pan'), isFalse);
    await desk.pressHere('Legend');
    await desk.settle();
    expect(desk.has('Drag to measure   ·   Middle-drag to pan'), isTrue);
    expect(desk.has('Save list'), isFalse);
    await desk.pressHere('Objects in view');
    await desk.settle();
    expect(desk.has('Drag to measure   ·   Middle-drag to pan'), isFalse);
    expect(desk.has('Save list'), isTrue);
    await desk.pressHere('Objects in view');
    await desk.settle();
    expect(desk.has('Save list'), isFalse);
    await desk.close();
  });

  testWidgets('the list opens over the map on a phone', (WidgetTester tester) async {
    final (EditingDesk desk, _Host _) = await map(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(desk.has('Objects in view'), isTrue);
    expect(desk.has('Small'), isTrue);
    await desk.pressHere('Tall');
    expect(desk.has('Save list'), isFalse);
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
