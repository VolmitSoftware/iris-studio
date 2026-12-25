import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio_desktop/region_eye.dart';

import '../../app/test/render_scene.dart';

/// The pixel and the depth of a block position.
(double, double, double) _seen(RegionEye eye, double x, double y, double z) {
  double row(int r) => eye.clip[r] * x + eye.clip[r + 4] * y + eye.clip[r + 8] * z + eye.clip[r + 12];
  final double w = row(3);
  return ((row(0) / w + 1) * eye.width / 2, (1 - row(1) / w) * eye.height / 2, row(2) / w);
}

void main() {
  final RegionOrbit scene = RegionOrbit(sceneVolume().renderer(sceneAtlas()))..yaw = .7..pitch = .58;

  for (final bool perspective in const <bool>[false, true]) {
    test('blocks land where the lens puts them, with a depth of 0 to 1, perspective $perspective', () {
      final OrbitLens lens = (RegionOrbit(scene.region)..yaw = .7..pitch = .58..perspective = perspective).lens();
      final RegionEye eye = RegionEye.orbit(lens, 900, 500, 2.5, -300, 40);
      for (final (double x, double y, double z) in const <(double, double, double)>[(0, 0, 0), (128, 96, 128), (31, 40, 90)]) {
        final (double u, double v) = lens.project(x, y, z);
        final (double px, double py, double depth) = _seen(eye, x, y, z);
        expect(px, closeTo(u * 2.5 - 300, .01));
        expect(py, closeTo(v * 2.5 + 40, .01));
        expect(depth, inInclusiveRange(0, 1));
      }
      final (double, double, double) near = _seen(eye, 128, 96, 128), far = _seen(eye, 0, 0, 0);
      expect(near.$3, lessThan(far.$3));
    });
  }

  test('a camera without perspective sees the same three sides everywhere', () {
    final RegionEye eye = RegionEye.orbit(scene.lens(), 900, 500, 1, 0, 0);
    expect(<bool>[for (int side = 0; side < 6; side++) eye.faces(side, 0, 64)], <bool>[true, false, true, false, true, false]);
    expect(<bool>[for (int side = 0; side < 6; side++) eye.faces(side, 900, 964)], <bool>[true, false, true, false, true, false]);
  });

  test('a camera close to a wall sees the sides around it', () {
    final RegionOrbit close = RegionOrbit(scene.region)..yaw = 0..pitch = 0..perspective = true;
    final RegionEye eye = RegionEye.orbit(close.lens(), 900, 500, 1, 0, 0);
    expect(<bool>[for (int side = 0; side < 6; side++) eye.faces(side, 0, 1)].where((bool seen) => seen), hasLength(3));
    int both = 0;
    for (int side = 0; side < 6; side += 2) {
      if (eye.faces(side, 0, 128) && eye.faces(side + 1, 0, 128)) both++;
    }
    expect(both, greaterThan(0));
  });

  test('a walker sees both sides of what stands around, and one side of what is far off', () {
    final RegionWalk player = RegionWalk(scene)..x = 40..y = 50..z = 40..yaw = math.pi / 2..pitch = 0;
    final RegionEye eye = RegionEye.walk(player, 800, 400);
    expect(eye.faces(2, 0, 64) && eye.faces(3, 0, 64), isTrue);
    expect(eye.faces(2, 64, 128), isFalse);
    expect(eye.faces(3, 64, 128), isTrue);
    final (double px, double py, double depth) = _seen(eye, 50, 51.62, 40);
    expect(px, closeTo(400, .01));
    expect(py, closeTo(200, .01));
    expect(depth, inInclusiveRange(0, 1));
  });

  test('only what is outside of the picture is left out', () {
    final RegionEye all = RegionEye.orbit(scene.lens(), scene.width, scene.height, 1, 0, 0);
    expect(all.sees(0, 0, 0, 64, 96, 64), isTrue);
    final RegionEye corner = RegionEye.orbit(scene.lens(), 100, 100, 8, 0, 0);
    expect(corner.sees(0, 0, 0, 64, 96, 64), isFalse);
    final RegionWalk player = RegionWalk(scene)..x = 40..y = 50..z = 40..yaw = math.pi / 2..pitch = 0;
    final RegionEye east = RegionEye.walk(player, 800, 400);
    expect(east.sees(64, 0, 0, 128, 96, 64), isTrue);
    expect(east.sees(0, 0, 0, 20, 96, 64), isFalse);
    expect(east.sees(0, 0, 0, 64, 96, 64), isTrue, reason: 'the walker stands in it');
  });
}
