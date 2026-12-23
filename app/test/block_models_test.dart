import 'dart:convert';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:image/image.dart' as im;
import 'package:test/test.dart';

import 'trace.dart';

Future<void> main() async {
  final atlas = await repositoryAtlas('..');
  test('raised rail pivots at the center, rescaled to reach both edges', () {
    final rail = atlas.shape('rail', {'shape': 'ascending_north'})!;
    expect(rail.hasPlanes, isTrue);
    expect(rail.boxes, isEmpty);
    for (final z in [.16, .35, .66, .92]) {
      final hits = [
        for (int i = 0; i < 16; i++)
          trace(rail, (i + .5) / 16, 1, z, 0, -1, 0, 0, 1),
      ].nonNulls;
      expect(hits, isNotEmpty);
      expect(hits.first.t, closeTo(z - 1 / 16, 1e-6));
      expect(hits.length, lessThan(16));
    }
  });

  test('powered levers lean opposite ways on the same base', () {
    final off = atlas.shape('lever', {'powered': 'false'})!;
    final on = atlas.shape('lever', {'powered': 'true'})!;
    expect(on.boxes.length, 2);
    expect(on.boxes.first.y1, 2.98 / 16);
    expect(on.boxes.last.z0, lessThan(off.boxes.last.z0));
    expect(on.boxes.last.z1, lessThan(off.boxes.last.z1));
    expect(
      atlas.icon('lever').rgba,
      isNot(equals(atlas.icon('lever', {'powered': 'true'}).rgba)),
    );
    final lantern = atlas.shape('lantern', {'waterlogged': 'true'})!;
    expect(lantern.crossed, isFalse);
    expect(lantern.hasPlanes, isTrue);
    expect(lantern.wet, isTrue);
    expect(trace(lantern, .5, .25, 1, 0, 0, -1, 0, 1), isNotNull);
    expect(trace(lantern, .05, .25, 1, 0, 0, -1, 0, 1), isNull);
  });

  test('rotated log caps and corner stairs use their own state geometry', () {
    final cap = atlas.face('oak_log', {'axis': 'y'}, 'up').toList()..sort();
    final end = atlas.face('oak_log', {'axis': 'x'}, 'east').toList()..sort();
    final bark = atlas.face('oak_log', {'axis': 'x'}, 'up').toList()..sort();
    expect(end, cap);
    expect(bark, isNot(equals(cap)));
    double upperArea(String shape) => atlas
        .shape('oak_stairs', {'shape': shape})!
        .boxes
        .where((b) => b.y0 == .5)
        .fold<double>(0, (a, b) => a + (b.x1 - b.x0) * (b.z1 - b.z0));
    expect(upperArea('inner_left'), .75);
    expect(upperArea('straight'), .5);
    expect(upperArea('outer_right'), .25);
  });

  test('conditional multipart, inherited textures, rotated cropped UVs and fallback', () {
    final image = im.Image(width: 16, height: 16, numChannels: 4);
    for (final p in image) {
      p.setRgba(p.x * 10, p.y * 10, 0, 255);
    }
    final custom = Atlas(
      repositoryBundle('..', 'shapes'),
      {'assets/minecraft/textures/block/stone.png': im.encodePng(image)},
      sourceLabel: 'fixture',
      modelFiles: {
        'assets/minecraft/blockstates/stone.json': jsonEncode({
          'multipart': [
            {
              'when': {
                'AND': [
                  {'facing': 'east|west'},
                  {
                    'OR': [
                      {'lit': 'true'},
                      {'active': 'true'},
                    ],
                  },
                ],
              },
              'apply': [
                {'model': 'block/test'},
              ],
            },
          ],
        }),
        'assets/minecraft/models/block/test.json': jsonEncode({
          'parent': 'block/base',
          'textures': {'sample': 'block/stone'},
        }),
        'assets/minecraft/models/block/base.json': jsonEncode({
          'textures': {'top': '#sample'},
          'elements': [
            {
              'from': [0, 0, 0],
              'to': [16, 8, 16],
              'faces': {
                'up': {
                  'texture': '#top',
                  'rotation': 90,
                  'uv': [4, 8, 12, 16],
                },
              },
            },
          ],
        }),
      },
    );
    expect(custom.shape('stone', {'facing': 'north'}), isNull);
    expect(custom.shape('stone', {'facing': 'east', 'lit': 'false'}), isNull);
    final part = custom.shape('stone', {'facing': 'west', 'active': 'true'})!;
    final VoxelHit hit = trace(part, .125, 1, .375, 0, -1, 0, 0, 1)!;
    expect(hit.t, .5);
    expect(hit.color & 255, 70);
    expect(hit.color >> 8 & 255, 150);
    expect(custom.render('stone').blank, isFalse);
  });

  test('blocks that caves hang up grow from the side they are held by', () {
    const Map<String, (double, double, double)> sides = <String, (double, double, double)>{
      'up': (0, 1, 0),
      'down': (0, -1, 0),
      'north': (0, 0, -1),
      'south': (0, 0, 1),
      'west': (-1, 0, 0),
      'east': (1, 0, 0),
    };
    // What a thin slice of the block along one side shows, from outside and from across.
    int paint(VoxelShape shape, String side) {
      final (double nx, double ny, double nz) = sides[side]!;
      int hits = 0;
      for (int i = 0; i < 256; i++) {
        final double u = (i % 16 + .5) / 16, v = (i ~/ 16 + .5) / 16;
        double at(double n, double other) => n == 0 ? other : n > 0 ? 1 : 0;
        if (trace(shape, at(nx, u), at(ny, nx == 0 ? v : u), at(nz, v), -nx, -ny, -nz, 0, .2) != null) hits++;
        if (v > .2) continue;
        double deep(double n) => n > 0 ? 1 - v : v;
        final VoxelHit? across = nx != 0
            ? trace(shape, deep(nx), u, 0, 0, 0, 1, 0, 1)
            : ny != 0
            ? trace(shape, u, deep(ny), 0, 0, 0, 1, 0, 1)
            : trace(shape, 0, u, deep(nz), 1, 0, 0, 0, 1);
        if (across != null) hits++;
      }
      return hits;
    }

    String opposite(String side) {
      final (double x, double y, double z) = sides[side]!;
      return sides.entries.firstWhere((MapEntry<String, (double, double, double)> e) => e.value == (0 - x, 0 - y, 0 - z)).key;
    }

    for (final String side in sides.keys) {
      final VoxelShape crystal = atlas.shape('ice_crystal', <String, String>{'facing': side})!;
      expect(paint(crystal, opposite(side)), greaterThan(paint(crystal, side)), reason: 'ice_crystal $side');
      final VoxelShape lichen = atlas.shape('glow_lichen', <String, String>{side: 'true'})!;
      expect(paint(lichen, side), greaterThan(0), reason: 'glow_lichen $side');
      expect(paint(lichen, opposite(side)), 0, reason: 'glow_lichen $side');
      if (side == 'up' || side == 'down') continue;
      final VoxelShape vine = atlas.shape('vine', <String, String>{side: 'true'})!;
      expect(paint(vine, side), greaterThan(0), reason: 'vine $side');
      expect(paint(vine, opposite(side)), 0, reason: 'vine $side');
      for (final String block in <String>['soul_wall_torch', 'shelf_mushroom']) {
        final VoxelShape shape = atlas.shape(block, <String, String>{'facing': side})!;
        expect(paint(shape, opposite(side)), greaterThan(paint(shape, side)), reason: '$block $side');
      }
    }
  });
}
