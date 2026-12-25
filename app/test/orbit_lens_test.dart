import 'dart:math' as math;

import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sight.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

void main() {
  final RegionVolume terrain = sceneVolume();
  final RegionRenderer renderer = terrain.renderer(sceneAtlas());

  test('a picked block projects back to the pointer', () {
    int hits = 0;
    for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (3.3, 1.2), (5.5, -.8)]) {
      final RegionOrbit scene = RegionOrbit(renderer)..yaw = yaw..pitch = pitch;
      for (double u = 60; u < scene.width; u += 37) {
        scene
          ..anchor = null
          ..grab(u, scene.height * .52, 8);
        final OrbitAnchor? hit = scene.anchor;
        if (hit == null) continue;
        hits++;
        scene.anchor = null;
        final (double x, double y) = scene.lens().project(hit.x, hit.y, hit.z);
        expect(x, closeTo(u, 1e-6));
        expect(y, closeTo(scene.height * .52, 1e-6));
      }
    }
    expect(hits, greaterThan(6));
  });

  test('a line of sight goes through the block under the pointer and away from there', () {
    int hits = 0;
    for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (3.3, 1.2), (5.5, -.8), (2, 0)]) {
      final RegionOrbit scene = RegionOrbit(renderer)..yaw = yaw..pitch = pitch;
      for (double u = 60; u < scene.width; u += 37) {
        final double v = scene.height * .52;
        scene
          ..anchor = null
          ..grab(u, v, 8);
        final OrbitAnchor? hit = scene.anchor;
        if (hit == null) continue;
        hits++;
        scene.anchor = null;
        final Sight sight = scene.lens().sight(u, v);
        final Point at = sight.through, along = sight.along;
        final (double x, double y, double z) = (hit.x - at.x, hit.y - at.y, hit.z - at.z);
        final double t = x * along.x + y * along.y + z * along.z;
        expect(math.sqrt(math.pow(x - along.x * t, 2) + math.pow(y - along.y * t, 2) + math.pow(z - along.z * t, 2)), closeTo(0, 1e-6));
        // From below the direction goes up.
        expect(along.y.sign, -pitch.sign);
      }
    }
    expect(hits, greaterThan(6));
  });

  test('the anchor stays under the pointer while the camera turns', () {
    final RegionOrbit scene = RegionOrbit(renderer)..grab(120, 90, 4);
    final OrbitAnchor hit = scene.anchor!;
    for (int i = 0; i < 5; i++) {
      scene.turn(31, 12);
      final (double x, double y) = scene.lens().project(hit.x, hit.y, hit.z);
      expect(x, closeTo(hit.u, 1e-6));
      expect(y, closeTo(hit.v, 1e-6));
    }
  });

  Model box(int width, int height, int depth, {int x = 0}) => Model()
    ..voxels.addAll(<Voxel>[
      for (int a = 0; a < width; a++)
        for (int b = 0; b < height; b++)
          for (int c = 0; c < depth; c++) (x: x + a, y: b, z: c, block: 'minecraft:stone'),
    ]);

  /// The columns and rows of the picture that have a pixel.
  (int, int, int, int) drawn(Pixels frame) {
    int left = frame.width, right = -1, top = frame.height, bottom = -1;
    for (int i = 0; i < frame.rgba.length; i++) {
      if (frame.rgba[i] == 0) continue;
      left = math.min(left, i % frame.width);
      right = math.max(right, i % frame.width);
      top = math.min(top, i ~/ frame.width);
      bottom = math.max(bottom, i ~/ frame.width);
    }
    return (left, right, top, bottom);
  }

  final Map<String, Model> models = <String, Model>{
    'a wide castle': box(90, 4, 80)..voxels.addAll(box(5, 30, 5, x: 40).voxels),
    'a tower': box(7, 60, 7),
    'a wall': box(60, 5, 2),
    'one block': box(1, 1, 1),
    'a sign beside empty air': box(2, 3, 1)..voxels.add((x: 30, y: 30, z: 30, block: 'air')),
  };
  models.forEach((String name, Model model) {
    test('$name fills its frame and stays inside it', () {
      final RegionOrbit scene = RegionOrbit(RegionVolume.model(model).renderer(sceneAtlas()));
      final (int left, int right, int top, int bottom) = drawn(scene.render());
      final double across = (right - left) / scene.width, high = (bottom - top) / scene.height;
      // A wall needs room for its length when it turns.
      expect(math.max(across, high), greaterThan(name == 'a wall' ? .7 : .9));
      // A frame is never much higher than wide.
      if (name != 'a tower') expect(math.min(across, high), greaterThan(.7));
      expect((top + bottom + 1 - scene.height).abs(), lessThan(scene.height * .06), reason: 'the space above and below');
      for (double yaw = 0; yaw < 6.2; yaw += .7) {
        for (final double pitch in const <double>[-1.5, -.4, 0, .58, 1.1, 1.56]) {
          scene
            ..yaw = yaw
            ..pitch = pitch;
          final (int left, int right, int top, int bottom) = drawn(scene.render());
          expect(left, greaterThan(2));
          expect(top, greaterThan(2));
          expect(right, lessThan(scene.width - 3));
          expect(bottom, lessThan(scene.height - 3));
        }
      }
    });
  });
}
