import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  Creation start(Foundation kind) => Creation(kind, catalog: catalog)
    ..key = 'example'
    ..name = 'Example';
  Json dimension(Creation design) {
    final Pack pack = design.build();
    return pack.read(pack.dimension);
  }

  test('regions and biomes keep the names that people give them', () {
    final Creation design = start(Foundation.blank)
      ..addRegion(' Old West ')
      ..addBiome('Red Dune', Foundation.desert);
    final Pack pack = design.build();
    expect(pack.read('regions/old-west.json')['name'], 'Old West');
    expect(pack.read('biomes/red-dune.json')['name'], 'Red Dune');
    expect(pack.read('regions/old-west.json')['landBiomes'], contains('red-dune'));
    design
      ..removeRegion('old-west')
      ..removeBiome('red-dune');
    expect(design.regionNames, isEmpty);
    expect(design.biomeNames, isEmpty);
  });

  Json heights(Pack pack, String biome) => pack.read('biomes/$biome.json')['generators'].single as Json;

  group('an unnamed design', () {
    test('has its land from the start', () {
      final Creation design = Creation(Foundation.standard, catalog: catalog);
      expect(design.landErrors, isEmpty);
      expect(design.errors, <String>[design.nameIssue!, design.keyIssue!]);
      expect(design.build, throwsFormatException);
      final Pack sketch = design.sketch();
      final Pack named = (start(Foundation.standard)..name = Foundation.standard.title).build();
      expect(sketch.files['regions/starter.json'], named.files['regions/starter.json']);
      expect(sketch.read(sketch.dimension), named.read(named.dimension));
      expect(inspector.index(sketch).exportErrors, isEmpty);
    });
    test('keeps a valid name and identifier', () {
      final Creation design = Creation(Foundation.underworld, catalog: catalog)..key = 'deep';
      expect(design.sketch().dimension, 'dimensions/deep.json');
      design.name = 'Deep';
      expect(design.sketch().zip(), design.build().zip());
    });
    test('has no land while its settings are wrong', () {
      final Creation design = start(Foundation.blank)..floor = 7;
      expect(design.landErrors, isNotEmpty);
      expect(design.sketch, throwsFormatException);
    });
  });

  test('the largest terrain scale stays inside the limits of Iris', () {
    final Creation design = start(Foundation.standard)..scale = 85;
    expect(design.landErrors, isEmpty);
    expect(dimension(design)['continentZoom'], lessThanOrEqualTo(IrisDimension.continentZoomRange.max));
    design.scale = 86;
    expect(design.landErrors, <String>['Terrain scale must be at most 85.']);
  });

  group('deposits', () {
    test('stay without ready-made regions', () {
      final Creation design = start(Foundation.standard);
      final List<dynamic> all = dimension(design)['deposits'] as List<dynamic>;
      design.habitats.clear();
      expect(dimension(design)['deposits'], all);
      expect(inspector.index(design.build()).exportErrors, isEmpty);
    });
    test('wait in an untouched Blank project for the first change', () {
      final Creation design = start(Foundation.blank)
        ..author = 'Someone'
        ..description = 'Notes';
      expect(dimension(design), isNot(contains('deposits')));
      expect(design.mineralBands, isNotEmpty);
      expect(design.excludedMinerals, design.mineralBands.keys.toSet());
      design.low = 4;
      expect(design.excludedMinerals, isEmpty);
      expect(dimension(design)['deposits'], isNotEmpty);
    });
    test('keep the choice of the author', () {
      final Creation design = start(Foundation.blank);
      design.excludedMinerals = <String>{...design.excludedMinerals}..remove('minecraft:iron_ore');
      final List<dynamic> iron = dimension(design)['deposits'] as List<dynamic>;
      expect(iron, design.mineralBands['minecraft:iron_ore']);
      design.low = 4;
      expect(dimension(design)['deposits'], iron);
      design.excludedMinerals = design.mineralBands.keys.toSet();
      expect(dimension(design), isNot(contains('deposits')));
    });
  });

  group('own biomes', () {
    test('leave a sea that is too high to the check of the design', () {
      final Creation design = start(Foundation.blank)
        ..biomes['meadow'] = Foundation.standard
        ..sea = 300;
      expect(design.landErrors, isNotEmpty);
      expect(() => design.generator, returnsNormally);
    });
    test('of the kind Blank take the heights of the land', () {
      final Creation design = start(Foundation.overworld)
        ..habitats.clear()
        ..low = 5
        ..high = 28
        ..biomes['bare'] = Foundation.blank;
      expect(heights(design.build(), 'bare'), heights(design.build(), 'starter'));
    });
    test('never lie below the land', () {
      final Creation design = start(Foundation.blank)
        ..biomes['dunes'] = Foundation.desert
        ..biomes['ice'] = Foundation.frozen;
      final Pack pack = design.build();
      expect(heights(pack, 'dunes'), <String, dynamic>{'generator': 'terrain', 'min': 96, 'max': 134});
      expect(heights(pack, 'ice'), <String, dynamic>{'generator': 'terrain', 'min': 96, 'max': 164});
      design
        ..low = 2
        ..high = 20;
      expect(heights(design.build(), 'dunes'), <String, dynamic>{'generator': 'terrain', 'min': 4, 'max': 42});
    });
    test('stay inside the world', () {
      final Creation design = start(Foundation.blank)
        ..ceiling = 176
        ..biomes['dunes'] = Foundation.desert;
      expect(heights(design.build(), 'dunes')['max'], 112);
    });
    test('share one smooth generator with flat land', () {
      final Creation design = start(Foundation.blank)..biomes['dunes'] = Foundation.desert;
      final Pack pack = design.build();
      expect(heights(pack, 'starter'), <String, dynamic>{'generator': 'terrain', 'min': 96, 'max': 96});
      expect(pack.files.keys.where((String path) => path.startsWith('generators/')), <String>['generators/terrain.json']);
      expect(pack.read('generators/terrain.json')['interpolator']['function'], isNot('NONE'));
      design.biomes['dunes'] = Foundation.blank;
      expect(design.build().files.keys, contains('generators/flat.json'));
    });
  });

  test('ready-made regions replace the two height offsets', () {
    final Creation design = start(Foundation.overworld)
      ..habitats.clear()
      ..low = 40
      ..high = 90;
    expect(design.ownHeights, isTrue);
    expect(heights(design.build(), 'starter')['max'], 90);
    design.restoreHabitats();
    expect(design.ownHeights, isFalse);
    expect(
      heights(design.build(), 'starter'),
      <String, dynamic>{'generator': 'terrain', 'min': Foundation.overworld.low, 'max': Foundation.overworld.high},
    );
    final Creation blank = start(Foundation.blank)..habitats.add('orchards');
    expect(heights(blank.build(), 'starter')['max'], Foundation.overworld.high);
  });

  test('the start of a kit has a name of its own', () {
    final Pack pack = (start(Foundation.blank)..kit = 'Modular settlement').build();
    final String structure = pack.placedKit;
    final Json document = pack.read(structure);
    expect(document['startPool'], endsWith('/entrance'));
    final ResourceIndex index = inspector.index(pack);
    expect(index.exportErrors, isEmpty);
    final Set<String> pools = index.byType['jigsaw-pools']!.map(loadKey).toSet();
    final Set<String> pieces = index.byType['jigsaw-pieces']!.map(loadKey).toSet();
    expect(pools.intersection(pieces), isEmpty);
    expect(utf8.decode(pack.files[structure] ?? Uint8List(0)), isNot(contains('/start')));
  });
}
