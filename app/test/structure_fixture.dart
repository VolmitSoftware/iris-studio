import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/nbt.dart';

import 'mod_fixture.dart';

typedef Cell = (int x, int y, int z);

/// A jigsaw block for [templateOf].
class Joint {
  final String orientation, name, target, pool, becomes;
  final String? joint;
  final int selection, placement;
  const Joint(
    this.orientation, {
    this.name = 'minecraft:empty',
    this.target = 'minecraft:empty',
    this.pool = 'minecraft:empty',
    this.becomes = 'minecraft:air',
    this.joint,
    this.selection = 0,
    this.placement = 0,
  });
}

/// A block with a block entity for [templateOf].
class Tile {
  final String block;
  final Map<String, Nbt> fields;
  const Tile(this.block, this.fields);
}

Nbt _numbers(List<int> numbers) => Nbt.list(<Nbt>[for (final int number in numbers) Nbt.int32(number)]);

Nbt _state(String block) {
  final List<String> parts = block.replaceAll(']', '').split('[');
  return Nbt.compound(<String, Nbt>{
    'Name': Nbt.text(parts.first),
    if (parts.length > 1)
      'Properties': Nbt.compound(<String, Nbt>{
        for (final String pair in parts.last.split(',')) pair.split('=').first: Nbt.text(pair.split('=').last),
      }),
  });
}

/// An entity for [templateOf] that stands in the middle of its cell, [above] its lower side.
class Being {
  final String type;
  final Cell at;
  final double above;

  /// Whether it has the fields that the game writes for everything that is alive.
  final bool alive;
  final Map<String, Nbt> fields;
  const Being(this.type, {this.at = (0, 0, 0), this.above = 0, this.alive = true, this.fields = const <String, Nbt>{}});

  Nbt get saved => Nbt.compound(<String, Nbt>{
    'pos': Nbt.list(<Nbt>[Nbt.double64(at.$1 + .5), Nbt.double64(at.$2 + above), Nbt.double64(at.$3 + .5)]),
    'blockPos': _numbers(<int>[at.$1, at.$2, at.$3]),
    'nbt': Nbt.compound(<String, Nbt>{
      'id': Nbt.text(type),
      if (alive) ...const <String, Nbt>{'PersistenceRequired': Nbt.byte(0), 'CanPickUpLoot': Nbt.byte(0), 'LeftHanded': Nbt.byte(0)},
      ...fields,
    }),
  });
}

/// A structure file of the game. [blocks] are names of blocks, a [Joint] or a [Tile].
Uint8List templateOf(int width, int height, int depth, Map<Cell, Object> blocks, {
  List<Being> entities = const <Being>[],
  List<Map<String, String>> materials = const <Map<String, String>>[],
}) {
  final List<String> palette = <String>[];
  int state(String block) {
    if (!palette.contains(block)) palette.add(block);
    return palette.indexOf(block);
  }

  final Nbt cells = Nbt.list(<Nbt>[
    for (final MapEntry<Cell, Object> cell in blocks.entries)
      Nbt.compound(<String, Nbt>{
        'pos': _numbers(<int>[cell.key.$1, cell.key.$2, cell.key.$3]),
        ...switch (cell.value) {
          final Joint joint => <String, Nbt>{
            'state': Nbt.int32(state('minecraft:jigsaw[orientation=${joint.orientation}]')),
            'nbt': Nbt.compound(<String, Nbt>{
              'id': const Nbt.text('minecraft:jigsaw'),
              'name': Nbt.text(joint.name),
              'target': Nbt.text(joint.target),
              'pool': Nbt.text(joint.pool),
              'final_state': Nbt.text(joint.becomes),
              if (joint.joint case final String joint) 'joint': Nbt.text(joint),
              if (joint.selection != 0) 'selection_priority': Nbt.int32(joint.selection),
              if (joint.placement != 0) 'placement_priority': Nbt.int32(joint.placement),
            }),
          },
          final Tile tile => <String, Nbt>{'state': Nbt.int32(state(tile.block)), 'nbt': Nbt.compound(tile.fields)},
          final Object block => <String, Nbt>{'state': Nbt.int32(state('$block'))},
        },
      }),
  ]);
  final Nbt plain = Nbt.list(<Nbt>[for (final String block in palette) _state(block)]);
  return (NbtWriter()..add('', Nbt.compound(<String, Nbt>{
    'DataVersion': const Nbt.int32(4000),
    'size': _numbers(<int>[width, height, depth]),
    if (materials.isEmpty)
      'palette': plain
    else
      'palettes': Nbt.list(<Nbt>[
        plain,
        for (final Map<String, String> material in materials) Nbt.list(<Nbt>[for (final String block in palette) _state(material[block] ?? block)]),
      ]),
    'entities': Nbt.list(<Nbt>[
      for (final Being being in entities) being.saved,
    ]),
    'blocks': cells,
  }))).take();
}

/// A box of [block] with nothing inside, from corner to corner.
Map<Cell, Object> shell(int width, int height, int depth, String block) => <Cell, Object>{
  for (int x = 0; x < width; x++)
    for (int y = 0; y < height; y++)
      for (int z = 0; z < depth; z++)
        (x, y, z): x == 0 || y == 0 || z == 0 || x == width - 1 || y == height - 1 || z == depth - 1 ? block : 'minecraft:air',
};

Json elementJson(String location, {
  int weight = 1,
  String type = 'minecraft:single_pool_element',
  Object processors = 'minecraft:empty',
  String projection = 'rigid',
  Json more = const <String, dynamic>{},
}) => <String, dynamic>{
  'weight': weight,
  'element': <String, dynamic>{'element_type': type, 'location': location, 'processors': processors, 'projection': projection, ...more},
};

/// What an element needs around it: [corners] of its lowest corners in a cave.
Json caveJson(Object corners, {double most = 0}) => <String, dynamic>{
  'corner_constraint': <Json>[
    <String, dynamic>{
      'density_function': 'minecraft:overworld/final_density',
      'acceptable_density': <String, dynamic>{'min_inclusive': -64, 'max_inclusive': most},
      'corners': 'bottom',
      'required_corners': corners,
    },
  ],
};

Json emptyJson({int weight = 1}) => <String, dynamic>{
  'weight': weight,
  'element': const <String, dynamic>{'element_type': 'minecraft:empty_pool_element'},
};

Json poolJson(List<Json> elements, {String fallback = 'minecraft:empty'}) => <String, dynamic>{'fallback': fallback, 'elements': elements};

Json jigsawJson(String startPool, {
  int size = 7,
  Object reach = 80,
  Object? height = const <String, dynamic>{'absolute': 0},
  String? heightmap = 'WORLD_SURFACE_WG',
  Object biomes = const <String>['test:meadow'],
  Json more = const <String, dynamic>{},
}) => <String, dynamic>{
  'type': 'minecraft:jigsaw',
  'biomes': biomes,
  'step': 'surface_structures',
  'spawn_overrides': const <String, dynamic>{},
  'start_pool': startPool,
  'size': size,
  'start_height': height,
  'project_start_to_heightmap': ?heightmap,
  'max_distance_from_center': reach,
  'use_expansion_hack': false,
  ...more,
};

Json setJson(Map<String, int> structures, {int spacing = 24, int separation = 8, int salt = 7, Json more = const <String, dynamic>{}}) => <String, dynamic>{
  'structures': <Json>[
    for (final MapEntry<String, int> each in structures.entries) <String, dynamic>{'structure': each.key, 'weight': each.value},
  ],
  'placement': <String, dynamic>{'type': 'minecraft:random_spread', 'spacing': spacing, 'separation': separation, 'salt': salt, ...more},
};

/// A datapack whose files under `data/test/` are [files]: templates by `structure/<name>` and JSON by its path without ending.
Future<ModJar> structureJar(Map<String, Object> files) => readModJar(jarOf(<String, Object>{
  'pack.mcmeta': const <String, dynamic>{'pack': <String, dynamic>{'pack_format': 107, 'description': 'Test'}},
  for (final MapEntry<String, Object> file in files.entries)
    '${file.key.startsWith('data/') ? '' : 'data/test/'}${file.key}${file.value is Uint8List ? '.nbt' : '.json'}': file.value,
}));
