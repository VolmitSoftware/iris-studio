import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;

import 'desk.dart';

const String _file = 'procedural/sample.json';

Json _recipe(Object drawing) => <String, dynamic>{
  'materials': <Json>[
    <String, dynamic>{'role': 'wall', 'block': 'minecraft:stone'},
    <String, dynamic>{'role': 'roof', 'block': 'minecraft:oak_planks'},
  ],
  'parts': <Json>[
    <String, dynamic>{'drawing': drawing},
  ],
};

const Json _house = <String, dynamic>{
  'legend': <Json>[
    <String, dynamic>{'symbol': '#', 'role': 'wall'},
    <String, dynamic>{'symbol': '^>v<', 'role': 'roof', 'form': 'STAIRS'},
  ],
  'layers': <Json>[
    <String, dynamic>{'rows': <String>['###', '# #', '###']},
    <String, dynamic>{'rows': <String>['#']},
  ],
};

extension on Desk {
  Finder grid(int layer) => find.bySemanticsLabel('Layer $layer').last;

  /// The middle of a cell of the layer that is shown.
  Offset cell(int x, int z, {int layer = 1}) => tester.getRect(grid(layer)).topLeft + Offset((x + 1.5) * 24, (z + 1.5) * 24);

  Future<void> click(int x, int z, {int layer = 1}) async {
    await tester.ensureVisible(grid(layer));
    await settle();
    await tester.tapAt(cell(x, z, layer: layer));
    await settle();
  }

  /// The drawing as the last exact preview got it.
  Future<Json> drawing(String file, Json Function(Json document) find) async {
    await press('Generate variants');
    return find(host.asked.last.$2.read(file));
  }

  Future<Json> get drawn => drawing(_file, (Json recipe) => ((recipe['parts'] as List<dynamic>).single as Json)['drawing'] as Json);
}

List<Object?> _rows(Json drawing, int layer) => ((drawing['layers'] as List<dynamic>)[layer] as Json)['rows'] as List<Object?>;

void main() {
  testWidgets('a click sets the chosen symbol on the layer that is shown', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(_house));
    expect(desk.text('Layer 1 of 2'), findsOneWidget);

    await desk.click(1, 1);
    expect(_rows(await desk.drawn, 0), <String>['###', '###', '###']);

    await desk.press('Roof stairs');
    await desk.press('Roof stairs 90°');
    await desk.press('Layer above');
    expect(desk.text('Layer 2 of 2'), findsOneWidget);
    await desk.click(2, 1, layer: 2);
    expect(_rows(await desk.drawn, 1), <String>['#', '  >']);
    expect(tester.takeException(), isNull);
    await desk.close();
  });

  testWidgets('a stroke is one step, and the eraser leaves the size', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(_house));
    await desk.press('Erase');
    final TestGesture stroke = await tester.startGesture(desk.cell(0, 0), kind: PointerDeviceKind.mouse);
    await stroke.moveTo(desk.cell(1, 0));
    await stroke.moveTo(desk.cell(2, 2));
    await stroke.up();
    await desk.settle();
    expect(_rows(await desk.drawn, 0), <String>['  #', '#  ', '## ']);
    await desk.press('Undo');
    expect(_rows(await desk.drawn, 0), <String>['###', '# #', '###']);
    await desk.close();
  });

  testWidgets('symbols and layers are added, picked, renamed and removed', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe(_house));
    await desk.press('Add layer');
    expect(desk.text('Layer 2 of 3'), findsOneWidget);
    await desk.press('Remove layer');
    expect(desk.text('Layer 2 of 2'), findsOneWidget);
    await desk.press('Layer below');

    await desk.press('Add symbol');
    await desk.click(1, 1);
    expect(_rows(await desk.drawn, 0)[1], '#!#');

    await desk.press('Pick symbol');
    await desk.click(0, 0);
    await desk.press('Change character');
    await tester.enterText(find.byType(EditableText).last, 'W');
    await desk.settle();
    await desk.tap(desk.text('Change character'));
    expect(_rows(await desk.drawn, 0), <String>['WWW', 'W!W', 'WWW']);

    await desk.press('Remove symbol');
    final Json drawing = await desk.drawn;
    expect(drawing['legend'], hasLength(2));
    expect(_rows(drawing, 0), <String>['   ', ' ! ', '   ']);
    expect(tester.takeException(), isNull);
    await desk.close();
  });

  testWidgets('a drawing in a file is edited in the file', (WidgetTester tester) async {
    const String shared = 'snippet/procedural-drawing/house.json';
    final Desk desk = Desk(tester);
    await desk.open(_file, _recipe('snippet/procedural-drawing/house'), others: const <String, Object>{shared: _house});
    expect(desk.named('Choose Drawing'), findsOneWidget);
    await desk.press('Open Shared procedural drawing House');
    await desk.press('Design');
    await desk.click(1, 1);
    await desk.press('Source');
    final String source = tester.widgetList<EditableText>(find.byType(EditableText)).map((EditableText text) => text.controller.text).join();
    expect(source.replaceAll(RegExp(r'\s'), ''), contains('["###","###","###"]'));
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
