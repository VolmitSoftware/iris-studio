import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/assembly_templates.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/structure_placement.dart';
import 'package:test/test.dart';

import 'site_room.dart';

void main() {
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  final AssemblyTemplates assemblies = AssemblyTemplates(repositoryBundle('..', 'assemblies'));
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  Creation start(Foundation kind) => Creation(kind, catalog: catalog, assemblies: assemblies)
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
      expect(design.sketch().archive, design.build().archive);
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

  test('a structure template is planned by its layout and placed on the surface', () {
    for (final MapEntry<String, String> template in layoutTemplates.entries) {
      final Creation design = start(Foundation.overworld)
        ..template = template.key
        ..spacing = 19;
      final Pack pack = Pack.unzip(design.build().zip());
      final Json placement = pack.read(pack.dimension)['structures'].single as Json;
      expect(placement['structures'], <String>[design.templateKey]);
      expect(placement['spacing'], 19);
      expect(placement['anchor'] ?? IrisStructurePlacement.anchor, 'SURFACE');
      expect(pack.read('structures/${design.templateKey}.json')['layout'], contains(template.value));
      expect(inspector.index(pack).exportErrors, isEmpty, reason: template.key);
    }
    expect((start(Foundation.blank)..template = 'Moon base').landErrors, <String>['Choose a structure template.']);
  });

  test('each placement of a structure has its own id', () {
    final Pack pack = start(Foundation.blank).build();
    final Pack twice = pack.placeStructure('old/well', pack.dimension).placeStructure('old/well', pack.dimension);
    expect(<Object?>[for (final Json placed in (twice.read(pack.dimension)['structures'] as List<dynamic>).cast<Json>()) placed['placementId']], <String>['old-well', 'old-well-2']);
    expect(pack.read(pack.dimension)['structures'], isNull);
  });

  test('an uploaded model that is placed as a structure stands in the center of a site', () {
    for (final (int width, int depth) in <(int, int)>[(1, 1), (32, 9), (9, 33), (200, 40)]) {
      final Uint8List model = encodeFixedObject(width, 1, depth, const <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]);
      final Pack pack = (start(Foundation.blank)
            ..model = model
            ..asStructure = true
            ..spacing = 21)
          .build();
      final Json structure = pack.read('structures/landmark.json');
      expect(structure['layout'], <String, dynamic>{
        'site': <String, dynamic>{
          'center': <Json>[<String, dynamic>{'place': <String>['landmark'], 'sink': 1}],
        },
      });
      expect(roomIn(structure), greaterThanOrEqualTo(math.max(width, depth) / 2), reason: '$width × $depth');
      expect(pack.files['objects/landmark.iob'], model);
      expect(pack.read(pack.dimension)['structures'], <Json>[
        <String, dynamic>{'structures': <String>['landmark'], 'placementId': 'landmark', 'spacing': 21, 'separation': 8, 'anchor': 'SURFACE'},
      ]);
      expect(pack.read('biomes/starter.json'), isNot(contains('objects')));
      expect(inspector.index(pack).exportErrors, isEmpty);
    }
  });
}
