import 'dart:io';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;

import 'crypt.dart';
import 'desk.dart';

const String _file = 'structures/village.json';
const Map<String, Json> _pack = <String, Json>{
  'procedural/house.json': <String, dynamic>{
    'materials': <Json>[<String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'}],
    'parts': <Json>[
      <String, dynamic>{'role': 'wall', 'building': <String, dynamic>{'width': 7, 'depth': 7}},
    ],
  },
};

extension on Desk {
  Future<void> openStructure(Json structure, {Size size = const Size(1500, 1800)}) =>
      open(_file, structure, others: _pack, size: size);

  /// The structure as Iris would get it.
  Future<Json> get structure async {
    await press('Assemble');
    return host.asked.last.$2.read(_file);
  }
}

/// The kinds of layout Iris has, by its own list.
List<String> _kinds() {
  final Json definitions =
      (jsonDecode(File('../build/iris/schemas.json').readAsStringSync()) as Json)['definitions'] as Json;
  final Json layout = definitions.entries.firstWhere((MapEntry<String, dynamic> entry) => entry.key.endsWith('-irisstructurelayout')).value as Json;
  return <String>[
    for (final MapEntry<String, dynamic> setting in (layout['properties'] as Json).entries)
      if (RegExp(r'-iris\w+layout$').hasMatch('${(setting.value as Json)[r'$ref']}')) setting.key,
  ];
}

String _title(String kind) => '${kind[0].toUpperCase()}${kind.substring(1)}';

void main() {
  testWidgets('a layout of any kind takes the place of the start pool', (WidgetTester tester) async {
    final List<String> kinds = _kinds();
    expect(kinds, hasLength(greaterThan(3)));
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{'startPool': 'hall', 'maxSizeChunks': 4});
    for (final String kind in kinds) {
      await desk.press(_title(kind));
      expect(tester.takeException(), isNull, reason: kind);
      final Json structure = await desk.structure;
      expect((structure['layout'] as Json).keys, <String>[kind]);
      expect(structure.keys, unorderedEquals(<String>['maxSizeChunks', 'layout']));
      expect(desk.text('Graph'), findsNothing);
      expect(desk.text('Placement'), findsWidgets);
    }
    await desk.press('Start pool');
    expect(await desk.structure, <String, dynamic>{'maxSizeChunks': 4});
    expect(desk.text('Graph'), findsWidgets);
    await desk.close();
  });

  testWidgets('what a layout has without a setting is not offered as missing', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{
      'layout': <String, dynamic>{
        'compound': <String, dynamic>{
          'buildings': <Json>[<String, dynamic>{'place': <String>['procedural/house']}],
        },
      },
    }, size: const Size(1500, 2600));
    expect(desk.text('Defaults'), findsOneWidget);
    await desk.press('Defaults of Wall');
    await desk.type('Height', '9');
    expect((await desk.structure)['layout']['compound']['wall'], <String, dynamic>{'height': 9});
    await desk.press('Add Cloister');
    await desk.close();
  });

  testWidgets('a layout has a form for its settings, themes and pieces', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{
      'layout': <String, dynamic>{
        'site': <String, dynamic>{
          'objects': <Json>[<String, dynamic>{'place': <String>['procedural/house']}],
        },
      },
    }, size: const Size(1500, 2600));
    await desk.press('Choose Pattern');
    await desk.press('GRID');
    await desk.type('Rings', '2');
    await desk.press('Value of Radius');
    await desk.press('Apply Radius');
    await desk.press('Open Objects');
    await desk.press('Open Objects 1');
    await desk.type('Weight', '5');
    await desk.type('Decay', '0.25');
    await desk.press('Add Themes');
    await desk.press('Town');
    final Json layout = (await desk.structure)['layout'] as Json;
    expect(tester.takeException(), isNull);
    expect(layout.keys, unorderedEquals(<String>['decay', 'themes', 'town']));
    expect(layout['decay'], .25);
    await desk.press('Undo');
    final Json site = ((await desk.structure)['layout'] as Json)['site'] as Json;
    expect(site['pattern'], 'GRID');
    expect(site['rings'], 2);
    expect(site['radius'], isNotNull);
    expect(site['objects'], <Json>[<String, dynamic>{'place': <String>['procedural/house'], 'weight': 5}]);
    await desk.close();
  });

  testWidgets('a layout says how far it stays from the next site', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{'layout': <String, dynamic>{'town': <String, dynamic>{'buildings': <Json>[]}}},
        size: const Size(1500, 2600));
    expect(desk.text('Apart'), findsNothing);
    await desk.type('Blocks to next site', '240');
    expect((await desk.structure)['layout'], <String, dynamic>{'town': <String, dynamic>{'buildings': <Json>[]}, 'apart': 240});
    await desk.press('Reset Blocks to next site');
    expect(((await desk.structure)['layout'] as Json).keys, <String>['town']);
    await desk.close();
  });

  testWidgets('the decay slider reaches the plan and not the structure', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{'layout': <String, dynamic>{'site': <String, dynamic>{'objects': <Json>[]}}});
    final Finder slider = find.byWidgetPredicate((Widget widget) => '${widget.runtimeType}' == 'Slider').last;
    await tester.tapAt(tester.getCenter(slider));
    await desk.settle();
    expect(((await desk.structure)['layout'] as Json)['decay'], isNull);
    expect(desk.host.decay, closeTo(.5, .05));
    await desk.press('Reset decay');
    await desk.structure;
    expect(desk.host.decay, isNull);
    await desk.close();
  });

  testWidgets('without Iris a layout shows the objects it names', (WidgetTester tester) async {
    const Json layout = <String, dynamic>{
      'town': <String, dynamic>{
        'buildings': <Json>[<String, dynamic>{'place': <String>['procedural/house', 'procedural/barn']}],
        'center': <Json>[<String, dynamic>{'place': <String>['procedural/house']}],
      },
    };
    for (final bool engine in <bool>[false, true]) {
      final Desk desk = Desk(tester, engine: engine);
      desk.host.assembly = <String, dynamic>{
        ...desk.host.assembly,
        'replay': const <String, dynamic>{
          'steps': <Json>[
            <String, dynamic>{
              'action': 'PLACE',
              'key': 'procedural/house',
              'reason': 'Planned by the layout',
              'bounds': <String, dynamic>{'minX': 0, 'minY': 0, 'minZ': 0, 'maxX': 6, 'maxY': 5, 'maxZ': 6},
            },
          ],
          'outcome': 'COMPLETE',
          'omitted': 0,
        },
        'transforms': const <Json>[
          <String, dynamic>{'x': 0, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'procedural/house', 'model': 0},
        ],
        'models': const <Json>[
          <String, dynamic>{'palette': <String>['minecraft:stone'], 'voxels': <int>[0, 0, 0, 0]},
        ],
      };
      await desk.openStructure(<String, dynamic>{'layout': layout});
      expect(desk.text('Footprint'), engine ? findsOneWidget : findsNothing);
      // One object is there at once, so there is nothing to step through.
      expect(desk.text('1 / 1'), findsNothing);
      expect(desk.named('Open step resource'), engine ? findsOneWidget : findsNothing);
      expect(desk.text('PLACE   House'), findsNothing);
      expect(desk.text('Sketch · 2 objects'), engine ? findsNothing : findsOneWidget);
      expect(desk.text('Decay'), findsWidgets);
      expect(desk.text('Assemble'), engine ? findsOneWidget : findsNothing);
      expect(desk.text('Assembly seed'), engine ? findsWidgets : findsNothing);
      expect(desk.named('Next seed'), engine ? findsWidgets : findsNothing);
      expect(desk.text('Structure templates'), findsOneWidget);
      if (!engine) {
        expect(desk.text('Barn'), findsOneWidget);
        expect(desk.text('Missing'), findsOneWidget);
        await desk.press('Open House');
      } else {
        await desk.press('Open step resource');
      }
      expect(desk.text('Hierarchy'), findsOneWidget);
      await desk.close();
    }
  });

  testWidgets('without Iris a layout that names nothing stays empty', (WidgetTester tester) async {
    final Desk desk = Desk(tester, engine: false);
    await desk.openStructure(<String, dynamic>{'layout': <String, dynamic>{'dungeon': <String, dynamic>{'levels': 2}}});
    expect(desk.text('Needs Iris'), findsOneWidget);
    expect(desk.text('Connect Iris'), findsNothing);
    expect(desk.text('Footprint'), findsNothing);
    expect(find.byWidgetPredicate((Widget widget) => '${widget.runtimeType}' == 'Slider'), findsNothing);
    await desk.close();
  });

  testWidgets('without Iris a layout shows the wall, rooms and corridors it builds', (WidgetTester tester) async {
    for (final (Json layout, List<String> names) in <(Json, List<String>)>[
      (<String, dynamic>{'town': <String, dynamic>{'wall': <String, dynamic>{}}}, <String>['Wall']),
      (<String, dynamic>{
        'dungeon': <String, dynamic>{
          'chambers': <Json>[<String, dynamic>{'shape': 'OCTAGON'}],
          'corridors': <Json>[<String, dynamic>{'style': 'CANAL'}],
        },
      }, <String>['Octagon', 'Canal']),
    ]) {
      final Desk desk = Desk(tester, engine: false);
      await desk.openStructure(<String, dynamic>{'layout': layout});
      expect(desk.text('No objects'), findsNothing);
      for (final String name in names) {
        expect(desk.text(name), findsWidgets);
      }
      expect(tester.takeException(), isNull);
      await desk.close();
    }
  });

  testWidgets('a dungeon has a form for its rooms and what they hold', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{'layout': <String, dynamic>{'dungeon': <String, dynamic>{}}}, size: const Size(1500, 3000));
    await desk.press('Defaults of Entrance');
    await desk.press('Choose Entrance way');
    await desk.press('SHAFT');
    await desk.press('Add Corridors');
    await desk.type('Doors', '0.5');
    await desk.press('Add Chambers');
    await desk.type('Zone', '0.4');
    await desk.press('Add Chambers 1 furniture');
    await desk.press('Choose Chambers 1 furniture 1 at');
    await desk.press('CORNER');
    await desk.press('Duplicate Chambers 1');
    await desk.press('Close Chambers');
    await desk.press('Add Contents');
    await desk.press('Choose Contents 1 area');
    await desk.press('END');
    final Json dungeon = ((await desk.structure)['layout'] as Json)['dungeon'] as Json;
    expect(tester.takeException(), isNull);
    final Json chamber = <String, dynamic>{
      'zone': <num>[0, .4],
      'furniture': <Json>[<String, dynamic>{'blocks': <Json>[<String, dynamic>{}], 'at': 'CORNER'}],
    };
    expect(dungeon, <String, dynamic>{
      'entrance': <String, dynamic>{'way': 'SHAFT'},
      'corridors': <Json>[<String, dynamic>{'doors': .5}],
      'chambers': <Json>[chamber, chamber],
      'contents': <Json>[<String, dynamic>{'area': 'END'}],
    });
    await desk.close();
  });

  testWidgets('a theme takes a role of its layout or one of its own', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{
      'layout': <String, dynamic>{
        'dungeon': <String, dynamic>{},
        'themes': <Json>[<String, dynamic>{'materials': <Json>[<String, dynamic>{'block': 'minecraft:tuff'}]}],
      },
    });
    Future<Object?> role() async => ((((await desk.structure)['layout'] as Json)['themes'] as List<dynamic>).single as Json)['materials'][0]['role'];
    await desk.press('Open Themes');
    await desk.press('Open Themes 1');
    await desk.press('Open Themes 1 materials');
    await desk.press('Open Themes 1 materials 1');
    await desk.press('Choose Themes 1 materials 1 role');
    expect(desk.text('rubble'), findsWidgets);
    expect(desk.text('rampart'), findsNothing);
    await desk.press('ceiling');
    expect(await role(), 'ceiling');
    await desk.press('Choose Themes 1 materials 1 role');
    await tester.enterText(find.byType(EditableText).last, 'vault');
    await desk.settle();
    await desk.press('Use vault');
    expect(await role(), 'vault');
    await desk.close();
  });

  testWidgets('a layout underground opens at its first level', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{'layout': <String, dynamic>{'dungeon': <String, dynamic>{}}});
    expect(desk.text('Level 1'), findsNothing);
    desk.host.assembly = crypt(<int>[-20, -40]);
    await desk.press('Assemble');
    expect(desk.text('Level 2'), findsWidgets);
    expect(desk.text('drawn:site'), findsNothing);
    await desk.press('Textured model');
    expect(desk.text('Cutaway'), findsNothing);
    expect(desk.text('-17'), findsWidgets);
    await desk.press('Level 2');
    expect(desk.text('-37'), findsWidgets);
    await desk.press('Outside');
    expect(desk.text('-37'), findsNothing);
    await desk.press('Level 1');
    desk.host.assembly = crypt(<int>[-24, -44]);
    await desk.press('Assemble');
    expect(desk.text('-21'), findsWidgets, reason: 'the cut follows the new plan');
    expect(tester.takeException(), isNull);
    await desk.close();
  });

  testWidgets('a layout fits on a phone', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openStructure(<String, dynamic>{
      'layout': <String, dynamic>{
        'themes': <Json>[<String, dynamic>{'name': 'old', 'materials': <dynamic>[]}],
        'compound': <String, dynamic>{
          'main': <Json>[<String, dynamic>{'place': <String>['procedural/house']}],
          'wall': <String, dynamic>{'moat': <String, dynamic>{}},
        },
      },
    }, size: const Size(375, 4200));
    await desk.press('Open Wall');
    await desk.press('Open Wall moat');
    await desk.press('Open Themes');
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
