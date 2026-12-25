/// The templates of a mod that its structures are made of, with everything the game reads from them.
library;

import 'dart:typed_data';

import 'block_file.dart' show fullBlock;
import 'block_upgrade.dart';
import 'mod_json.dart';
import 'nbt.dart';
import 'nbt_file.dart';
import 'object_build.dart';
import 'structure_replay.dart' show GridPoint, StructureBox;
import 'tile_upgrade.dart';

/// A block with its place in the palettes, and what its block entity says.
typedef TemplateBlock = ({int x, int y, int z, int state, Map<String, Nbt>? tile});

/// An entity [above] the lower side of the cell [at], with the data version of its file.
typedef TemplateEntity = ({String type, GridPoint at, double above, Map<String, Nbt> fields, int version});

const Map<String, GridPoint> _ways = <String, GridPoint>{
  'north': (x: 0, y: 0, z: -1),
  'east': (x: 1, y: 0, z: 0),
  'south': (x: 0, y: 0, z: 1),
  'west': (x: -1, y: 0, z: 0),
  'up': (x: 0, y: 1, z: 0),
  'down': (x: 0, y: -1, z: 0),
};

const String noPool = 'minecraft:empty';

/// A block where templates join.
class TemplateJigsaw {
  final GridPoint at, front, top;
  final String name, target, pool;
  final bool rollable;

  /// The higher one is tried first, and what it joins goes on first.
  final int selection, placement;
  const TemplateJigsaw({
    required this.at,
    required this.front,
    required this.top,
    this.name = noPool,
    this.target = noPool,
    this.pool = noPool,
    this.rollable = false,
    this.selection = 0,
    this.placement = 0,
  });

  factory TemplateJigsaw.read(GridPoint at, String state, Map<String, Nbt> fields) {
    final String orientation = RegExp(r'orientation=(\w+)').firstMatch(state)?[1] ?? 'north_up';
    final List<String> words = orientation.split('_');
    final GridPoint front = _ways[words.first] ?? _ways['north']!, top = _ways[words.last] ?? _ways['up']!;
    String id(String field) => switch (fields[field]?.value) { final String id when id.isNotEmpty => fullId(id), _ => noPool };
    int whole(String field) => switch (fields[field]?.value) { final int number => number, _ => 0 };
    return TemplateJigsaw(
      at: at,
      front: front,
      top: top,
      name: id('name'),
      target: id('target'),
      pool: id('pool'),
      rollable: switch (fields['joint']?.value) { 'rollable' => true, 'aligned' => false, _ => front.y != 0 },
      selection: whole('selection_priority'),
      placement: whole('placement_priority'),
    );
  }
}

class StructureTemplate {
  final int width, height, depth;

  /// Block states. A template can come in several materials, which use the same places.
  final List<List<String>> palettes;

  /// Jigsaws are in here as the blocks that take their place.
  final List<TemplateBlock> blocks;
  final List<TemplateJigsaw> jigsaws;

  final List<TemplateEntity> entities;
  const StructureTemplate(this.width, this.height, this.depth, this.palettes, this.blocks, this.jigsaws, this.entities);

  /// Its box with its lowest corner at the origin.
  StructureBox get box => StructureBox((x: 0, y: 0, z: 0), (x: width - 1, y: height - 1, z: depth - 1));

  /// Null for a file that is damaged or has no blocks to place.
  static StructureTemplate? read(Uint8List file) {
    try {
      return _read(readNbt(file).$2);
    } on FormatException {
      return null;
    }
  }

  static StructureTemplate? _read(Map<String, Nbt> root) {
    final List<int> size = placeOf(root['size']);
    if (size.any((int side) => side < 1 || side > 512)) return null;
    final int version = switch (root['DataVersion']?.value) { final int version => version, _ => 0 };
    final List<List<Nbt>> written = <List<Nbt>>[
      if (root['palettes'] case final Nbt several) for (final Nbt palette in tagsOf(several)) tagsOf(palette) else tagsOf(root['palette']),
    ];
    final List<List<String>> palettes = <List<String>>[
      for (final List<Nbt> palette in written) <String>[for (final Nbt state in palette) currentBlock(blockOf(fieldsOf(state)), version)],
    ];
    if (palettes.isEmpty || palettes.any((List<String> palette) => palette.length != palettes.first.length)) return null;
    final List<String> names = List<String>.of(palettes.first);
    final Map<String, int> finals = <String, int>{};
    final List<TemplateBlock> blocks = <TemplateBlock>[];
    final List<TemplateJigsaw> jigsaws = <TemplateJigsaw>[];
    for (final Nbt entry in tagsOf(root['blocks'])) {
      final Map<String, Nbt> block = fieldsOf(entry);
      final <int>[int x, int y, int z] = placeOf(block['pos']);
      int state = switch (block['state']?.value) { final int state when state >= 0 && state < names.length => state, _ => throw const FormatException() };
      Map<String, Nbt>? tile = block['nbt'] == null ? null : fieldsOf(block['nbt']!);
      final String kind = names[state].split('[').first;
      if (kind == 'minecraft:structure_block' || kind == 'minecraft:structure_void') continue;
      if (kind == 'minecraft:jigsaw') {
        jigsaws.add(TemplateJigsaw.read((x: x, y: y, z: z), names[state], tile ?? const <String, Nbt>{}));
        final String becomes = switch (tile?['final_state']?.value) {
          final String state when state.isNotEmpty => currentBlock(fullBlock(state), version),
          _ => 'minecraft:air',
        };
        if (becomes == 'minecraft:structure_void') continue;
        state = finals.putIfAbsent(becomes, () => names.length + finals.length);
        tile = null;
      }
      if (tile != null) tile = currentTile(tile, version);
      blocks.add((x: x, y: y, z: z, state: state, tile: tile));
    }
    return StructureTemplate(size[0], size[1], size[2], <List<String>>[
      for (final List<String> palette in palettes) <String>[...palette, ...finals.keys],
    ], blocks, jigsaws, <TemplateEntity>[
      for (final Nbt entity in tagsOf(root['entities'])) ?_entity(fieldsOf(entity), version),
    ]);
  }

  static TemplateEntity? _entity(Map<String, Nbt> saved, int version) {
    final Map<String, Nbt> fields = saved['nbt'] == null ? const <String, Nbt>{} : fieldsOf(saved['nbt']!);
    final Object? id = fields['id']?.value;
    if (id is! String || saved['blockPos'] == null) return null;
    final <int>[int x, int y, int z] = placeOf(saved['blockPos']);
    final double height = switch (tagsOf(saved['pos'])) { <Nbt>[_, Nbt(value: final double y), _] => y, _ => y.toDouble() };
    return (type: fullId(id), at: (x: x, y: y, z: z), above: height - y, fields: fields, version: version);
  }
}
