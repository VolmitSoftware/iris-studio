import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/object_import.dart' show NamedFile;
import 'package:iris_studio/pack.dart';

import '../../app/test/mod_fixture.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

/// A mod with an ore, a tree, a biome, a structure, blocks and items. The biome has the key of the ore.
Uint8List _tin([String version = '1.0']) => jarOf(<String, Object>{
  'fabric.mod.json': <String, Object>{'id': 'tin', 'name': 'Tin and more', 'version': version},
  'assets/tin/lang/en_us.json': <String, String>{
    'block.tin.tin_ore': 'Tin Ore', 'item.tin.spoon': 'Tin Spoon', 'biome.tin.hills': 'Tin Hills',
  },
  for (final String block in <String>['tin_ore', 'tin_block', 'tin_log'])
    'assets/tin/blockstates/$block.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{'model': 'tin:block/$block'}}},
  'assets/tin/models/item/spoon.json': <String, Object>{'parent': 'minecraft:item/generated'},
  'data/tin/worldgen/placed_feature/hills.json': placedJson(oreJson('tin:tin_ore')),
  'data/tin/worldgen/placed_feature/oak.json': placedJson(<String, Object>{
    'type': 'minecraft:tree',
    'config': <String, Object>{
      'trunk_provider': <String, Object>{'type': 'minecraft:simple_state_provider', 'state': <String, Object>{'Name': 'tin:tin_log'}},
      'foliage_provider': <String, Object>{'type': 'minecraft:simple_state_provider', 'state': <String, Object>{'Name': 'tin:tin_block'}},
      'trunk_placer': <String, Object>{'type': 'minecraft:straight_trunk_placer', 'base_height': 4, 'height_rand_a': 2, 'height_rand_b': 0},
      'foliage_placer': <String, Object>{'type': 'minecraft:blob_foliage_placer', 'radius': 2, 'offset': 0, 'height': 3},
      'minimum_size': <String, Object>{'type': 'minecraft:two_layers_feature_size', 'limit': 1, 'lower_size': 0, 'upper_size': 1},
    },
  }),
  'data/tin/worldgen/biome/hills.json': biomeJson(temperature: 0.5),
  'data/tin/worldgen/structure/hut.json': <String, Object>{'type': 'minecraft:jigsaw', 'biomes': 'tin:hills'},
});

class _ModHost extends DeskHost {
  List<NamedFile> picked = <NamedFile>[(name: 'tin.jar', bytes: _tin())];
  final List<Completer<ModBuild>> builds = <Completer<ModBuild>>[];
  void Function(List<NamedFile> files)? drop;

  @override
  Future<List<NamedFile>> pickAll(List<String> extensions, {bool many = true}) async => picked;

  @override
  Future<ModBuild> buildMod(ModPart part, String key, ModJar jar, Pack pack) {
    builds.add(Completer<ModBuild>());
    return builds.last.future;
  }

  @override
  void watchDrops({void Function(bool held)? over, void Function(List<NamedFile> files)? drop}) => this.drop = drop;
}

Pack _pack() => (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build()
    .write('biomes/meadow.json', <String, dynamic>{
      'name': 'Meadow',
      'layers': <Json>[
        <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:stone'}]},
      ],
    })
    .write('regions/starter.json', <String, dynamic>{'name': 'Starter', 'landBiomes': <String>['starter', 'meadow']})
    .write('loot/chest.json', <String, dynamic>{'name': 'Chest', 'loot': <Json>[]});

void main() {
  late _ModHost host;
  Future<Desk> added(WidgetTester tester, {Size size = const Size(1500, 1000)}) async {
    host = _ModHost();
    final Desk desk = Desk(tester, host: host);
    await desk.start(_pack());
    await desk.design('biomes/meadow.json');
    await desk.press('Back to Pack');
    await desk.press('Mods and datapacks');
    await desk.press('Add mod or datapack');
    await desk.settle();
    tester.view.physicalSize = size;
    await desk.settle();
    return desk;
  }

  /// The biomes of the mod do not name the oak, so it needs one of the pack.
  Future<void> plantOak(Desk desk) async {
    await desk.press('Oak: Iris');
    await desk.press('Select Biome Meadow');
    await desk.press('Add to 1 biome');
  }

  ModBuild oak({List<String> notes = const <String>[]}) => ModBuild(
    files: <String, Object>{'objects/tin/oak_1.iob': Uint8List.fromList(<int>[1]), 'trees/tin/oak.json': <String, dynamic>{'name': 'Oak'}},
    entries: const <Json>[<String, dynamic>{'place': <String>['tin/oak_1']}],
    list: 'objects',
    notes: notes,
  );

  testWidgets('a jar gets a page with what it has', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    for (final String section in <String>['Ores', 'Trees', 'Biomes', 'Structures', 'Blocks', 'Items']) {
      expect(desk.named(section), findsOneWidget, reason: section);
    }
    expect(desk.named('Plants'), findsNothing);
    expect(desk.has('1.0  ·  Mod'), isTrue);
    expect(desk.has('Open Tin and more'), isTrue);
    await desk.press('Blocks');
    expect(desk.has('Tin Ore'), isTrue);
    await tester.enterText(find.byType(EditableText).first, 'log');
    await desk.settle();
    expect(desk.has('Tin Log'), isTrue);
    expect(desk.has('Tin Ore'), isFalse);
    await desk.close();
  });

  testWidgets('a feature is switched off, and undo switches it on', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    final Pack before = desk.pack;
    await desk.press('Tin Hills: Off');
    expect(identical(desk.pack, before), isFalse);
    await desk.press('Undo');
    expect(identical(desk.pack, before), isTrue);
    await desk.close();
  });

  testWidgets('a tree is built while the person goes on', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    await desk.press('Trees');
    await plantOak(desk);
    expect(desk.has('Building'), isTrue);
    await desk.press('Structures');
    await desk.press('Hut: Off');
    final Pack edited = desk.pack;
    host.builds.single.complete(oak(notes: const <String>['No beehives', 'Four variants']));
    await desk.settle();
    expect(desk.pack.files['objects/tin/oak_1.iob'], <int>[1]);
    expect(desk.pack.files[desk.pack.dimension], isNot(_pack().files['dimensions/test.json']));
    await desk.press('Trees');
    expect(desk.has('Building'), isFalse);
    expect(desk.has('No beehives  ·  Four variants'), isTrue);
    await desk.press('About Oak');
    expect(desk.has('Four variants'), isTrue);
    expect(desk.has('Files'), isTrue);
    await desk.press('Close');
    await desk.press('Undo');
    expect(identical(desk.pack, edited), isTrue);
    expect(desk.has('No beehives  ·  Four variants'), isFalse);
    await desk.press('Redo');
    expect(desk.has('No beehives  ·  Four variants'), isTrue);
    await desk.close();
  });

  testWidgets('a build that was taken back, or whose mod is gone, changes nothing', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    await desk.press('Trees');
    await plantOak(desk);
    await desk.press('Oak: Mod');
    final Pack before = desk.pack;
    host.builds.single.complete(oak());
    await desk.settle();
    expect(identical(desk.pack, before), isTrue);

    await plantOak(desk);
    await desk.press('Remove Tin and more');
    final Pack removed = desk.pack;
    host.builds.last.complete(oak());
    await desk.settle();
    expect(identical(desk.pack, removed), isTrue);
    expect(desk.has('Open Tin and more'), isFalse);
    await desk.press('Undo');
    expect(desk.has('Open Tin and more'), isTrue);
    await desk.close();
  });

  testWidgets('a refused build says why', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    await desk.press('Trees');
    await plantOak(desk);
    host.builds.single.complete(const ModBuild(refusal: 'Its trunk is drawn by code'));
    await desk.settle();
    expect(desk.has('Oak: Its trunk is drawn by code'), isTrue);
    expect(desk.has('Building'), isFalse);
    await desk.close();
  });

  testWidgets('a biome goes into a region and opens its file', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    await desk.press('Biomes');
    await desk.press('Add Tin Hills to region');
    await desk.press('Add to 1 region');
    expect(desk.has('Building'), isTrue);
    await desk.press('Stop building Tin Hills');
    host.builds.single.complete(const ModBuild(files: <String, Object>{'biomes/tin/hills.json': <String, dynamic>{}}));
    await desk.settle();
    expect(desk.has('Remove Tin Hills'), isFalse);

    await desk.press('Add Tin Hills to region');
    await desk.press('Add to 1 region');
    host.builds.last.complete(const ModBuild(
      files: <String, Object>{'biomes/tin/hills.json': <String, dynamic>{'layers': <Json>[<String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'tin:tin_block'}]}]}},
      notes: <String>['Without its icebergs'],
    ));
    await desk.settle();
    expect(String.fromCharCodes(desk.pack.files['biomes/tin/hills.json']!), contains('tin:tin_block'));
    await desk.press('About Tin Hills');
    expect(desk.has('Without its icebergs'), isTrue);
    await desk.press('Close');
    expect(desk.has('Remove Tin Hills'), isTrue);
    await desk.press('Open Tin Hills');
    expect(desk.has('Update Tin and more from a file'), isFalse);
    await desk.close();
  });

  testWidgets('chosen blocks are mixed into a palette and items go into loot', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    await desk.press('Blocks');
    await desk.press('Select');
    await desk.press('Select Tin Ore');
    await desk.press('Select Tin Block');
    await desk.press('Mix in');
    expect(desk.has('2 blocks'), isTrue);
    await tester.tap(find.textContaining('Mix into').last);
    await desk.settle();
    final Pack mixed = desk.pack;
    bool holds(String block) => mixed.files.entries.any(
      (MapEntry<String, Uint8List> file) => file.key.endsWith('.json') && String.fromCharCodes(file.value).contains('"$block"'),
    );
    expect(holds('tin:tin_ore') && holds('tin:tin_block'), isTrue);
    expect(desk.has('Select'), isTrue);

    await desk.press('Items');
    await desk.press('Add Tin Spoon to loot');
    await desk.press('Add to 1 table');
    expect(String.fromCharCodes(desk.pack.files['loot/chest.json']!), contains('tin:spoon'));
    await desk.close();
  });

  testWidgets('files without content and other mods are refused', (WidgetTester tester) async {
    final Desk desk = await added(tester);
    host.picked = <NamedFile>[(name: 'gem.jar', bytes: jarOf(<String, Object>{
      'fabric.mod.json': <String, Object>{'id': 'gem', 'name': 'Gem', 'version': '1'},
      'assets/gem/blockstates/gem.json': <String, Object>{'variants': <String, Object>{'': <String, Object>{}}},
    }))];
    await desk.press('Update Tin and more from a file');
    expect(find.textContaining('This is Gem, not Tin and more.', findRichText: true), findsWidgets);

    host.picked = <NamedFile>[(name: 'tin-2.jar', bytes: _tin('2.0'))];
    await desk.press('Update Tin and more from a file');
    expect(desk.has('2.0  ·  Mod'), isTrue);

    host.drop!(<NamedFile>[(name: 'lib.jar', bytes: jarOf(<String, Object>{'fabric.mod.json': <String, Object>{'id': 'lib', 'name': 'Lib', 'version': '1'}}))]);
    await desk.settle();
    expect(find.textContaining('holds nothing that Studio can use', findRichText: true), findsWidgets);
    await desk.close();
  });

  testWidgets('the page fits on a phone', (WidgetTester tester) async {
    final Desk desk = await added(tester, size: const Size(375, 760));
    for (final String section in <String>['Trees', 'Biomes', 'Blocks']) {
      await desk.press(section);
      expect(tester.takeException(), isNull, reason: section);
    }
    await desk.press('Mix in Tin Ore');
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
