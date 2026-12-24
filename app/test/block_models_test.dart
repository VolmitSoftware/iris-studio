import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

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
    final off = atlas.shape('lever', {'face': 'floor', 'powered': 'false'})!;
    final on = atlas.shape('lever', {'face': 'floor', 'powered': 'true'})!;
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
      repositoryBundle('..', 'iris/shapes'),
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

  test('a model turns around x, then y, then z, with or without its textures', () {
    final im.Image image = im.Image(width: 16, height: 16, numChannels: 4);
    for (final im.Pixel texel in image) {
      texel.setRgba(texel.x * 16, texel.y * 16, 0, 255);
    }
    final Map<String, Uint8List> images = <String, Uint8List>{
      'assets/minecraft/textures/block/stone.png': im.encodePng(image),
    };
    const List<String> sides = <String>['up', 'down', 'east', 'west', 'south', 'north'];
    Atlas turned(int x, int y, int z, {required bool uvlock}) => Atlas(
      repositoryBundle('..', 'iris/shapes'),
      images,
      sourceLabel: 'fixture',
      modelFiles: <String, String>{
        'assets/minecraft/blockstates/stone.json': jsonEncode(<String, Object>{
          'variants': <String, Object>{
            '': <String, Object>{'model': 'block/part', 'x': x, 'y': y, 'z': z, 'uvlock': uvlock},
          },
        }),
        'assets/minecraft/models/block/part.json': jsonEncode(<String, Object>{
          'elements': <Object>[
            <String, Object>{
              'from': <int>[0, 0, 0],
              'to': <int>[2, 5, 16],
              'faces': <String, Object>{for (final String side in sides) side: <String, String>{'texture': 'block/stone'}},
            },
          ],
        }),
      },
    );

    // The corner of the part that lies at the origin, by the rule of Minecraft.
    (int, int, int) quarter((int, int, int) p, int axis, int turns) {
      for (int i = 0; i < turns; i++) {
        p = switch (axis) {
          0 => (p.$1, p.$3, -p.$2),
          1 => (-p.$3, p.$2, p.$1),
          _ => (p.$2, -p.$1, p.$3),
        };
      }
      return p;
    }

    for (int turn = 0; turn < 64; turn++) {
      final int x = turn & 3, y = turn >> 2 & 3, z = turn >> 4;
      (int, int, int) at((int, int, int) p) => quarter(quarter(quarter(p, 0, x), 1, y), 2, z);
      final (int, int, int) a = at((-8, -8, -8)), b = at((-6, -3, 8));
      final String reason = 'x $x y $y z $z';
      for (final bool uvlock in <bool>[false, true]) {
        final VoxelShape shape = turned(x * 90, y * 90, z * 90, uvlock: uvlock)
            .shape('stone', const <String, String>{})!;
        final VoxelBox box = shape.boxes.single;
        double low(int m, int n) => (math.min(m, n) + 8) / 16;
        double high(int m, int n) => (math.max(m, n) + 8) / 16;
        expect((box.x0, box.y0, box.z0), (low(a.$1, b.$1), low(a.$2, b.$2), low(a.$3, b.$3)), reason: reason);
        expect((box.x1, box.y1, box.z1), (high(a.$1, b.$1), high(a.$2, b.$2), high(a.$3, b.$3)), reason: reason);
        if (!uvlock) continue;
        // A locked texture lies as on a block that nobody turned.
        for (final ShapePlane face in shape.planes) {
          final double u = face.ox + (face.ux + face.vx) / 2, v = face.oy + (face.uy + face.vy) / 2;
          final double w = face.oz + (face.uz + face.vz) / 2;
          final (double s, double t) = switch (face.light) {
            0 => (u, w),
            1 => (u, 1 - w),
            2 => (1 - w, 1 - v),
            3 => (w, 1 - v),
            4 => (u, 1 - v),
            _ => (1 - u, 1 - v),
          };
          expect(face.s0 + (face.su + face.sv) / 2, closeTo(s, 1e-6), reason: '$reason side ${face.light}');
          expect(face.t0 + (face.tu + face.tv) / 2, closeTo(t, 1e-6), reason: '$reason side ${face.light}');
        }
      }
    }
  });

  test('an icicle points the way its state says', () {
    double middle(String direction, String thickness) {
      double sum = 0;
      int faces = 0;
      for (final ShapePlane face in atlas
          .shape('icicle', <String, String>{'vertical_direction': direction, 'thickness': thickness})!
          .planes) {
        for (int i = 0; i < 256; i++) {
          if (face.pixels[i] >>> 24 == 0) continue;
          final double t = ((i >> 4) + .5) / 16;
          sum += face.oy + face.vy * (t - face.t0) / face.tv;
          faces++;
        }
      }
      return sum / faces;
    }

    expect(middle('down', 'tip'), greaterThan(.5));
    expect(middle('up', 'tip'), lessThan(.5));
    expect(middle('up', 'tip'), closeTo(1 - middle('down', 'tip'), 1e-6));
    for (final String direction in <String>['up', 'down']) {
      final VoxelShape icicle = atlas.shape('icicle', <String, String>{'vertical_direction': direction})!;
      expect(icicle.planes.map((ShapePlane face) => face.light), everyElement(0), reason: direction);
    }
  });

  test('a wall torch leans on its wall and a chain lies along its axis', () {
    const Map<String, (int, double)> walls = <String, (int, double)>{
      'east': (0, 0), 'west': (0, 1), 'south': (2, 0), 'north': (2, 1),
    };
    for (final MapEntry<String, (int, double)> wall in walls.entries) {
      final VoxelBox torch = atlas.shape('wall_torch', <String, String>{'facing': wall.key})!.boxes.first;
      final (double from, double to) = wall.value.$1 == 0 ? (torch.x0, torch.x1) : (torch.z0, torch.z1);
      expect(wall.value.$2 == 0 ? from : 1 - to, 0, reason: wall.key);
      expect(to - from, lessThan(.45), reason: wall.key);
    }
    for (final String axis in <String>['x', 'y', 'z']) {
      final Iterable<ShapePlane> faces = atlas.shape('iron_chain', <String, String>{'axis': axis})!.planes;
      double long(double Function(ShapePlane) u, double Function(ShapePlane) v) =>
          faces.map((ShapePlane face) => u(face).abs() + v(face).abs()).reduce(math.max);
      final Map<String, double> spans = <String, double>{
        'x': long((ShapePlane f) => f.ux, (ShapePlane f) => f.vx),
        'y': long((ShapePlane f) => f.uy, (ShapePlane f) => f.vy),
        'z': long((ShapePlane f) => f.uz, (ShapePlane f) => f.vz),
      };
      expect(spans.remove(axis), closeTo(1, 1e-6), reason: axis);
      expect(spans.values, everyElement(lessThan(.2)), reason: axis);
    }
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
