import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_gpu/gpu.dart' show gpuContext;
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart' show Model;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_session.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/region_stage.dart';

import '../../app/test/render_scene.dart';

/// These pictures need: flutter test --enable-impeller --enable-flutter-gpu
bool get _works {
  try {
    return gpuContext.minimumUniformByteAlignment > 0;
  } on Exception {
    return false;
  }
}

Future<void> _wait(bool Function() done) async {
  final Stopwatch time = Stopwatch()..start();
  while (!done()) {
    if (time.elapsed > const Duration(seconds: 60)) fail('Nothing happened for a minute');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// A stage that has the whole volume of [scene].
Future<ImageStage> _open(RegionCard card, RegionOrbit scene, {bool walk = false}) async {
  final ImageStage stage = (await card.open(() {}))! as ImageStage;
  stage.follow(scene);
  await _wait(() => stage.covers(scene, walk: walk) && !stage.busy);
  return stage;
}

Future<Pixels> _shoot(ImageStage stage, LiveCamera camera, RegionWindow window) async {
  await _wait(() => switch (stage.paint(camera, window)) {
    Painted.done => true,
    Painted.later => false,
    Painted.missing => fail('The stage lost its volume'),
  });
  expect(stage.source.size, ui.Size(window.width + 0.0, window.height + 0.0));
  return _read(stage);
}

/// The picture that [stage] shows.
Future<Pixels> _read(ImageStage stage) async {
  final ByteData data = (await stage.image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
  final Pixels out = Pixels(stage.source.width.toInt(), stage.source.height.toInt());
  for (int y = 0; y < out.height; y++) {
    out.rgba.setRange(y * out.width, (y + 1) * out.width, Uint32List.sublistView(data), y * stage.image!.width);
  }
  return out;
}

/// The part of the software picture around the middle, and where it lies.
Future<(Pixels, RegionWindow)> _software(RegionOrbit scene, int zoom) async {
  final int width = scene.width ~/ zoom, height = scene.height ~/ zoom;
  final int left = (scene.width - width) ~/ 2, top = (scene.height - height) ~/ 2;
  final double scale = zoom.toDouble();
  final Pixels image = (await scene.refine(null, RegionCrop(left, top, width, height, scale), () => true))!;
  return (image, (width: image.width, height: image.height, scale: scale, x: -left * scale, y: -top * scale));
}

/// The averages of squares of pixels, with the holes as black.
Pixels _averages(Pixels image, int size) {
  final Pixels out = Pixels(image.width ~/ size, image.height ~/ size);
  for (int i = 0; i < out.rgba.length; i++) {
    final List<int> sums = <int>[0, 0, 0, 0];
    for (int k = 0; k < size * size; k++) {
      final int x = i % out.width * size + k % size, y = i ~/ out.width * size + k ~/ size;
      final int pixel = image.rgba[y * image.width + x], alpha = pixel >>> 24;
      for (int c = 0; c < 4; c++) {
        sums[c] += c == 3 ? alpha : (pixel >> c * 8 & 255) * alpha ~/ 255;
      }
    }
    for (int c = 0; c < 4; c++) {
      out.rgba[i] |= sums[c] ~/ (size * size) << c * 8;
    }
  }
  return out;
}

/// The shares of drawn pixels that differ by at most [near] and by more than 40.
({double same, double wrong}) _compare(Pixels a, Pixels b, {int near = 8}) {
  int drawn = 0, same = 0, wrong = 0;
  for (int i = 0; i < a.rgba.length; i++) {
    final int p = a.rgba[i], q = b.rgba[i];
    if (p == 0 && q == 0) continue;
    drawn++;
    final int most = <int>[for (int c = 0; c < 32; c += 8) ((p >>> c & 255) - (q >>> c & 255)).abs()].reduce(math.max);
    if (most <= near) same++;
    if (most > 40) wrong++;
  }
  return (same: same / drawn, wrong: wrong / drawn);
}

/// Edges are smooth here and hard in software, which leaves a few pixels on them.
void _expectSame(Pixels software, Pixels card, String reason) {
  final ({double same, double wrong}) result = _compare(software, card);
  expect(result.same, greaterThan(.92), reason: reason);
  expect(result.wrong, lessThan(.045), reason: reason);
}

/// Blocks of a few pixels show average colors here and single texels in software.
void _expectLike(Pixels software, Pixels card, String reason) {
  final ({double same, double wrong}) result = _compare(_averages(software, 4), _averages(card, 4), near: 16);
  expect(result.same, greaterThan(.9), reason: reason);
  expect(result.wrong, lessThan(.005), reason: reason);
}

/// Pixels inside solid ground of the software picture where the background shines through. One
/// or two are blocks that end within a pixel, a cut that leaks has dozens.
int _gaps(Pixels software, Pixels card) {
  bool solid(Pixels image, int x, int y) => image.rgba[y * image.width + x] >>> 24 == 255;
  int gaps = 0;
  for (int y = 1; y < card.height - 1; y++) {
    for (int x = 1; x < card.width - 1; x++) {
      if (solid(card, x, y)) continue;
      bool inside = true;
      for (int k = 0; k < 9 && inside; k++) {
        inside = solid(software, x - 1 + k % 3, y - 1 + k ~/ 3);
      }
      if (inside) gaps++;
    }
  }
  return gaps;
}

/// A cube of stone with other blocks inside, which only a cut shows.
Model _rock() {
  const Map<(int, int, int), String> inside = <(int, int, int), String>{
    (4, 4, 4): slab, (4, 4, 2): 'minecraft:poppy', (4, 4, 6): 'minecraft:lightning_rod',
    (2, 5, 5): slab, (6, 5, 5): 'minecraft:poppy', (4, 2, 4): wetSlab, (4, 6, 4): wetSlab, (2, 2, 2): leaves,
    (4, 6, 3): 'minecraft:water', (4, 6, 5): 'minecraft:water', (4, 7, 4): 'minecraft:water',
  };
  final Model model = Model();
  for (int i = 0; i < 9 * 9 * 9; i++) {
    final (int x, int y, int z) = (i % 9, i ~/ 9 % 9, i ~/ 81);
    model.voxels.add((x: x, y: y, z: z, block: inside[(x, y, z)] ?? 'minecraft:stone'));
  }
  return model;
}

void main() {
  test('views stay on software without Flutter GPU', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await RegionCard().open(() {}), isNull);
  }, skip: _works);

  group('the graphics card shows', () {
    final Atlas atlas = sceneAtlas();
    final RegionVolume terrain = sceneVolume(overhangs: true);
    final SliceBox all = terrain.limits;
    late RegionCard card;
    setUp(() => card = RegionCard());
    RegionOrbit orbit(RegionVolume area, {double yaw = .7, double pitch = .58, bool perspective = false}) =>
        RegionOrbit(area.renderer(atlas))..yaw = yaw..pitch = pitch..perspective = perspective;

    void picture(String what, Future<void> Function() body) =>
        testWidgets(what, (WidgetTester tester) => tester.runAsync(body), timeout: const Timeout(Duration(minutes: 3)));

    Future<void> expectPictures(ImageStage stage, RegionOrbit scene, String reason) async {
      final LiveCamera camera = LiveCamera(stage, scene);
      final (Pixels far, RegionWindow whole) = await _software(scene, 1);
      _expectLike(far, await _shoot(stage, camera, whole), '$reason from far');
      // Below 16 pixels a block the card averages texels where software picks one.
      final (Pixels near, RegionWindow part) = await _software(scene, 16);
      _expectSame(near, await _shoot(stage, camera, part), '$reason from near');
    }

    for (final bool perspective in const <bool>[false, true]) {
      final String eye = perspective ? ', in perspective' : '';
      picture('land, plants, leaves and slabs from every direction$eye', () async {
        final RegionOrbit scene = orbit(terrain, perspective: perspective);
        final ImageStage stage = await _open(card, scene);
        for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (2.5, .3), (3.9, 1.2), (5.1, 1.1), (2.2, -.5)]) {
          scene..yaw = yaw..pitch = pitch;
          await expectPictures(stage, scene, '$yaw $pitch');
        }
      });

      picture('slices of the same mesh on every side$eye', () async {
        final RegionOrbit scene = orbit(terrain, perspective: perspective);
        final ImageStage stage = await _open(card, scene);
        for (final (double yaw, double pitch, int cut) in const <(double, double, int)>[(.7, .58, 27), (.7, .58, 33), (4.1, .58, 20), (2.4, -.4, 31)]) {
          scene
            ..yaw = yaw
            ..pitch = pitch
            ..bounds = (x: (all.x.$1 + 9, all.x.$2 - 30), y: (all.y.$1 + 3, all.y.$1 + cut), z: (all.z.$1 + 20, all.z.$2 - 11));
          expect(stage.covers(scene), isTrue, reason: 'a slice needs no other mesh');
          await expectPictures(stage, scene, '$yaw $pitch $cut');
        }
      });

      picture('what a cut opens in solid rock, without light between the blocks$eye', () async {
        final RegionOrbit scene = orbit(RegionVolume.model(_rock()), perspective: perspective);
        final SliceBox rock = scene.area.limits;
        SliceBox cut(String axis, int from, int to) {
          final int low = rock.along(axis).$1;
          return rock.withRange(axis, (low + from, low + to));
        }

        final ImageStage stage = await _open(card, scene);
        final LiveCamera camera = LiveCamera(stage, scene);
        for (final (double yaw, double pitch, SliceBox box) in <(double, double, SliceBox)>[
          (.7, .58, cut('X', 0, 4)), (3.9, .4, cut('X', 4, 8)), (.7, .5, cut('X', 4, 4)), (.7, .58, cut('Z', 0, 4)),
          (.7, .58, cut('Y', 0, 4)), (2.7, .9, cut('Y', 0, 6)), (.7, -.6, cut('Y', 4, 8)), (.7, .58, cut('Y', 0, 2)),
        ]) {
          scene..yaw = yaw..pitch = pitch..bounds = box;
          // The whole rock, and the blocks in its middle.
          for (final int zoom in const <int>[1, 2, 5]) {
            final (Pixels software, RegionWindow window) = await _software(scene, zoom);
            final Pixels shown = await _shoot(stage, camera, window);
            _expectSame(software, shown, '$box $zoom');
            expect(_gaps(software, shown), lessThan(4), reason: '$box $zoom');
          }
        }
      });

      picture('the sides of slabs on a cut far from the corner$eye', () async {
        final Model model = Model();
        for (int i = 0; i < 40 * 6 * 6; i++) {
          model.voxels.add((x: i ~/ 36, y: i ~/ 6 % 6, z: i % 6, block: i % 6 < 3 ? slab : wetSlab));
        }
        final RegionOrbit scene = orbit(RegionVolume.model(model), perspective: perspective);
        final SliceBox whole = scene.area.limits;
        final ImageStage stage = await _open(card, scene);
        final LiveCamera camera = LiveCamera(stage, scene);
        for (final double yaw in const <double>[.7, 3.9]) {
          final SliceBox layer = whole.withRange('X', (whole.x.$1 + 33, whole.x.$1 + 33));
          scene
            ..yaw = yaw
            ..bounds = layer
            ..pivot = layer;
          final (Pixels software, RegionWindow window) = await _software(scene, 1);
          _expectSame(software, await _shoot(stage, camera, window), '$yaw');
        }
      });

      picture('land without light along its cut faces$eye', () async {
        final RegionOrbit scene = orbit(terrain, perspective: perspective);
        final ImageStage stage = await _open(card, scene);
        final LiveCamera camera = LiveCamera(stage, scene);
        for (final SliceBox? box in <SliceBox?>[
          null, all.withRange('X', (all.x.$1, all.x.$1 + 70)), all.withRange('Z', (all.z.$1, all.z.$1 + 60)),
        ]) {
          scene.bounds = box;
          for (final int zoom in const <int>[2, 12]) {
            final (Pixels software, RegionWindow window) = await _software(scene, zoom);
            expect(_gaps(software, await _shoot(stage, camera, window)), lessThan(4), reason: '$box $zoom');
          }
        }
      });
    }

    picture('a model with water, a wet slab and parts over its neighbors', () async {
      final RegionOrbit scene = orbit(RegionVolume.model(sceneModel()));
      final ImageStage stage = await _open(card, scene);
      final LiveCamera camera = LiveCamera(stage, scene);
      for (final (double yaw, bool perspective) in const <(double, bool)>[(.7, false), (2.5, false), (4.4, false), (2.5, true)]) {
        scene..yaw = yaw..perspective = perspective;
        final (Pixels software, RegionWindow window) = await _software(scene, 1);
        _expectSame(software, await _shoot(stage, camera, window), '$yaw');
      }
    });

    picture('a highlighted block over faint ones', () async {
      final RegionOrbit scene = orbit(terrain)..highlight = leaves;
      final ImageStage stage = await _open(card, scene);
      await expectPictures(stage, scene, 'leaves');
      scene.highlight = 'minecraft:dirt';
      await _wait(() => stage.covers(scene) && !stage.busy);
      await expectPictures(stage, scene, 'dirt');
      scene.highlight = null;
      expect(stage.covers(scene), isTrue);
      await expectPictures(stage, scene, 'nothing');
    });

    picture('caves in the colors of their depth', () async {
      final RegionOrbit scene = orbit(terrain.cavities);
      await expectPictures(await _open(card, scene), scene, 'caves');
    });

    picture('what a walker sees', () async {
      final RegionOrbit scene = orbit(terrain);
      final ImageStage stage = await _open(card, scene, walk: true);
      final RegionWalk player = RegionWalk(scene)..spawn();
      final LiveCamera camera = LiveCamera(stage, scene, walk: player);
      for (final (double yaw, double pitch) in const <(double, double)>[(1.1, -.25), (3.9, .1), (5.2, -1)]) {
        player..yaw = yaw..pitch = pitch;
        _expectSame(player.render(560, 320), await _shoot(stage, camera, (width: 560, height: 320, scale: 1, x: 0, y: 0)), '$yaw');
      }
    });

    picture('several views in windows of any size', () async {
      final RegionOrbit land = orbit(terrain), model = orbit(RegionVolume.model(sceneModel()));
      final List<(ImageStage, RegionOrbit)> views = <(ImageStage, RegionOrbit)>[
        (await _open(card, land), land), (await _open(card, model), model),
      ];
      for (final (int width, int height) in const <(int, int)>[(300, 200), (301, 200), (700, 520), (90, 33)]) {
        final Iterable<Future<(Pixels, Pixels)>> shots = views.map(((ImageStage, RegionOrbit) view) async {
          final (ImageStage stage, RegionOrbit scene) = view;
          final (Pixels whole, _) = await _software(scene, 1);
          final Pixels part = Pixels(width, height);
          final int left = (scene.width - width) ~/ 2, top = (scene.height - height) ~/ 2;
          for (int i = 0; i < part.rgba.length; i++) {
            final int x = i % width + left, y = i ~/ width + top;
            if (x >= 0 && y >= 0 && x < scene.width && y < scene.height) part.rgba[i] = whole.rgba[y * scene.width + x];
          }
          final LiveCamera camera = LiveCamera(stage, scene);
          return (part, await _shoot(stage, camera, (width: width, height: height, scale: 1, x: -left + 0.0, y: -top + 0.0)));
        });
        for (final (Pixels software, Pixels shown) in await Future.wait(shots)) {
          _expectLike(software, shown, '$width x $height');
        }
      }
      final Pixels copy = (await views.first.$1.copy(LiveCamera(views.first.$1, land), land.width, land.height))!;
      _expectLike((await _software(land, 1)).$1, copy, 'copy');
      views.first.$1.dispose();
      expect(await views.first.$1.copy(LiveCamera(views.first.$1, land), 10, 10), isNull);
    });

    picture('fewer pixels while a slow card moves', () async {
      final RegionPace pace = RegionPace();
      card = RegionCard(pace: () => pace);
      final RegionOrbit scene = orbit(terrain);
      final ImageStage stage = await _open(card, scene);
      final LiveCamera camera = LiveCamera(stage, scene)..moving = true;
      final (Pixels software, RegionWindow window) = await _software(scene, 1);
      await _shoot(stage, camera, window);
      while (pace.detail == RegionDetail.full) {
        pace.frame(RegionPace.stuck + 1);
      }
      await _wait(() => stage.paint(camera, window) == Painted.done);
      expect(stage.source.size, ui.Size(window.width ~/ 2 + 0.0, window.height ~/ 2 + 0.0));
      _expectLike(_averages(software, 2), await _read(stage), 'half');
      camera.moving = false;
      _expectLike(software, await _shoot(stage, camera, window), 'whole');
    });

    picture('the camera of now after a busy moment', () async {
      final RegionOrbit scene = orbit(terrain);
      final ImageStage stage = await _open(card, scene, walk: true);
      const RegionWindow window = (width: 300, height: 200, scale: 1, x: 0, y: 0);
      final LiveCamera walk = LiveCamera(stage, scene, walk: RegionWalk(scene)..spawn()), next = LiveCamera(stage, scene);
      expect(<Painted>[for (int i = 0; i < 3; i++) stage.paint(walk, window)], <Painted>[Painted.done, Painted.done, Painted.later]);
      int asked = 0;
      next.redraw = () => asked++;
      expect(stage.paint(next, window), Painted.later);
      await _wait(() => asked > 0);
      expect(stage.paint(next, window), Painted.done);
    });

    picture('nothing of a view that gave its memory back', () async {
      card = RegionCard(limit: 1);
      final RegionOrbit scene = orbit(terrain), other = orbit(RegionVolume.model(sceneModel()));
      final ImageStage stage = await _open(card, scene);
      const RegionWindow window = (width: 300, height: 200, scale: 1, x: 0, y: 0);
      final Pixels shown = await _shoot(stage, LiveCamera(stage, scene), window);
      final ImageStage second = await _open(card, other);
      await _shoot(second, LiveCamera(second, other), window);
      expect(stage.covers(scene), isFalse, reason: 'no room for both');
      expect((await _read(stage)).rgba, shown.rgba, reason: 'software has not taken over');
      stage.hide();
      expect(stage.image, isNull);
      second.dispose();
      expect(second.image, isNull);
    });

    picture('another volume after a change', () async {
      final RegionOrbit scene = orbit(terrain);
      final ImageStage stage = await _open(card, scene);
      final RegionOrbit next = orbit(terrain, yaw: 2.4)..bounds = (x: all.x, y: (all.y.$1, all.y.$1 + 34), z: all.z);
      stage.follow(next);
      expect(stage.covers(scene), isFalse);
      expect(stage.paint(LiveCamera(stage, scene), (width: 10, height: 10, scale: 1, x: 0, y: 0)), Painted.missing);
      expect(stage.image, isNull);
      await _wait(() => stage.covers(next));
      await expectPictures(stage, next, 'water');
    });
  }, skip: !_works);
}
