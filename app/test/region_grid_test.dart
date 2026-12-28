import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/opening.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_grid.dart';
import 'package:test/test.dart';

Pack _world(String environment) => Pack('example', <String, Uint8List>{
  'dimensions/example.json': utf8.encode('{"environment":"$environment"}'),
});

void main() {
  test('squares follow the region files', () {
    final RegionGrid grid = RegionGrid.of(_world('NORMAL'));
    expect(<int>[-513, -512, -1, 0, 511, 512].map(grid.at), <int>[-2, -1, -1, 0, 0, 1]);
    expect((grid.chunk(-1), grid.start(-1), grid.middle(1)), (-32, -32, 768));
    expect(grid.name(-1, 2), 'r.-1.2');
  });

  test('the main island of the End lies in the middle of square 0, 0', () {
    final RegionGrid grid = RegionGrid.of(_world('THE_END'));
    expect(<int>[-257, -256, 0, 255, 256].map(grid.at), <int>[-1, 0, 0, 0, 1]);
    expect((grid.chunk(0), grid.start(0), grid.start(-17), grid.middle(0)), (-16, -16, -48, 0));
    expect(grid.area(1, -1), (x: 512, z: -512, span: 512.0));
    expect(grid.name(0, 0), 'Region 0, 0');
  });

  test('every square starts where the one before it ends', () {
    for (final RegionGrid grid in const <RegionGrid>[RegionGrid(), RegionGrid(centered: true)]) {
      for (int chunk = -100; chunk < 100; chunk++) {
        final int start = grid.start(chunk), number = grid.at(chunk * 16);
        expect(chunk - start, inInclusiveRange(0, 31));
        expect(grid.chunk(number), start);
        expect(grid.at(grid.middle(number)), number);
      }
    }
  });

  test('views, maps and pictures name the same square', () {
    final Pack pack = _world('THE_END');
    expect(squareOf((pack: pack, seed: 1, x: 16, z: -16)), 'Region 1, 0');
    final WorldMap map = WorldMap(
      const MapRequest('BIOME', size: 32, x: -300, z: 300, scale: 1), Pixels(1, 1), ByteData(0), const <int, MapSubject>{},
    );
    expect(map.regionAt(null, RegionGrid.of(pack)), (-1, 1));
    expect(openingRegion(pack, map), (0, 0));
    final RegionVolume area = RegionVolume.arrays(
      -16, 16, 0, 16, const <String>['air'], Uint32List(1), Uint32List(512 * 512 + 1)..fillRange(1, 512 * 512 + 1, 1), //
    );
    expect((area.regionX, area.regionZ), (0, 1));
  });
}
