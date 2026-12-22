import 'package:iris_studio/region.dart';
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
}
