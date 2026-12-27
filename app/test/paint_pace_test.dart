import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

/// The pixels of a picture that a painter with [each] milliseconds for a million
/// pixels and [start] for every picture settles on.
int _settle(PaintPace pace, int wanted, double each, {double start = 0, int pictures = 200}) {
  int pixels = 0;
  for (int i = 0; i < pictures; i++) {
    pixels = wanted < pace.budget ? wanted : pace.budget;
    pace.took(start + each * pixels / 1e6, pixels);
  }
  return pixels;
}

class _Counted extends PaintPace {
  int pictures = 0;
  _Counted(super.budget);
  @override
  void took(double milliseconds, int pixels) => pictures++;
}

void main() {
  test('pictures that are in time keep every pixel', () {
    final PaintPace pace = PaintPace(RegionCrop.most);
    expect(_settle(pace, 3800000, 10), 3800000);
    expect(pace.budget, RegionCrop.most);
  });

  test('one or two late pictures change nothing', () {
    final PaintPace pace = PaintPace(RegionCrop.most);
    for (int i = 0; i < 50; i++) {
      pace
        ..took(300, 1600000)
        ..took(300, 1600000)
        ..took(20, 1600000);
    }
    expect(pace.budget, RegionCrop.most);
  });

  test('three late pictures in a row take as many pixels away as they have to', () {
    final PaintPace pace = PaintPace(RegionCrop.most)
      ..took(80, 1600000)
      ..took(80, 1600000);
    expect(pace.budget, RegionCrop.most);
    pace.took(80, 1600000);
    expect(pace.budget, 800000);
  });

  test('one slow picture among fast ones does not hold back the detail', () {
    final PaintPace pace = PaintPace(400000);
    for (final double time in <double>[8, 8, 45, 8, 8, 8]) {
      pace.took(time, 400000);
    }
    expect(pace.budget, 1129411);
  });

  test('a slow moment of the computer costs little', () {
    final PaintPace pace = PaintPace(RegionCrop.most)
      ..took(900, 1600000)
      ..took(60, 1600000)
      ..took(900, 1600000);
    expect(pace.budget, 1066666);
    pace
      ..took(900, 1000000)
      ..took(900, 1000000)
      ..took(900, 1000000);
    expect(pace.budget, 250000);
  });

  test('the detail comes back with the speed', () {
    final PaintPace pace = PaintPace(RegionCrop.most);
    final int slow = _settle(pace, 1600000, 200);
    expect(slow, 200000);
    expect(_settle(pace, 1600000, 8, start: 2), 1600000);
  });

  test('a painter that is a little too slow does not go back and forth', () {
    final PaintPace pace = PaintPace(RegionCrop.most);
    _settle(pace, 1600000, 36);
    final int budget = pace.budget;
    for (int i = 0; i < 100; i++) {
      _settle(pace, 1600000, 36, pictures: 1);
      expect(pace.budget, budget);
    }
  });

  test('the slowest painter still gets a picture to steer by', () {
    final PaintPace pace = PaintPace(RegionCrop.most);
    expect(_settle(pace, 1600000, 5000), PaintPace.least);
  });

  test('a part that has to have fewer pixels keeps its place', () {
    const RegionCrop part = RegionCrop(20, 30, 300, 200, 8);
    expect(part.within(part.pixels), same(part));
    final RegionCrop less = part.within(2000000);
    expect((less.left, less.top, less.width, less.height, less.scale), (20, 30, 300, 200, 5));
    expect(part.within(40000).scale, 1);
    final RegionCrop rough = part.within(20000);
    expect((rough.left, rough.top, rough.width, rough.height, rough.scale), (20, 30, 300, 200, .5));
    // Three units for a pixel do not fit into 200.
    final RegionCrop least = part.within(7000);
    expect((least.width, least.height, least.pixelWidth, least.pixelHeight), (300, 201, 100, 67));
  });

  test('a moving object has the size and the textures of one at rest', () {
    final RegionOrbit scene = RegionOrbit(RegionVolume.model(sceneModel()).renderer(sceneAtlas()));
    final RegionCrop part = RegionCrop.visible(scene.lens(), 800, 600, 1, 0, 0, 2, pad: false)!;
    for (int i = 0; i < 4; i++) {
      scene.turn(20, 4);
      final Pixels moving = scene.move(part.within(RegionCrop.most), PaintPace(RegionCrop.most));
      expect(moving.rgba, scene.patch(part).rgba);
      expect(scene.move(null, PaintPace(RegionCrop.most)), same(scene.render()));
    }
    final Pixels small = scene.move(null, PaintPace(120000));
    expect((small.width, small.height), (scene.width ~/ 2, scene.height ~/ 2));
  });

  test('a picture that did not have to be painted again says nothing about the speed', () {
    final RegionVolume area = sceneVolume();
    final RegionOrbit scene = RegionOrbit(area.renderer(sceneAtlas()));
    final _Counted pace = _Counted(120000);
    final Pixels first = scene.move(null, pace);
    expect(pace.pictures, 1);
    // The cut goes down through the air above the land.
    for (int i = 0; i < 6; i++) {
      scene.bounds = area.limits.withCut('Y', area.limits.y.$2 - i);
      expect(scene.move(null, pace), same(first));
    }
    expect(pace.pictures, 1);
    scene.turn(20, 0);
    scene.move(null, pace);
    expect(pace.pictures, 2);
  });

  test('a camera that has to be fast gets smaller pictures sooner', () {
    PaintPace walk() => PaintPace(RegionCrop.most, aim: 24, patience: 1);
    expect(_settle(walk(), 1600000, 40, pictures: 2), 600000);
    expect(_settle(PaintPace(RegionCrop.most), 1600000, 25, pictures: 2), 1600000);
    expect(_settle(walk(), 1600000, 18), 1600000);
  });
}
