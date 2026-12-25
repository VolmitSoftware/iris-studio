import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;

import 'desk.dart';
import 'desktop_widgets.dart';

const String _file = 'structures/vaults.json';
const Json _layout = <String, dynamic>{
  'layout': <String, dynamic>{'assembly': <String, dynamic>{}},
};

Json _refusal(int placed, String key, String reason, {Json? bounds}) =>
    <String, dynamic>{'placed': placed, 'key': key, 'reason': reason, 'bounds': ?bounds};

/// What Iris would answer for rooms in a row, and what it turned down on the way.
Json _rooms(int count, List<Json> refusals, {String outcome = 'COMPLETE'}) => <String, dynamic>{
  'replay': <String, dynamic>{
    'outcome': outcome,
    'refusals': refusals,
    'steps': <Json>[
      for (int i = 0; i < count; i++)
        <String, dynamic>{
          'key': 'vaults/room',
          'bounds': <String, dynamic>{'minX': i * 4, 'minY': 0, 'minZ': 0, 'maxX': i * 4, 'maxY': 0, 'maxZ': 0},
        },
    ],
  },
  'transforms': <Json>[
    for (int i = 0; i < count; i++)
      <String, dynamic>{'x': i * 4, 'y': 0, 'z': 0, 'north': 'NORTH_NEGATIVE_Z', 'object': 'vaults/room', 'drawn': false, 'model': 0},
  ],
  'models': <Json>[
    <String, dynamic>{'palette': <String>['minecraft:stone'], 'voxels': <int>[0, 0, 0, 0]},
  ],
  'floors': <int>[],
  'ground': const <String, dynamic>{'palette': <String>[], 'voxels': <int>[]},
  'land': const <String, dynamic>{'palette': <String>[], 'voxels': <int>[]},
};

void main() {
  const Json bounds = <String, dynamic>{'minX': 1, 'minY': 0, 'minZ': 3, 'maxX': 3, 'maxY': 2, 'maxZ': 6};

  testWidgets('every step names what Iris refused there', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    desk.host.assembly = _rooms(3, <Json>[
      _refusal(1, 'vaults/hall', 'Overlaps another piece', bounds: bounds),
      _refusal(1, 'vaults/bend', 'Outside its zone'),
      _refusal(3, 'vaults/cell', 'Too little rock above', bounds: bounds),
    ]);
    await desk.open(_file, _layout, size: const Size(1500, 1400));
    expect(desk.text('Too little rock above'), findsOneWidget);
    expect(desk.text('Overlaps another piece'), findsNothing);
    final double timeline = tester.getTopLeft(desk.named('Assembly timeline').first).dy;
    await desk.press('Previous');
    expect(desk.text('Refused here'), findsNothing);
    expect(tester.getTopLeft(desk.named('Assembly timeline').first).dy, timeline, reason: 'the picture keeps its size');
    await desk.press('Start');
    expect(desk.text('Overlaps another piece'), findsOneWidget);
    expect(desk.text('Outside its zone'), findsOneWidget);
    for (int i = 0; i < 2; i++) {
      await desk.press('Hall  ·  Overlaps another piece');
      expect(tester.takeException(), isNull);
    }
    await desk.press('Footprint');
    await desk.press('Hall  ·  Overlaps another piece');
    expect(tester.takeException(), isNull);
    await desk.press('Next');
    expect(desk.text('Overlaps another piece'), findsNothing);
    await desk.close();
  });

  testWidgets('the final layout sums up what Iris refused', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    desk.host.assembly = _rooms(3, <Json>[
      _refusal(1, 'vaults/hall', 'Overlaps another piece', bounds: bounds),
      _refusal(2, 'vaults/hall', 'Overlaps another piece', bounds: bounds),
    ]);
    await desk.open(_file, _layout);
    expect(desk.text('Overlaps another piece  ·  2 times'), findsOneWidget);
    await desk.press('Previous');
    expect(desk.text('Overlaps another piece'), findsOneWidget);
    await desk.close();
  });

  testWidgets('a refused site says what was tried and how often', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    desk.host.assembly = _rooms(0, <Json>[
      for (int i = 0; i < 3; i++) _refusal(i, 'vaults/hall', 'Overlaps another piece', bounds: bounds),
      _refusal(3, 'vaults/cell', 'Outside its zone'),
    ], outcome: 'Too few pieces fit');
    await desk.open(_file, _layout);
    expect(desk.text('Iris   ·   Too few pieces fit'), findsOneWidget);
    expect(desk.text('Overlaps another piece  ·  3 times'), findsOneWidget);
    expect(desk.text('Outside its zone'), findsOneWidget);
    await desk.close();
  });
}
