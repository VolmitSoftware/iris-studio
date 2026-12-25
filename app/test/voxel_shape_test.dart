import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

Future<void> main() async {
  final atlas = await repositoryAtlas('..');
  const slab = 'oak_slab[type=bottom,waterlogged=false]';
  const wet = 'oak_slab[type=bottom,waterlogged=true]';
  RegionOrbit cube(String name) =>
      RegionOrbit(
          RegionVolume.model(
            Model()..voxels.add((x: 0, y: 0, z: 0, block: name)),
          ).renderer(atlas),
        )
        ..yaw = 0
        ..pitch = 0;

  test(
    'shape data uses the same rotated models for all four stair facings',
    () {
      expect(atlas.shape('stone', {}), isNull);
      expect(atlas.shape('seagrass', {})!.crossed, isTrue);
      expect(atlas.shape('poppy', {})!.wet, isFalse);
      expect(atlas.shape('kelp', {})!.wet, isTrue);
      final halves = <(double, double, double, double)>{};
      for (final facing in ['north', 'east', 'south', 'west']) {
        final shape = atlas.shape('oak_stairs', {
          'half': 'bottom',
          'facing': facing,
        })!;
        expect(shape.boxes, hasLength(2));
        final upper = shape.boxes.firstWhere((b) => b.y0 == .5);
        halves.add((upper.x0, upper.x1, upper.z0, upper.z1));
      }
      expect(halves, hasLength(4));
    },
  );
  test(
    'side elevation shows water in gaps, wood on the slab and dry air above it',
    () {
      final dry = cube(slab).render(),
          filled = cube(wet).render(),
          fluid = cube('water').render();
      int at(Pixels p, int y) => p.rgba[p.width * y + 320];
      expect(at(dry, 230), 0);
      expect(at(filled, 230), isNot(0));
      expect(at(filled, 230), at(fluid, 230));
      expect(at(dry, 400), isNot(0));
      expect(at(filled, 400), at(dry, 400));
      expect(at(filled, 400), isNot(at(fluid, 400)));
    },
  );
  test('crossed flowers leave gaps and submerged plants leave water', () {
    final flower = cube('poppy').render();
    final scene = cube('seagrass');
    final plant = scene.render();
    final water = cube('water').render();
    int holes = 0, petals = 0, visibleWater = 0, blades = 0;
    for (double y = .02; y < .85; y += .01) {
      for (double x = .02; x < .99; x += .01) {
        final (double u, double v) = scene.lens().project(x, y, 1);
        final i = v.floor() * plant.width + u.floor();
        if (flower.rgba[i] == 0) {
          holes++;
        } else {
          petals++;
        }
        if (plant.rgba[i] == 0) fail('Missing water at $x, $y');
        if (plant.rgba[i] == water.rgba[i]) {
          visibleWater++;
        } else {
          blades++;
        }
      }
    }
    for (final count in [holes, petals, visibleWater, blades]) {
      expect(count, greaterThan(100));
    }
  });

  test('side view of waterlogged stairs exposes both steps and the water', () {
    final stairs = cube('oak_stairs[half=bottom,facing=east,waterlogged=true]')
        .render();
    final water = cube('water').render();
    bool fluid(int x, int y) {
      final i = y * stairs.width + x;
      expect(stairs.rgba[i], isNot(0));
      return stairs.rgba[i] == water.rgba[i];
    }

    expect(fluid(190, 220), isNot(fluid(450, 220)));
    expect(fluid(190, 420), isFalse);
    expect(fluid(450, 420), isFalse);
  });

  test('picking, jumping and landing use the top face of the half block', () {
    final camera = cube(slab)..pitch = 1.38;
    camera.grab(320, 320, 1);
    expect(camera.anchor!.y, closeTo(.5, 1e-5));
    final walk = RegionWalk(camera);
    expect(walk.spawn(), isTrue);
    expect(walk.y, .5);
    walk.keys.add('SPACE');
    walk.step(.12);
    walk.keys.clear();
    expect(walk.y, greaterThan(.5));
    for (int i = 0; i < 32; i++) {
      walk.step(.04);
    }
    expect(walk.y, .5);
    expect(walk.grounded, isTrue);
    final underside = cube('oak_slab[type=top]')..pitch = -1.38;
    underside.grab(320, 320, 1);
    expect(underside.anchor!.y, closeTo(.5, 1e-5));
  });
  test('Walk sees the fluid and the solid portions separately', () {
    Pixels view(String block) {
      final model = Model()
        ..voxels.addAll([
          (x: 0, y: 0, z: 0, block: 'stone'),
          (x: 0, y: 2, z: 0, block: block),
          (x: 0, y: 0, z: 3, block: 'stone'),
        ]);
      final scene = RegionOrbit(RegionVolume.model(model).renderer(atlas));
      final player = RegionWalk(scene)
        ..x = -scene.area.startX + .5
        ..y = 1
        ..z = 3.5
        ..yaw = 0
        ..pitch = 0
        ..fov = 60;
      return player.render(101, 101);
    }

    final air = view('air'),
        dry = view(slab),
        water = view('water'),
        filled = view(wet);
    final center = 50 * 101 + 50;
    expect(dry.rgba[center], air.rgba[center]);
    expect(filled.rgba[center], water.rgba[center]);
    expect(filled.rgba[center], isNot(dry.rgba[center]));
    final bottom = 61 * 101 + 50;
    expect(filled.rgba[bottom], dry.rgba[bottom]);
    expect(filled.rgba[bottom], isNot(water.rgba[bottom]));
  });

  test('a ray that only touches the corner of a wet block shows no water', () {
    // The middle strip follows the diagonal and meets the row beside it in points.
    Pixels view(String block) {
      final Model model = Model();
      for (int i = 0; i < 14; i++) {
        if (i > 0) model.voxels.add((x: i - 1, y: 0, z: i, block: block));
      }
      // Holds the diagonal in the middle of the picture.
      model.voxels.addAll(<Voxel>[
        (x: 13, y: 0, z: 0, block: 'stone'),
        (x: 0, y: 0, z: 13, block: 'stone'),
      ]);
      return RegionOrbit(RegionVolume.model(model).renderer(atlas)).render(moving: true);
    }

    final Pixels filled = view(wet), dry = view(slab);
    int beside = 0;
    for (int i = filled.width ~/ 2; i < filled.rgba.length; i += filled.width) {
      expect(filled.rgba[i], dry.rgba[i]);
      if (filled.rgba[i - 1] != dry.rgba[i - 1]) beside++;
    }
    expect(beside, greaterThan(20));
  });

  test('a strip of parallel rays finds what each ray finds alone', () {
    final Registries registries = Schemas(repositoryBundle('..', 'iris/editor')).values.registries;
    final math.Random random = math.Random(5);
    final ShapeStrip strip = ShapeStrip();
    final VoxelHit one = VoxelHit(), row = VoxelHit();
    int shapes = 0, hits = 0, layers = 0;
    for (final String name in atlas.blocks) {
      final Map<String, String> state = <String, String>{
        for (final MapEntry<String, List<String>> option
            in (registries.states(name) ?? const <String, List<String>>{}).entries)
          option.key: option.value.elementAt(random.nextInt(option.value.length)),
      };
      final VoxelShape? shape = atlas.shape(name, state);
      if (shape == null || !shape.hasPlanes) continue;
      shapes++;
      for (int i = 0; i < 12; i++) {
        final double turn = random.nextDouble() * math.pi * 2, tilt = random.nextDouble() * 3 - 1.5;
        final double near = random.nextDouble(), far = near + random.nextDouble() * 1.2;
        final double dx = -math.sin(turn), dz = -math.cos(turn), middle = (near + far) / 2;
        final Float64List ray = Float64List.fromList(<double>[
          random.nextDouble() - dx * middle, 0, random.nextDouble() - dz * middle, dx, tilt, dz, near, far,
        ]);
        final bool entered = strip.enter(shape, ray);
        for (int j = 0; j < 12; j++) {
          ray[1] = random.nextDouble() * 1.4 - .2 - tilt * middle;
          final bool found = shape.intersect(ray, one);
          final String reason = '$name $state $ray';
          expect(entered && strip.cast(ray, row), found, reason: reason);
          expect(ray[7], far, reason: reason);
          if (!found) continue;
          hits++;
          expect((row.t, row.side, row.color), (one.t, one.side, one.color), reason: reason);
          if (!strip.layered) continue;
          layers++;
          final int face = <int>[
            for (int rank = 0; rank < strip.count; rank++) strip.layer(rank),
          ].firstWhere((int face) => strip.look(face, ray) != 0);
          expect((strip.distance(face), strip.light(face), strip.look(face, ray)), (one.t, one.side, one.color),
              reason: reason);
        }
      }
    }
    expect(shapes, greaterThan(400));
    expect(hits, greaterThan(20000));
    expect(layers, greaterThan(2000));
  });
}
