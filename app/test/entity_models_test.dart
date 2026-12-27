import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/entity_textures.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'drawn.dart';
import 'trace.dart';

void main() {
  final shapes = repositoryBundle('..', 'iris/shapes');
  Uint8List sheet(int w, int h) {
    final image = im.Image(width: w, height: h, numChannels: 4);
    im.fill(image, color: im.ColorRgba8(240, 240, 240, 255));
    return im.encodePng(image);
  }

  final full = sheet(64, 64), half = sheet(64, 32);
  final atlas = Atlas(
    shapes,
    Atlas.gameImages({
      for (final path in entityFiles)
        path: wideEntityFiles.contains(path) ? half : full,
    }),
    sourceLabel: 'fixture',
  );

  test(
    'only known entity textures at the expected aspect ratio are accepted',
    () {
      const chest = '${entityPrefix}chest/normal.png';
      const skeleton = '${entityPrefix}skeleton/skeleton.png';
      expect(
        Atlas.gameImages({
          chest: full,
          skeleton: half,
          '${entityPrefix}chest/../chest/normal.png': full,
          '${entityPrefix}player/wide/other.png': full,
          '${entityPrefix}creeper/creeper.png': full,
          '${entityPrefix}shulker/shulker.png': half,
        }).keys,
        unorderedEquals([chest, skeleton]),
      );
      final fallback = Atlas(shapes, {skeleton: half}, sourceLabel: 'partial');
      expect(fallback.shape('chest', {})?.hasPlanes, isNot(true));
    },
  );

  test(
    'a waterlogged chest has a solid inset front and a flush rotating latch',
    () {
      final south = atlas.shape('chest', {
        'facing': 'south',
        'waterlogged': 'true',
      })!;
      expect(south.wet, isTrue);
      expect(trace(south, .5, .5, 1, 0, 0, -1, 0, 1)!.t, closeTo(0, 1e-6));
      expect(
        trace(south, .3, .5, 1, 0, 0, -1, 0, 1)!.t,
        closeTo(1 / 16, 1e-6),
      );
      expect(trace(south, .02, .5, 1, 0, 0, -1, 0, 1), isNull);
      final west = atlas.shape('chest', {'facing': 'west'})!;
      expect(trace(west, 0, .5, .5, 1, 0, 0, 0, 1)!.t, closeTo(0, 1e-6));
      expect(west.wet, isFalse);
      for (final side in ['left', 'right']) {
        final half = atlas.shape('chest', {'type': side, 'facing': 'south'})!;
        final left = side == 'left';
        expect(left ? half.boxes.last.x0 : half.boxes.last.x1, left ? 0 : 1);
        expect(
          trace(half, left ? 0 : 1, .5, .5, left ? 1 : -1, 0, 0, 0, .5),
          isNull,
        );
      }
    },
  );

  test('mounts, shulker lids and pot silhouette follow the block state', () {
    expect(
      atlas.shape('blue_shulker_box', {'facing': 'south'})!.boxes.last.z0,
      .25,
    );
    expect(
      atlas.shape('blue_shulker_box', {'facing': 'down'})!.boxes.last.y1,
      .75,
    );
    expect(atlas.shape('decorated_pot', {})!.overhang!.y1, 17 / 16);
    expect(
      atlas.shape('creeper_wall_head', {'facing': 'east'})!.boxes.first.x1,
      .5,
    );
    expect(atlas.shape('piglin_head', {})!.boxes, hasLength(6));
    expect(atlas.shape('conduit', {})!.boxes.single.y0, 5 / 16);
  });

  test('banner icons keep the cloth inside the frame at every rotation', () {
    for (final (name, state) in [
      for (int i = 0; i < 16; i++) ('red_banner', {'rotation': '$i'}),
      for (final dir in ['north', 'east', 'south', 'west'])
        ('blue_wall_banner', {'facing': dir}),
    ]) {
      final im.Image icon = atlas.render(name, state).image;
      expect(
        icon.where(
          (p) => p.a > 0 && (p.x < 1 || p.y < 1 || p.x >= 67 || p.y >= 67),
        ),
        isEmpty,
      );
      expect(
        icon.any(
          (p) => p.a > 0 && (name.startsWith('red') ? p.r > p.b : p.b > p.r),
        ),
        isTrue,
      );
      expect(atlas.shape(name, state)!.overhang, isNotNull);
    }
  });

  void framed(im.Image image) {
    expect(image.any((p) => p.a > 0), isTrue);
    expect(
      image.any(
        (p) =>
            p.a > 0 &&
            (p.x == 0 ||
                p.y == 0 ||
                p.x == image.width - 1 ||
                p.y == image.height - 1),
      ),
      isFalse,
    );
  }

  test('dragon head turns, mounts and drops the jaw while keeping its icon inside the frame', () {
    final rest = atlas.shape('dragon_head', {'rotation': '8'})!;
    final powered = atlas.shape('dragon_head', {'rotation': '8', 'powered': 'true'})!;
    expect(rest.boxes, hasLength(7));
    expect(rest.overhang!.z1, closeTo(26 / 16, 1e-6));
    expect(powered.overhang!.y0, lessThan(rest.overhang!.y0));
    expect(trace(rest, .5, .3, 2, 0, 0, -1, 0, 2)!.t, closeTo(6 / 16, 1e-6));
    for (int i = 0; i < 16; i++) {
      framed(
        atlas.render('dragon_head', {'rotation': '$i', 'powered': 'true'}).image,
      );
    }
    for (final dir in ['north', 'south', 'east', 'west']) {
      final state = {'facing': dir};
      final wall = atlas.shape('dragon_wall_head', state)!;
      expect(wall.boxes.first.y0, closeTo(.25, 1e-6));
      final b = wall.overhang!;
      final front = switch (dir) {
        'north' => 1 - b.z0,
        'south' => b.z1,
        'east' => b.x1,
        _ => 1 - b.x0,
      };
      expect(front, closeTo(22 / 16, 1e-6));
      framed(atlas.render('dragon_wall_head', state).image);
    }
  });

  test('heads look north at rotation 0, banners and signs south, and all of them turn clockwise', () async {
    final Atlas client = await repositoryAtlas('..');
    // Iris exports the shape that it took from the game.
    final Json head = jsonDecode(utf8.decode(shapes['assets/minecraft/models/block/studio/dragon_head_0.json']!)) as Json;
    expect((head['elements'] as List<dynamic>).map((dynamic part) => (part['from'] as List<dynamic>).last as num).reduce(math.min), 8 - 18);
    for (int rotation = 0; rotation < 16; rotation++) {
      final double turned = rotation * math.pi / 8, east = math.sin(turned), south = -math.cos(turned);
      final Map<String, String> state = <String, String>{'rotation': '$rotation'};
      // How far a block reaches from its middle, clockwise from the north, or from the south for [back].
      double reach(Atlas atlas, String block, double y, {bool back = false, bool side = false}) {
        final double x = side ? -south : back ? -east : east, z = side ? east : back ? -south : south;
        return 2 - trace(atlas.shape(block, state)!, .5 + x * 2, y, .5 + z * 2, -x, 0, -z, 0, 2)!.t;
      }

      final Matcher snout = closeTo(18 / 16, 1e-6), banner = closeTo(4 / 3 / 16, 1e-6);
      expect(reach(atlas, 'dragon_head', .3), snout, reason: '$rotation');
      expect(reach(atlas, 'dragon_head', .3, back: true), lessThan(1), reason: '$rotation');
      expect(reach(atlas, 'piglin_head', .1), closeTo(5 / 16, 1e-6), reason: '$rotation');
      expect(reach(atlas, 'piglin_head', .1, back: true), closeTo(4 / 16, 1e-6), reason: '$rotation');
      expect(reach(atlas, 'red_banner', 1.2, back: true), banner, reason: '$rotation');
      expect(reach(client, 'oak_sign', .8, back: true), lessThan(.1), reason: '$rotation');
      expect(reach(client, 'oak_sign', .8, side: true), greaterThan(.45), reason: '$rotation');
    }

    // The face is on another part of the sheet than the back.
    final im.Image image = im.Image(width: 64, height: 64, numChannels: 4);
    im.fill(image, color: im.ColorRgba8(40, 40, 240, 255));
    im.fillRect(image, x1: 8, y1: 8, x2: 15, y2: 15, color: im.ColorRgba8(240, 40, 40, 255));
    // No hat over it.
    for (int at = 0; at < 32 * 16; at++) {
      image.setPixelRgba(32 + at % 32, at ~/ 32, 0, 0, 0, 0);
    }
    final Atlas faces = Atlas(shapes, Atlas.gameImages(<String, Uint8List>{
      for (final String path in entityFiles)
        path: im.encodePng(wideEntityFiles.contains(path) ? im.copyCrop(image, x: 0, y: 0, width: 64, height: 32) : image),
    }), sourceLabel: 'faces');
    for (final String block in <String>['skeleton_skull', 'wither_skeleton_skull', 'creeper_head', 'zombie_head', 'player_head']) {
      for (final (String state, double yaw) in <(String, double)>[
        ('$block[rotation=0]', math.pi),
        ('$block[rotation=4]', math.pi / 2),
        ('$block[rotation=8]', 0),
        ('$block[rotation=12]', -math.pi / 2),
        ('${block.replaceFirst(RegExp('_(?=skull|head)'), '_wall_')}[facing=north]', math.pi),
      ]) {
        final Model model = Model()..voxels.add((x: 0, y: 0, z: 0, block: 'minecraft:$state'));
        int face(double yaw) => (RegionOrbit(RegionVolume.model(model).renderer(faces))
              ..yaw = yaw
              ..pitch = 0)
            .render()
            .rgba
            .where((int pixel) => pixel >>> 24 > 0 && pixel & 255 > pixel >> 16 & 255)
            .length;
        expect(face(yaw), greaterThan(1000), reason: state);
        expect(face(yaw + math.pi), 0, reason: state);
      }
    }
  });

  test('statue poses and weathering use one model for icons, ray hits and overhangs', () async {
    final client = await repositoryAtlas('..');
    const name = 'copper_golem_statue';
    final standing = client.shape(name, {'facing': 'south'})!;
    expect(standing.boxes, hasLength(9));
    expect(standing.overhang!.y1, 1.5);
    expect(trace(standing, .5, 2, .5, 0, -1, 0, 0, 2)!.t, closeTo(.5, 1e-6));
    final poses = <String>{};
    for (final pose in ['standing', 'sitting', 'running', 'star']) {
      for (final dir in ['north', 'south', 'east', 'west']) {
        final state = {'facing': dir, 'copper_golem_pose': pose};
        final shape = client.shape(name, state)!;
        expect(shape.overhang!.y0, closeTo(0, 1e-6));
        framed(client.render(name, state).image);
        final wet = {...state, 'waterlogged': 'true'};
        expect(client.shape(name, wet)!.wet, isTrue);
        final im.Image icon = client.render(name, wet).image;
        framed(icon);
        expect(icon.any((p) => p.b > p.r && p.a > 0), isTrue);
        expect(icon.any((p) => p.r > p.b && p.a > 0), isTrue);
        if (dir == 'south') poses.add('${client.icon(name, state).rgba}');
      }
    }
    expect(poses, hasLength(4));
    final variants = <String>{};
    for (final key in statueSheets.keys) {
      final icon = client.icon(key);
      expect(client.icon('waxed_$key').png(), icon.png());
      variants.add('${icon.rgba}');
    }
    expect(variants, hasLength(4));
    final model = Model()..voxels.add((x: 0, y: 0, z: 0, block: name));
    final orbit = RegionOrbit(RegionVolume.model(model).renderer(client))
      ..yaw = 0
      ..pitch = 0;
    final frame = orbit.render();
    final top = frame.rgba.indexWhere((v) => v != 0);
    expect(top, greaterThanOrEqualTo(0));
    orbit.grab(top % frame.width + .5, top ~/ frame.width + .5, 1);
    expect(orbit.anchor!.y, greaterThan(1.4));
  });

  test(
    'client sheets resolve with block models and preserve copper variants',
    () async {
      final client = await repositoryAtlas('..');
      for (final block in [
        ...chestSheets.keys,
        ...headSheets.keys,
        'light_blue_shulker_box',
        'conduit',
        'red_banner',
        'decorated_pot',
      ]) {
        expect(client.shape(block, {})?.hasPlanes, isTrue, reason: block);
        expect(client.render(block).blank, isFalse, reason: block);
      }
      expect(
        client.icon('waxed_oxidized_copper_chest').png(),
        client.icon('oxidized_copper_chest').png(),
      );
      expect(
        client.icon('copper_chest').rgba,
        isNot(equals(client.icon('oxidized_copper_chest').rgba)),
      );
      expect(
        client.icon('skeleton_skull').rgba,
        isNot(equals(client.icon('skeleton_skull', {'rotation': '4'}).rgba)),
      );
    },
  );
}
