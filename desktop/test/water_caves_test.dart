import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

void main() {
  testWidgets('sinking rivers and grottos lead on into a cave of the pack', (WidgetTester tester) async {
    final Pack overworld = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..rivers = true)
        .build();
    final Desk desk = Desk(tester);
    await desk.open(
      'dimensions/test.json',
      overworld.read('dimensions/test.json'),
      part: 'Water',
      others: <String, Object>{
        'caves/tube.json': const <String, dynamic>{'tunnel': <String, dynamic>{}},
        'caves/holes.json': const <String, dynamic>{'noise': <String, dynamic>{}},
      },
      size: const Size(1460, 1400),
    );
    await desk.pressHere('Caves');
    for (final String text in <String>[
      'Sinking rivers', 'Sink side rivers', 'Drop', 'Lowest Y', 'Fall height', 'Hall radius', 'Passages', //
    ]) {
      expect(desk.text(text), findsWidgets, reason: text);
    }
    await desk.press('Passages');
    expect(desk.text('Holes'), findsNothing);
    await desk.press('Tube');
    await desk.pressHere('Coasts');
    expect(desk.text('Arms'), findsWidgets);
    expect(desk.text('Tube'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
