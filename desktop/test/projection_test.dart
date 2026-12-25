import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart' show ArcaneApp;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio_desktop/still.dart';
import 'package:iris_studio_desktop/studio_slots.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'desk.dart';
import 'desktop_widgets.dart';
import 'repository_assets.dart';

class _Host extends DeskHost {
  @override
  Future<Uint8List> sampleRegion(String name) async => Uint8List.fromList(
    gzip.decode(File('../app/lib/assets/regions/$name.gz').readAsBytesSync()),
  );
}

final Finder _terrain = find.byType(NativeTerrain);
List<Pixels> _shown(WidgetTester tester) => <Pixels>[
  for (final NativeTerrain view in tester.widgetList<NativeTerrain>(_terrain)) view.data.source.pixels(),
];

/// The width of the picture in one row, where there is anything.
int _reach(Pixels frame, int row) {
  int left = frame.width, right = -1;
  for (int x = 0; x < frame.width; x++) {
    if (frame.rgba[row * frame.width + x] == 0) continue;
    if (x < left) left = x;
    right = x;
  }
  return right - left;
}

void main() {
  testWidgets('one press shows every 3D view in perspective and is remembered', (WidgetTester tester) async {
    final _Host host = _Host();
    final Desk desk = Desk(tester, host: host);
    await desk.start((Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test'
          ..trees = true)
        .build());
    host.agent.draft!.reveal('', 'Objects');
    await desk.settle();
    await desk.press(ObjectWall(host.agent.draft!.index()).objects.firstWhere((WallObject o) => o.variant != null).name);
    await desk.press('Compare');
    await desk.settle();
    final List<Pixels> before = _shown(tester);
    expect(before, hasLength(2));
    await desk.press('Perspective');
    final List<Pixels> after = _shown(tester);
    for (int i = 0; i < 2; i++) {
      expect(after[i].rgba, isNot(before[i].rgba), reason: 'view $i');
    }
    expect(host.saved['projection'], 'Perspective');

    // A view that opens later starts the same way.
    await desk.press('Compare');
    await desk.press('Compare');
    await desk.settle();
    for (final (int i, Pixels frame) in _shown(tester).indexed) {
      expect(frame.rgba, after[i].rgba);
    }
    await desk.press('Perspective');
    for (final (int i, Pixels frame) in _shown(tester).indexed) {
      expect(frame.rgba, before[i].rgba);
    }
    expect(host.saved['projection'], 'Isometric');
    await desk.close();
  });

  testWidgets('the next start shows what was chosen', (WidgetTester tester) async {
    final Uint8List cube = encodeFixedObject(8, 8, 8, <Voxel>[
      for (int i = 0; i < 512; i++) (x: (i & 7) - 4, y: ((i >> 3) & 7) - 4, z: (i >> 6) - 4, block: 'minecraft:stone'),
    ]);
    Future<Pixels> look(String? projection) async {
      final _Host host = _Host();
      if (projection != null) host.saved['projection'] = projection;
      final Desk desk = Desk(tester, host: host);
      await desk.start((Creation(Foundation.blank)
            ..key = 'test'
            ..name = 'Test')
          .build()
          .write('objects/cube.iob', cube));
      host.agent.draft!.reveal('objects/cube.iob', 'Design');
      await desk.settle();
      await desk.settle();
      final Pixels frame = _shown(tester).last;
      await desk.close();
      return frame;
    }

    final Pixels isometric = await look(null), perspective = await look('Perspective');
    expect((await look('Isometric')).rgba, isometric.rgba);
    // The upright edges of a cube lean towards each other.
    double lean(Pixels frame) => _reach(frame, frame.height * 2 ~/ 5) / _reach(frame, frame.height * 3 ~/ 5);
    expect(lean(isometric), closeTo(1, .01));
    expect(lean(perspective), greaterThan(1.03));
  });

  testWidgets('a template leaves its isometric picture when perspective is on', (WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1660, 1000);
    addTearDown(tester.view.reset);
    final Finder still = find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region);
    for (final String projection in const <String>['Isometric', 'Perspective']) {
      final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
      await tester.pumpWidget(ArcaneApp(
        slots: studioSlots(),
        child: Studio(assets, _Host()..saved['projection'] = projection),
      ));
      for (int i = 0; i < 60 && _terrain.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(still, projection == 'Isometric' ? findsOneWidget : findsNothing);
      expect(_terrain, projection == 'Isometric' ? findsNothing : findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('the X slider keeps its place beside the icons of a narrow preview', (WidgetTester tester) async {
    final Desk desk = Desk(tester);
    await desk.start((Creation(Foundation.cavernous)
          ..key = 'test'
          ..name = 'Test')
        .build());
    desk.host.agent.draft!.reveal('caves/halls.json', 'Settings');
    await desk.settle();
    expect(desk.named('Perspective'), findsOneWidget);
    for (double width = 1300; width >= 1200; width -= 7) {
      tester.view.physicalSize = Size(width, 900);
      await desk.settle();
      final Finder slider = desk.named('X range');
      expect(slider, findsOneWidget, reason: '$width');
      final Rect room = tester.getRect(slider);
      Finder end(String layer) => find.descendant(of: find.ancestor(of: slider, matching: find.byType(Stack)).first, matching: desk.text(layer));
      // Both ends at the last block still show two numbers side by side.
      await tester.dragFrom(room.centerLeft + const Offset(8, 0), Offset(room.width, 0));
      await desk.settle();
      expect(tester.takeException(), isNull, reason: '$width');
      final List<Rect> ends = <Rect>[for (final Element at in end('63').evaluate()) tester.getRect(find.byWidget(at.widget))];
      expect(ends, hasLength(2), reason: '$width');
      expect(ends.first.overlaps(ends.last), isFalse, reason: '$width');
      for (final Rect at in ends) {
        expect(room.contains(at.centerLeft) && room.contains(at.centerRight), isTrue, reason: '$width $at in $room');
      }
      await desk.press('Surface');
    }
    await desk.close();
  });
}
