import 'dart:convert';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/studio_reload.dart';
import 'package:test/test.dart';

void main() {
  const String main = 'dimensions/frost.json', beach = 'biomes/cold/beach.json', cave = 'caves/ice.json';
  final Map<String, String> files = <String, String>{
    main: '{"name":"Frost","hydrology":{"rivers":{"depth":3}},"landmarks":[{"variants":[{"x":1}]}]}',
    beach: '{"layers":[{"palette":[{"block":"sand"}]},{"palette":[]}],"decorators":[]}',
    cave: '{"noise":{"enabled":false},"has":1}',
    'loot/cold/chest.json': '{"loot":[]}',
    'objects/pine.iob': '',
  };
  final Pack pack = Pack('frost', files.map((String file, String text) => MapEntry(file, utf8.encode(text))));
  List<(String, String)> places(String text) => <(String, String)>[
    for (final ({String file, List<Object> trail}) place in placesIn(text, pack.files)) (place.file, place.trail.join(' ')),
  ];

  test('a problem opens the setting that it names', () {
    expect(places("Biome 'cold/beach' layers[1].palette must not be empty."), <(String, String)>[(beach, 'layers 1 palette')]);
    expect(places("Dimension 'frost'.hydrology.rivers.depth is too large."), <(String, String)>[(main, 'hydrology rivers depth')]);
    expect(places("Dimension 'frost' landmarks[0].variants[0] must have a weight"), <(String, String)>[(main, 'landmarks 0 variants 0')]);
    expect(places('caves/ice.json noise.enabled must be true'), <(String, String)>[(cave, 'noise enabled')]);
    expect(places("Loot table 'cold/chest' loot is empty"), <(String, String)>[('loot/cold/chest.json', 'loot')]);
  });

  test('a setting that the file does not have opens what is around it', () {
    expect(places("Biome 'cold/beach' layers[7].palette must not be empty."), <(String, String)>[(beach, 'layers')]);
    expect(places("Biome 'cold/beach' has no layers"), <(String, String)>[(beach, '')]);
    expect(places('Cannot read objects/pine.iob'), <(String, String)>[('objects/pine.iob', '')]);
  });

  test('a file is found under the folders of the server', () {
    expect(places('Bad file /srv/plugins/Iris/packs/frost/biomes/cold/beach.json: layers'), <(String, String)>[(beach, 'layers')]);
  });

  test('every problem of one reload has its place once', () {
    expect(
      places("Studio pack update is invalid: Biome 'cold/beach' decorators must be an array.; "
          "Dimension 'frost' declares no regions.; Biome 'cold/beach' decorators must be short."),
      <(String, String)>[(beach, 'decorators'), (main, '')],
    );
  });

  test('a text without a file of the pack has no place', () {
    expect(places('The studio world is still reloading.'), isEmpty);
    expect(places("Dimension 'other' references missing region 'x'. See biomes/none.json."), isEmpty);
  });
}
