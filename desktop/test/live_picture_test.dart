import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/region_stage.dart';
import 'package:iris_studio_desktop/surface.dart';

import '../../app/test/render_scene.dart';

class _Stage implements ImageStage {
  final List<RegionWindow> windows = <RegionWindow>[];
  final List<(int, int)> copies = <(int, int)>[];
  final Pixels copied = Pixels(2, 2);
  Painted answer = Painted.done;
  _Stage(this._image);
  final ui.Image _image;

  @override
  Painted paint(LiveCamera camera, RegionWindow window) {
    windows.add(window);
    return answer;
  }

  @override
  ui.Image? get image => windows.isEmpty ? null : _image;
  @override
  Rect get source => const Rect.fromLTWH(0, 0, 2, 2);
  @override
  Future<Pixels?> copy(LiveCamera camera, int width, int height) async {
    copies.add((width, height));
    return copied;
  }

  @override
  void hide() => hidden++;
  int hidden = 0;

  @override
  bool alive = true, busy = false, slow = false;
  @override
  bool covers(RegionOrbit scene, {bool walk = false}) => true;
  @override
  void dispose() => alive = false;
  @override
  void follow(RegionOrbit scene) {}
}

const int _red = 0xff0000ff, _green = 0xff00ff00, _blue = 0xffff0000;

Pixels _solid(int color) {
  final Pixels out = Pixels(4, 4);
  out.rgba.fillRange(0, 16, color);
  return out;
}

Future<_Stage> _stage(WidgetTester tester) async {
  final ui.Image? image = await tester.runAsync(() {
    final Completer<ui.Image> done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        Uint8List.sublistView(Uint32List(4)..fillRange(0, 4, _green)), 2, 2, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  });
  return _Stage(image!);
}

void main() {
  final RegionOrbit scene = RegionOrbit(sceneVolume().renderer(sceneAtlas()));

  Future<void> show(WidgetTester tester, LiveCamera live, {Object camera = 1}) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(1200, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: 600,
          height: 300,
          child: NativeTerrain(TerrainFrame(Pixels(0, 0), 300, 'Land', camera, (_) {},
              widthUnits: 400, heightUnits: 100, live: live, viewport: (_, _, _, _, _, _) {}, orbit: (_, _) {})),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('every pixel of the display is drawn, at every zoom', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    await show(tester, LiveCamera(stage, scene));
    // 400 x 100 units fit 600 points, which are 1200 pixels.
    expect(stage.windows.last, (width: 1200, height: 600, scale: 3, x: 0, y: 150));

    final TransformationController camera =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    camera.value = Matrix4.diagonal3Values(4, 4, 4)..setTranslationRaw(-100, 30, 0);
    await tester.pump();
    expect(stage.windows.last, (width: 1200, height: 600, scale: 12, x: -200, y: 660));
  });

  testWidgets('nothing is drawn again without a reason', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    final LiveCamera live = LiveCamera(stage, scene);
    await show(tester, live);
    final int before = stage.windows.length;
    await show(tester, live);
    tester.renderObject(find.byType(CustomPaint).first).markNeedsPaint();
    await tester.pump();
    expect(stage.windows.length, before);
    live.redraw!();
    await tester.pump();
    expect(stage.windows.length, before + 1);
  });

  testWidgets('a picture that has to wait is asked for again', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    final LiveCamera live = LiveCamera(stage, scene);
    await show(tester, live);
    stage.answer = Painted.later;
    live.redraw!();
    await tester.pump();
    final int waited = stage.windows.length;
    stage.answer = Painted.done;
    live.redraw!();
    await tester.pump();
    await tester.pump();
    expect(stage.windows.length, waited + 1);
  });

  /// A view that software or a stage fills with one color.
  Future<void> fill(WidgetTester tester, Pixels software, LiveCamera? live, {String view = 'orbit'}) =>
      tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            child: SizedBox(
              width: 400,
              height: 400,
              child: NativeTerrain(key: ValueKey<String>(view), TerrainFrame(software, 400, 'Land', 1, (_) {},
                  widthUnits: 4, heightUnits: 4, live: live, viewport: (_, _, _, _, _, _) {}, orbit: (_, _) {})),
            ),
          ),
        ),
      ));

  /// The color in the middle of that view.
  Future<int> seen(WidgetTester tester) async => (await tester.runAsync(() async {
    final RenderRepaintBoundary view = tester.renderObject(find.ancestor(
        of: find.byType(NativeTerrain), matching: find.byType(RepaintBoundary)).first);
    final ui.Image image = await view.toImage();
    final Uint32List pixels = Uint32List.sublistView((await image.toByteData(format: ui.ImageByteFormat.rawRgba))!);
    return pixels[image.height ~/ 2 * image.width + image.width ~/ 2];
  }))!;

  /// Lets other threads decode until the view shows [color].
  Future<void> become(WidgetTester tester, int color) async {
    for (int i = 0; i < 500 && await seen(tester) != color; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(await seen(tester), color);
  }

  testWidgets('the last picture of the card stays until software has the one of now', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    final Pixels before = _solid(_blue);
    await fill(tester, before, null);
    await become(tester, _blue);
    await fill(tester, before, LiveCamera(stage, scene));
    expect(await seen(tester), _green);

    await fill(tester, _solid(_red), null);
    expect(stage.hidden, 0);
    expect(await seen(tester), _green, reason: 'blue is from before the camera moved');
    await become(tester, _red);
    expect(stage.hidden, 1);

    await fill(tester, before, LiveCamera(stage, scene));
    await become(tester, _green);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await fill(tester, before, null);
    await become(tester, _blue);
    expect(stage.hidden, 2, reason: 'software had this picture all along');
  });

  testWidgets('a new view shows software while the card still draws for the last one', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    await fill(tester, _solid(_blue), LiveCamera(stage, scene), view: 'walk');
    expect(await seen(tester), _green);
    stage.answer = Painted.later;
    final LiveCamera live = LiveCamera(stage, scene);
    await fill(tester, _solid(_red), live);
    await become(tester, _red);
    stage.answer = Painted.done;
    live.redraw!();
    await tester.pump();
    expect(await seen(tester), _green);
  });

  testWidgets('the picture outlives its view for the next one', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    final LiveCamera live = LiveCamera(stage, scene);
    await show(tester, live);
    expect(live.picture, isNull);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.copies, <(int, int)>[(400, 100)]);
    expect(live.picture!(), same(stage.copied));

    live.redraw!();
    expect(live.picture, isNull, reason: 'the camera moved');
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(stage.copies.length, 2, reason: 'closed before the view came to rest');
    expect(live.picture!(), same(stage.copied));
    expect(live.redraw, isNull);
  });

  testWidgets('a moving camera leaves no copy', (WidgetTester tester) async {
    final _Stage stage = await _stage(tester);
    final LiveCamera live = LiveCamera(stage, scene)..moving = true;
    await show(tester, live);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(stage.copies, isEmpty);
  });
}
