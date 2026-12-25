import 'package:flutter/widgets.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

void main() {
  testWidgets('the designer lays out its nodes, the result and the settings beside each other', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.open('expressions/hills.json', <String, Object>{
      'variables': <Object>[
        <String, Object>{'name': 'hills', 'styleValue': <String, Object>{'style': 'SIMPLEX', 'zoom': 4}},
      ],
      'expression': 'hills',
    });
    final Rect result = tester.getRect(desk.text('Result').first);
    final Rect bar = tester.getRect(desk.named('Add noise').first);
    expect(bar.left, greaterThan(270));
    expect(result.top, greaterThan(bar.bottom + 160));
    expect(result.left, greaterThan(270));
    await desk.close();
  });
}
