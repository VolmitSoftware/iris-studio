/// Writes templates of a mod as saved objects, with their processors done.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'block_cut.dart' show BlockTile;
import 'iris_engine.dart' show IrisObjectIO;
import 'materials.dart' show turnedBlock;
import 'mod_structure_creatures.dart';
import 'mod_structure_growth.dart';
import 'mod_structure_pools.dart';
import 'mod_structure_rules.dart';
import 'mod_structure_template.dart';
import 'nbt.dart';
import 'object_file.dart';
import 'preview.dart' show isAir;
import 'structure_replay.dart' show GridMath, GridPoint, StructureBox;
import 'tile_entity.dart';

/// An entity of the pack and the block it stands on, counted from the lowest corner of the object.
typedef MarkedCreature = ({GridPoint at, Json creature});

/// An object to save and where its lowest corner lies among the pieces it is made of.
class BakedObject {
  final ObjectFile object;
  final GridPoint low;
  final List<MarkedCreature> creatures;
  BakedObject(this.object, this.low, [this.creatures = const <MarkedCreature>[]]);

  int get width => object.width;
  int get height => object.height;
  int get depth => object.depth;
  late final Uint8List file = object.write();

  /// The same with its box down to the layer [y].
  BakedObject from(int y) {
    final int more = low.y - y;
    if (more <= 0) return this;
    final int shift = object.height ~/ 2 + more - (object.height + more) ~/ 2;
    final Int16List cells = Int16List.fromList(object.cells);
    for (int i = 1; i < cells.length; i += 4) {
      cells[i] += shift;
    }
    return BakedObject(
      ObjectFile(object.width, object.height + more, object.depth, object.palette, cells, <BlockTile>[
        for (final BlockTile tile in object.tiles) (x: tile.x, y: tile.y + shift, z: tile.z, data: tile.data),
      ]),
      (x: low.x, y: y, z: low.z),
      <MarkedCreature>[for (final MarkedCreature each in creatures) (at: (x: each.at.x, y: each.at.y + more, z: each.at.z), creature: each.creature)],
    );
  }
}

/// Blocks by their place, one layer after the other.
class _Cells {
  final StructureBox box;
  final List<Int32List?> _layers;
  final List<String> palette = <String>[];
  final Map<String, int> _numbers = <String, int>{};
  final Map<int, Map<String, Nbt>> tiles = <int, Map<String, Nbt>>{};
  _Cells(this.box) : _layers = List<Int32List?>.filled(box.size.y, null);

  int get _side => box.size.x;
  int _at(int x, int z) => (z - box.min.z) * _side + x - box.min.x;
  int _key(int x, int y, int z) => (y - box.min.y) * _side * box.size.z + _at(x, z);

  void put(int x, int y, int z, String state, Map<String, Nbt>? tile) {
    if (x < box.min.x || x > box.max.x || y < box.min.y || y > box.max.y || z < box.min.z || z > box.max.z) return;
    final Int32List layer = _layers[y - box.min.y] ??= Int32List(_side * box.size.z);
    final int number = _numbers.putIfAbsent(state, () {
      palette.add(state);
      return palette.length;
    });
    layer[_at(x, z)] = number;
    final int key = _key(x, y, z);
    tile == null || tile.isEmpty ? tiles.remove(key) : tiles[key] = tile;
  }

  /// Every block with its place and its number in [palette], from the lowest layer on.
  void each(void Function(int x, int y, int z, int state) visit) {
    for (int y = 0; y < _layers.length; y++) {
      final Int32List? layer = _layers[y];
      if (layer == null) continue;
      for (int i = 0; i < layer.length; i++) {
        if (layer[i] > 0) visit(i % _side + box.min.x, y + box.min.y, i ~/ _side + box.min.z, layer[i] - 1);
      }
    }
  }

  Map<String, Nbt>? tile(int x, int y, int z) => tiles[_key(x, y, z)];

  /// Whether a creature can stand on something here.
  bool solid(int x, int y, int z) {
    if (x < box.min.x || x > box.max.x || y < box.min.y || y > box.max.y || z < box.min.z || z > box.max.z) return false;
    final int number = _layers[y - box.min.y]?[_at(x, z)] ?? 0;
    return number > 0 && !isAir(palette[number - 1]);
  }
}

class StructureBake {
  static const int _longest = 512;
  final StructureFiles files;

  /// Whose processors become edits of the structure instead.
  final Set<TemplateRules> edited;

  /// The kinds of entities that stay out, and what the others have that Iris cannot set.
  final Set<String> lost = <String>{}, unset = <String>{};

  /// Block entities that are too large for an object, by their block.
  final Set<String> oversized = <String>{};
  final Map<Object, TemplateRules> _rules;
  StructureBake(this.files, {this.edited = const <TemplateRules>{}, StructureBake? like}) : _rules = like?._rules ?? <Object, TemplateRules>{};

  TemplateRules rules(ElementPart part) => _rules.putIfAbsent(part.processors ?? noPool, () => TemplateRules.read(part.processors, files.land));

  /// Whether its blocks are not the same each time.
  bool draws(GrownPiece piece) => piece.element.parts.any((ElementPart part) =>
      (part.template?.palettes.length ?? 1) > 1 || !edited.contains(rules(part)) && rules(part).chance);

  /// [pieces] as one object, or null when there is no block in them. [air] says at which heights their air stays.
  /// With [whole] the object is as large as the first one, even without a block, otherwise only as large as its blocks.
  BakedObject? bake(List<GrownPiece> pieces, {required int seed, required bool Function(int y) air, bool whole = false}) {
    if (pieces.isEmpty) return null;
    final List<StructureBox> bodies = <StructureBox>[for (final GrownPiece piece in pieces) piece.body];
    final StructureBox box = whole ? bodies.first : StructureBox.of(<GridPoint>[for (final StructureBox body in bodies) ...<GridPoint>[body.min, body.max]]);
    if (math.max(box.size.x, math.max(box.size.y, box.size.z)) > _longest) return null;
    final StructureBox first = pieces.first.box;
    final GridPoint middle = (x: first.min.x + first.size.x ~/ 2, y: first.min.y, z: first.min.z + first.size.z ~/ 2);
    final _Cells cells = _Cells(box);
    final math.Random random = math.Random(seed);
    final List<(GridPoint, Json, String)> creatures = <(GridPoint, Json, String)>[];
    final List<Map<String, String>> turned = <Map<String, String>>[for (int i = 0; i < 4; i++) <String, String>{}];
    for (final GrownPiece piece in pieces) {
      for (final ElementPart part in piece.element.parts) {
        final StructureTemplate? template = part.template;
        if (template == null) continue;
        final TemplateRules rules = this.rules(part);
        final List<String> palette = template.palettes[template.palettes.length == 1 ? 0 : random.nextInt(template.palettes.length)];
        final GridPoint corner = rules.ground == null ? piece.stands : (x: piece.corner.x, y: rules.ground!, z: piece.corner.z);
        for (final TemplateEntity entity in template.entities) {
          final Json? creature = creatureOf(entity.fields, entity.version, unset);
          final GridPoint at = entity.at.rotate(piece.turn).plus(corner);
          // It stands on a low block in its own cell, or on the one below.
          creature == null ? lost.add(entity.type) : creatures.add(((x: at.x, y: at.y - (entity.above > 0 ? 0 : 1), z: at.z), creature, entity.type));
        }
        // Heights in the rules count from where a piece joined, not from the ground it lies on.
        final GridPoint away = piece.corner.minus(middle);
        List<PlacedBlock> blocks = <PlacedBlock>[
          for (final TemplateBlock block in template.blocks)
            if ((x: block.x, y: block.y, z: block.z).rotate(piece.turn).plus(away) case final GridPoint at)
              (x: at.x, y: at.y, z: at.z, state: palette[block.state], tile: block.tile),
        ];
        if (!edited.contains(rules)) blocks = rules.apply(blocks, random.nextInt(1 << 30));
        final Map<String, String> states = turned[piece.turn];
        for (final PlacedBlock block in blocks) {
          if (!part.clears && isAir(block.state)) continue;
          cells.put(
            block.x - away.x + corner.x,
            block.y - away.y + corner.y,
            block.z - away.z + corner.z,
            states[block.state] ??= turnedBlock(block.state, piece.turn),
            block.tile,
          );
        }
      }
    }
    return _object(cells, air, whole, creatures);
  }

  /// The block for a creature that stands on [at], with nothing on it. The first one that comes gets a block.
  static GridPoint? _floor(_Cells cells, GridPoint at, Set<GridPoint> taken) {
    bool free(GridPoint block) => cells.solid(block.x, block.y, block.z) && !cells.solid(block.x, block.y + 1, block.z) && !taken.contains(block);
    // In the air, it comes from the floor.
    int y = at.y;
    while (y >= cells.box.min.y && !cells.solid(at.x, y, at.z)) {
      y--;
    }
    final GridPoint below = (x: at.x, y: y, z: at.z);
    if (y >= cells.box.min.y && !taken.contains(below)) return below;
    return <GridPoint>[
      for (final int up in const <int>[0, 1])
        for (final (int x, int z) in const <(int, int)>[(0, 0), (1, 0), (0, 1), (-1, 0), (0, -1)]) (x: at.x + x, y: at.y + up, z: at.z + z),
    ].where(free).firstOrNull;
  }

  BakedObject? _object(_Cells cells, bool Function(int y) air, bool whole, List<(GridPoint, Json, String)> creatures) {
    final List<bool> empty = <bool>[for (final String state in cells.palette) isAir(state)];
    int count = 0, solid = 0;
    int? lowX, lowY, lowZ, highX, highY, highZ;
    cells.each((int x, int y, int z, int state) {
      if (empty[state] && !air(y)) return;
      count++;
      if (!empty[state]) solid++;
      lowX = math.min(lowX ?? x, x);
      lowY = math.min(lowY ?? y, y);
      lowZ = math.min(lowZ ?? z, z);
      highX = math.max(highX ?? x, x);
      highY = math.max(highY ?? y, y);
      highZ = math.max(highZ ?? z, z);
    });
    if (solid == 0 && !whole) return null;
    final StructureBox box = whole ? cells.box : StructureBox((x: lowX!, y: lowY!, z: lowZ!), (x: highX!, y: highY!, z: highZ!));
    final GridPoint low = box.min, size = box.size;
    final List<String> palette = <String>[];
    final Map<int, int> numbers = <int, int>{};
    final Int16List written = Int16List(count * 4);
    final List<BlockTile> tiles = <BlockTile>[];
    int at = 0;
    cells.each((int x, int y, int z, int state) {
      if (empty[state] && !air(y)) return;
      final int own = numbers.putIfAbsent(state, () {
        palette.add(cells.palette[state]);
        return palette.length - 1;
      });
      final int cellX = x - low.x - size.x ~/ 2, cellY = y - low.y - size.y ~/ 2, cellZ = z - low.z - size.z ~/ 2;
      written
        ..[at++] = cellX
        ..[at++] = cellY
        ..[at++] = cellZ
        ..[at++] = own;
      final Map<String, Nbt>? tile = cells.tile(x, y, z);
      if (tile == null) return;
      try {
        if (tileData(palette[own], tile) case final Uint8List data) tiles.add((x: cellX, y: cellY, z: cellZ, data: data));
      } on FormatException {
        oversized.add(palette[own].split('[').first);
      }
    });
    if (palette.length > IrisObjectIO.MAX_PALETTE_ENTRIES) return null;
    final Set<GridPoint> taken = <GridPoint>{};
    final List<MarkedCreature> marked = <MarkedCreature>[];
    for (final (GridPoint at, Json creature, String type) in creatures) {
      final GridPoint? floor = _floor(cells, at, taken);
      if (floor == null) {
        lost.add(type);
      } else {
        taken.add(floor);
        marked.add((at: floor.minus(low), creature: creature));
      }
    }
    return BakedObject(ObjectFile(size.x, size.y, size.z, palette, written, tiles), low, marked);
  }
}
