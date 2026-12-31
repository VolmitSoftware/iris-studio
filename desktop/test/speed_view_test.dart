import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart' show BuildContext, Element, FocusManager, Size;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/speed_run.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

/// An Iris that answers when the test says so.
class _Iris extends DeskHost implements SpeedWorker {
  Completer<Json> answer = Completer<Json>();
  late Report report;
  final List<(Pack, String)> tests = <(Pack, String)>[];
  int stops = 0;

  @override
  SpeedWorker? createSpeedWorker() => hasEngine ? this : null;
  @override
  Future<Json> speed(Pack pack, String dimension, Report report) {
    tests.add((pack, dimension));
    this.report = report;
    return (answer = Completer<Json>()).future;
  }

  @override
  void cancel() {
    stops++;
    answer.completeError(const PreviewCancelled());
  }

  SpeedLog get log => SpeedLog.read(saved.entries.where((MapEntry<String, String> each) => each.key.startsWith('speed-')).firstOrNull?.value);
}

Pack _pack() => (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build();

final String _biome = _pack().files.keys.firstWhere((String path) => path.startsWith('biomes/')),
    _key = _biome.substring(7, _biome.length - 5);

Json _answer(double millis, {String dimension = 'test'}) {
  Json line(String name, double cost, double count) =>
      <String, dynamic>{'name': name, 'count': count, 'millis': <double>[cost, cost, cost]};
  return <String, dynamic>{
    'dimension': dimension,
    'chunks': 400,
    'total': <double>[millis - 1, millis, millis + 1],
    'stages': <Json>[line('Caves', millis * .75, 1), line('Water', 2, 1)],
    'biomes': <Json>[line(_key, millis, 100), line('elsewhere', 3, 50)],
    'regions': <Json>[],
    'objects': <Json>[],
    'structures': <Json>[],
  };
}

Future<(Desk, _Iris)> _open(WidgetTester tester, {Pack? pack, bool engine = true}) async {
  final _Iris iris = _Iris();
  final Desk desk = Desk(tester, engine: engine, host: iris);
  await desk.start(pack ?? _pack());
  return (desk, iris);
}

extension on Desk {
  /// The page loads its code when it opens for the first time, which takes real time.
  Future<void> openTest() async {
    await show('Speed test');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle();
    await settle();
  }

  Future<void> measure(_Iris iris, double millis) async {
    await press('Start');
    iris.answer.complete(_answer(millis));
    await settle();
  }
}

void main() {
  testWidgets('a test starts, tells how far it is and shows what costs the most', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    expect((desk.has('Start'), desk.has('No results yet.'), desk.has('Choose dimension')), (true, true, false));
    await desk.press('Start');
    expect(iris.tests.single, (desk.pack, 'test'));
    iris.report('Round 2 of 3', .6);
    await desk.settle();
    expect((desk.has('Round 2 of 3'), desk.has('Stop'), desk.has('Start')), (true, true, false));
    iris.answer.complete(_answer(20));
    await desk.settle();
    expect((desk.has('20.0 ms'), desk.has('50.0'), desk.has('± 1.00 ms')), (true, true, true));
    expect((desk.here('Caves'), desk.has('75%'), desk.has('15.0 ms')), (true, true, true));
    expect(desk.has('Difference'), isFalse);
    expect(iris.log.runs.single.iris, irisCommit);
    await desk.close();
  });

  testWidgets('a biome opens from the result, and the result stays', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    await desk.measure(iris, 20);
    await desk.pressHere('Biomes');
    expect(desk.has('25% of the area'), isTrue);
    await desk.tap(desk.text('25% of the area'));
    expect((desk.has('Start'), iris.agent.draft!.selection()['path']), (false, _biome));
    await desk.openTest();
    expect(desk.has('25% of the area'), isTrue);
    await desk.close();
  });

  testWidgets('the run before is beside the new one', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    await desk.measure(iris, 20);
    await desk.measure(iris, 21);
    expect((desk.has('Before'), desk.has('After'), desk.has('No difference')), (true, true, true));
    await desk.measure(iris, 42);
    expect((desk.has('+21.0 ms   +100%'), desk.has('21.0 ms'), desk.has('42.0 ms')), (true, true, true));
    await desk.press('Compare with');
    await desk.press('None');
    expect((desk.has('Before'), desk.has('Per chunk')), (false, true));
    await desk.close();
  });

  testWidgets('a stopped and a failed test keep the last result', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    await desk.measure(iris, 20);
    await desk.press('Start');
    await desk.press('Stop');
    expect((desk.has('Stopped'), desk.has('Start'), desk.has('20.0 ms')), (true, true, true));
    await desk.press('Start');
    expect(desk.has('Stopped'), isFalse);
    iris.answer.completeError(StateError('Iris stopped with exit code 1'));
    await desk.settle();
    expect((desk.has('Speed test failed'), desk.has('Iris stopped with exit code 1'), desk.has('20.0 ms')), (true, true, true));
    await desk.press('Start');
    expect(desk.has('Speed test failed'), isFalse);
    await desk.close();
    expect((iris.stops, iris.log.runs.length), (2, 1));
  });

  testWidgets('a test goes on while another page is on screen, and ends with the project', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    await desk.press('Start');
    await desk.show('Map');
    iris.report('Round 1 of 3', .3);
    iris.answer.complete(_answer(20));
    await desk.settle();
    expect(iris.log.runs, hasLength(1));
    await desk.openTest();
    expect(desk.has('20.0 ms'), isTrue);
    await desk.press('Start');
    await desk.close();
    expect(iris.stops, 1);
  });

  testWidgets('a pack with two dimensions asks for one', (WidgetTester tester) async {
    final Pack pack = _pack();
    final (Desk desk, _Iris iris) = await _open(
      tester,
      pack: pack.write('dimensions/moon.json', <String, dynamic>{...jsonDecode(utf8.decode(pack.files[pack.dimension]!)) as Json, 'name': 'Moon'}),
    );
    await desk.openTest();
    await desk.press('Choose dimension');
    await desk.press('Moon');
    await desk.press('Start');
    expect(iris.tests.single.$2, 'moon');
    await desk.close();
  });

  testWidgets('a narrow window has room, and the keyboard reaches all of it', (WidgetTester tester) async {
    final (Desk desk, _Iris iris) = await _open(tester);
    await desk.openTest();
    tester.view.physicalSize = const Size(390, 844);
    await desk.settle();
    await desk.measure(iris, 20);
    await desk.measure(iris, 42);
    expect((desk.has('+110%'), desk.has('Before')), (true, false));
    expect(tester.takeException(), isNull);
    // The bar of the window comes first.
    for (int i = 0; i < 90 && iris.tests.length < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null || find.descendant(of: find.byElementPredicate((Element e) => e == focused), matching: desk.text('Start')).evaluate().isEmpty) continue;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await desk.settle();
    }
    expect(iris.tests, hasLength(3));
    await desk.close();
  });

  testWidgets('there is no test without an engine', (WidgetTester tester) async {
    final (Desk desk, _Iris _) = await _open(tester, engine: false);
    // Every place of the tree is in sight.
    tester.view.physicalSize = const Size(1500, 2000);
    await desk.settle();
    expect((desk.has('Iris checks'), desk.has('Speed test')), (true, false));
    await desk.close();
  });
}
