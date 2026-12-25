import 'dart:math' as math;

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

/// Recorded frames. A change that only makes the renderer faster keeps them.
const Map<String, String> recorded = <String, String>{
  'orbit': '38a2020b0407654a6210',
  'cuts': 'c6a2c4dab11308797508',
  'close': 'c9df95ca57a7be840bdb',
  'overhangs': '977d7a130ba24d1cecb5',
  'objects': '5f06e02c739a399f9424',
  'walk': '398fa2880c4c35c49eca',
  'slices': '5254772defc5389567fd',
};

void main() {
  final Atlas atlas = sceneAtlas();
  final RegionVolume terrain = sceneVolume();
  final RegionVolume rods = sceneVolume(overhangs: true);
  final List<double> yaws = <double>[
    for (int i = 0; i < 8; i++) i * math.pi / 4 + .07 + .03 * i,
  ];
  const List<double> pitches = <double>[-1.3, -.6, -.1, .02, .35, .9, 1.5];

  void check(FrameDigest digest, String name, {int colors = 100}) {
    expect(digest.colors.length, greaterThan(colors), reason: name);
    expect('$digest', recorded[name], reason: name);
  }

  /// Offsets that put the middle of the volume in a 700 by 560 view.
  (double, double) middle(RegionOrbit camera, double zoom, double u, double v) {
    final double fit = math.min(700 / camera.width, 560 / camera.height);
    return (
      -camera.width * fit * zoom * u +
          350 -
          (700 - fit * camera.width) * zoom / 2,
      -camera.height * fit * zoom * v +
          280 -
          (560 - fit * camera.height) * zoom / 2,
    );
  }

  /// What a view of 700 x 560 shows, at a scale that these digests were made with.
  RegionCrop close(RegionOrbit camera, double zoom, double dx, double dy) {
    final RegionCrop seen = RegionCrop.visible(camera.width, camera.height, 700, 560, zoom, dx, dy, 1, pad: false, modelScale: 1)!;
    int scale = seen.scale;
    while (scale > 1 && seen.width * seen.height * scale * scale > 220000) {
      scale ~/= 2;
    }
    return RegionCrop(seen.left, seen.top, seen.width, seen.height, scale);
  }

  test('orbit frames at every side, from above and below', () {
    final FrameDigest digest = FrameDigest();
    final RegionOrbit camera = RegionOrbit(terrain.renderer(atlas));
    for (final double pitch in pitches) {
      for (final double yaw in yaws) {
        camera
          ..yaw = yaw
          ..pitch = pitch;
        digest
          ..add(camera.render())
          ..add(camera.render(shrink: 3));
      }
    }
    check(digest, 'orbit');
  });

  test('cuts, boxes and a highlighted block', () {
    final FrameDigest digest = FrameDigest();
    final RegionOrbit camera = RegionOrbit(terrain.renderer(atlas));
    for (final (String axis, int cut) in const <(String, int)>[
      ('X', -70),
      ('Y', -14),
      ('Y', -31),
      ('Z', 300),
    ]) {
      camera.axis = axis;
      for (int i = 0; i < 8; i += 3) {
        camera
          ..yaw = yaws[i]
          ..pitch = i == 3 ? -.7 : .5;
        digest.add(camera.render(cut: cut));
      }
    }
    camera
      ..axis = 'Y'
      ..bounds = (x: (-100, -40), y: (-36, 6), z: (270, 350));
    for (final double yaw in yaws) {
      camera
        ..yaw = yaw
        ..pitch = .4;
      digest.add(camera.render(cut: 0));
    }
    camera
      ..pivot = camera.bounds
      ..highlight = 'minecraft:dirt';
    digest
      ..add(camera.render())
      ..add(camera.render(shrink: 3));
    check(digest, 'cuts');
  });

  for (final (String name, RegionVolume area) in <(String, RegionVolume)>[
    ('close', terrain),
    ('overhangs', rods),
  ]) {
    test('textured close-ups, $name', () async {
      final FrameDigest digest = FrameDigest();
      final RegionOrbit camera = RegionOrbit(area.renderer(atlas));
      for (int i = 0; i < 8; i++) {
        camera
          ..yaw = yaws[i]
          ..pitch = pitches[i % pitches.length];
        for (final double zoom in const <double>[3, 8, 24, 40]) {
          final (double dx, double dy) = middle(camera, zoom, .5, .5);
          digest.add(camera.patch(close(camera, zoom, dx, dy)));
        }
        final Pixels fine = (await camera.refine(
          i.isEven ? null : -10,
          const RegionCrop(110, 60, 24, 18, 16),
          () => true,
        ))!;
        digest.add(fine);
        camera.grab(128 + 3.0 * i, 88, 2);
        final OrbitAnchor hit = camera.anchor!;
        digest.words(<int>[
          for (final double value in <double>[hit.x, hit.y, hit.z])
            (value * 4096).round(),
        ]);
        digest.add(camera.render(shrink: 3));
        camera.anchor = null;
      }
      expect(digest.filled, greaterThan(4000000));
      check(digest, name, colors: 2000);
    });
  }

  test('objects with leaves, partial shapes and overhanging models', () async {
    final FrameDigest digest = FrameDigest();
    final Model model = sceneModel();
    final RegionOrbit camera = RegionOrbit(
      RegionVolume.model(model).renderer(atlas),
    );
    for (int i = 0; i < 8; i++) {
      camera
        ..yaw = yaws[i]
        ..pitch = pitches[(i + 2) % pitches.length]
        ..highlight = i == 5 ? leaves : null;
      digest
        ..add(camera.render())
        ..add(camera.render(cut: 3, shrink: 3));
    }
    for (int turn = 0; turn < 4; turn++) {
      final ModelScene scene = ModelScene(atlas, model, turn);
      digest
        ..add(scene.overview(scene.overviewScale(300)))
        ..add(
          (await scene.detail(const RegionCrop(3, 4, 12, 9, 32), () => true))!,
        );
    }
    check(digest, 'objects');
  });

  test('a sparse object costs its blocks, not its extent', () {
    final Model model = Model()
      ..voxels.addAll(<Voxel>[
        (x: -(1 << 26), y: 0, z: -(1 << 26), block: 'stone'),
        (x: 1 << 26, y: 0, z: 1 << 26, block: 'stone'),
      ]);
    final ModelScene scene = ModelScene(atlas, model, 0);
    expect(scene.width, 6);
    expect(scene.overviewScale(1440), 0);
  });

  test('walk views', () {
    final FrameDigest digest = FrameDigest();
    for (final RegionVolume area in <RegionVolume>[terrain, rods]) {
      final RegionOrbit camera = RegionOrbit(area.renderer(atlas));
      final RegionWalk walk = RegionWalk(camera);
      expect(walk.spawn(), isTrue);
      for (int i = 0; i < 8; i++) {
        walk
          ..yaw = yaws[i]
          ..pitch = const <double>[-.14, -.9, .3, -1.4][i % 4];
        digest.add(walk.render(240, 160));
      }
      walk
        ..x += 23
        ..y += 9
        ..z -= 17;
      digest.add(walk.render(320, 200));
    }
    check(digest, 'walk', colors: 2000);
  });

  test('frames drawn in turns match one drawn at once', () async {
    final RegionOrbit camera = RegionOrbit(rods.renderer(atlas))
      ..yaw = 1.1
      ..pitch = .7;
    expect((await camera.finish(() => true))!.rgba, camera.render().rgba);
    final RegionWalk walk = RegionWalk(camera)..spawn();
    expect((await walk.finish(240, 163, () => true))!.rgba, walk.render(240, 163).rgba);
    expect(await camera.finish(() => false), isNull);
    expect(await walk.finish(240, 163, () => false), isNull);
  });

  test('slices, sections and cave volumes', () async {
    final FrameDigest digest = FrameDigest();
    final RegionRenderer region = terrain.renderer(atlas);
    for (int turn = 0; turn < 4; turn++) {
      digest
        ..add(region.render(turn: turn, stride: 2))
        ..add(region.render(turn: turn, cut: -12));
      final Pixels base = region.render(turn: turn);
      digest
        ..add(base)
        ..add(
          (await region.detail(
            base,
            8,
            turn,
            () => true,
            crop: const RegionCrop(100, 60, 70, 50, 8),
          ))!,
        )
        ..add(
          (await region.detail(
            base,
            16,
            turn,
            () => true,
            crop: const RegionCrop(120, 40, 30, 60, 16),
          ))!,
        );
    }
    digest
      ..add(region.section('X', -60))
      ..add(region.section('Y', -6))
      ..add(region.section('Z', 301));
    final RegionOrbit caves = RegionOrbit(terrain.cavities.renderer(atlas));
    for (int i = 0; i < 8; i += 2) {
      caves
        ..yaw = yaws[i]
        ..pitch = pitches[i % pitches.length];
      digest.add(caves.render());
    }
    check(digest, 'slices', colors: 1000);
  });
}
