import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;

import 'desk.dart';
import 'desktop_widgets.dart';
import 'editing.dart';

const String _barn = 'loot/barn.json';

Json _drop(String type, {int rarity = 1, int most = 1}) =>
    <String, dynamic>{'type': 'minecraft:$type', 'minAmount': 1, 'maxAmount': most, 'rarity': rarity};

/// The chests of these tests are those of SmoothIris: an entry with rarity 3 is in every third one.
void main() {
  Future<Desk> open(WidgetTester tester, List<Object> loot, {Map<String, Object> others = const <String, Object>{}, Size? size}) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.open(_barn, <String, dynamic>{'name': 'Barn', 'loot': loot}, others: others, size: size ?? const Size(1500, 1000));
    await desk.settle();
    return desk;
  }

  /// How many pictures of [item] there are. The row of an entry has one, and so has each slot.
  int pictures(WidgetTester tester, String item) =>
      find.byWidgetPredicate((Widget widget) => widget is Image && widget.semanticLabel == item).evaluate().length;

  bool within(WidgetTester tester, Finder finder) =>
      finder.evaluate().isNotEmpty && tester.getRect(finder.first).right <= tester.view.physicalSize.width;

  testWidgets('a loot table shows a chest, and Roll the next one', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>[_drop('hay_block', most: 40), _drop('ender_pearl', rarity: 2, most: 40)]);
    expect(desk.has('Chest 1'), isTrue);
    expect(desk.has('40'), isTrue);
    expect(pictures(tester, 'ender_pearl'), 1, reason: 'the second entry starts with chest 2');
    expect(desk.has('100% of chests'), isTrue);
    expect(desk.has('50% of chests'), isTrue);
    await desk.pressHere('Roll');
    expect(desk.has('Chest 2'), isTrue);
    expect(pictures(tester, 'ender_pearl'), greaterThan(1));
    expect(desk.has('16'), isTrue, reason: 'one slot holds no more pearls');
    await desk.close();
  });

  testWidgets('the chest follows an edit and stays the same one', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>[_drop('ender_pearl', rarity: 2, most: 3)]);
    await desk.pressHere('Roll');
    expect(desk.has('Empty'), isTrue);
    expect(desk.has('50% of chests'), isTrue);
    await desk.type('1 in', '1');
    expect(desk.has('Chest 2'), isTrue);
    expect(desk.has('Empty'), isFalse);
    expect(pictures(tester, 'ender_pearl'), greaterThan(1));
    expect(desk.has('100% of chests'), isTrue);
    await desk.close();
  });

  testWidgets('a table without drops is an empty chest', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>[]);
    expect(desk.has('Chest 1'), isTrue);
    expect(desk.has('Empty'), isTrue);
    await desk.close();
  });

  testWidgets('a row of a shared file has the share of its one drop', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>['snippet/loot/egg', 'snippet/loot/tools'], others: <String, Object>{
      'snippet/loot/egg.json': _drop('egg', rarity: 5),
      'snippet/loot/tools.json': _drop('iron_hoe', rarity: 4),
    });
    expect(desk.has('20% of chests'), isTrue);
    expect(desk.has('25% of chests'), isTrue);
    await desk.close();
  });

  testWidgets('the problem that Iris has with a table stands in place of the chest', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>[_drop('egg', rarity: 0)]);
    expect(desk.has('Chest 1'), isFalse);
    expect(desk.has('0 is below the minimum of 1'), isTrue);
    expect(desk.has('Barn   ·   Loot 1 › Rarity'), isTrue);
    expect(desk.has('Add item'), isTrue);
    await desk.pressHere('Remove drop 1');
    expect(desk.has('Chest 1'), isTrue);
    expect(desk.has('Empty'), isTrue);
    await desk.close();
  });

  testWidgets('the preview has the chest too, also at the width of a phone', (WidgetTester tester) async {
    final Desk desk = await open(tester, <Object>[_drop('hay_block', most: 40), _drop('ender_pearl', rarity: 2)]);
    await desk.pressHere('Preview');
    await desk.settle();
    expect(desk.has('Chest 1'), isTrue);
    expect(desk.has('1 to 40  ·  1/1  ·  100% of chests'), isTrue);
    expect(desk.has('1  ·  1/2  ·  50% of chests'), isTrue);
    tester.view.physicalSize = const Size(390, 844);
    await desk.settle();
    expect(within(tester, desk.text('40')), isTrue);
    expect(within(tester, desk.named('Roll')), isTrue);
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
