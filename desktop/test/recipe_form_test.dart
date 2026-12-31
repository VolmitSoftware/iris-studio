import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/recipes.dart';

import 'desk.dart';

const String _file = 'procedural/sample.json';

extension on Desk {
  Future<void> openRecipe(
    Json recipe, {
    Size size = const Size(1500, 1000),
    Map<String, Object> others = const <String, Object>{},
  }) => open(_file, recipe, others: others, size: size);

  /// The recipe as an exact preview would get it.
  Future<Json> get recipe async {
    await press('Generate variants');
    return host.asked.last.$2.read(_file);
  }

  /// Chooses [item] from the menu of the selected part.
  Future<void> part(String item) async {
    await tap(find.byWidgetPredicate((Widget it) => it is Semantics && (it.properties.label ?? '').startsWith('Part parts.')));
    await press(item);
  }
}

const Json _stone = <String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'};
Json _recipe(Json part, [Json more = const <String, dynamic>{}]) => <String, dynamic>{
  'materials': <Json>[_stone],
  'parts': <Json>[part],
  ...more,
};

void main() {
  testWidgets('each kind of part can be added and has a form', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'stem': <String, dynamic>{'length': 4},
    }));
    for (final String kind in shapesByName.keys.where((String kind) => kind != 'object')) {
      await desk.press('Add part');
      await desk.press('Add $kind');
      expect(find.textContaining(partName(kind), findRichText: true), findsWidgets, reason: kind);
      expect(tester.takeException(), isNull, reason: kind);
    }
    final Json recipe = await desk.recipe;
    expect(
      <String>{for (final Object? part in recipe['parts'] as List<dynamic>) ...(part! as Json).keys},
      shapesByName.keys.toSet()..remove('object'),
    );
    await desk.close();
  });

  testWidgets('an object is joined as a whole and a part as its parent or on its own', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'stem': <String, dynamic>{'length': 4},
    }));
    Future<List<Object?>> joined() async {
      final Json recipe = await desk.recipe;
      return <Object?>[recipe['joined'], ((recipe['parts'] as List<dynamic>).single as Json)['joined']];
    }

    await desk.press('Variants');
    await desk.turn('Joined', true);
    expect(await joined(), <Object?>[true, null]);
    await desk.press('Part');
    await desk.press('Joined false');
    expect(await joined(), <Object?>[true, false]);
    await desk.press('Joined true');
    expect(await joined(), <Object?>[true, true]);
    await desk.press('Joined as parent');
    expect(await joined(), <Object?>[true, null]);
    await desk.close();
  });

  testWidgets('a number follows a param and the param keeps its name', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'stem': <String, dynamic>{'length': 4},
    }));
    await desk.press('Params');
    await desk.press('Add param');
    await desk.press('Add param');
    await desk.type('Value', '12');
    await desk.press('Part');
    await desk.press('Value of Length');
    await desk.press('Param');
    await desk.type('Times', '0.5');
    await desk.type('Plus', '1');
    await desk.press('Apply Length');
    expect(desk.text('size × 0.5 + 1'), findsOneWidget);
    await desk.press('Params');
    await desk.press('Rename size');
    await tester.enterText(find.byType(EditableText).last, 'height');
    await desk.settle();
    await desk.press('Rename param');
    final Json recipe = await desk.recipe;
    expect(recipe['params'], <Json>[<String, dynamic>{'name': 'height', 'value': 12}]);
    expect((recipe['parts'] as List<dynamic>).single, <String, dynamic>{
      'stem': <String, dynamic>{
        'length': <String, dynamic>{'param': 'height', 'times': .5, 'plus': 1},
      },
    });
    await desk.close();
  });

  testWidgets('an end of a range follows a param', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'stem': <String, dynamic>{'length': <num>[4, 8]},
    }, <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': 6}],
    }));
    await desk.press('Value of Length');
    await desk.press('Use a param for Maximum value');
    await desk.type('Plus', '2');
    await desk.press('Apply Maximum value');
    await desk.press('Apply Length');
    expect(((await desk.recipe)['parts'] as List<dynamic>).single, <String, dynamic>{
      'stem': <String, dynamic>{
        'length': <dynamic>[4, <String, dynamic>{'param': 'size', 'plus': 2}],
      },
    });
    await desk.close();
  });

  testWidgets('themes, wear, a condition and a fixture have forms', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{'building': <String, dynamic>{}}), size: const Size(1500, 2600));
    await desk.press('Themes');
    await desk.press('Add theme');
    await desk.press('Add theme');
    await desk.press('Add Wear');
    await desk.type('Decay', '0.4');
    await desk.press('Add Wear keep');
    await desk.press('stone');
    await desk.press('Add Wear overgrowth');
    await desk.press('Part');
    await desk.press('Add When');
    await desk.press('Choose When theme');
    await desk.press('theme');
    await desk.type('Chance', '0.75');
    await desk.press('Courtyard');
    await desk.press('Add Rooms');
    await desk.press('Add Rooms 1 furniture');
    await desk.press('Open Rooms 1 furniture 1 blocks');
    await desk.press('Open Rooms 1 furniture 1 blocks 1');
    await desk.press('Add Rooms 1 furniture 1 blocks 1 fixture');
    await desk.press('Choose Rooms 1 furniture 1 blocks 1 fixture spawner');
    await desk.press('minecraft:blaze');
    final Json recipe = await desk.recipe;
    expect(tester.takeException(), isNull);
    expect(recipe['themes'], <Object>[
      isA<Json>().having((Json theme) => theme['name'], 'name', 'theme'),
    ]);
    expect(recipe['wear'], <String, dynamic>{
      'decay': .4,
      'keep': <String>['stone'],
      'overgrowth': <Json>[<String, dynamic>{}],
    });
    final Json part = (recipe['parts'] as List<dynamic>).single as Json;
    expect(part['when'], <String, dynamic>{'theme': 'theme'});
    expect(part['chance'], .75);
    final Json building = part['building'] as Json;
    expect(building['footprints'], <String>['COURTYARD']);
    final Json block = (((building['rooms'] as List<dynamic>).single as Json)['furniture'] as List<dynamic>).single as Json;
    expect(((block['blocks'] as List<dynamic>).single as Json)['fixture'], <String, dynamic>{'spawner': 'minecraft:blaze'});
    await desk.close();
  });

  testWidgets('parts move between places and alternatives take options', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'choose': <Json>[<String, dynamic>{'part': <String, dynamic>{'blob': <String, dynamic>{'radius': 2}}}],
    }));
    await desk.press('Add child');
    await desk.press('Add wall');
    await desk.type('Weight', '3');
    await desk.part('Move up');
    await desk.press('Add child');
    await desk.press('Add roof');
    await desk.part('Move to');
    await desk.press('Root');
    expect(await desk.recipe, _recipe(<String, dynamic>{
      'choose': <Json>[
        <String, dynamic>{'part': <String, dynamic>{'wall': <String, dynamic>{}}, 'weight': 3},
        <String, dynamic>{'part': <String, dynamic>{'blob': <String, dynamic>{'radius': 2}}},
      ],
    })..['parts'].add(<String, dynamic>{'roof': <String, dynamic>{}}));
    await desk.close();
  });

  testWidgets('a part can come from a snippet file', (WidgetTester tester) async {
    const String folder = 'snippet/procedural-part';
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'stem': <String, dynamic>{'length': 4},
    }), others: <String, Object>{
      '$folder/crown.json': <String, dynamic>{'blob': <String, dynamic>{'radius': 3}},
      '$folder/roots.json': <Json>[
        <String, dynamic>{'stem': <String, dynamic>{'length': 2}},
        <String, dynamic>{'stem': <String, dynamic>{'length': 3}},
      ],
    });
    await desk.press('Add child');
    await desk.press('Add shared setting');
    await desk.press('Crown');
    expect(desk.text('1  crown'), findsWidgets);
    await desk.press('Choose Children 1');
    await desk.press('Roots');
    await desk.part('Duplicate');
    final Json recipe = await desk.recipe;
    expect((recipe['parts'] as List<dynamic>).single, <String, dynamic>{
      'stem': <String, dynamic>{'length': 4},
      'children': <String>['$folder/roots', '$folder/roots'],
    });
    await desk.press('Open Shared procedural part Roots');
    expect(tester.takeException(), isNull);
    expect(desk.text('Roots'), findsWidgets);
    await desk.close();
  });

  testWidgets('the decay slider reaches the exact preview and not the file', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{'box': <String, dynamic>{}}));
    expect((await desk.recipe)['wear'], isNull);
    final Finder slider = find.byWidgetPredicate((Widget widget) => '${widget.runtimeType}' == 'Slider').last;
    await tester.tapAt(tester.getCenter(slider));
    await desk.settle();
    expect((await desk.recipe)['wear'], isNull);
    expect(desk.host.decay, closeTo(.5, .05));
    await desk.press('Reset decay');
    expect((await desk.recipe)['wear'], isNull);
    expect(desk.host.decay, isNull);
    await desk.close();
  });

  testWidgets('the focus brings a tab into view', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{'box': <String, dynamic>{}}), size: const Size(320, 900));
    await desk.press('Part');
    Focus.of(tester.element(desk.text('Part').first)).requestFocus();
    await desk.settle();
    for (final String name in <String>['Materials', 'Params', 'Themes', 'Variants']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await desk.settle();
      final Finder tab = desk.text(name).last;
      expect(Focus.of(tester.element(tab)).hasPrimaryFocus, isTrue, reason: name);
      final Rect place = tester.getRect(tab);
      expect(place.left >= 0 && place.right <= 320, isTrue, reason: '$name at $place');
    }
    await desk.close();
  });

  testWidgets('the forms fit on a phone', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.openRecipe(_recipe(<String, dynamic>{
      'building': <String, dynamic>{'width': <num>[9, 13], 'rooms': <Json>[<String, dynamic>{'name': 'Kitchen'}]},
    }, <String, dynamic>{
      'params': <Json>[<String, dynamic>{'name': 'size', 'value': 6}],
      'wear': <String, dynamic>{'decay': .3},
    }), size: const Size(375, 5200));
    await desk.press('Open Rooms');
    await desk.press('Open Rooms 1');
    for (final String section in <String>['Materials', 'Params', 'Themes', 'Variants', 'Part']) {
      await desk.press(section);
      expect(tester.takeException(), isNull, reason: section);
    }
    await desk.close();
  });
}
