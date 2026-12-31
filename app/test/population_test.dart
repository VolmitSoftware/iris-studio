import 'dart:typed_data' show Uint8List;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/population.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

Pack _made(Population plan, Pack pack) => plan.place(
  pack.edit(<String, Uint8List?>{
    for (final MapEntry<String, Json> file in plan.documents.entries) file.key: encodeDocument(file.value),
  }),
);

void main() {
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  final pack =
      (Creation(Foundation.blank)
            ..name = 'Valley'
            ..key = 'valley'
            ..model = encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]))
          .build();
  test(
    'each preset adds a complete graph without losing the host settings',
    () {
      for (final p in PopulationPreset.values) {
        final plan = Population('biomes/starter.json')
          ..key = 'animals/${p.name}'
          ..preset(p)
          ..replaceDrops = true;
        final result = _made(plan, pack);
        final index = inspector.index(result);
        expect(index.errors, isEmpty);
        expect(index.reachable, containsAll(plan.documents.keys));
        expect(
          result.read('biomes/starter.json')['objects'],
          pack.read('biomes/starter.json')['objects'],
        );
      }
    },
  );
  test('initial marker population becomes reachable from a placement', () {
    final plan = Population(pack.dimension)
      ..preset(PopulationPreset.pasture)
      ..key = 'spawn'
      ..marker = true
      ..initial = true;
    final base = _made(plan, pack);
    final spawner = base.read('spawners/spawn.json');
    expect(spawner.containsKey('timeBlock'), isFalse);
    expect(spawner.containsKey('initialSpawns'), isTrue);
    expect(
      inspector.index(base).reachable,
      isNot(contains('markers/spawn.json')),
    );
    final linked = base.tagPlacement('biomes/starter.json', 0, 'spawn', {
      'block': 'minecraft:stone',
    });
    expect(inspector.index(linked).reachable, containsAll(plan.documents.keys));
    expect(linked.files[pack.dimension], same(pack.files[pack.dimension]));
    expect(linked.read('entities/spawn.json').containsKey('loot'), isFalse);
    expect(
      () => base.tagPlacement('biomes/starter.json', 4, 'spawn', {}),
      throwsFormatException,
    );
  });
  test('a group without a place is in the pack and unused', () {
    final Population plan = Population('')
      ..preset(PopulationPreset.cave)
      ..key = 'spiders';
    final Pack result = _made(plan, pack);
    expect(result.files.keys, containsAll(plan.documents.keys));
    expect(inspector.index(result).reachable, isNot(contains('spawners/spiders.json')));
  });
  test('clock wraps at midnight with inclusive Iris endpoints', () {
    expect(
      [
        for (int hour = 0; hour < 24; hour++)
          if (activeHour(20, 5, hour)) hour,
      ],
      [0, 1, 2, 3, 4, 5, 20, 21, 22, 23],
    );
    expect(activeHour(-1, -1, 9), false);
    expect(activeHour(6, 6, 3), true);
    expect(activeHour(6, 18, 19), false);
  });
  test('reports range mistakes before export', () {
    final issues = populationErrors('spawners', {
      'initialSpawns': [
        {'minSpawns': 5, 'maxSpawns': 2},
      ],
      'allowedLightLevels': {'min': 5, 'max': 3},
    });
    expect(issues, hasLength(2));
    expect(
      populationErrors('loot', {
        'minPicked': 3,
        'maxPicked': 1,
        'loot': [
          {'minAmount': 4, 'maxAmount': 3},
        ],
      }),
      hasLength(2),
    );
  });
}
