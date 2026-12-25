import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'region_parts.dart';
import 'render_scene.dart';

const int _floor = -64, _height = 384;

/// Flat land of stone, [top] blocks over the floor.
RegionVolume _land(int top) {
  final BytesBuilder data = BytesBuilder()
    ..add((ByteData(24)
          ..setUint32(0, 0x49525331)
          ..setInt32(12, _floor)
          ..setUint16(16, _height)
          ..setUint16(18, 32)
          ..setUint32(20, 2))
        .buffer
        .asUint8List());
  for (final String block in const <String>['minecraft:air', 'minecraft:stone']) {
    data.add(<int>[0, block.length, ...block.codeUnits]);
  }
  final Uint32List runs = Uint32List.fromList(<int>[for (int i = 0; i < 1024 * 256; i++) ...<int>[1 << 16, top]]);
  return RegionVolume.read((data..add(runs.buffer.asUint8List())).takeBytes());
}

RegionOrbit _scene(RegionVolume land) => RegionOrbit(land.renderer(sceneAtlas()));

void main() {
  test('land of another height shows under the same camera', () {
    final RegionOrbit low = _scene(_land(90)), high = _scene(_land(160));
    expect(high.lens().unit, isNot(low.lens().unit));
    high.pivot = low.framed;
    for (final RegionOrbit scene in <RegionOrbit>[low, high]) {
      scene.turn(40, 12);
    }
    final OrbitLens before = low.lens(), after = high.lens();
    expect(after.unit, before.unit);
    for (final (double, double, double) spot in const <(double, double, double)>[(0, 0, 0), (256, 90, 256), (500, 140, 20)]) {
      expect(after.project(spot.$1, spot.$2, spot.$3), before.project(spot.$1, spot.$2, spot.$3));
    }
    expect(high.framed, low.framed);
  });

  test('a picture tells when land reaches over its top edge', () {
    final RegionOrbit low = _scene(_land(40)), high = _scene(_land(380));
    expect(low.cropped, isFalse);
    expect(high.cropped, isFalse);
    high.pivot = low.framed;
    expect(high.cropped, isTrue);
    high.bounds = high.area.limits.withCut('Y', _floor + 39);
    expect(high.cropped, isFalse);
  });

  group('a walk', () {
    RegionWalk stand(RegionVolume land) => RegionWalk(_scene(land))
      ..spawn()
      ..yaw = 1.2
      ..pitch = .3;

    test('comes out on top of higher land with the same place and direction', () {
      final RegionWalk before = stand(_land(90));
      expect(before.y, 90);
      final RegionWalk after = RegionWalk(_scene(_land(130)))..resume(before);
      expect((after.x, after.y, after.z), (before.x, 130, before.z));
      expect((after.yaw, after.pitch), (1.2, .3));
    });

    test('keeps its place over lower land until it moves', () {
      final RegionWalk before = stand(_land(90));
      final RegionWalk after = RegionWalk(_scene(_land(60)))..resume(before);
      expect((after.x, after.y, after.z), (before.x, 90, before.z));
      for (int i = 0; i < 100; i++) {
        after.step(.05);
      }
      expect(after.y, 60);
    });

    test('does not fall where chunks are still missing', () {
      final RegionWalk before = stand(_land(90));
      final RegionVolume land =
          RegionStream(0, 0).add(regionPart(0, 0, 'minecraft:stone', land: <int>[0], floor: _floor, height: _height)).volume;
      final RegionWalk between = RegionWalk(_scene(land))..resume(before);
      for (int i = 0; i < 100; i++) {
        between.step(.05);
      }
      expect((between.x, between.y, between.z), (before.x, 90, before.z));
      between.keys.add('W');
      between.step(.1);
      expect(math.max((between.x - before.x).abs(), (between.z - before.z).abs()), greaterThan(.1));
      expect(between.y, 90);
    });
  });
}
