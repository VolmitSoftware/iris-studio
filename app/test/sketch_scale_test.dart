import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';


void main() {
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  Pack build(Foundation base, [void Function(Creation draft)? edit]) {
    final Creation draft = Creation(base, catalog: catalog)
      ..key = 'example'
      ..name = 'Example';
    edit?.call(draft);
    return draft.build();
  }

  test('every landscape states the size of its continents and regions', () {
    expect(build(Foundation.blank).read('dimensions/example.json').keys, isNot(contains('regionZoom')));
    // The regions of the End are cells around the middle, so it has no continents.
    for (final Foundation base in Foundation.values.skip(1).where((Foundation base) => base != Foundation.end)) {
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
