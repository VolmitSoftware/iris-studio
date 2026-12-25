import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio_desktop/paint_pool.dart';

import '../../app/test/render_scene.dart';

bool _always() => true;

void _same(Pixels? painted, Pixels expected, String view) {
  expect((painted?.width, painted?.height), (expected.width, expected.height), reason: view);
  expect(painted!.rgba, expected.rgba, reason: view);
  expect(painted.multiplied, <int>[for (final int px in expected.rgba) _multiplied(px)], reason: '$view, on screen');
}

/// The color the engine takes for a pixel with straight alpha.
int _multiplied(int px) {
  final int alpha = px >>> 24;
  int channel(int shift) => ((px >>> shift & 255) * alpha + 127) ~/ 255;
  return Pixels.channels(channel(0), channel(8), channel(16), alpha);
}

/// Keeps what the threads report.
class _Times extends PaintPace {
  final List<(double, int)> all = <(double, int)>[];
  _Times() : super(RegionCrop.most);
  @override
  void took(double milliseconds, int pixels) => all.add((milliseconds, pixels));
}

/// The same volume on this thread alone and on those of a pool.
Future<void> _compare(RegionVolume Function() make, Atlas atlas) async {
  final RegionOrbit alone = RegionOrbit(make().renderer(atlas));
  PaintHost.current = PaintPool(3);
  final RegionRenderer region = make().renderer(atlas)..hold();
  PaintHost.current = null;
  expect(region.shared, isTrue);
  final RegionOrbit scene = RegionOrbit(region);
  Future<void> look(String view) async {
    alone
      ..yaw = scene.yaw
      ..pitch = scene.pitch
      ..perspective = scene.perspective
      ..bounds = scene.bounds
      ..pivot = scene.pivot
      ..highlight = scene.highlight;
    _same(await scene.glance(null, _always), alone.render(), '$view, moving');
    final Pixels full = alone.render();
    expect(full.rgba.any((int pixel) => pixel != 0), isTrue, reason: view);
    _same(await scene.finish(_always), full, view);
    final RegionCrop crop = RegionCrop(scene.width ~/ 3, scene.height ~/ 3, 90, 70, 4);
    _same(await scene.refine(null, crop, _always), (await alone.refine(null, crop, _always))!, '$view, close');
    final double u = scene.width / 2, v = scene.height * .55;
    await scene.grabShared(u, v, 4);
    alone.grab(u, v, 4);
    expect(scene.anchor, alone.anchor, reason: view);
  }

  await look('first');
  scene.turn(140, -30);
  await look('turned');
  scene.bounds = scene.area.limits.withCut('Y', scene.area.floor + scene.area.height ~/ 3);
  await look('cut');
  scene.highlight = scene.area.palette[1];
  await look('highlighted');
  scene.highlight = null;
  scene.pivot = scene.bounds;
  scene.turn(0, -300);
  await look('from below');
  scene
    ..perspective = true
    ..anchor = alone.anchor = null;
  await look('from below in perspective');
  scene
    ..pivot = null
    ..highlight = scene.area.palette[1]
    ..turn(0, 200);
  await look('highlighted in perspective');
  region.release();
  expect(region.shared, isFalse);
}

void main() {
  final Atlas atlas = sceneAtlas();
  tearDown(() => PaintHost.current = null);

  test('threads paint a region as one would', () => _compare(() => sceneVolume(overhangs: true), atlas));
  test('threads paint an object as one would', () => _compare(() => RegionVolume.model(sceneModel()), atlas));
  test('threads paint a field as one would', () => _compare(
      () => RegionVolume.field(32, 0, (int x, int y, int z) => x + z < y ? 0 : 0x400000 + x * 8), atlas));

  test('threads paint a walk as one would', () async {
    final RegionWalk alone = RegionWalk(RegionOrbit(sceneVolume(overhangs: true).renderer(atlas)))..spawn();
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume(overhangs: true).renderer(atlas)..hold();
    expect(region.solid, isFalse);
    await region.solidify();
    expect(region.solid, isTrue);
    final RegionWalk walk = RegionWalk(RegionOrbit(region))..spawn();
    for (int i = 0; i < 4; i++) {
      for (final RegionWalk player in <RegionWalk>[walk, alone]) {
        player
          ..look(160, 20)
          ..keys.add('W')
          ..step(.4);
      }
      expect((walk.x, walk.y, walk.z), (alone.x, alone.y, alone.z));
      _same(await walk.glance(120, 80, _always), alone.render(120, 80), 'step $i');
    }
    _same(await walk.finish(320, 200, _always), alone.render(320, 200), 'resting');
    region.release();
  });

  test('only pictures somebody waits for are finished', () async {
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume().renderer(atlas)..hold();
    final RegionOrbit scene = RegionOrbit(region);
    bool wanted = true;
    final Future<Pixels?> old = scene.glance(null, () => wanted);
    wanted = false;
    expect(await scene.glance(null, _always), isNotNull);
    expect(await old, isNull);

    final Future<Pixels?> cut = scene.glance(null, _always);
    region.release();
    expect(await cut, isNull);
    region.hold();
    expect(await scene.glance(null, _always), isNotNull);
    region.release();
  });

  test('threads tell the pace how long a finished picture took', () async {
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume().renderer(atlas)..hold();
    final RegionOrbit scene = RegionOrbit(region);
    final _Times pace = _Times();
    Future<void> timed(int pixels, Future<Pixels?> Function() paint) async {
      final Stopwatch clock = Stopwatch()..start();
      expect((await paint())!.rgba, hasLength(pixels));
      final (double milliseconds, int counted) = pace.all.single;
      expect(counted, pixels);
      expect(milliseconds, inExclusiveRange(0, clock.elapsedMicroseconds / 1000 + 1));
      pace.all.clear();
    }

    await timed(scene.width * scene.height, () => scene.glance(null, _always, pace));
    const RegionCrop crop = RegionCrop(20, 20, 90, 70, 4);
    await timed(crop.pixels, () => scene.glance(crop, _always, pace));
    await region.solidify();
    final RegionWalk walk = RegionWalk(scene)..spawn();
    await timed(120 * 80, () => walk.glance(120, 80, _always, pace));

    bool wanted = true;
    final Future<Pixels?> old = scene.glance(crop, () => wanted, pace);
    wanted = false;
    await timed(crop.pixels, () => scene.glance(crop, _always, pace));
    expect(await old, isNull);
    expect(pace.all, isEmpty);
    region.release();
  });

  test('only a picture with a chosen material has other colors on screen', () async {
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume().renderer(atlas)..hold();
    final RegionOrbit scene = RegionOrbit(region);
    final Pixels plain = (await scene.glance(null, _always))!;
    expect(plain.multiplied, same(plain.rgba));
    scene.highlight = scene.area.palette[1];
    final Pixels faded = (await scene.glance(null, _always))!;
    expect(faded.rgba.where((int px) => px >>> 24 == 40), isNotEmpty);
    expect(faded.multiplied, isNot(same(faded.rgba)));
    region.release();
  });

  test('a sharp picture leaves room for questions and other views', () async {
    PaintHost.current = PaintPool(1);
    final RegionRenderer region = sceneVolume(overhangs: true).renderer(atlas)..hold();
    final RegionRenderer other = sceneVolume().renderer(atlas)..hold();
    final RegionOrbit scene = RegionOrbit(region), beside = RegionOrbit(other);
    await scene.glance(null, _always);
    await beside.glance(null, _always);
    final List<String> ended = <String>[];
    // Large enough that a busy computer can ask for the others before it is done.
    final RegionCrop crop = RegionCrop(0, 0, scene.width, scene.height, 12);
    final Future<Pixels?> sharp = scene.refine(null, crop, _always)..then((_) => ended.add('sharp'));
    // The same volume from elsewhere and another one, painted in between.
    final RegionOrbit turned = RegionOrbit(region)..turn(140, -30);
    final Future<Pixels?> small = turned.glance(null, _always)..then((_) => ended.add('small'));
    final Future<Pixels?> second = beside.glance(null, _always)..then((_) => ended.add('beside'));
    await beside.grabShared(beside.width / 2, beside.height * .55, 4);
    ended.add('answer');
    final Pixels? picture = await sharp;
    expect(ended.last, 'sharp');
    expect(ended, hasLength(4));
    PaintHost.current = null;
    final RegionOrbit alone = RegionOrbit(sceneVolume(overhangs: true).renderer(atlas));
    _same(picture, (await alone.refine(null, crop, _always))!, 'sharp');
    _same(await small, (alone..turn(140, -30)).render(), 'small');
    _same(await second, RegionOrbit(sceneVolume().renderer(atlas)).render(), 'beside');
    region.release();
    other.release();
  });

  test('a late answer does not move a camera that went on', () async {
    PaintHost.current = PaintPool(1);
    final RegionRenderer region = sceneVolume().renderer(atlas)..hold();
    final RegionOrbit scene = RegionOrbit(region);
    final Future<void> asked = scene.grabShared(scene.width / 2, scene.height * .55, 4);
    scene.turn(40, 0);
    await asked;
    expect(scene.anchor, isNull);
    region.release();
  });

  test('threads read bundled images and models', () async {
    final MojangMedia media = await repositoryMedia('..');
    final Map<String, Uint8List> shapes = repositoryBundle('..', 'iris/shapes');
    await _compare(() => sceneVolume(overhangs: true),
        Atlas(shapes, media.textures, sourceLabel: 'client', modelFiles: media.models));
    await _compare(() => sceneVolume(overhangs: true),
        Atlas(shapes, bundled(Map<String, Uint8List>.of(media.textures)), sourceLabel: 'pack'));
  });

  test('a view keeps the volume of another one', () async {
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume().renderer(atlas)
      ..hold()
      ..hold()
      ..release();
    expect(await RegionOrbit(region).glance(null, _always), isNotNull);
    region.release();
    expect(region.shared, isFalse);
  });

  test('a picture that fails says why', () async {
    PaintHost.current = PaintPool(2);
    final RegionRenderer region = sceneVolume().renderer(atlas)..hold();
    final RegionWalk walk = RegionWalk(RegionOrbit(region))..x = double.nan;
    await expectLater(walk.glance(60, 40, _always), throwsUnsupportedError);
    walk.x = 20;
    expect(await walk.glance(60, 40, _always), isNotNull);
    region.release();
  });
}
