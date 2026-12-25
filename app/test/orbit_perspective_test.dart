import 'dart:typed_data';

import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'mesh_canvas.dart';
import 'render_scene.dart';

/// Above, steeply, near the horizon and below.
const List<(double, double)> _cameras = <(double, double)>[(.785398, .58), (2.1, 1.3), (3.9, .1), (5.4, -.6)];
bool _always() => true;

/// A 32 block cube of rock with dirt all through it and up its corners.
RegionVolume _rock({bool rest = true}) => RegionVolume.blocks(
    32, 0, const <String>['minecraft:air', 'minecraft:stone', 'minecraft:dirt'], (int x, int y, int z) {
      if (x % 31 == 0 && z % 31 == 0 && y < 25) return 2;
      if (y > 24 - (x + z) ~/ 4 || (x + y * 2 + z) % 13 < 4) return 0;
      return (x ~/ 3 + y ~/ 2 + z ~/ 3) % 5 == 0 ? 2 : rest ? 1 : 0;
    });

void main() {
  final RegionRenderer terrain = sceneVolume(overhangs: true).renderer(sceneAtlas());

  RegionOrbit camera(RegionRenderer region, (double, double) way) => RegionOrbit(region)
    ..yaw = way.$1
    ..pitch = way.$2
    ..perspective = true;

  test('a part of the picture shows what the whole one does', () async {
    for (final (double, double) way in _cameras) {
      final RegionOrbit scene = camera(terrain, way);
      final RegionCrop crop = RegionCrop(scene.width ~/ 2 - 33, scene.height ~/ 2 - 21, 71, 50, 5);
      final Pixels part = (await scene.refine(null, crop, _always))!;
      final Pixels whole = (await scene.refine(null, RegionCrop(0, 0, scene.width, scene.height, 5), _always))!;
      final Uint32List same = Uint32List(part.rgba.length);
      for (int y = 0; y < part.height; y++) {
        final int from = (crop.top * 5 + y) * whole.width + crop.left * 5;
        same.setRange(y * part.width, (y + 1) * part.width, whole.rgba, from);
      }
      expect(agreement(part, Pixels.view(part.width, part.height, same)), greaterThan(.9995), reason: '$way');
    }
  });

  test('a picture drawn in turns matches one drawn at once', () async {
    final RegionOrbit scene = camera(terrain, (1.1, .7));
    expect((await scene.finish(_always))!.rgba, (camera(terrain, (1.1, .7))).render().rgba);
  });

  test('a chosen material shows through everything else', () {
    final RegionRenderer rock = _rock().renderer(sceneAtlas()), dirt = _rock(rest: false).renderer(sceneAtlas());
    for (final (double, double) way in _cameras) {
      final Pixels all = (camera(rock, way)..highlight = 'minecraft:dirt').render();
      final Pixels alone = camera(dirt, way).render(), plain = camera(rock, way).render();
      int faded = 0;
      for (int i = 0; i < all.rgba.length; i++) {
        if (alone.rgba[i] != 0) {
          expect(all.rgba[i], alone.rgba[i]);
        } else if (plain.rgba[i] != 0) {
          faded++;
          expect(all.rgba[i], (plain.rgba[i] & 0xffffff) | 0x28000000);
        } else {
          expect(all.rgba[i], 0);
        }
      }
      expect(faded, greaterThan(100), reason: '$way');
    }
  });

  test('a pick takes the block that is drawn, and only the chosen material', () {
    final RegionRenderer rock = _rock().renderer(sceneAtlas());
    for (final (double, double) way in _cameras) {
      final RegionOrbit scene = camera(rock, way), marked = camera(rock, way)..highlight = 'minecraft:dirt';
      int hits = 0;
      for (int u = 3; u < scene.width; u += 7) {
        final int v = scene.height ~/ 2;
        final int drawn = marked.render().rgba[v * scene.width + u];
        marked.grab(u + .5, v + .5, 1);
        expect(marked.anchor != null, drawn >>> 24 == 255, reason: '$way $u');
        marked.anchor = null;
        scene.grab(u + .5, v + .5, 1);
        if (scene.anchor case final OrbitAnchor at?) {
          hits++;
          for (final double place in <double>[at.x, at.z]) {
            expect(place, inInclusiveRange(-1e-6, 32 + 1e-6));
          }
          scene.anchor = null;
          final (double x, double y) = scene.lens().project(at.x, at.y, at.z);
          expect(x, closeTo(u + .5, 1e-6));
          expect(y, closeTo(v + .5, 1e-6));
        }
      }
      expect(hits, greaterThan(3), reason: '$way');
    }
  });

  test('a cut opens the volume from above', () {
    final RegionOrbit scene = camera(terrain, _cameras.first);
    final Pixels whole = scene.render();
    scene.bounds = scene.area.limits.withCut('Y', scene.area.floor + 8);
    final Pixels cut = scene.render();
    int filled(Pixels frame) => frame.rgba.where((int pixel) => pixel != 0).length;
    expect(filled(cut), lessThan(filled(whole)));
    final int middle = (scene.height * .6).toInt() * scene.width + scene.width ~/ 2;
    expect(cut.rgba[middle], isNot(whole.rgba[middle]));
  });
}
