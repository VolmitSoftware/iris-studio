import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

class _Host extends DeskHost {
  final List<Completer<List<Model>>> requests = <Completer<List<Model>>>[];
  @override
  Future<List<Model>> models(Pack pack, String key, {int? seed, double? decay, Report? report}) {
    final Completer<List<Model>> request = Completer<List<Model>>();
    requests.add(request);
    return request.future;
  }
}

List<Model> _block(String block) => <Model>[Model()..voxels.add((x: 0, y: 0, z: 0, block: block))];

/// The first recipe on the wall.
String _object(Desk desk) =>
    ObjectWall(desk.host.agent.draft!.index()).objects.firstWhere((WallObject object) => object.variant != null).name;

void main() {
  testWidgets('a comparison that was left asks again', (WidgetTester tester) async {
    final _Host host = _Host();
    final Desk desk = Desk(tester, host: host);
    await desk.start((Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..trees = true)
        .build());
    host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    await desk.press(_object(desk));
    await desk.press('Compare');
    final int asked = host.requests.length;
    host.agent.draft!.reveal('', 'Image maps');
    await desk.settle();
    host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    expect(host.requests, hasLength(asked + 1));
    host.requests.last.complete(_block('minecraft:gold_block'));
    await desk.settle();
    expect(desk.text('minecraft:gold_block'), findsOneWidget);
    await desk.close();
  });

  testWidgets('a comparison renders by itself and ignores a superseded engine result', (WidgetTester tester) async {
    final _Host host = _Host();
    final Desk desk = Desk(tester, host: host);
    final Pack pack = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..trees = true)
        .build();
    await desk.start(pack, size: const Size(1440, 900));
    host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    await desk.press(_object(desk));
    expect(find.byType(NativeTerrain), findsOneWidget);
    host.requests.clear();

    await desk.press('Compare');
    expect(host.requests, hasLength(1));
    expect(find.byType(NativeTerrain), findsNWidgets(2));
    await desk.press('Compare');
    expect(find.byType(NativeTerrain), findsOneWidget);
    host.requests.removeRange(1, host.requests.length);
    await desk.press('Compare');
    expect(host.requests, hasLength(2));
    host.requests.last.complete(_block('minecraft:gold_block'));
    await desk.settle();
    host.requests.first.complete(_block('minecraft:iron_block'));
    await desk.settle();
    expect(desk.text('minecraft:gold_block'), findsOneWidget);
    expect(desk.text('minecraft:iron_block'), findsNothing);
    expect(host.requests, hasLength(2));

    await desk.press('Open Left model');
    expect(desk.has('Hierarchy'), isTrue);
    expect(desk.has('Compare'), isFalse);
    await desk.close();
  });
}
