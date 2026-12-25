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

  /// A cube of the terrain by its first block and its size.
  SliceBox cube(int x, int y, int z, int size) {
    final SliceBox all = terrain.limits;
    SliceRange side(int from, int at) => (from + at, from + at + size - 1);
    return (x: side(all.x.$1, x), y: side(all.y.$1, y), z: side(all.z.$1, z));
  }

  for (final bool perspective in const <bool>[false, true]) {
    group(perspective ? 'perspective' : 'isometric', () {
      test('a picked block projects back to the pointer', () {
        int hits = 0;
        for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (3.3, 1.2), (5.5, -.8)]) {
          final RegionOrbit scene = RegionOrbit(renderer)..yaw = yaw..pitch = pitch..perspective = perspective;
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
          final RegionOrbit scene = RegionOrbit(renderer)..yaw = yaw..pitch = pitch..perspective = perspective;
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
            expect(along.x * along.x + along.y * along.y + along.z * along.z, closeTo(1, 1e-9));
            // From below the direction goes up.
            if (!perspective || pitch != 0) expect(along.y.sign, -pitch.sign);
          }
        }
        expect(hits, greaterThan(6));
      });

      test('a selection stays in the picture when its cuts open and close around a turn', () {
        int filled(RegionOrbit scene) => scene.render().rgba.where((int pixel) => pixel != 0).length;
        final SliceBox all = terrain.limits;
        for (final int size in const <int>[7, 17, 29]) {
          final SliceBox small = cube(50, 1, 50, size);
          final RegionOrbit scene = RegionOrbit(renderer)..perspective = perspective..pivot = small..cut(small);
          final int framed = filled(scene);
          for (final (double u, double v) in const <(double, double)>[(.5, .5), (.35, .6), (.6, .7)]) {
            scene
              ..anchor = null
              ..cut(all)
              ..grab(scene.width * u, scene.height * v, 2)
              ..turn(3, 1, zoom: 2);
            expect(scene.anchor, isNotNull);
            (double, double) middle() => scene.lens().project(50 + size / 2, 1 + size / 2, 50 + size / 2);
            final (double x, double y) = middle();
            scene.cut(small);
            expect(middle().$1, closeTo(x, 1e-6));
            expect(middle().$2, closeTo(y, 1e-6));
            expect(filled(scene), greaterThan(framed * .8), reason: '$size $u $v');
          }
        }
      });

      test('the anchor stays under the pointer while the camera turns', () {
        final RegionOrbit scene = RegionOrbit(renderer)..perspective = perspective..grab(120, 90, 4);
        final OrbitAnchor hit = scene.anchor!;
        for (int i = 0; i < 5; i++) {
          scene.turn(31, 12);
          final (double x, double y) = scene.lens().project(hit.x, hit.y, hit.z);
          expect(x, closeTo(hit.u, 1e-6));
          expect(y, closeTo(hit.v, 1e-6));
        }
      });
    });
  }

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

    test('$name stays inside its frame in perspective', () {
      final RegionOrbit scene = RegionOrbit(RegionVolume.model(model).renderer(sceneAtlas()))..perspective = true;
      double most = 0;
      for (double yaw = 0; yaw < 6.2; yaw += .7) {
        for (final double pitch in const <double>[-1.5, -.4, 0, .58, 1.1, 1.56]) {
          scene
            ..yaw = yaw
            ..pitch = pitch;
          final (int left, int right, int top, int bottom) = drawn(scene.render());
          expect(left, greaterThan(2), reason: '$yaw $pitch');
          expect(top, greaterThan(2), reason: '$yaw $pitch');
          expect(right, lessThan(scene.width - 3), reason: '$yaw $pitch');
          expect(bottom, lessThan(scene.height - 3), reason: '$yaw $pitch');
          if (pitch == .58) most = math.max(most, math.max((right - left) / scene.width, (bottom - top) / scene.height));
        }
      }
      expect(most, greaterThan(.8));
    });
  });

  test('parallel rays have no eye, and the matrix agrees with the projection either way', () {
    final SliceBox all = terrain.limits;
    for (final bool perspective in const <bool>[false, true]) {
      for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (3.3, 1.5), (5.5, -.8)]) {
        final RegionOrbit scene = RegionOrbit(renderer)
          ..yaw = yaw
          ..pitch = pitch
          ..perspective = perspective
          ..bounds = all.withCut('X', all.x.$2 - 20)
          ..grab(130, 100, 4);
        final OrbitLens lens = scene.lens();
        final OrbitView view = lens.view(2.5, 14, -30, 700, 500);
        expect(view.eye == null, !perspective);
        for (int i = 0; i < 8; i++) {
          final double x = (i & 1 == 0 ? lens.box.x.$1 : lens.box.x.$2 + 1).toDouble();
          final double y = (i & 2 == 0 ? lens.box.y.$1 : lens.box.y.$2 + 1).toDouble();
          final double z = (i & 4 == 0 ? lens.box.z.$1 : lens.box.z.$2 + 1).toDouble();
          double row(int r) => view.matrix[r] * x + view.matrix[r + 4] * y + view.matrix[r + 8] * z + view.matrix[r + 12];
          final double w = row(3);
          final (double u, double v) = lens.project(x, y, z);
          expect(w, greaterThan(0));
          expect((row(0) / w + 1) * 350, closeTo(14 + u * 2.5, .01));
          expect((1 - row(1) / w) * 250, closeTo(-30 + v * 2.5, .01));
          expect((row(2) / w).abs(), lessThanOrEqualTo(1));
        }
      }
    }
  });

  test('the eye stands outside of what it shows, and near blocks are larger', () {
    final RegionOrbit scene = RegionOrbit(renderer)..perspective = true;
    final SliceBox all = terrain.limits;
    for (final SliceBox? pivot in <SliceBox?>[null, all.withCut('X', all.x.$1 + 20).withCut('Z', all.z.$1 + 20)]) {
      scene.pivot = pivot;
      for (double yaw = 0; yaw < 6.2; yaw += .5) {
        for (final double pitch in const <double>[-1.4, -.4, .3, 1.2]) {
          scene
            ..yaw = yaw
            ..pitch = pitch;
          final OrbitLens lens = scene.lens();
          final Point eye = lens.eye!;
          final SliceBox box = lens.box;
          expect(
            eye.x < box.x.$1 || eye.x > box.x.$2 + 1 || eye.y < box.y.$1 || eye.y > box.y.$2 + 1 ||
                eye.z < box.z.$1 || eye.z > box.z.$2 + 1,
            isTrue,
          );
          double size(double t) {
            final Sight sight = lens.sight(scene.width / 2, scene.height / 2);
            final double x = sight.through.x - sight.along.x * t, y = sight.through.y - sight.along.y * t;
            final double z = sight.through.z - sight.along.z * t;
            return lens.project(x + lens.sz, y, z - lens.sx).$1 - lens.project(x, y, z).$1;
          }

          expect(size(10), greaterThan(size(-10)));
        }
      }
    }
  });

  test('the eye stands clear of every block that an opened cut shows', () {
    // A house on a post, framed at the post.
    final Model house = Model()
      ..voxels.addAll(<Voxel>[
        for (int y = 0; y < 10; y++) (x: 12, y: y, z: 12, block: 'minecraft:stone'),
        for (final Voxel v in box(25, 8, 25).voxels) (x: v.x, y: v.y + 10, z: v.z, block: v.block),
      ]);
    final RegionVolume land = RegionVolume.model(house);
    final SliceBox all = land.limits, small = cube(40, 2, 60, 9);
    for (final (RegionRenderer region, SliceBox pivot, List<SliceBox> cuts, int foot) in <(RegionRenderer, SliceBox, List<SliceBox>, int)>[
      (land.renderer(sceneAtlas()), all.withCut('Y', all.y.$1 + 9), <SliceBox>[all.withCut('Y', all.y.$1 + 10), all], 10),
      (renderer, small, <SliceBox>[small.withRange('X', terrain.limits.x), terrain.limits], 0),
    ]) {
      final RegionOrbit scene = RegionOrbit(region)..perspective = true..pivot = pivot;
      for (final SliceBox cut in cuts) {
        scene.bounds = cut;
        for (double yaw = 0; yaw < 6.2; yaw += .5) {
          for (final double pitch in const <double>[-1.5, -.4, 0, .58, 1.2, 1.56]) {
            scene
              ..yaw = yaw
              ..pitch = pitch;
            final OrbitLens lens = scene.lens();
            final Point eye = lens.eye!;
            for (int i = 0; i < 8; i++) {
              final int x = i & 1 == 0 ? lens.box.x.$1 : lens.box.x.$2 + 1;
              final int y = i & 2 == 0 ? math.max(foot, lens.box.y.$1) : math.min(lens.box.y.$2 + 1, region.surfaceY + 1 - region.area.floor);
              final int z = i & 4 == 0 ? lens.box.z.$1 : lens.box.z.$2 + 1;
              final double before = ((eye.x - x) * lens.sx + (eye.z - z) * lens.sz) * lens.up + (eye.y - y) * lens.tilt;
              expect(before, greaterThan(1), reason: '$cut $yaw $pitch');
            }
          }
        }
      }
    }
  });

  test('a cut that opens moves nothing at the pivot, and nothing at all until it comes near the eye', () {
    final SliceBox all = terrain.limits, small = cube(40, 10, 60, 21);
    final RegionOrbit scene = RegionOrbit(renderer)..perspective = true..pivot = small..bounds = small;
    final SliceBox at = terrain.local(small);
    (double, double) corner() => scene.lens().project(at.x.$1 + 0.0, at.y.$2 + 1.0, at.z.$1 + 0.0);
    (double, double) middle() => scene.lens().project(at.x.$1 + 10.5, at.y.$1 + 10.5, at.z.$1 + 10.5);
    final (double, double) corner0 = corner(), middle0 = middle();
    scene.bounds = cube(40, 10, 60, 27);
    expect(corner(), corner0);
    scene.bounds = all;
    expect(corner(), isNot(corner0));
    expect(middle().$1, closeTo(middle0.$1, 1e-9));
    expect(middle().$2, closeTo(middle0.$2, 1e-9));
  });

  test('a block that a cut took away does not push the selection out of the picture', () {
    final SliceBox all = terrain.limits;
    for (final int size in const <int>[7, 17, 29]) {
      final SliceBox small = cube(50, 1, 50, size);
      final RegionOrbit scene = RegionOrbit(renderer)..pivot = small..bounds = all;
      scene
        ..grab(scene.width * .4, scene.height * .6, 2)
        ..bounds = small
        ..perspective = true;
      expect(scene.anchor, isNotNull);
      final (int left, int right, int top, int bottom) = drawn(scene.render());
      expect((right - left) * (bottom - top), greaterThan(scene.width * scene.height * .4), reason: '$size');
    }
  });
}
