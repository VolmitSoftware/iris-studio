import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/still.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'desk.dart';
import 'repository_assets.dart';

class _Host extends StudioHost {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  final List<Uint8List> saved = <Uint8List>[];
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<bool> save(String name, Uint8List data) async {
    saved.add(data);
    return true;
  }
  @override
  Future<Uint8List> sampleRegion(String name) async => Uint8List.fromList(
    gzip.decode(File('../app/lib/assets/regions/$name.gz').readAsBytesSync()),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stage implements RegionStage {
  final void Function() changed;
  _Stage(this.changed);
  @override
  bool alive = true;
  @override
  bool busy = true;
  @override
  bool slow = false;
  bool ready = false, disposed = false;
  RegionOrbit? scene;
  @override
  void follow(RegionOrbit scene) => this.scene = scene;
  @override
  bool covers(RegionOrbit scene, {bool walk = false}) => ready && identical(scene, this.scene);
  @override
  void dispose() => disposed = true;

  void evict() {
    scene = null;
    answer(ready: false);
  }

  void answer({required bool ready, bool alive = true, bool slow = false}) {
    this
      ..ready = ready
      ..alive = alive
      ..slow = slow
      ..busy = false;
    changed();
  }
}

class _Gpu implements RegionHost {
  final bool works;
  _Stage? stage;
  int opened = 0;
  _Gpu({this.works = true});
  @override
  Future<RegionStage?> open(void Function() changed) async {
    opened++;
    return works ? stage = _Stage(changed) : null;
  }
}

final Finder _terrain = find.byType(NativeTerrain);
TerrainFrame _view(WidgetTester tester) => tester.widget<NativeTerrain>(_terrain).data;

Future<_Host> _open(WidgetTester tester, _Gpu gpu) async {
  RegionHost.current = gpu;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1660, 1000);
  final _Host host = _Host();
  final slots = nativeSlots()
    ..register(surfaceSlot, desktopSurface)
    ..register(pictureSlot, nativePicture)
    ..register(terrainSlot, NativeTerrain.new)
    ..register(stillSlot, NativeStill.new);
  final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
  await tester.pumpWidget(ArcaneApp(slots: slots, child: Studio(assets, host)));
  addTearDown(() {
    RegionHost.current = null;
    tester.view.reset();
  });
  await tester.tap(find.byWidgetPredicate((Widget w) => w is NativeStill && w.data.region));
  for (int i = 0; i < 300 && _terrain.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  return host;
}

Finder _named(String label) =>
    find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == label).first;

/// A volume of one chunk, which the GPU has quickly.
Future<void> _openSmall(WidgetTester tester, _Gpu gpu) async {
  await _open(tester, gpu);
  await tester.tap(_named('Location 1'));
  await _small(tester);
}

Future<void> _small(WidgetTester tester) async {
  await tester.pump();
  for (int i = 0; i < 300 && (_terrain.evaluate().isEmpty || _view(tester).widthUnits >= 1024); i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// Lets software finish, and the GPU take over.
Future<void> _shine(WidgetTester tester, _Gpu gpu) async {
  for (int i = 0; i < 300 && gpu.stage!.scene == null; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
  gpu.stage!.answer(ready: true);
  await tester.pump();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 2));
}

bool _coarse(TerrainFrame view) => view.source.width == view.widthUnits ~/ 3;

void main() {
  testWidgets('software draws a large volume before the GPU reads it', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    expect(_coarse(_view(tester)), isTrue);
    expect(gpu.opened, 1);
    for (int i = 0; i < 300 && _coarse(_view(tester)); i++) {
      expect(gpu.stage?.scene, isNull);
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(_view(tester).source.width, _view(tester).widthUnits);
    expect(_view(tester).live, isNull);
    await tester.pump();
    expect(gpu.stage!.scene, isNotNull);

    gpu.stage!.answer(ready: true);
    await tester.pump();
    final LiveCamera live = _view(tester).live!;
    expect(live.stage, gpu.stage);
    expect(live.moving, isFalse);
    expect(gpu.opened, 1);
    int redraws = 0;
    live.redraw = () => redraws++;
    await tester.pump(const Duration(milliseconds: 300));
    expect(redraws, 0, reason: 'nothing changed');
    await _close(tester);
    expect(gpu.stage!.disposed, isTrue);
  });

  testWidgets('a small volume has all of its detail before the GPU has it', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _openSmall(tester, gpu);
    final Raster first = _view(tester).source;
    expect(first.width, _view(tester).widthUnits);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_view(tester).source, same(first));
    gpu.stage!.answer(ready: true);
    await tester.pump();
    expect(_view(tester).live, isNotNull);
    await _close(tester);
  });

  testWidgets('a GPU that takes long leaves a full frame', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _openSmall(tester, gpu);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_view(tester).source.width, _view(tester).widthUnits);
    expect(_view(tester).live, isNull);
    gpu.stage!.answer(ready: true);
    await tester.pump();
    expect(_view(tester).live, isNotNull);
    await _close(tester);
  });

  testWidgets('a browser without a GPU gets its full frame at once', (WidgetTester tester) async {
    await _open(tester, _Gpu(works: false));
    await tester.pump(const Duration(milliseconds: 30));
    expect(_view(tester).source.width, _view(tester).widthUnits);
    await _close(tester);
  });

  testWidgets('a stage that ends early is replaced at once', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    gpu.stage!.answer(ready: false, alive: false);
    await tester.pump(const Duration(milliseconds: 30));
    expect(_view(tester).source.width, _view(tester).widthUnits);
    await _close(tester);
  });

  testWidgets('a lost picture stays until software has drawn it', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    gpu.stage!.answer(ready: false, alive: false);
    expect(_view(tester).live, isNotNull);
    await tester.pump(const Duration(milliseconds: 30));
    expect(_view(tester).live, isNull);
    expect(_view(tester).source.width, _view(tester).widthUnits);
    await _close(tester);
  });

  testWidgets('a view that opens again takes the picture of the one before', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _openSmall(tester, gpu);
    await _shine(tester, gpu);
    final TerrainFrame before = _view(tester);
    final Pixels image = Pixels(before.widthUnits, before.heightUnits);
    before.live!.picture = () => image;
    final int opened = gpu.opened;
    tester.view.physicalSize = const Size(620, 1000);
    await _small(tester);
    expect(gpu.opened, opened + 1);
    expect(_view(tester).source, same(image));
    await _close(tester);
  });

  testWidgets('a whole model turns around its middle, a close one around the block under the pointer', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    RegionHost.current = gpu;
    addTearDown(() => RegionHost.current = null);
    final Desk desk = Desk(tester);
    await desk.open('procedural/sample.json', <String, dynamic>{
      'materials': <dynamic>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
      'parts': <dynamic>[
        <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': 9, 'depth': 9, 'height': 9}},
      ],
    });
    await _shine(tester, gpu);
    Future<RegionOrbit> turned() async {
      final TestGesture mouse = await tester.startGesture(
        tester.getCenter(_terrain) + const Offset(12, 9),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.moveBy(const Offset(40, 0));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 240));
      return _view(tester).live!.orbit;
    }

    final double yaw = _view(tester).live!.orbit.yaw;
    final RegionOrbit whole = await turned();
    expect(whole.yaw, isNot(yaw));
    expect(whole.anchor, isNull);
    _view(tester).zoom(4);
    expect((await turned()).anchor, isNotNull);
    _view(tester).zoom(1);
    final OrbitAnchor middle = (await turned()).anchor!;
    expect((middle.x, middle.y, middle.z), (4.5, 4.5, 4.5));
    await desk.close();
  });

  /// Ends the stage of an object, and then changes the object.
  Future<void> edited(WidgetTester tester, {required bool slow}) async {
    final _Gpu gpu = _Gpu();
    RegionHost.current = gpu;
    addTearDown(() => RegionHost.current = null);
    Map<String, dynamic> cube(int size) => <String, dynamic>{
      'materials': <dynamic>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
      'parts': <dynamic>[
        <String, dynamic>{'role': 'stone', 'box': <String, dynamic>{'width': size, 'depth': size, 'height': size}},
      ],
    };
    final Desk desk = Desk(tester);
    await desk.open('procedural/sample.json', cube(9));
    await _shine(tester, gpu);
    expect(_view(tester).live, isNotNull);
    final int opened = gpu.opened;
    gpu.stage!.answer(ready: false, alive: false, slow: slow);
    await desk.settle();
    expect(_view(tester).live, isNull);
    expect(gpu.opened, opened);
    final Future<String?> changed = desk.host.agent.draft!.edit!(desk.pack, desk.pack.write('procedural/sample.json', cube(5)));
    await desk.settle();
    expect(await changed, isNull);
    expect(gpu.opened, slow ? opened + 1 : opened);
    if (slow) await _shine(tester, gpu);
    expect(_view(tester).live, slow ? isNotNull : isNull);
    await desk.close();
  }

  testWidgets('an object too much for the GPU gets another try once it changes',
      (WidgetTester tester) => edited(tester, slow: true));
  testWidgets('an object the GPU cannot take stays with software',
      (WidgetTester tester) => edited(tester, slow: false));

  testWidgets('land turns around its middle until it is close', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    Future<RegionOrbit> turned() async {
      final TestGesture mouse = await tester.startGesture(
        tester.getCenter(_terrain) + const Offset(8, 6),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.moveBy(const Offset(40, 0));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 240));
      return _view(tester).live!.orbit;
    }

    final RegionOrbit whole = await turned();
    expect(whole.anchor, isNull);
    _view(tester).zoom(4);
    expect((await turned()).anchor, isNotNull);
    await _close(tester);
  });

  testWidgets('a turn only asks the host for new pictures', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    final TerrainFrame view = _view(tester);
    int redraws = 0;
    view.live!.redraw = () => redraws++;
    final double yaw = view.live!.orbit.yaw;
    final TestGesture mouse = await tester.startGesture(
      tester.getCenter(_terrain),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    for (int i = 0; i < 4; i++) {
      await mouse.moveBy(const Offset(12, 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(redraws, 4);
    expect(view.live!.moving, isTrue);
    expect(view.live!.orbit.yaw, isNot(yaw));
    expect(_view(tester), same(view));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(redraws, 5);
    expect(view.live!.moving, isFalse);
    expect(_view(tester).live, same(view.live));
    await _close(tester);
  });

  testWidgets('a cut moves its slider and leaves the rest until it settles', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    final Finder slider = find.byWidgetPredicate(
      (Widget w) => w is Semantics && w.properties.label == 'Sample slice',
    );
    final Rect box = tester.getRect(slider);
    final TestGesture mouse = await tester.startGesture(
      box.topCenter + const Offset(0, 14),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(Offset(0, box.height * .1));
    await tester.pump(const Duration(milliseconds: 16));
    final TerrainFrame view = _view(tester);
    String value() => tester.widget<Semantics>(slider).properties.value!;
    final String before = value();
    await mouse.moveBy(Offset(0, box.height * .1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(value(), isNot(before));
    expect(_view(tester), same(view));
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(_view(tester), isNot(same(view)));
    expect(_view(tester).live, same(view.live));
    await _close(tester);
  });

  testWidgets('a saved picture is the software frame', (WidgetTester tester) async {
    Future<Uint8List> save(_Gpu gpu) async {
      final _Host host = await _open(tester, gpu);
      if (gpu.works) await _shine(tester, gpu);
      await tester.tap(_named('Download'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Picture'));
      await tester.pump(const Duration(milliseconds: 50));
      await _close(tester);
      return host.saved.single;
    }

    expect(await save(_Gpu()), await save(_Gpu(works: false)));
  });

  testWidgets('a walk whose volume had to leave the GPU waits for the next step', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    await tester.tap(_named('Walk around'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(_view(tester).live!.walk, isNotNull);
    gpu.stage!.evict();
    await tester.pump(const Duration(milliseconds: 300));
    expect(gpu.stage!.scene, isNull, reason: 'two walks would take turns forever');
    expect(_view(tester).live, isNull);
    _view(tester).walkKey!('W', true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(gpu.stage!.scene, isNotNull);
    _view(tester).walkKey!('W', false);
    await _close(tester);
  });

  testWidgets('a walk goes on with the same stage', (WidgetTester tester) async {
    final _Gpu gpu = _Gpu();
    await _open(tester, gpu);
    await _shine(tester, gpu);
    await tester.tap(_named('Walk around'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final TerrainFrame walk = _view(tester);
    expect(walk.live!.walk, isNotNull);
    int redraws = 0;
    walk.live!.redraw = () => redraws++;
    walk.walkKey!('W', true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(redraws, greaterThan(2));
    expect(_view(tester), same(walk));
    walk.walkKey!('W', false);
    await tester.pump(const Duration(milliseconds: 400));
    gpu.stage!.answer(ready: false, alive: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_view(tester).live, isNull);
    expect(_view(tester).source.width, greaterThan(1));
    _view(tester).walkKey!('ESCAPE', true);
    await tester.pump();
    expect(_view(tester).live, isNull);
    expect(gpu.opened, 1);
    await _close(tester);
  });
}
