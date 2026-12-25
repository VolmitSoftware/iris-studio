import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_spot.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const WorldHeight _world = WorldHeight(-64, 256, 320, 50);

/// Its middle is Y 0.
const Json _design = <String, dynamic>{
  'cavern': <String, dynamic>{},
  'depth': <String, dynamic>{'min': -40, 'max': 40},
};

CutCave _open(bool Function(int x, int y, int z) open) => CutCave((int x, int y, int z) => open(x, y, z) ? CaveCell.open.index : CaveCell.rock.index);

/// The middle of the large picture.
Future<(int, int, int)> _volume(IrisCarving cave, [Json design = _design]) async {
  final CavePosition found = (await caveSpot(cave, design, _world, () => true))!;
  return (found.x, found.y, found.z);
}

/// The middle of the picture in a list.
Future<(int, int, int)> _layer(CutCave cave) async {
  final Uint8List shown = (await caveLayer(cave, _design, _world, () => true))!;
  for (final BlockBox box in cave.boxes.toList()) {
    final Uint8List cells = (await cave.blocks(box, () => true))!.cells;
    if (Iterable<int>.generate(shown.length).every((int i) => cells[i] == shown[i])) return (box.x + 64, box.y, box.z + 64);
  }
  throw StateError('Another layer was taken');
}

void main() {
  test('a cave that shows well at the middle of its heights is seen there', () async {
    bool rooms(int x, int y, int z) => (x + z) % 3 == 0;
    final CutCave cave = _open(rooms);
    expect(await _volume(cave), (0, 0, 0));
    expect(cave.boxes, hasLength(1));
    expect(await _layer(_open(rooms)), (0, 0, 0));
  });

  test('a layer is judged by all that its picture shows', () async {
    // A quarter of it would do for the middle alone.
    expect(await _layer(_open((int x, int y, int z) => y > 5 ? x < 0 : x.abs() < 16 && z.abs() < 16)), (0, 20, 0));
    expect(await _layer(_open((int x, int y, int z) => y == 0 && (x.abs() > 40 || z.abs() > 40))), (0, 0, 0), reason: 'the middle may be rock');
    expect(await _layer(_open((int x, int y, int z) => y > -5 && y < 25 || y == 30 && z > 0)), (0, 30, 0), reason: 'a hall without walls');
    expect(await _layer(_open((int x, int y, int z) => x < -190 && z > 0)), (-256, 0, 0));
  });

  test('a large picture is judged by its volume', () async {
    // Its middle layer is wide open, and nothing else.
    expect(await _volume(_open((int x, int y, int z) => y == 0 || x > 200 && y > -20 && y < 10)), (256, 0, 0));
    expect(await _volume(_open((int x, int y, int z) => y < -30)), (0, -20, 0));
    // The most that a layer shows can be beside its middle.
    expect(await _volume(_open((int x, int y, int z) => x < -34 && z > 34)), (-32, 0, 32));
    expect(await _volume(_open((int x, int y, int z) => z > 44)), (0, 0, 32));
  });

  test('a volume at the lowest heights stays in the world', () async {
    final CutCave cave = _open((int x, int y, int z) => y < -50 && x >= 0);
    const Json low = <String, dynamic>{
      'tunnel': <String, dynamic>{},
      'depth': <String, dynamic>{'min': -64, 'max': -50},
    };
    expect(await _volume(cave, low), (0, -57, 0));
    expect(cave.boxes.single.y, _world.floor);
  });

  test('the best of a cave that never shows well is the same every time', () async {
    final CutCave cave = _open((int x, int y, int z) => x == 20 && (y == 10 && z.abs() < 9 || y == -30 && z.abs() < 5));
    expect(await _layer(cave), (0, 10, 0));
    expect(await _layer(cave), (0, 10, 0));
    expect(await _volume(cave), await _volume(cave));
    final CutCave rock = _open((int x, int y, int z) => false);
    expect(await _layer(rock), (0, 0, 0));
    expect(await _volume(rock), (0, 0, 0));
    expect(await _layer(_open((int x, int y, int z) => y == 20)), (0, 20, 0), reason: 'all open shows more than all rock');
  });

  test('nothing is looked for once it is not wanted', () async {
    final CutCave cave = _open((int x, int y, int z) => false);
    expect(await caveSpot(cave, _design, _world, () => false), isNull);
    expect(await caveLayer(cave, _design, _world, () => false), isNull);
  });

  test('the look from above mixes the blocks of a pixel and has nothing for solid rock', () async {
    Future<Pixels?> seen(IrisCarving cave) async =>
        caveFromAbove((await caveLayer(cave, _design, _world, () => true))!, size: 32);
    expect(await seen(_open((int x, int y, int z) => false)), isNull);
    final Pixels picture = (await seen(CutCave((int x, int y, int z) => (z >= 32
            ? CaveCell.water
            : x >= 0
                ? CaveCell.rejected
                : z < 0
                    ? CaveCell.rock
                    : x % 2 == 0
                        ? CaveCell.open
                        : CaveCell.rock)
        .index)))!;
    int of(int rgb) => Pixels.channels(rgb >> 16, rgb >> 8 & 255, rgb & 255);
    int half(int shift) => ((CaveCell.open.rgb >> shift & 255) + (CaveCell.rock.rgb >> shift & 255)) ~/ 2;
    expect(picture.rgba.first, of(CaveCell.rock.rgb));
    expect(picture.rgba[16 * 32], Pixels.channels(half(16), half(8), half(0)));
    expect(picture.rgba[31], of(CaveCell.open.rgb), reason: 'Iris leaves a rejected pocket dry');
    expect(picture.rgba.last, of(CaveCell.water.rgb));
  });
}
