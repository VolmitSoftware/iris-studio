import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'mesh_canvas.dart';
import 'render_scene.dart';

RegionLooks _looks(RegionOrbit scene) => RegionLooks(scene)..read();

/// The software frame and the mesh drawn at the same pixels.
double _compare(RegionOrbit scene, {double zoom = 1}) {
  final Uint32List software;
  final RegionCrop crop;
  if (zoom == 1) {
    final Pixels frame = scene.render();
    software = frame.rgba;
    crop = RegionCrop(0, 0, scene.width, scene.height, 1);
  } else {
    final double w = scene.width.toDouble(), h = scene.height.toDouble();
    crop = RegionCrop.visible(scene.width, scene.height, w, h, zoom, w * (1 - zoom) / 2, h * (1 - zoom) / 2, 1,
        pad: false, modelScale: 1)!.within(220000)!;
    software = scene.patch(crop).rgba;
  }
  final int width = crop.width * crop.scale, height = crop.height * crop.scale;
  final Pixels mesh = MeshCanvas(_looks(scene), width, height).draw(scene, crop);
  return agreement(Pixels.view(width, height, software), mesh);
}

Future<void> main() async {
  final Atlas atlas = sceneAtlas(), media = await repositoryAtlas('..');
  final RegionVolume terrain = sceneVolume(overhangs: true);

  for (final bool perspective in const <bool>[false, true]) {
    group(perspective ? 'perspective' : 'isometric', () {
      RegionOrbit camera(RegionVolume area, {Atlas? of, double yaw = .7, double pitch = .58}) =>
          RegionOrbit(area.renderer(of ?? atlas))..yaw = yaw..pitch = pitch..perspective = perspective;

      test('the mesh shows the picture of the software camera', () {
        expect(_compare(camera(terrain)), greaterThan(.99));
        expect(_compare(camera(terrain, yaw: 3.9, pitch: 1.2)), greaterThan(.99));
        expect(_compare(camera(terrain, yaw: 2.2, pitch: -.5)), greaterThan(.99));
      });

      test('cuts on every side show the same blocks', () {
        final RegionOrbit scene = camera(terrain);
        final SliceBox all = terrain.limits;
        scene.bounds = (x: (all.x.$1 + 9, all.x.$2 - 30), y: (all.y.$1 + 3, all.y.$1 + 27), z: (all.z.$1 + 20, all.z.$2 - 11));
        expect(_compare(scene), greaterThan(.99));
        scene.yaw = 4.1;
        expect(_compare(scene), greaterThan(.99));
      });

      test('textures, plants, slabs and overhangs agree up close', () {
        for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (2.5, .3), (5.1, 1.1)]) {
          expect(_compare(camera(terrain, yaw: yaw, pitch: pitch), zoom: 12), greaterThan(.99), reason: '$yaw $pitch');
        }
      });

      test('block models keep their textures from every side', () {
        for (final String block in const <String>[
          'oak_stairs[facing=east,half=bottom,shape=straight]', 'poppy', 'lantern[hanging=false]',
          'chest[facing=north,type=single]', 'cactus', 'rail[shape=north_east]', 'grindstone[face=floor,facing=east]',
        ]) {
          final Model model = Model()..voxels.add((x: 0, y: 0, z: 0, block: 'minecraft:$block'));
          final RegionVolume area = RegionVolume.model(model);
          for (final (double yaw, double pitch) in const <(double, double)>[(.7, .58), (2.5, .3), (4.4, -.6)]) {
            expect(_compare(camera(area, of: media, yaw: yaw, pitch: pitch)), greaterThan(.985), reason: '$block $yaw');
          }
        }
      });

      test('a region that arrives in groups of chunks draws the same way', () {
        final RegionVolume grown = RegionStream(terrain.x, terrain.z).append(terrain);
        expect(_compare(camera(grown)), greaterThan(.99));
      });
    });
  }

  test('color-coded caves carry no texture', () {
    final RegionLooks looks = _looks(RegionOrbit(terrain.cavities.renderer(atlas)));
    expect(looks.tiles, isEmpty);
    expect(looks.flat, isTrue);
  });

  test('reading in slices gives the same tables', () {
    final RegionOrbit scene = RegionOrbit(terrain.renderer(atlas));
    final RegionLooks whole = _looks(scene), sliced = RegionLooks(scene);
    int turns = 0;
    while (!sliced.read(budget: 0)) {
      turns++;
      if (turns > 1000) fail('A slice made no progress');
    }
    expect(sliced.table, whole.table);
    expect(sliced.planes, whole.planes);
  });
}
