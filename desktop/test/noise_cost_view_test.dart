import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/noise_meter.dart' show CostRequest, OnCost;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';

import '../../app/test/smooth_iris.dart';
import 'editing.dart';

/// Measures nothing. The test says what each noise costs.
class _Costs extends LocalSketches {
  final List<CostRequest> asked = <CostRequest>[];
  late OnCost answer;
  late Completer<bool> _running;
  bool get running => !_running.isCompleted;
  _Costs() : super(() async => SmoothIris());

  @override
  SketchJob<bool> costs(Pack pack, CostRequest request, OnCost onCost) {
    asked.add(request);
    answer = onCost;
    final Completer<bool> running = _running = Completer<bool>();
    return SketchJob<bool>(running.future, () {
      if (!running.isCompleted) running.completeError(const SketchCancelled());
    });
  }

  void finish() => _running.complete(true);
}

class _Host extends EditingHost {
  final _Costs costs = _Costs();
  @override
  Sketches createSketches() => costs;
}

const String _swell = 'expressions/swell.json', _terrain = 'generators/terrain.json';

void main() {
  Future<(EditingDesk, _Costs)> wall(WidgetTester tester, Size size) async {
    final _Host host = _Host();
    final EditingDesk desk = EditingDesk(tester, engine: false, host: host);
    await desk.openAll(editingPack(), size: size);
    await desk.show('Noise styles');
    await desk.pressHere('All styles');
    await desk.press('All noise');
    return (desk, host.costs);
  }

  // A palette has the name of the terrain shape.
  double left(EditingDesk desk, String name) => desk.tester.getTopLeft(desk.named(name).last).dx;

  testWidgets('the wall shows what its noises cost and puts the slowest first', (WidgetTester tester) async {
    final (EditingDesk desk, _Costs costs) = await wall(tester, const Size(1500, 1000));
    expect(desk.has('Sort by cost'), isFalse);
    await desk.pressHere('Measure cost');
    final CostRequest request = costs.asked.single;
    expect(request.wanted, containsAll(<String>[_swell, _terrain, 'SIMPLEX']));
    expect(request.all, request.wanted);
    expect(desk.has('Measure cost'), isFalse);

    costs
      ..answer(_terrain, 3.44, .1)
      ..answer(_swell, 41, .2)
      ..answer('SIMPLEX', 1, .3);
    costs.finish();
    await desk.settle();
    expect(desk.has('3.4× simplex'), isTrue);
    expect(desk.has('41× simplex'), isTrue);
    expect(desk.has('Cancel'), isFalse);
    expect(left(desk, 'Terrain'), lessThan(left(desk, 'Swell')));

    await desk.pressHere('Sort by cost');
    expect(left(desk, 'Terrain'), greaterThan(left(desk, 'Swell')));
    await desk.close();
  });

  testWidgets('the costs that arrived stay when measuring stops, and only the others are measured next', (WidgetTester tester) async {
    final (EditingDesk desk, _Costs costs) = await wall(tester, const Size(1500, 1000));
    await desk.pressHere('Measure cost');
    costs.answer(_terrain, 3.44, .1);
    await desk.pressHere('Cancel');
    expect(costs.running, isFalse);
    expect(desk.has('3.4× simplex'), isTrue);
    await desk.pressHere('Measure cost');
    expect(costs.asked.last.wanted, isNot(contains(_terrain)));
    expect(costs.asked.last.all, contains(_terrain));
    await desk.close();
  });

  testWidgets('the biomes add up their terrain shapes and open at them', (WidgetTester tester) async {
    final (EditingDesk desk, _Costs costs) = await wall(tester, const Size(1500, 1000));
    await desk.pressHere('Measure cost');
    costs
      ..answer(_terrain, 3.44, .1)
      ..finish();
    await desk.settle();
    await desk.pressHere('Biomes');
    expect(desk.has('Terrain cost by biome'), isTrue);
    expect(desk.has('1 terrain shape'), isTrue);
    await desk.tap(desk.text('1 terrain shape').first);
    expect(desk.has('Terrain cost by biome'), isFalse);
    expect(desk.has('Close Biome Meadow'), isTrue);
    expect(desk.has('Terrain shapes 1'), isTrue);
    await desk.close();
  });

  testWidgets('the cost tools fit a phone', (WidgetTester tester) async {
    final (EditingDesk desk, _Costs costs) = await wall(tester, const Size(390, 844));
    await desk.pressHere('Measure cost');
    costs.answer(_terrain, 344, .1);
    await desk.settle();
    expect(tester.takeException(), isNull);
    expect(desk.has('Cancel'), isTrue);
    costs.finish();
    await desk.settle();
    expect(desk.has('340× simplex'), isTrue);
    await desk.pressHere('Biomes');
    expect(tester.takeException(), isNull);
    await desk.close();
  });
}
