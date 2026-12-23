import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/expression.dart' show Sample;
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final Map<String, Uint8List> tiles = repositoryBundle('..', 'iris/noise');
  final List<String> names = Schemas(repositoryBundle('..', 'iris/editor')).values.noiseNames;

  test('the schema names every tile, in the order of the Iris enum', () {
    expect(names.toSet(), tiles.keys.toSet());
    expect(names, hasLength(tiles.length));
    expect(names.take(5), <String>['STATIC', 'STATIC_BILINEAR', 'STATIC_BICUBIC', 'STATIC_HERMITE', 'IRIS']);
  });

  test('the tiles are the noise of Iris around the origin', () {
    final Json golden =
        jsonDecode(File('../build/iris/golden/noise.json').readAsStringSync()) as Json;
    final Json values = golden['values'] as Json;
    expect(values.keys, names);
    final NoiseAtlas atlas = NoiseAtlas(tiles);
    int near = 0;
    for (final String style in names) {
      final Sample sample = atlas.source(style, 0);
      final List<Object?> wanted = (values[style] as List<Object?>).first as List<Object?>;
      expect(sample(0, 0), closeTo(wanted.first as num, 1 / 255), reason: style);
      // Between two pixels a hard edge moves by up to three blocks.
      if ((sample(12.5, -40.25) - (wanted[1] as num)).abs() < .06) near++;
    }
    expect(near, greaterThanOrEqualTo(174));
  });

  test('a known style without its tile is a flat middle field until the tile arrives', () {
    final List<String> asked = <String>[];
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = asked.add;
    expect(atlas.revision, 0);
    final Sample flat = atlas.source('PERLIN', 7);
    for (final (double x, double z) in <(double, double)>[(0, 0), (-513.5, 90), (1e6, -1e6)]) {
      expect(flat(x, z), .5);
    }
    expect(flat(double.nan, 0).isNaN, isTrue);
    atlas.source('PERLIN', 8);
    expect(asked, <String>['PERLIN'], reason: 'one request per tile');
    expect(atlas.tiles.keys, isEmpty);

    atlas.add(<String, Uint8List>{'PERLIN': tiles['PERLIN']!});
    expect(atlas.revision, 1);
    expect(atlas.tiles.keys, <String>['PERLIN']);
    final Sample whole = NoiseAtlas(tiles).source('PERLIN', 7);
    final Sample late = atlas.source('PERLIN', 7);
    for (int i = -20; i < 20; i++) {
      expect(late(i * 13.7, i * -9.1), whole(i * 13.7, i * -9.1));
    }
    expect(late(40, 90), isNot(.5));
    expect(asked, <String>['PERLIN']);
  });

  test('drawing asks for a tile only once, also after it failed', () {
    final List<String> asked = <String>[];
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = asked.add;
    atlas.source('IRIS', 0);
    atlas.failed('IRIS');
    atlas.failed('PERLIN');
    for (int i = 0; i < 3; i++) {
      atlas.source('IRIS', 0);
      atlas.icon('PERLIN');
    }
    expect(asked, <String>['IRIS']);
  });

  test('a preview drawn after a failed request is drawn again too', () {
    final NoiseAtlas atlas = NoiseAtlas()..names = names;
    atlas.failed('PERLIN');
    atlas.add(<String, Uint8List>{'IRIS': tiles['IRIS']!});
    expect(atlas.revision, 0);
    atlas.add(<String, Uint8List>{'PERLIN': tiles['PERLIN']!});
    expect(atlas.revision, 1);
  });

  test('unknown styles still fail', () {
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = (String _) => fail('Unknown styles have no tile');
    expect(
      () => atlas.source('PERLN', 0),
      throwsA(isA<FormatException>().having((FormatException e) => e.message, 'message', 'No offline sample for PERLN.')),
    );
    expect(() => NoiseAtlas().source('PERLIN', 0), throwsFormatException);
    expect(() => NoiseAtlas(tiles).source('PERLN', 0), throwsFormatException);
  });

  test('the icon of a missing tile is flat and is drawn again once it arrives', () {
    final NoiseAtlas atlas = NoiseAtlas()
      ..names = names
      ..request = (String _) {};
    final im.Image blank = im.decodePng(atlas.icon('SIMPLEX').png())!;
    expect(blank.width, 160);
    expect(blank.every((im.Pixel p) => p.r == blank.getPixel(0, 0).r), isTrue);
    atlas.add(<String, Uint8List>{'SIMPLEX': tiles['SIMPLEX']!});
    expect(atlas.icon('SIMPLEX').rgba, NoiseAtlas(tiles).icon('SIMPLEX').rgba);
    expect(atlas.revision, 0, reason: 'no preview showed a flat field');
  });

  test('a pack needs the styles it names and the style Iris uses for cell warps', () {
    final Pack pack = Pack('one', <String, Uint8List>{
      'dimensions/one.json': encodeDocument(<String, Object?>{
        'regionStyle': <String, Object?>{'style': 'CELLULAR_HEIGHT'},
        'note': 'SIMPLEX is only a word here',
      }),
      'snippet/style/soft.json': encodeDocument(<String, Object?>{'style': 'FRACTAL_FBM_SIMPLEX'}),
      'biomes/broken.json': Uint8List.fromList('{"style":"PERLIN"'.codeUnits),
      'objects/tree.iob': Uint8List.fromList('"STATIC"'.codeUnits),
      // Iris lists every style in the schemas it adds to a pack.
      '.iris/schema/biomes-schema.json': Uint8List.fromList('{"enum":["STATIC"]}'.codeUnits),
    });
    final NoiseAtlas atlas = NoiseAtlas()..names = names;
    const Set<String> expected = <String>{'FLAT', 'IRIS', 'CELLULAR_HEIGHT', 'FRACTAL_FBM_SIMPLEX', 'PERLIN'};
    expect(atlas.stylesIn(pack), expected);
    expect(atlas.stylesIn(pack, <String, Object?>{'style': 'STATIC'}), <String>{...expected, 'STATIC'});
    atlas.names = const <String>['FLAT', 'IRIS', 'PERLIN'];
    expect(atlas.stylesIn(pack), <String>{'FLAT', 'IRIS', 'PERLIN'});
  });
}
