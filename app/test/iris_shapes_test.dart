import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:test/test.dart';

const String _textures = 'assets/minecraft/textures/';
const List<String> _sides = <String>['up', 'down', 'east', 'west', 'south', 'north'];

/// The light of a face on each side of a block, in the order of [_sides].
const List<double> _lights = <double>[1, .5, .6, .6, .8, .8];

/// Every image that the shapes name. The red and the green of a texel tell where it lies.
Map<String, Uint8List> _images(Map<String, Uint8List> shapes) {
  final im.Image image = im.Image(width: 16, height: 16, numChannels: 4);
  for (final im.Pixel texel in image) {
    texel.setRgba(texel.x * 16, texel.y * 16, 0, 255);
  }
  final Uint8List png = im.encodePng(image);
  return <String, Uint8List>{
    for (final MapEntry<String, Uint8List> file in shapes.entries)
      if (file.key.contains('/models/'))
        for (final RegExpMatch name in RegExp('"minecraft:(block/[a-z0-9_]+)"').allMatches(utf8.decode(file.value)))
          '$_textures${name[1]}.png': png,
  };
}

List<double> _numbers(ShapePlane face) => <double>[
  face.ox, face.oy, face.oz, face.ux, face.uy, face.uz, face.vx, face.vy, face.vz,
  face.s0, face.t0, face.su, face.tu, face.sv, face.tv, _lights[face.light],
];

/// The lights of the sides that a face looks at. Between two sides, rounding picks one.
List<double> _near(List<double> face) {
  double cross(int a, int b) => face[6 + a] * face[3 + b] - face[6 + b] * face[3 + a];
  final double x = cross(1, 2), y = cross(2, 0), z = cross(0, 1);
  final List<double> toward = <double>[y, -y, x, -x, z, -z];
  final double most = toward.reduce(math.max) * .9999;
  return <double>[
    for (final (int side, double value) in toward.indexed)
      if (value >= most) _lights[side],
  ];
}

/// The texel that a face of a whole cube shows in the middle of each of its 256 squares.
int _texel(List<double> face, int side, int square) {
  final double u = (square % 16 + .5) / 16, v = (square ~/ 16 + .5) / 16;
  final List<double> at = switch (side) {
    0 || 1 => <double>[u, face[1], v],
    2 || 3 => <double>[face[0], 1 - v, u],
    _ => <double>[u, 1 - v, face[2]],
  };
  double along(int edge) {
    double sum = 0;
    for (int i = 0; i < 3; i++) {
      sum += (at[i] - face[i]) * face[edge + i];
    }
    return sum;
  }

  final double across = along(3), down = along(6);
  int texel(int start) => ((face[start] + across * face[start + 2] + down * face[start + 4]) * 16).floor();
  return 0xff000000 | texel(10) * 16 << 8 | texel(9) * 16;
}

void main() {
  final Map<String, Uint8List> shapes = repositoryBundle('..', 'iris/shapes');
  final Atlas atlas = Atlas(shapes, _images(shapes), sourceLabel: 'fixture');

  test('every face lies where Iris draws it', () {
    final List<Object?> golden = jsonDecode(File('../build/iris/golden/shapes.json').readAsStringSync()) as List<Object?>;
    int cubes = 0;
    for (final Json drawn in golden.cast<Json>()) {
      final String block = drawn['block'] as String;
      final String name = block.split('[').first.split(':').last;
      final Map<String, String> state = <String, String>{
        for (final String pair in block.split('[').last.split(']').first.split(','))
          if (pair.contains('=')) pair.split('=').first: pair.split('=').last,
      };
      final List<List<double>> faces = <List<double>>[
        for (final Object? face in drawn['faces'] as List<Object?>)
          <double>[for (final num value in (face as List<Object?>).cast<num>()) value.toDouble()],
      ];
      final VoxelShape? shape = atlas.shape(name, state);
      if (shape == null) {
        cubes++;
        expect(faces, hasLength(6), reason: block);
        for (final (int side, String word) in _sides.indexed) {
          final int axis = side < 2 ? 1 : side < 4 ? 0 : 2;
          final double edge = side.isEven ? 1 : 0;
          final List<double> face = faces.singleWhere((List<double> face) =>
              face[axis] == edge && face[axis + 3] == 0 && face[axis + 6] == 0);
          expect(atlas.face(name, state, word), <int>[for (int i = 0; i < 256; i++) _texel(face, side, i)],
              reason: '$block $word');
        }
        continue;
      }
      final List<List<double>> planes = shape.planes.map(_numbers).toList();
      expect(planes, hasLength(faces.length), reason: block);
      for (final (int i, List<double> face) in faces.indexed) {
        for (int n = 0; n < 15; n++) {
          expect(planes[i][n], closeTo(face[n], 2e-5), reason: '$block face $i number $n');
        }
        expect(face[15] == 1 ? const <double>[1] : _near(face), allOf(contains(face[15]), contains(planes[i][15])),
            reason: '$block face $i light');
      }
    }
    expect(golden.length - cubes, greaterThan(200));
    expect(cubes, 3);
  });

  test('a state that leaves something out is the usual state of the block', () {
    void same(String block, Map<String, String> short, Map<String, String> full) =>
        expect(atlas.render(block, short).rgba, atlas.render(block, full).rgba, reason: '$block $short');
    same('wall_torch', const <String, String>{}, const <String, String>{'facing': 'north'});
    same('oak_stairs', const <String, String>{'half': 'top'},
        const <String, String>{'half': 'top', 'facing': 'north', 'shape': 'straight', 'waterlogged': 'false'});
    same('cobblestone_wall', const <String, String>{'north': 'low'}, const <String, String>{
      'north': 'low', 'east': 'none', 'south': 'none', 'west': 'none', 'up': 'true', 'waterlogged': 'false',
    });
  });

  test('redstone is as bright as its power', () {
    int red(String power) {
      final Iterable<int> lit = atlas
          .shape('redstone_wire', <String, String>{'power': power})!
          .planes
          .expand((ShapePlane face) => face.pixels)
          .where((int texel) => texel >>> 24 > 0);
      return lit.map((int texel) => texel & 255).reduce(math.max);
    }

    expect(red('0'), inExclusiveRange(0, red('7')));
    expect(red('7'), lessThan(red('15')));
  });

  test('without images a block keeps its place in the world', () {
    final Atlas plain = Atlas(shapes, const <String, Uint8List>{}, sourceLabel: 'none');
    expect(plain.shape('stone', const <String, String>{}), isNull);
    expect(plain.shape('poppy', const <String, String>{})!.boxes, isEmpty);
    final VoxelBox slab = plain.shape('oak_slab', const <String, String>{'type': 'top'})!.boxes.single;
    expect((slab.y0, slab.y1), (.5, 1));
    expect(plain.shape('no_such_block', const <String, String>{}), isNull);
  });
}
