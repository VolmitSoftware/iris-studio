import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart' show shapesByName;
import 'package:iris_studio_desktop/surface.dart' show NativeTerrain;

import 'desk.dart';
import 'desktop_widgets.dart';

const String _file = 'procedural/box.json';
const Json _stone = <String, dynamic>{'role': 'main', 'block': 'minecraft:stone'};
const Json _box = <String, dynamic>{
  'materials': <Json>[_stone],
  'parts': <Json>[<String, dynamic>{'box': <String, dynamic>{}}],
};

extension on Desk {
  /// The parts as Iris would get them.
  Future<List<dynamic>> get parts async {
    await press('Generate variants');
    return host.asked.last.$2.read(_file)['parts'] as List<dynamic>;
  }

  /// Chooses [item] from the menu of the selected part.
  Future<void> part(String item) async {
    await tap(find.byWidgetPredicate((Widget it) => it is Semantics && (it.properties.label ?? '').startsWith('Part parts.')));
    await press(item);
  }
}

void main() {
  testWidgets('a comparison goes on when the models change sides', (WidgetTester tester) async {
    final Desk desk = Desk(tester, engine: false);
    final Pack trees = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..trees = true)
        .build();
    final String tree = trees.files.keys.firstWhere((String file) => file.startsWith('procedural/'));
    await desk.start(trees.write('procedural/twin.json', trees.read(tree)));
    await desk.design(tree);
    String open() => '${desk.host.agent.draft!.selection()['path']}';
    await desk.press('Compare');
    await desk.press('Right model');
    await desk.press('Twin');
    await desk.press('Swap sides');
    expect(open(), 'procedural/twin.json');
    expect(find.byType(NativeTerrain), findsNWidgets(2));
    await desk.press('Open Right model');
    expect(open(), tree);
    expect(find.byType(NativeTerrain), findsOneWidget);
    await desk.close();
  });

  testWidgets('the menu of a part bypasses and rerolls it', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _box);
    await desk.part('Bypass');
    expect(((await desk.parts).single as Json)['enabled'], isFalse);
    await desk.part('Enable');
    expect(((await desk.parts).single as Json)['enabled'], isTrue);
    await desk.part('Reroll');
    expect(((await desk.parts).single as Json)['salt'], 1);
    await desk.close();
  });

  testWidgets('an object without parts offers every kind of part', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, const <String, dynamic>{'materials': <Json>[_stone], 'parts': <Json>[]});
    expect((desk.has('Graph'), desk.has('Add at least one root part.')), (false, false));
    for (final String kind in shapesByName.keys) {
      expect(desk.named('Add $kind'), findsWidgets, reason: kind);
    }
    await desk.press('Add box');
    expect((await desk.parts).single, <String, dynamic>{'box': <String, dynamic>{}});
    expect(desk.has('Graph'), isTrue);
    await desk.close();
  });

  testWidgets('the uses of an object show the structures that take it through another object', (WidgetTester tester) async {
    final Desk desk = Desk(tester, engine: false);
    await desk.open('procedural/house.json', _box, others: <String, Object>{
      'procedural/yard.json': <String, dynamic>{
        'materials': <Json>[<String, dynamic>{'role': 'main', 'block': 'minecraft:stone'}],
        'parts': <Json>[
          <String, dynamic>{'object': <String, dynamic>{'place': <String>['procedural/house']}},
        ],
      },
      'structures/farm.json': <String, dynamic>{
        'layout': <String, dynamic>{
          'site': <String, dynamic>{
            'objects': <Json>[<String, dynamic>{'place': <String>['procedural/yard']}],
          },
        },
      },
    });
    await desk.press('Uses');
    expect(desk.text('Also in structures   1'), findsOneWidget);
    expect(desk.has('Yard'), isTrue);
    await desk.close();
  });
}
