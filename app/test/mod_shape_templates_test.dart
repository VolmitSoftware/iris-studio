import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_shape_blocks.dart';
import 'package:iris_studio/mod_shape_features.dart';
import 'package:iris_studio/mod_shape_random.dart';
import 'package:iris_studio/mod_shape_rules.dart';
import 'package:iris_studio/mod_shape_run.dart';
import 'package:iris_studio/mod_shape_scene.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:iris_studio/nbt.dart';
import 'package:test/test.dart';

import 'mod_fixture.dart';
import 'mod_shape_fixture.dart';

Future<ShapeWorld> build(Json feature, Map<String, Object> files, {ShapeScene? scene, String seed = 'a'}) async {
  final ModJar jar = await readModJar(jarOf(<String, Object>{'fabric.mod.json': <String, dynamic>{'id': 'test', 'version': '1', 'schemaVersion': 1}, ...files}));
  final ShapeWorld world = ShapeWorld(scene ?? groundScene('minecraft:grass_block'));
  final ShapeRun run = ShapeRun(
    world, ShapeBlocks(ModLand.none, jar), ShapeRandom(seed), const HeightLimits(-64, 384, 63), <String>{}, <Json, ShapeNoise>{}, shapeFeatures,
  );
  run.feature(feature, 0, 0, 0);
  return world;
}

Map<Spot, String> cellsOf(ShapeWorld world) => <Spot, String>{for (final (int x, int y, int z, String state) in world.cells) (x, y, z): state};

final Uint8List row = templateFile(3, 1, 1, <String>['test:log[axis=x]', 'minecraft:chest[facing=north]'], <(int, int, int, int, Map<String, Nbt>?)>[
  (0, 0, 0, 0, null), (1, 0, 0, 0, null), (2, 0, 0, 1, <String, Nbt>{'LootTable': const Nbt.text('test:loot')}),
]);

Json template(String id, {List<String>? rotations, Object? processors}) => <String, dynamic>{
  'type': 'minecraft:template',
  'templates': <Json>[
    <String, dynamic>{'data': <String, dynamic>{'id': id, 'rotations': ?rotations}, 'weight': 1},
  ],
  'processors': ?processors,
};

void main() {
  test('A template stands with its middle at the feature and keeps what a chest holds', () async {
    final ShapeWorld world = await build(template('test:row', rotations: <String>['none']), <String, Object>{'data/test/structure/row.nbt': row});
    expect(cellsOf(world), <Spot, String>{(-1, 0, 0): 'test:log[axis=x]', (0, 0, 0): 'test:log[axis=x]', (1, 0, 0): 'minecraft:chest[facing=north]'});
    expect(world.tile(1, 0, 0)!['LootTable']!.value, 'test:loot');
  });

  test('A template turns with its blocks', () async {
    final ShapeWorld world = await build(template('test:row', rotations: <String>['clockwise_90']), <String, Object>{'data/test/structures/row.nbt': row});
    expect(cellsOf(world), <Spot, String>{(0, 0, -1): 'test:log[axis=z]', (0, 0, 0): 'test:log[axis=z]', (0, 0, 1): 'minecraft:chest[facing=east]'});
  });

  test('Air of a template removes the ground, structure voids do not', () async {
    final Uint8List file = templateFile(3, 1, 1, <String>['minecraft:air', 'minecraft:structure_void'], <(int, int, int, int, Map<String, Nbt>?)>[
      (0, 0, 0, 0, null), (1, 0, 0, 1, null), (2, 0, 0, 0, null),
    ]);
    final ShapeWorld world = await build(
      template('test:hole', rotations: <String>['none']), <String, Object>{'data/test/structure/hole.nbt': file}, scene: rockScene('minecraft:stone'),
    );
    expect(cellsOf(world), <Spot, String>{(-1, 0, 0): carved, (1, 0, 0): carved});
  });

  test('Processors of a list and of the feature itself change the blocks', () async {
    final Uint8List file = templateFile(
      10, 10, 10, <String>['minecraft:stone'], <(int, int, int, int, Map<String, Nbt>?)>[for (int i = 0; i < 1000; i++) (i % 10, i ~/ 10 % 10, i ~/ 100, 0, null)],
    );
    final Json rot = <String, dynamic>{
      'processors': <Json>[
        <String, dynamic>{'processor_type': 'minecraft:block_rot', 'integrity': 0.5},
        <String, dynamic>{
          'processor_type': 'minecraft:rule',
          'rules': <Json>[
            <String, dynamic>{
              'input_predicate': <String, dynamic>{'predicate_type': 'minecraft:random_block_match', 'block': 'minecraft:stone', 'probability': 0.5},
              'location_predicate': <String, dynamic>{'predicate_type': 'minecraft:always_true'},
              'output_state': <String, dynamic>{'Name': 'test:moss'},
            },
          ],
        },
      ],
    };
    for (final Object processors in <Object>['test:rot', 'test:list', rot]) {
      final Map<Spot, String> cells = cellsOf(await build(template('test:cube', processors: processors), <String, Object>{
        'data/test/structure/cube.nbt': file, 'data/test/worldgen/processor_list/rot.json': rot, 'data/test/worldgen/processor_list/list.json': rot['processors'] as Object,
      }));
      expect(cells.length, inInclusiveRange(400, 600));
      expect(cells.values.where((String state) => state == 'test:moss').length, inInclusiveRange(180, 320));
    }
  });

  test('A capped processor changes only as many blocks as it may', () async {
    final Uint8List file = templateFile(5, 1, 5, <String>['minecraft:sand'], <(int, int, int, int, Map<String, Nbt>?)>[for (int i = 0; i < 25; i++) (i % 5, 0, i ~/ 5, 0, null)]);
    final ShapeWorld world = await build(
      template('test:floor', processors: <String, dynamic>{
        'processors': <Json>[
          <String, dynamic>{
            'processor_type': 'minecraft:capped', 'limit': 2,
            'delegate': <String, dynamic>{
              'processor_type': 'minecraft:rule',
              'rules': <Json>[
                <String, dynamic>{
                  'input_predicate': <String, dynamic>{'predicate_type': 'minecraft:block_match', 'block': 'minecraft:sand'},
                  'location_predicate': <String, dynamic>{'predicate_type': 'minecraft:always_true'},
                  'output_state': <String, dynamic>{'Name': 'minecraft:suspicious_sand'},
                  'block_entity_modifier': <String, dynamic>{'type': 'minecraft:append_loot', 'loot_table': 'test:dig'},
                },
              ],
            },
          },
        ],
      }),
      <String, Object>{'data/test/structure/floor.nbt': file},
    );
    final Iterable<Spot> found = cellsOf(world).entries.where((MapEntry<Spot, String> cell) => cell.value == 'minecraft:suspicious_sand').map((MapEntry<Spot, String> cell) => cell.key);
    expect(found.length, 2);
    for (final Spot spot in found) {
      expect(world.tile(spot.$1, spot.$2, spot.$3)!['LootTable']!.value, 'test:dig');
    }
  });

  test('A fossil lies deep in the ground', () async {
    final ShapeWorld world = await build(<String, dynamic>{
      'type': 'minecraft:fossil', 'fossil_structures': <String>['test:row'], 'overlay_structures': <String>['test:row'], 'max_empty_corners_allowed': 4,
      'fossil_processors': <String, dynamic>{'processors': <Json>[]}, 'overlay_processors': <String, dynamic>{'processors': <Json>[]},
    }, <String, Object>{'data/test/structure/row.nbt': row});
    final Map<Spot, String> cells = cellsOf(world);
    expect(cells.length, 3);
    expect(cells.keys.every((Spot spot) => spot.$2 <= -15 && spot.$2 >= -24), isTrue);
  });

  test('A template that no file has is named', () async {
    await expectLater(build(template('minecraft:fossil/skull'), const <String, Object>{}), throwsA(isA<Refusal>().having((Refusal refusal) => refusal.reason, 'reason', contains('fossil/skull'))));
  });
}
