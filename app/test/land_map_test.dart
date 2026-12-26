import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/land_map.dart';
import 'package:iris_studio/map_colours.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/sketches.dart' show LocalSketches;
import 'package:test/test.dart';

import 'smooth_iris.dart';

const MapHead _head = (
  subjects: <int, MapSubject>{0: MapSubject(0, 0x808080, 'biomes/a.json', 'A'), 1: MapSubject(1, 0xc0c0c0, 'biomes/b.json', 'B')},
  missing: <String>['rivers'],
  bottom: -64,
  top: 320,
  fluid: 63,
);

/// Rows of the first biome in full light, with heights where the map has some.
MapRows _rows(MapRequest request, int from, int to, {int height = 80}) {
  final int cells = (to - from) * request.size;
  return (
    from: from,
    to: to,
    rgba: Uint32List(cells)..fillRange(0, cells, Pixels.opaque(0x808080)),
    labels: ByteData(cells * 2),
    heights: request.layer == 'HEIGHT' ? (Int16List(cells)..fillRange(0, cells, height)) : null,
    shade: Uint8List(cells)..fillRange(0, cells, MapSheet.lightStep),
  );
}

int _rgb(WorldMap map, int x, int y) {
  final Pixels image = map.image.pixels();
  final Uint8List channels = Uint8List.sublistView(image.rgba);
  final int i = (y * image.width + x) * 4;
  return channels[i] << 16 | channels[i + 1] << 8 | channels[i + 2];
}

Int8List _features(int size, [Map<int, int> at = const <int, int>{}]) {
  final Int8List features = Int8List(size * size)..fillRange(0, size * size, -1);
  at.forEach((int i, int feature) => features[i] = feature);
  return features;
}

void main() {
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'test'
        ..name = 'Test')
      .build();
  LandMap land(MapRequest request) => LandMap(smoothNoise(), pack, 1337, request);

  test('rows that are drawn on their own fit together', () async {
    for (final String layer in const <String>['BIOME', 'HEIGHT', 'REGION', 'CONTINENT', 'CAVE_LAND', 'RIVER']) {
      final MapRequest request = MapRequest(layer, x: -300, z: 170, size: 64, scale: 5);
      for (final int cell in land(request).passes(rough: true)) {
        final MapRows whole = (await land(request).draw(cell, 0, 64, () => true))!;
        final LandMap other = land(request);
        for (final (int from, int to) in const <(int, int)>[(32, 64), (0, 7), (7, 32)]) {
          final MapRows part = (await other.draw(cell, from, to, () => true))!;
          final int at = from * 64;
          expect(part.rgba, Uint32List.sublistView(whole.rgba, at, to * 64), reason: '$layer $cell');
          expect(Uint8List.sublistView(part.labels), Uint8List.sublistView(whole.labels, at * 2, to * 128), reason: '$layer $cell');
          expect(part.heights, whole.heights == null ? isNull : Int16List.sublistView(whole.heights!, at, to * 64));
        }
      }
    }
  });

  test('a rough pass keeps the regions and biomes of the last one', () async {
    const MapRequest request = MapRequest('BIOME_LAND', size: 64, scale: 8);
    final LandMap map = land(request);
    expect(map.passes(rough: true), <int>[0, 8, 1]);
    expect(map.passes(rough: false), <int>[1]);
    final List<MapRows> drawn = <MapRows>[for (final int cell in map.passes(rough: true)) (await map.draw(cell, 0, 64, () => true))!];
    for (final MapRows rows in drawn) {
      expect(Uint8List.sublistView(rows.labels), Uint8List.sublistView(drawn.last.labels));
    }
    expect(land(const MapRequest('REGION', size: 64, shading: false)).passes(rough: true), <int>[0]);
  });

  test('a region that is picked shows its biomes', () async {
    final String region = land(const MapRequest('REGION', size: 64)).land.world.regions.first;
    MapRequest request(String layer) => MapRequest(layer, x: 90, z: -40, size: 64, scale: 8, region: region);
    final MapRows picked = (await land(request('REGION')).draw(1, 0, 64, () => true))!;
    final MapRows biomes = (await land(request('BIOME')).draw(1, 0, 64, () => true))!;
    expect(Uint8List.sublistView(picked.labels), Uint8List.sublistView(biomes.labels));
    expect(land(request('REGION')).passes(rough: false), land(request('BIOME')).passes(rough: false));
  });

  test('a map that nobody wants any more has no rows', () async {
    expect(await land(const MapRequest('HEIGHT', size: 64)).draw(1, 0, 64, () => false), isNull);
  });

  test('a river colours the land it crosses and not the sea', () {
    const MapRequest request = MapRequest('RIVER', size: 16);
    final int feature = waterFeatures.keys.first;
    final MapSheet sheet = MapSheet(request, (subjects: waterFeatures, missing: _head.missing, bottom: -64, top: 320, fluid: 63));
    final MapRows rows = _rows(request, 0, 16);
    rows.shade![17] = 0;
    sheet
      ..flow((features: _features(16, <int, int>{16: feature, 17: feature}), heights: null, surface: null, banks: const <MapSubject>[]))
      ..add(rows);
    final WorldMap map = sheet.map();
    expect(_rgb(map, 0, 1), waterFeatures[feature]!.color);
    expect(map.at(0, 1)!.name, waterFeatures[feature]!.name);
    expect(_rgb(map, 1, 1), 0x808080);
    expect(map.complete, isFalse);
    expect(map.progress, 'Partial coverage');
  });

  test('ground as high as the sea is dry', () {
    int blue(int y) => heightColour(y, _head.bottom, _head.top, _head.fluid) & 255;
    int green(int y) => heightColour(y, _head.bottom, _head.top, _head.fluid) >> 8 & 255;
    expect(blue(_head.fluid - 1), greaterThan(green(_head.fluid - 1)));
    expect(blue(_head.fluid), lessThan(green(_head.fluid)));
  });

  test('a bed cuts into the heights, and finer land keeps it', () {
    const MapRequest request = MapRequest('HEIGHT', size: 16);
    final Int16List beds = Int16List(256)..fillRange(0, 256, dryGround);
    beds[8 * 16 + 8] = 70;
    final MapSheet sheet = MapSheet(request, _head)
      ..add(_rows(request, 0, 16))
      ..flow((features: _features(16), heights: beds, surface: null, banks: const <MapSubject>[]));
    WorldMap map = sheet.map();
    expect((map.heights![8 * 16 + 8], map.heights![0]), (70, 80));
    // The slopes around it have their own light.
    expect(_rgb(map, 8 + 1, 8), isNot(_rgb(map, 0, 0)));

    sheet.add(_rows(request, 0, 16, height: 90));
    map = sheet.map(complete: true);
    expect((map.heights![8 * 16 + 8], map.heights![0]), (70, 90));
    expect(map.complete, isTrue);
    expect(map.progress, map.source);
  });

  test('a bank brings its own biome', () {
    const MapRequest request = MapRequest('BIOME', size: 16, water: false);
    const MapSubject bank = MapSubject(2, 0x404040, 'biomes/bank.json', 'Bank');
    final Uint16List surface = Uint16List(256);
    surface[5] = 2;
    surface[6] = 1;
    final MapSheet sheet = MapSheet(request, _head)
      ..add(_rows(request, 0, 16))
      ..flow((features: _features(16), heights: null, surface: surface, banks: const <MapSubject>[bank]));
    final WorldMap map = sheet.map(complete: true);
    expect(<String>[for (final int x in <int>[4, 5, 6]) map.at(x, 0)!.name], <String>['A', 'Bank', 'B']);
    expect(<int>[for (final int x in <int>[4, 5, 6]) _rgb(map, x, 0)], <int>[0x808080, 0x404040, 0xc0c0c0]);
    expect(map.source, 'Exact');
    expect((MapSheet(const MapRequest('BIOME', size: 16), _head)..add(_rows(const MapRequest('BIOME', size: 16), 0, 16))).map(complete: true).source,
        'Estimate  ·  sketched rivers');
  });

  test('a map of distant cells says that the ground does not bend where land from elsewhere begins', () async {
    final LocalSketches sketches = smoothSketches()..lands = (_) async => landFile(const <String>['minecraft:plains']);
    final Pack borrowing = pack.write('regions/borrowed.json', const <String, dynamic>{
      'name': 'Borrowed',
      'land': <String, dynamic>{'dimension': 'minecraft:overworld'},
    });
    Pack listing(List<String> regions) => borrowing.write(pack.dimension, <String, dynamic>{...pack.read(pack.dimension), 'regions': regions});
    final List<String> own = pack.files.keys.where((String path) => path.startsWith('regions/')).map((String path) => path.substring(8, path.length - 5)).toList();
    Future<List<String>> gaps(List<String> regions, String layer, double scale) async =>
        (await sketches.map(listing(regions), 3, MapRequest(layer, size: 16, scale: scale, water: false)).result).gaps;
    final List<String> both = <String>[...own, 'borrowed'];
    for (final String layer in const <String>['HEIGHT', 'BIOME']) {
      expect(await gaps(both, layer, 4), isNot(contains('no bend at borders')));
      expect(await gaps(both, layer, 4.5), contains('no bend at borders'));
    }
    expect(await gaps(both, 'REGION', 8), isEmpty);
    expect(await gaps(own, 'HEIGHT', 8), isNot(contains('no bend at borders')));
    expect(await gaps(const <String>['borrowed'], 'HEIGHT', 8), isNot(contains('no bend at borders')));
  });

  test('a map comes in parts that end in the whole', () async {
    final List<WorldMap> parts = <WorldMap>[];
    const MapRequest request = MapRequest('HEIGHT', size: 192, scale: 4);
    final WorldMap whole = await smoothSketches().map(pack, 3, request, onPart: parts.add).result;
    expect(whole.complete, isTrue);
    expect(parts.every((WorldMap part) => !part.complete && part.request == request), isTrue);
    expect(whole.heights, (await mapOf(pack, 3, request)).heights);
  });
}
