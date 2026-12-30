import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/components.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/templates.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/samples.dart';
import 'package:test/test.dart';

import 'site_room.dart';
import 'smooth_iris.dart';

void main() {
  final PackNoise noise = smoothNoise();
  final catalog = LandscapeCatalog(
    repositoryBundle('..', 'landscapes'),
  );
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  Creation start(Foundation kind) => Creation(kind, catalog: catalog)
    ..key = 'example'
    ..name = 'Example';
  test('both packs build Crooked houses from rooms and keep Domed towers upright', () {
    final files = repositoryBundle('..', 'landscapes');
    for (final world in ['overworld', 'underworld']) {
      Json read(String path) => jsonDecode(utf8.decode(files['$world/$path.json']!)) as Json;
      for (final name in [
        'balcony-house', 'bay-house', 'big-house', 'clock-tower', 'coffin-shop', 'crooked-cottage',
        'crooked-gate', 'crooked-inn', 'crooked-keep', 'crooked-tower', 'crooked-wall-tower',
        'gable-house', 'haunted-house', 'mansard-house', 'tall-house',
      ]) {
        final recipe = Recipe(read('procedural/buildings/crooked/$name'));
        expect(recipe.hasHouseControls, isTrue, reason: '$world/$name');
        for (final part in recipe.nodes.where((p) => p.kind == 'building')) {
          for (final path in part.shape['rooms'] as List) {
            final furniture = read(path as String)['furniture'] as List;
            expect(furniture.any((f) => f['when']?['param'] == 'layout' && f['count']?['param'] == 'decor'), isTrue);
          }
        }
      }
      final prefix = '$world/procedural/buildings/domed/';
      int towers = 0;
      for (final key in files.keys.where((file) => file.startsWith(prefix))) {
        final recipe = Recipe(jsonDecode(utf8.decode(files[key]!)) as Json);
        for (final param in recipe.params.where((p) => ['bow', 'roof_bend'].contains(p['name']))) {
          expect(param['value'], 0, reason: key);
          towers++;
        }
      }
      expect(towers, greaterThanOrEqualTo(24));
    }
  });
  test('generated samples match each default pack and stay out of exports', () {
    for (final kind in Foundation.values) {
      final samples = TerrainSamples(repositoryBundle('..', 'samples/${kind.name}'));
      final project =
          (start(kind)
                ..key = kind.name
                ..name = kind.title)
              .build();
      expect(
        samples.version,
        TerrainSamples.fingerprint(project),
        reason: kind.title,
      );
      expect(project.files.keys.where((s) => s.endsWith('.bin')), isEmpty);
      final seen = <(int, int)>{};
      final count = samples.count;
      expect(count, kind.habitats.isEmpty ? 2 : 9);
      for (var i = 0; i < count; i++) {
        final chunk = samples.chunk(i);
        expect(seen.add((chunk.x, chunk.z)), isTrue);
        final Creation draft = start(kind);
        expect((chunk.minY, chunk.height), (draft.floor, draft.ceiling - draft.floor));
        expect(chunk.block(0, chunk.surface(0, null)), isNotEmpty);
      }
    }
  });
  test('fresh projects and components open without warnings', () {
    final Map<String, Pack> packs = <String, Pack>{
      for (final Foundation kind in Foundation.values) kind.title: start(kind).build(),
      for (final String source in <String>['overworld', 'underworld', 'end']) source: catalog.components(source),
    };
    for (final MapEntry<String, Pack> entry in packs.entries) {
      final ResourceIndex index = inspector.index(entry.value);
      expect(index.warnings, isEmpty, reason: entry.key);
      expect(index.unrecognized, isEmpty, reason: entry.key);
    }
  });
  test('only the land of a region can lack vegetation', () {
    final Pack pack = start(Foundation.blank).build();
    final Pack sea = pack.edit(<String, Uint8List?>{
      'biomes/sea.json': utf8.encode(jsonEncode(<String, dynamic>{'name': 'Sea'})),
      'regions/starter.json': utf8.encode(
        jsonEncode(<String, dynamic>{
          ...pack.read('regions/starter.json'),
          'seaBiomes': <String>['sea'],
        }),
      ),
    });
    final ResourceIndex index = inspector.index(sea);
    expect(index.designNotes, <String>{'biomes/starter.json has no vegetation'});
    expect(index.warnings, isEmpty);
  });
  test(
    'all curated landscapes ship with complete editable resource graphs',
    () {
      final seen = <String>{};
      for (final kind in Foundation.values) {
        final d = start(kind);
        seen.addAll(d.habitats);
        final source = Pack.unzip(d.build().zip());
        final index = inspector.index(source);
        expect(index.exportErrors, isEmpty, reason: kind.title);
        expect(
          index.reachable,
          containsAll(source.files.keys),
          reason: kind.title,
        );
        if (d.habitats.isEmpty) {
          expect(source.files, hasLength(4));
        } else {
          expect(
            index.targets('biomes').length,
            greaterThanOrEqualTo(kind == Foundation.end ? 6 : 10),
            reason: kind.title,
          );
          expect(index.targets('generators').length, greaterThan(kind == Foundation.end ? 0 : 2));
          expect(index.targets('objects'), isNotEmpty, reason: kind.title);
          if (d.caves) expect(index.targets('caves').length, greaterThan(1));
        }
      }
      final Set<String> others = catalog.regions.keys.toSet().difference(seen);
      final Set<String> islands = <String>{for (final String id in others) if (catalog.regions[id]!.source == 'end') id};
      expect(others.difference(islands), {'fallen'});
      for (final (Foundation kind, Set<String> rest) in <(Foundation, Set<String>)>[(Foundation.standard, {'fallen'}), (Foundation.end, islands)]) {
        final Pack extended = Pack.unzip((start(kind)..habitats.addAll(rest)).build().zip());
        final ResourceIndex index = inspector.index(extended);
        expect(index.exportErrors, isEmpty);
        expect(index.reachable, containsAll(extended.files.keys));
      }
    },
  );
  test(
    'selecting a subset omits unused definitions and preserves shared links',
    () {
      final d = start(Foundation.standard)
        ..caves = false
        ..trees = false
        ..regionalStructures = false
        ..decorateHabitats = false;
      d.habitats
        ..clear()
        ..add('orchards');
      d.assignments['wild/orchards'] = {'temperate/meadows'};
      final p = d.build();
      final index = inspector.index(p);
      expect(index.exportErrors, isEmpty);
      expect(p.read('regions/wild/orchards.json')['landBiomes'], [
        'temperate/meadows',
      ]);
      expect(
        p.files,
        isNot(contains('biomes/temperate/golden-poplar-grove.json')),
      );
      expect(index.targets('caves'), isEmpty);
      expect(index.targets('objects'), isEmpty);
      d.preset(Foundation.underworld);
      expect(d.habitats, contains('souls'));
      expect(d.assignments, isEmpty);
      d.preset(Foundation.blank);
      expect(d.habitats, isEmpty);
    },
  );

  test('all regional biomes have a preview and searchable names', () async {
    for (final r in catalog.regions.values) {
      final pack = catalog.components(r.source, only: r);
      expect(r.matches((r.caves.firstOrNull ?? r.name).toUpperCase()), isTrue);
      for (final key in r.keys) {
        final model = await biomeSketch(pack, pack.read('biomes/$key.json'), 310, noise, (Set<String> _) async => pack.files);
        expect(model.voxels, isNotEmpty, reason: key);
      }
    }
  });
  test(
    'landmarks follow cave assignments and only bring selected dependencies',
    () {
      final d = start(Foundation.underworld);
      final p = Pack.unzip(d.build().zip());
      final dim = p.read(p.dimension);
      final rooms = dim['subterrainFeatures'] as List;
      expect(rooms, hasLength(5));
      expect(
        rooms.singleWhere((f) => f['id'] == 'last-oasis')['allowedRegions'],
        ['wild/embers'],
      );
      expect(p.files, contains('biomes/carving/sand-hollows-child.json'));
      expect(p.files, contains('spawners/nether/lava.json'));
      expect(p.files, contains('entities/nether/strider.json'));
      expect(dim['loot']['tables'], ['global-clutter']);
      expect(p.files, contains('loot/global-clutter.json'));
      final initial = d.fingerprint;
      d.excludedRooms.add('last-oasis');
      expect(d.fingerprint, isNot(initial));
      d.regionalSpawns = false;
      d.regionalLoot = false;
      final guarded = inspector.index(d.build());
      expect(guarded.exportErrors, isEmpty);
      expect(guarded.targets('entities'), isNotEmpty, reason: 'building guards');
      d.regionalStructures = false;
      final light = d.build();
      expect(
        light.files,
        isNot(contains('biomes/carving/sand-hollows-child.json')),
      );
      expect(light.read(light.dimension), isNot(contains('loot')));
      final index = inspector.index(light);
      expect(index.exportErrors, isEmpty);
      for (final kind in ['entities', 'spawners']) {
        expect(index.targets(kind), isEmpty);
      }
      // Chests that belong to a camp or a tomb of a biome keep what they hold.
      for (final String path in light.files.keys.where((String path) => path.startsWith('biomes/') || path.startsWith('regions/'))) {
        expect(light.read(path), isNot(contains('loot')), reason: path);
      }
      expect(index.reachable, containsAll(light.files.keys));
      d.caves = false;
      expect(
        d.build().read(light.dimension),
        isNot(contains('subterrainFeatures')),
      );
    },
  );

  test('biome creatures leave out the residents of buildings', () {
    final Pack pack = start(Foundation.underworld).build();
    final Set<String> creatures = biomeCreatures(pack);
    expect(creatures, contains('entities/nether/strider.json'));
    expect(creatures.where((String path) => path.startsWith('entities/buildings/')), isEmpty);
    expect(pack.files.keys, containsAll(creatures));
  });

  test('deposit groups and absolute room bands adapt to custom dimensions', () {
    final d = start(Foundation.standard)
      ..floor = -128
      ..ceiling = 256;
    final p = d.build();
    final dim = p.read(p.dimension);
    expect(dim['deposits'], hasLength(19));
    expect(d.mineralBands['minecraft:diamond_ore']!.first['minHeight'], -80);
    for (final r in d.regionalRooms) {
      expect(r['worldYRange']['min'], greaterThan(d.floor));
      expect(r['worldYRange']['max'], lessThan(d.sea));
      expect(r['allowedRegions'], isNotEmpty);
    }
    d.excludedMinerals = <String>{'minecraft:diamond_ore'};
    final filtered = d.build().read(p.dimension)['deposits'] as List;
    expect(filtered, hasLength(15));
    expect(
      filtered.any((b) => b['palette'][0]['block'] == 'minecraft:diamond_ore'),
      isFalse,
    );
    d.floor = 48;
    expect(d.regionalRooms, isEmpty);
    d.excludedMinerals = d.mineralBands.keys.toSet();
    final shallow = d.build();
    expect(shallow.read(shallow.dimension), isNot(contains('deposits')));
    expect(inspector.index(shallow).exportErrors, isEmpty);
    d.habitats.clear();
    expect(d.build().files, isNot(contains('loot/global-clutter.json')));
  });

  test('regions bring the generated structures of their climate', () {
    final Creation d = start(Foundation.standard);
    final Pack pack = Pack.unzip(d.build().zip());
    final ResourceIndex index = inspector.index(pack);
    expect(index.exportErrors, isEmpty);
    final List<Json> placed = List<Json>.from(pack.read('regions/wild/orchards.json')['structures']);
    expect(placed.map((Json row) => row['placementId']), containsAll(<String>['generated-hamlets', 'generated-castles']));
    for (final String key in placed.expand((Json row) => List<String>.from(row['structures']))) {
      expect(pack.read('structures/$key.json')['layout'], isA<Json>(), reason: key);
    }
    expect(pack.files.keys.any((String path) => path.startsWith('procedural/buildings/')), isTrue);
    final Object initial = d.fingerprint;
    d.regionalStructures = false;
    expect(d.fingerprint, isNot(initial));
    final Pack bare = d.build();
    final ResourceIndex rest = inspector.index(bare);
    expect(rest.targets('structures'), isEmpty);
    expect(rest.reachable, containsAll(bare.files.keys));
    expect(catalog.regions['orchards']!.structures, isNotEmpty);
    expect(catalog.regions['souls']!.structures, isNotEmpty);
  });

  test('foundations start with the water that suits them', () {
    Json water(Foundation kind) {
      final Pack pack = start(kind).build();
      return pack.read(pack.dimension)['hydrology']['underground'];
    }

    expect(water(Foundation.standard)['grottos']['enabled'], isTrue);
    expect(water(Foundation.islands)['grottos']['enabled'], isTrue);
    final Creation d = start(Foundation.islands);
    d.preset(Foundation.blank);
    expect(d.waterStyles, isEmpty);
    d.waterStyles.add('Oases');
    d.preset(Foundation.standard);
    expect(d.waterStyles, <String>{'Oases'});
  });

  test('editable landmarks include only the selected builds', () {
    final d = start(Foundation.blank);
    final initial = d.fingerprint;
    d.landmarks.addAll(['wild/watchtowers', 'wild/soul-crystals']);
    d.spacing = 19;
    expect(d.fingerprint, isNot(initial));
    final pack = Pack.unzip(d.build().zip());
    final index = inspector.index(pack);
    expect(index.exportErrors, isEmpty);
    expect(index.reachable, containsAll(pack.files.keys));
    final placement = pack.read(pack.dimension)['structures'].single;
    expect(placement['structures'], d.landmarks.toList());
    expect(placement['spacing'], 19);
    expect(index.targets('objects'), hasLength(5));
    expect(index.targets('structures'), hasLength(2));
    d.landmarks.clear();
    expect(d.build().files, hasLength(4));
    d.landmarks.add('wild/unknown');
    expect(d.build, throwsFormatException);
  });

  test('landmarks fit their sites and coexist with every starter', () {
    final draft = start(Foundation.underworld);
    draft.landmarks.addAll(catalog.landmarks.keys);
    draft.template = 'Crypt';
    draft.model = catalog.landmarks.values.first.variants.first;
    draft.asStructure = true;
    final pack = draft.build();
    final index = inspector.index(pack);
    expect(index.exportErrors, isEmpty);
    expect(index.reachable, containsAll(pack.files.keys));
    expect(pack.read(pack.dimension)['structures'], hasLength(3));
    expect(catalog.landmarks, hasLength(21));
    for (final item in catalog.landmarks.values) {
      final Json structure = pack.read('structures/${item.id}.json');
      final Json site = structure['layout']['site'] as Json;
      expect(structure['layout'], hasLength(1));
      expect(site, hasLength(1));
      expect(
        <Uint8List?>[
          for (final Json entry in (site['center'] as List<dynamic>).cast<Json>())
            pack.files['objects/${(entry['place'] as List<dynamic>).single}.iob'],
        ],
        item.variants,
      );
      for (final Json entry in (site['center'] as List<dynamic>).cast<Json>()) {
        expect((entry['weight'] ?? IrisLayoutPiece.weight, entry['sink']), (1, 1), reason: item.name);
      }
      for (final bytes in item.variants) {
        final model = FixedObject.read(bytes);
        expect(roomIn(structure), greaterThanOrEqualTo(math.max(model.width, model.depth) / 2), reason: item.name);
        final (w, h, d) = (model.width, model.height, model.depth);
        bool inside(int x, int size) =>
            x >= -(size ~/ 2) && x < size - size ~/ 2;
        expect(
          model.model.voxels.every(
            (v) => inside(v.x, w) && inside(v.y, h) && inside(v.z, d),
          ),
          isTrue,
          reason: item.name,
        );
      }
    }
  });

  test('rejects mixed editions and empty land pools', () {
    final d = start(Foundation.tropical);
    d.habitats.add('souls');
    expect(d.build, throwsFormatException);
    d.restoreHabitats();
    d.assignments['wild/caldera'] = {};
    expect(d.build, throwsFormatException);
    d.restoreHabitats();
    final p = d.build();
    final water = p.read(p.dimension)['hydrology'];
    expect(
      [for (final f in water['fluids']) f['name']],
      ['water', 'lava', 'crust'],
    );
    expect(
      p.read('biomes/tropical/volcanoes.json')['hydrologyPolicy']['fluid'],
      'lava',
    );
  });

  test(
    'components copy into other editions without clobbering names or links',
    () {
      final library = inspector.index(catalog.components('underworld'));
      final startPack = start(Foundation.frozen).build();
      final template = StudioTemplate.capture(
        library,
        'regions/wild/souls.json',
        'Soul glass barrens',
        inspector.schemas,
      );
      final pack = template
          .instantiate(startPack, 'polar', {})
          .attach(startPack.dimension, 'regions/polar.json');
      expect(
        pack.read('regions/polar.json')['landBiomes'],
        contains('frozen/ice-spikes-2'),
      );
      expect(
        pack.read('biomes/frozen/ice-spikes-2.json')['name'],
        'Underworld Ice Spikes',
      );
      for (final f in startPack.files.keys.where(
        (f) => f != startPack.dimension,
      )) {
        expect(pack.files[f], same(startPack.files[f]), reason: f);
      }
      final graph = inspector.index(pack);
      expect(graph.exportErrors, isEmpty);
      expect(graph.reachable, containsAll(pack.files.keys));
      for (final role in BiomeRole.values) {
        final placed = pack.attach(
          'regions/starter.json',
          'biomes/frozen/ice-spikes-2.json',
          role: role,
        );
        expect(
          placed.read('regions/starter.json')[role.field],
          contains('frozen/ice-spikes-2'),
        );
      }
    },
  );
}
