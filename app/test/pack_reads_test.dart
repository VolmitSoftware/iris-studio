import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/population.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

import 'watched_pack.dart';

/// The classes and names that one piece of code asks for though only some of its objects have them.
const Set<String> shared = <String>{
  'regions layers', 'regions generators', 'regions decorators', //
  'spawners palette', 'loot palette', 'entities palette',
  'markers palette', 'snippet/procedural-theme palette', 'snippet/procedural-part palette',
  'snippet/procedural-room palette', 'snippet/procedural-furniture palette',
  'snippet/layout-fence palette', 'snippet/layout-piece palette',
  'snippet/town-road palette', 'snippet/town-field palette',
  'irisstructurelayout place', 'irissitelayout place',
  'irismaterialpalette minHeight', 'irismaterialpalette maxHeight',
  'proceduralmaterial data', 'proceduraldecoration data', 'materialrule data',
  'partstem stretchX', 'partstem stretchZ',
  'partbranches roughness', 'partbranches jitter', 'partbranches facing',
  'partblob pitch', 'partblob facing', 'partblob azimuth',
  'partcluster pitch', 'partcluster azimuth', 'partcluster roughness', 'partcluster jitter',
  'partcolony roughness', 'partcolony jitter', 'proceduralpart group',
  'cavevalue share',
};

Future<void> main() async {
  final Atlas atlas = await repositoryAtlas('..');
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));

  Pack start(Foundation base) {
    final Pack pack = (Creation(base, catalog: catalog)
          ..name = 'Hills'
          ..key = 'hills'
          ..trees = true
          ..flowers = true
          ..spawns = true
          ..caves = true
          ..rivers = true)
        .build();
    return pack
        .insertKit('ruins', jigsawTemplates[2], parent: pack.dimension)
        .write('images/map.png', im.encodePng(im.Image(width: 4, height: 4)))
        .write('image-maps/sample.json', <String, dynamic>{'type': 'RGB_HEIGHT', 'source': 'map'});
  }

  test('a watched pack notes a name that Iris does not have', () {
    final WatchedPack pack = WatchedPack(start(Foundation.overworld), schemas);
    final Json doc = pack.read(pack.dimension);
    expect(doc['regions'], isNotEmpty);
    expect(doc['hydrology']['enabled'], isTrue);
    expect(pack.strangers, isEmpty);
    doc['landBiomes'];
    expect(doc['hydrology'].containsKey('regions'), isFalse);
    expect(pack.strangers, <String>['dimensions landBiomes', 'irishydrology regions']);
    expect(encodeDocument(doc), pack.files[pack.dimension]);
  });

  test('new packs and templates hold only settings of Iris', () {
    final PackInspector inspector = PackInspector(schemas);
    // The landscapes come from IrisDimensions, so the bases without them show what Studio writes itself.
    for (final Foundation base in Foundation.values.where((Foundation base) => base.habitats.isEmpty)) {
      Pack pack = start(base);
      for (final (int i, String kit) in jigsawTemplates.indexed) {
        pack = pack.insertKit('kit-$i', kit, parent: pack.dimension);
      }
      pack = pack.edit(<String, Uint8List?>{
        for (final (int i, Json cave) in caveTemplates.values.indexed) 'caves/template-$i.json': encodeDocument(cave),
        for (final (int i, String name) in recipeTemplates.indexed)
          'procedural/template-$i.json': encodeDocument(recipeTemplate(name)),
        for (final (int i, Json water) in waterTemplates.values.indexed)
          'dimensions/water-$i.json': encodeDocument(<String, dynamic>{'hydrology': water}),
        for (final (int i, Object layers) in noiseTemplates.values.indexed)
          'generators/template-$i.json': encodeDocument(<String, dynamic>{'composite': layers}),
        'regions/water-plants.json': encodeDocument(<String, dynamic>{
          'hydrologyPolicy': <String, dynamic>{'decorators': waterPlants.values.toList()},
        }),
      });
      for (final PopulationPreset preset in PopulationPreset.values) {
        pack = (Population('biomes/starter.json')
              ..key = 'animals/${preset.name}'
              ..preset(preset))
            .build(pack);
      }
      for (final (int i, String preset) in BiomePlan.presets.keys.indexed) {
        pack = (BiomePlan('regions/starter.json')
              ..preset(preset)
              ..id = 'summer-$i'
              ..name = 'Summer $i')
            .build(pack);
      }
      expect(inspector.index(pack).unrecognized, isEmpty, reason: base.title);
    }
  });

  test('the sketches ask each object only for settings that Iris has there', () async {
    final Set<String> strangers = <String>{};
    for (final Foundation base in <Foundation>[Foundation.standard, Foundation.underworld]) {
      final WatchedPack pack = WatchedPack(start(base), schemas, strangers);
      for (final MapTile tile in mapTiles) {
        final MapRequest request = MapRequest(tile.id, size: 48, scale: 8);
        sketch(pack, request, 1337);
        if (usesTerrainGrid(pack, request)) {
          await estimateTerrainMap(pack, 1337, request, () => true, noise: noise);
        }
      }
      await estimateRegion((pack: pack, seed: 1337, x: 0, z: 0), () => true, noise: noise);
      final ResourceRenderer cards = ResourceRenderer(pack, atlas, noise, 1337, small: true);
      final Set<String> seen = <String>{};
      for (final String path in pack.files.keys) {
        // Only Iris samples expressions that bring noise of their own.
        if (path.startsWith('expressions/')) continue;
        if (seen.add(Schemas.forPath(path))) cards.render(path);
      }
    }
    expect(strangers.difference(shared), isEmpty, reason: 'Studio reads what the class does not have');
    expect(shared.difference(strangers), isEmpty, reason: 'an exception that no sketch needs');
  });
}
