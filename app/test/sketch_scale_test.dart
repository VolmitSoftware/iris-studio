import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch.dart';
import 'package:test/test.dart';

void main() {
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  Pack build(Foundation base, [void Function(Creation draft)? edit]) {
    final Creation draft = Creation(base, catalog: catalog)
      ..key = 'example'
      ..name = 'Example';
    edit?.call(draft);
    return draft.build();
  }

  final Pack standard = build(Foundation.standard);
  Pack sized(Json zooms) => standard.write(standard.dimension, <String, dynamic>{...standard.read(standard.dimension), ...zooms});

  /// The mean number of blocks along x before the map changes its subject.
  double patch(Pack pack, String layer, {NoiseAtlas? styles}) {
    const int size = 256;
    int changes = 0;
    for (final (int x, int z) in const <(int, int)>[(0, 0), (5000, -3000), (-7000, 4000), (2500, 9000)]) {
      final WorldMap map = sketch(pack, MapRequest(layer, size: size, scale: 8, x: x, z: z), 1337, styles: styles);
      for (int i = 1; i < size * size; i++) {
        if (i % size != 0 && map.labels.getInt16(2 * i) != map.labels.getInt16(2 * i - 2)) changes++;
      }
    }
    return 4 * size * (size - 1) * 8 / changes;
  }

  test('regions and biomes have the size that Iris gives them', () {
    // Measured on maps of Iris at seed 1337 and the same four places.
    final Pack small = sized(<String, dynamic>{'regionZoom': 1, 'continentZoom': 1, 'continentalStyle': <String, dynamic>{'style': 'CELLULAR_IRIS', 'zoom': .87}});
    expect(patch(small, 'REGION', styles: noise), closeTo(44, 14));
    expect(patch(standard, 'REGION', styles: noise), closeTo(293, 60));
    expect(patch(standard, 'BIOME_LAND', styles: noise), closeTo(115, 35));
  });

  test('a pack drawn without the noise of the styles has about the same size', () {
    expect(patch(standard, 'REGION') / patch(standard, 'REGION', styles: noise), inInclusiveRange(.6, 1.7));
  });

  test('the zoom of land and of sea belongs to its own biomes', () {
    final Pack land = sized(<String, dynamic>{'landZoom': 4}), sea = sized(<String, dynamic>{'seaZoom': 4});
    expect(patch(land, 'BIOME_LAND', styles: noise), greaterThan(patch(standard, 'BIOME_LAND', styles: noise)));
    expect(patch(sea, 'BIOME_LAND', styles: noise), patch(standard, 'BIOME_LAND', styles: noise));
  });

  test('every landscape states the size of its continents and regions', () {
    expect(build(Foundation.blank).read('dimensions/example.json').keys, isNot(contains('regionZoom')));
    for (final Foundation base in Foundation.values.skip(1)) {
      final Json dimension = build(base).read('dimensions/example.json');
      expect(dimension['continentZoom'], closeTo(6 * base.scale, .001), reason: base.title);
      expect(dimension['regionZoom'], 8, reason: base.title);
      expect(dimension['continentalStyle'], <String, dynamic>{'style': 'NOWHERE_CELLULAR'}, reason: base.title);
      final Json region = build(base).read('regions/starter.json');
      expect(region['landBiomeZoom'], 3, reason: base.title);
      expect(region['seaBiomeZoom'], 3, reason: base.title);
    }
    expect(build(Foundation.standard, (Creation draft) => draft.scale = 2).read('dimensions/example.json')['continentZoom'], 12);
  });
}
