import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/components.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  Creation start() => Creation(Foundation.end, catalog: catalog)
    ..key = 'example'
    ..name = 'Example';
  Json dimension(Creation design) {
    final Pack pack = design.build();
    return pack.read(pack.dimension);
  }

  /// The numbers that the formula of the regions can give, as places in the list of regions.
  ({int middle, int? edge, int first, int count, int all}) picked(Pack pack) {
    final String text = pack.read('expressions/regions.json')['expression'] as String;
    final RegExpMatch parts = RegExp(
      r'^\(if\(r<\d+,(\d+)(?:\+floor\(\d+\.9999\*[^,]+,[\d.]+\)\))?,(?:if\(r<\d+,(\d+),)?(\d+)\+floor\(.*\*(\d+)\)\)?\)\+\.5\)/(\d+)$',
    ).firstMatch(text)!;
    int number(int group) => int.parse(parts[group]!);
    return (
      middle: number(1),
      edge: parts[2] == null ? null : number(2),
      first: number(3),
      count: number(4),
      all: number(5),
    );
  }

  test('the End is a world of islands without ground, sea or caves', () {
    final Creation design = start();
    final Json world = dimension(design);
    expect(world['environment'], 'THE_END');
    expect(world['bedrock'], isFalse);
    expect(world['dimensionHeight'], <String, dynamic>{'min': -128, 'max': 448});
    expect(world['fluidHeight'], -128);
    expect(world['fluidPalette'], Creation.palette('air'));
    expect(world['rockPalette'], Creation.palette('end_stone'));
    expect(world.keys.where(<String>{'hydrology', 'caves', 'upperDimension', 'deposits', 'loot'}.contains), isEmpty);
    expect((design.rivers, design.caves, design.coast), (false, false, false));
  });

  test('each cell of islands gets one of the chosen regions', () {
    final Pack pack = start().build();
    final Json world = pack.read(pack.dimension);
    final List<String> regions = List<String>.from(world['regions'] as List<dynamic>);
    expect(world['regionStyle'], <String, dynamic>{'expression': 'regions'});
    final ({int middle, int? edge, int first, int count, int all}) pick = picked(pack);
    expect(pick.all, regions.length);
    expect(regions[pick.middle], 'wild/galaxy');
    expect(pick.edge, isNull);
    expect(regions.sublist(pick.first), <String>[
      'starter', 'wild/helix', 'wild/groves', 'wild/hours', 'wild/orrery', 'wild/organ', //
    ]);
    expect(pick.count, regions.length - pick.first);
  });

  test('the shore rings the middle, and the seed picks between main islands', () {
    final Creation design = start()..habitats.addAll(<String>['maelstrom', 'starfall']);
    final Pack pack = design.build();
    final List<String> regions = List<String>.from(pack.read(pack.dimension)['regions'] as List<dynamic>);
    final ({int middle, int? edge, int first, int count, int all}) pick = picked(pack);
    expect(regions.sublist(pick.middle, pick.middle + 2).toSet(), <String>{'wild/galaxy', 'wild/maelstrom'});
    expect(pack.read('expressions/regions.json')['expression'], contains('floor(1.9999*'));
    expect(regions[pick.edge!], 'wild/starfall');
    expect(regions.sublist(pick.first), isNot(contains('wild/starfall')));
  });

  test('without a main island the starter islands take the middle', () {
    final Creation design = start()..habitats.remove('galaxy');
    final Pack pack = design.build();
    final Json world = pack.read(pack.dimension);
    expect((world['regions'] as List<dynamic>)[picked(pack).middle], 'starter');
    expect(world.keys.where((String key) => key.startsWith('dragon') || key == 'staticObjects'), isEmpty);
  });

  test('a main island brings its pillars, crystals and gateways', () {
    final Creation design = start()..habitats.add('last-hour');
    final Pack pack = design.build();
    final Json world = pack.read(pack.dimension);
    for (final String island in <String>['wild/galaxy', 'wild/last-hour']) {
      List<Json> of(String key) => <Json>[
        for (final Json entry in (world[key] as List<dynamic>).cast<Json>())
          if ((entry['regions'] as List<dynamic>).single == island) entry,
      ];
      expect(of('staticObjects').where((Json entry) => '${entry['object']}'.contains('pillar')), hasLength(6));
      expect(of('dragonCrystals'), hasLength(6));
      expect(of('dragonGateways'), hasLength(3));
      for (final Json entry in of('staticObjects')) {
        expect(pack.files, contains('objects/${entry['object']}.iob'));
      }
    }
    expect((world['staticObjects'] as List<dynamic>).cast<Json>().map((Json entry) => '${entry['regions']}').toSet(), hasLength(2));
  });

  test('the cities of the regions replace those of Minecraft', () {
    final Creation design = start();
    expect(dimension(design)['importedStructures'], <String, dynamic>{
      'disabled': <String>['minecraft:end_city'],
    });
    design.regionalStructures = false;
    final Pack pack = design.build();
    expect(pack.read(pack.dimension), isNot(contains('importedStructures')));
    expect(pack.files.keys.where((String path) => path.startsWith('structures/')), isEmpty);
  });

  test('every selection opens without errors, and every file has a use', () {
    final List<Creation> designs = <Creation>[
      start(),
      start()..habitats.clear(),
      start()..habitats.addAll(<String>[for (final Habitat region in catalog.regions.values) if (region.source == 'end') region.id]),
      start()..regionalStructures = false,
      start()..decorateHabitats = false,
      start()
        ..addBiome('Red dune', Foundation.desert)
        ..addRegion('Far islands')
        ..landmarks.add('wild/end-frames')
        ..template = 'Hamlet',
      Creation(Foundation.end)
        ..key = 'bare'
        ..name = 'Bare',
    ];
    for (final (int index, Creation design) in designs.indexed) {
      final Pack pack = Pack.unzip(design.build().zip());
      final ResourceIndex found = inspector.index(pack);
      expect(found.exportErrors, isEmpty, reason: '$index');
      expect(found.warnings, isEmpty, reason: '$index');
      expect(found.reachable, containsAll(pack.files.keys), reason: '$index');
    }
  });

  test('own biomes share the starter islands, at their heights', () {
    final Creation design = start()
      ..addBiome('Red dune', Foundation.desert)
      ..skyBottom = 40
      ..skyTop = 60;
    final Pack pack = design.build();
    final Json starter = pack.read('biomes/starter.json');
    for (final String key in <String>['starter', 'red-dune']) {
      final Json biome = pack.read('biomes/$key.json');
      expect(biome['terrain3D'], starter['terrain3D']);
      expect(biome['generators'], starter['generators']);
      expect((biome['ores'] as List<dynamic>).single['palette'], Creation.palette('air'));
    }
    expect(starter['terrain3D']['densityStyle'], <String, dynamic>{'expression': 'islands/land'});
    expect(pack.read('expressions/islands/top.json')['expression'], startsWith('40+20*'));
  });

  test('nothing stands on the floor below the islands', () {
    final Creation design = start()
      ..landmarks.add('wild/end-frames')
      ..template = 'Hamlet'
      ..trees = true
      ..flowers = true
      ..addBiome('Red dune', Foundation.tropical);
    final Pack pack = design.build();
    final Json world = pack.read(pack.dimension);
    for (final Json row in (world['structures'] as List<dynamic>).cast<Json>()) {
      expect(row['minHeight'], greaterThan(design.floor), reason: '${row['placementId']}');
    }
    for (final (String key, String ground) in const <(String, String)>[('starter', 'end_stone'), ('red-dune', 'grass_block')]) {
      final Json biome = pack.read('biomes/$key.json');
      for (final Json plant in (biome['decorators'] as List<dynamic>).cast<Json>()) {
        expect(plant['whitelist'], <Json>[
          <String, dynamic>{'block': 'minecraft:$ground'},
        ]);
      }
      final Json tree = ((biome['proceduralObjects'] as Json)['recipes'] as List<dynamic>).single as Json;
      expect((tree['clamp'] as Json)['minimumHeight'], greaterThan(4));
    }
  });

  test('the islands keep to the heights that the terrain can reach', () {
    final Creation design = start()..floor = -64;
    expect(design.landErrors, contains('The End regions need Y -128 to 448.'));
    design.habitats.clear();
    expect(design.landErrors, isEmpty);
    design
      ..skyBottom = 90
      ..skyTop = 80;
    expect(design.landErrors, <String>['Keep the starter islands between Y -24 and 176.']);
    design.ceiling = 0;
    expect(design.landErrors, <String>['Leave room for islands between the floor and the ceiling.']);
  });

  test('switching to the End and back leaves nothing behind', () {
    final Creation design = Creation(Foundation.standard, catalog: catalog)..rivers = true;
    final Object before = Creation(Foundation.standard, catalog: catalog).fingerprint;
    design.preset(Foundation.end);
    expect(
      (design.floor, design.ceiling, design.sea, design.rock, design.fluid, design.environment, design.skyBottom),
      (-128, 448, -128, 'end_stone', 'air', 'THE_END', Foundation.end.skyLow),
    );
    expect(design.habitats, Foundation.end.habitats);
    expect((design.rivers, design.caves, design.coast), (false, false, false));
    design.preset(Foundation.standard);
    expect(design.fingerprint, before);
  });

  test('an End biome in another world stands on the ground', () {
    final Pack host = (Creation(Foundation.blank)
          ..key = 'host'
          ..name = 'Host')
        .build();
    final Json biome = host.insertBiome('regions/starter.json', 'pale', Foundation.end).read('biomes/pale.json');
    expect(biome, isNot(contains('terrain3D')));
    expect(biome, isNot(contains('ores')));
    expect((biome['generators'] as List<dynamic>).single['max'], Foundation.end.high);
  });

  test('a biome added to islands takes their shape', () {
    final Pack world = start().build();
    for (final (String region, String land) in const <(String, String)>[
      ('regions/starter.json', 'biomes/starter.json'),
      ('regions/wild/helix.json', 'biomes/end/helix.json'),
    ]) {
      final Pack pack = world.insertBiome(region, 'dune', Foundation.desert);
      final Json biome = pack.read('biomes/dune.json'), shaped = pack.read(land);
      expect(biome['terrain3D'], shaped['terrain3D']);
      expect(biome['generators'], shaped['generators']);
      expect((biome['ores'] as List<dynamic>).single['palette'], Creation.palette('air'));
      expect(pack.read(region)['landBiomes'], contains('dune'));
      expect(pack.files, isNot(contains('generators/terrain/dune.json')));
      expect(inspector.index(pack).exportErrors, isEmpty);
    }
  });

  test('the End has its own components and landmarks', () {
    final Pack parts = catalog.components('end');
    expect(parts.files.keys.where((String path) => path.startsWith('regions/')), hasLength(14));
    expect(catalog.types('end'), containsAll(<String>['regions', 'biomes', 'expressions', 'objects', 'structures']));
    expect(catalog.types('end'), isNot(contains('caves')));
    expect(catalog.landmarks.values.where((Landmark mark) => mark.source == 'end'), hasLength(4));
  });
}
