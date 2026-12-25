import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Atlas, Json;
import 'cave_pools.dart';
import 'cave_styles.dart';
import 'cave_water_style.dart';
import 'caves.dart';
import 'iris_engine.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'placed_objects.dart';
import 'preview.dart';
import 'region.dart';
import 'water_config.dart' show flagOr, numberOr, objectOrEmpty;

part 'cave_growth.dart';
part 'cave_objects.dart';

/// A box of carved rock. The cells hold [CaveCell] indices, lowest layer first.
class CaveSpace {
  final int width, height, depth;

  /// The world block of the lowest corner.
  final int x, y, z;

  /// The blocks that one cell is wide. Its height is always one block.
  final int step;
  final Uint8List cells;
  final Uint16List labels;
  final List<String> biomes;

  CaveSpace(this.width, this.height, this.depth, this.cells, this.labels, this.biomes, {this.x = 0, this.y = 0, this.z = 0, this.step = 1});

  /// Where a cell lies in the world.
  int east(int x) => this.x + x * step;
  int south(int z) => this.z + z * step;

  /// A copy that may be opened further. A refused pocket is plain air.
  factory CaveSpace.of(CaveVolume volume) {
    final Uint8List cells = Uint8List.fromList(volume.cells);
    for (int i = 0; i < cells.length; i++) {
      if (cells[i] == CaveCell.rejected.index) cells[i] = CaveCell.open.index;
    }
    return CaveSpace(CaveVolume.n, CaveVolume.n, CaveVolume.n, cells, Uint16List.fromList(volume.labels), volume.biomes,
        x: volume.x, y: volume.y, z: volume.z);
  }

  int at(int x, int y, int z) => (y * depth + z) * width + x;
  bool holds(int x, int y, int z) => x >= 0 && y >= 0 && z >= 0 && x < width && y < height && z < depth;
  static bool isOpen(int cell) => cell != CaveCell.rock.index && cell != CaveCell.pillar.index;
  bool open(int x, int y, int z) => holds(x, y, z) && isOpen(cells[at(x, y, z)]);

  List<int> get counts {
    final List<int> count = List<int>.filled(CaveCell.values.length, 0);
    for (final int cell in cells) {
      count[cell]++;
    }
    return count;
  }

  /// Whether rock is known to be here. The world outside the box is not.
  bool solid(int x, int y, int z) => holds(x, y, z) && !isOpen(cells[at(x, y, z)]);
}

int _product(int a, int b) => ((a & 0xffff) * b + (((((a >> 16) & 0xffff) * b) & 0xffff) << 16)) & 0xffffffff;

/// Rolls that belong to a place, so an edit leaves everything else alone.
class CaveRolls extends CaveField {
  final int seed;
  const CaveRolls(this.seed);

  @override
  double call(int x, int y, int z, int salt) => at(x, y, z, salt);

  /// From 0 up to 1.
  double at(int x, int y, int z, int salt) {
    int h = _product((seed ^ salt * 0x9e3779b1) & 0xffffffff, 0x85ebca77);
    h = _product(h ^ (x & 0xffffffff), 0xc2b2ae3d);
    h = _product(h ^ (h >> 15) ^ (y & 0xffffffff), 0xc2b2ae3d);
    h = _product(h ^ (h >> 15) ^ (z & 0xffffffff), 0xc2b2ae3d);
    h ^= h >> 15;
    h = _product(h, 0x27d4eb2f);
    return (h ^ (h >> 13)) / 0x100000000;
  }

  /// Smooth noise from -1 to 1 that changes over [scale] blocks.
  double drift(num x, num z, double scale, int salt) {
    final double u = x / scale, v = z / scale;
    final int a = u.floor(), b = v.floor();
    double ease(double t) => t * t * (3 - 2 * t);
    final double p = ease(u - a), q = ease(v - b);
    double corner(int i, int j) => at(a + i, 0, b + j, salt);
    return ((corner(0, 0) * (1 - p) + corner(1, 0) * p) * (1 - q) + (corner(0, 1) * (1 - p) + corner(1, 1) * p) * q) * 2 - 1;
  }
}

/// Reads the palettes, layers and decorators of a pack for one cave.
class CaveMaterials {
  final Pack pack;
  final CaveStyles styles;

  /// The place of a block in the palette of the picture.
  final int Function(String block) id;
  CaveMaterials(this.pack, this.styles, this.id);

  /// Null where [raw] names no block.
  CavePalette? palette(Object? raw, {num zoom = IrisMaterialPalette.zoom}) {
    final Json? doc = resolveMaterial(pack, raw);
    if (doc?['palette'] case final List<dynamic> list) {
      final List<(int, int)> rows = <(int, int)>[];
      int total = 0;
      for (final dynamic item in list) {
        final Json? block = item is String && !item.startsWith('snippet/') ? <String, dynamic>{'block': item} : resolveMaterial(pack, item);
        if (block == null || block['block'] is! String) continue;
        total += weightOf(block);
        rows.add((total, id(resolveBlock(pack, blockWithState(block)).key)));
      }
      if (rows.isEmpty) return null;
      return CavePalette._(rows, rows.length == 1 ? null : styles.field(doc!['style'], zoom: numberOr(doc['zoom'], zoom), seed: total));
    }
    return null;
  }

  List<CaveLayer> layers(Object? raw) => <CaveLayer>[
        if (raw is List<dynamic>)
          for (final dynamic item in raw)
            if (resolveMaterial(pack, item) case final Json layer)
              if (palette(<String, dynamic>{...layer, 'palette': layer['palette'] ?? IrisBiomePaletteLayer.palette}, zoom: IrisBiomePaletteLayer.zoom)
                  case final CavePalette blocks)
                (
                  min: numberOr(layer['minHeight'], IrisBiomePaletteLayer.minHeight).round(),
                  max: numberOr(layer['maxHeight'], IrisBiomePaletteLayer.maxHeight).round(),
                  blocks: blocks,
                ),
      ];

  List<CaveGrowth> growth(Object? raw) => <CaveGrowth>[
        if (raw is List<dynamic>)
          for (final dynamic row in raw) ?_growth(row),
      ];

  CaveGrowth? _growth(Object? raw) {
    final Json? row = resolveMaterial(pack, raw);
    CavePalette? blocks(Object? list) => palette(<String, dynamic>{'palette': list, 'style': row!['variance']}, zoom: 1);
    final CavePalette? own = row == null ? null : blocks(row['palette'] ?? IrisDecorator.palette);
    if (row == null || own == null) return null;
    Set<String>? surfaces(Object? list) => list is List<dynamic>
        ? <String>{
            for (final dynamic item in list)
              if (resolveMaterial(pack, item) case final Json block) resolveBlock(pack, blockWithState(block)).id,
          }
        : null;
    final Json style = objectOrEmpty(row['style']);
    return CaveGrowth._(row, own, blocks(row['topPalette']) ?? own, styles.field(row['style'], zoom: numberOr(style['zoom'], IrisGeneratorStyle.zoom), seed: 77),
        surfaces(row['whitelist']), surfaces(row['blacklist']));
  }
}

/// The blocks of a palette with their weights.
class CavePalette {
  final List<(int, int)> _rows;
  final CaveField? _field;
  const CavePalette._(this._rows, this._field);

  Iterable<int> get blocks => _rows.map(((int, int) row) => row.$2);
  int get first => _rows.first.$2;

  /// Whether every place gets the [first] block.
  bool get uniform => _field == null;

  /// The block for a place in the world.
  int at(int x, int y, int z, int salt) {
    final CaveField? field = _field;
    if (field == null) return first;
    return palettePick(_rows, field(x, y, z, salt));
  }

  /// Paints these [cells] of a [space]. The noise of Iris is far quicker for all of them than for one after the other.
  void paint(Uint16List blocks, CaveSpace space, Int32List cells, int salt) {
    final CaveField? field = _field;
    if (field == null) {
      for (final int cell in cells) {
        blocks[cell] = first;
      }
      return;
    }
    final int layer = space.width * space.depth;
    final Int32List places = Int32List(cells.length * 3);
    for (int i = 0; i < cells.length; i++) {
      final int cell = cells[i];
      places[i * 3] = space.east(cell % space.width);
      places[i * 3 + 1] = space.y + cell ~/ layer;
      places[i * 3 + 2] = space.south(cell % layer ~/ space.width);
    }
    final Float32List values = field.all(places, salt);
    for (int i = 0; i < cells.length; i++) {
      blocks[cells[i]] = palettePick(_rows, values[i]);
    }
  }
}

/// The palettes that a space is painted with. The last one that a cell gets counts.
class _Coats {
  final List<(CavePalette, int)> _coats = <(CavePalette, int)>[];
  final Map<(CavePalette, int), int> _numbers = <(CavePalette, int), int>{};
  final Uint16List _cells;
  _Coats(int cells) : _cells = Uint16List(cells);

  void add(int cell, CavePalette palette, int salt) => _cells[cell] = _numbers.putIfAbsent((palette, salt), () {
    _coats.add((palette, salt));
    return _coats.length;
  });

  void paint(Uint16List blocks, CaveSpace space) {
    final Int32List sizes = Int32List(_coats.length + 1);
    for (final int coat in _cells) {
      sizes[coat]++;
    }
    final List<Int32List> found = <Int32List>[Int32List(0), for (final int size in sizes.skip(1)) Int32List(size)];
    sizes.fillRange(0, sizes.length, 0);
    for (int cell = 0; cell < _cells.length; cell++) {
      final int coat = _cells[cell];
      if (coat != 0) found[coat][sizes[coat]++] = cell;
    }
    for (final (int i, (CavePalette palette, int salt)) in _coats.indexed) {
      palette.paint(blocks, space, found[i + 1], salt);
    }
  }
}

typedef CaveLayer = ({int min, int max, CavePalette blocks});

/// One entry of a decorator list, with the blocks it may use.
class CaveGrowth {
  final String part;
  final double chance, topThreshold;
  final IrisHeadroomRule headroom;
  final IrisWallBandRule band;
  final CavePalette blocks;
  final CavePalette top;
  final CaveField _spots;
  final int stackMin, stackMax, absoluteMaxStack;
  final bool scales, forced;
  final Set<String>? _allowed, _denied;

  CaveGrowth._(Json row, this.blocks, this.top, this._spots, this._allowed, this._denied)
      : part = '${row['partOf'] ?? IrisDecorator.partOf}',
        chance = numberOr(row['chance'], IrisDecorator.chance).toDouble(),
        topThreshold = numberOr(row['topThreshold'], IrisDecorator.topThreshold).toDouble(),
        headroom = headroomRule(row['headroom']),
        band = _band(objectOrEmpty(row['wallBand'])),
        stackMin = numberOr(row['stackMin'], IrisDecorator.stackMin).round(),
        stackMax = numberOr(row['stackMax'], IrisDecorator.stackMax).round(),
        absoluteMaxStack = numberOr(row['absoluteMaxStack'], IrisDecorator.absoluteMaxStack).round(),
        scales = flagOr(row['scaleStack'], IrisDecorator.scaleStack),
        forced = flagOr(row['forcePlace'], IrisDecorator.forcePlace);

  /// Whether the pattern of this row reaches a place.
  bool grows(int x, int y, int z, int salt) => _spots(x, y, z, salt) <= chance;

  /// Reads the pattern for many places in one go: x, y and z of one after the other.
  void expect(Int32List places) => _spots.expect(places);

  static IrisWallBandRule _band(Json band) => IrisWallBandRule(
      from: numberOr(band['from'], IrisWallBand.from).toDouble(),
      to: numberOr(band['to'], IrisWallBand.to).toDouble(),
      floorGap: numberOr(band['floorGap'], IrisWallBand.floorGap).round(),
      ceilingGap: numberOr(band['ceilingGap'], IrisWallBand.ceilingGap).round());

  bool get stacks => stackMax > 1;

  /// How many blocks stand on each other where [space] blocks are open.
  int length(double roll, int space) {
    final int stack = stackMin + (roll * (math.max(stackMin, stackMax) - stackMin + 1)).floor();
    return scales ? math.min((space * stack / 100).ceil(), absoluteMaxStack) : math.min(space, stack);
  }

  /// Takes the [name] of a block without its states.
  bool standsOn(String name) =>
      forced || _allowed?.contains(name) != false && _denied?.contains(name) != true;
}

/// Everything a cave biome puts on the rock around it.
class CaveSkin {
  final CavePalette? wall;
  final List<CaveLayer> floor, ceiling;
  final List<CaveGrowth> growth;

  CaveSkin._(this.wall, this.floor, this.ceiling, this.growth);

  factory CaveSkin(CaveMaterials materials, Json doc) => CaveSkin._(
      materials.palette(doc['wall'] ?? IrisBiome.wall),
      materials.layers(doc['layers'] ?? IrisBiome.layers),
      materials.layers(doc['caveCeilingLayers']),
      materials.growth(layersFor(doc, 'decorators')));

  static final CaveSkin bare = CaveSkin._(null, const <CaveLayer>[], const <CaveLayer>[], const <CaveGrowth>[]);

  late final List<(int, CaveGrowth)> stand = rowsFor(growth, 'NONE'), hang = rowsFor(growth, 'CEILING'), cling = rowsFor(growth, 'WALL');
}

/// The rows that grow on one [part] of a cave, with their numbers in [rows].
List<(int, CaveGrowth)> rowsFor(List<CaveGrowth> rows, String part) => <(int, CaveGrowth)>[
      for (final (int i, CaveGrowth row) in rows.indexed)
        if (row.part == part) (i, row),
    ];

/// The sides of a wall block, and the way each one lies.
const List<(String, int, int)> _sides = <(String, int, int)>[('north', 0, -1), ('east', 1, 0), ('south', 0, 1), ('west', -1, 0)];

bool _aquatic(String block) => Atlas.containsWater(block.split('[').first.split(':').last, inlineStates(block)['waterlogged']);

String _named(String block) => block.contains(':') ? block : 'minecraft:$block';

/// [block] with [states] on top of its own.
String withStates(String block, Map<String, String> states) =>
    blockWithState(<String, dynamic>{'block': block.split('[').first, 'data': <String, String>{...inlineStates(block), ...states}});

/// The block as it hangs on the wall to the [side], or null where none can.
/// Blocks that cover several sides at once also take the [others].
String? hangOnWall(String block, String side, [Set<String> others = const <String>{}]) {
  final int? turn = wallBlocks[_named(block.split('[').first)];
  if (turn == null) return null;
  final ({bool manySided, Map<String, Map<String, String>> sides}) turns = wallTurns[turn];
  return withStates(block, <String, String>{
    ...turns.sides[side]!,
    if (turns.manySided)
      for (final String other in others) other: 'true',
  });
}

/// The rock, the paint and the growth of a carved space, block by block.
class CaveDressing {
  static const int air = 0;
  final CaveSpace space;
  final List<String> palette = <String>['minecraft:air'];
  final Map<String, int> _ids = <String, int>{'minecraft:air': 0};
  final Uint16List blocks;
  final CaveRolls rolls;
  final Pack pack;
  final Json dimension;

  /// The cave biome of the region map, for openings that no cave paints.
  final String Function(int x, int z)? biomeAt;
  final String Function(int x, int z)? regionAt;
  late final CaveMaterials materials = CaveMaterials(pack, CaveStyles(pack, noise, rolls), id);
  final PackNoise noise;
  final Map<String, CaveSkin> _skins = <String, CaveSkin>{};
  final Set<int> _fluids = <int>{};

  /// [flood] opens the water of the cave. Without it every chunk gets the
  /// pools and crevasses it would have in Iris. [objects] stand in between.
  CaveDressing(this.pack, this.dimension, this.space, int seed, this.noise,
      {this.biomeAt, this.regionAt, double share = 1, void Function(CaveWaterworks works)? flood, CaveObjects? objects})
      : rolls = CaveRolls(seed),
        blocks = Uint16List(space.cells.length) {
    final CaveWaterStyles water = CaveWaterStyles(materials, step: space.step);
    final CaveWaterworks works = CaveWaterworks(space, rolls, water, (int x, int y, int z) {
      final int east = space.east(x), south = space.south(z);
      return water.at(biome(x, y, z), regionAt?.call(east, south) ?? '', under: biomeAt?.call(east, south));
    }, share: share);
    (flood ?? (CaveWaterworks works) => works.run())(works);
    works.label();
    _fill();
    _paint();
    works.blocks.forEach((int cell, int block) {
      blocks[cell] = block;
      if (CaveSpace.isOpen(space.cells[cell])) _fluids.add(block);
    });
    if (objects != null) _CaveFurnisher(this, objects, works).run();
    _grow();
    _plant(works);
  }

  int id(String block) => _ids.putIfAbsent(_named(block), () {
        palette.add(_named(block));
        return palette.length - 1;
      });

  String block(int x, int y, int z) => palette[blocks[space.at(x, y, z)]];

  /// What grows in cells wider than a block, by its place in blocks.
  final Map<int, int> grown = <int, int>{};

  /// The cells that [grown] has something in.
  late final Uint8List _overgrown = Uint8List(space.cells.length);

  // What was already worked out about the blocks of the palette.
  final List<String> _names = <String>[];
  final Map<String, Map<int, int>> _changed = <String, Map<int, int>>{};
  final Map<int, int> _hanging = <int, int>{};

  // The skins of the biomes that a cave paints, and of the land above the others.
  late final List<CaveSkin?> _painted = List<CaveSkin?>.filled(space.biomes.length, null);
  late final List<CaveSkin?> _below = List<CaveSkin?>.filled(space.width * space.depth, null);

  /// The skin that decides at an open cell.
  CaveSkin _skinOf(int cell) {
    final int label = space.labels[cell];
    if (space.biomes[label].isNotEmpty) return _painted[label] ??= skin(space.biomes[label]);
    final int column = cell % (space.width * space.depth);
    return _below[column] ??= skin(biomeAt?.call(space.east(column % space.width), space.south(column ~/ space.width)) ?? '');
  }

  /// The cave biome that decides at an open cell.
  String biome(int x, int y, int z) {
    final String own = space.biomes[space.labels[space.at(x, y, z)]];
    return own.isNotEmpty ? own : biomeAt?.call(space.east(x), space.south(z)) ?? '';
  }

  CaveSkin skin(String biome) => _skins.putIfAbsent(biome, () {
        final String path = 'biomes/$biome.json';
        return biome.isEmpty || !pack.files.containsKey(path) ? CaveSkin.bare : CaveSkin(materials, pack.read(path));
      });

  void _fill() {
    int single(Object? raw, String usual) => materials.palette(raw)?.first ?? id(usual);
    final CavePalette? rock = materials.palette(dimension['rockPalette'] ?? IrisDimension.rockPalette);
    final int stone = id('minecraft:stone');
    final Uint16List fluids = Uint16List(CaveCell.values.length)
      ..[CaveCell.water.index] = id('minecraft:water')
      ..[CaveCell.lava.index] = id('minecraft:lava')
      ..[CaveCell.palette.index] = single(dimension['fluidPalette'], 'minecraft:water');
    _fluids.addAll(<int>[for (final CaveCell cell in <CaveCell>[CaveCell.water, CaveCell.lava, CaveCell.palette]) fluids[cell.index]]);
    final bool plain = rock == null || rock.uniform;
    final int usual = rock?.first ?? stone;
    int at = 0;
    for (int y = 0; y < space.height; y++) {
      for (int z = 0; z < space.depth; z++) {
        for (int x = 0; x < space.width; x++, at++) {
          final int cell = space.cells[at];
          blocks[at] = CaveSpace.isOpen(cell)
              ? fluids[cell]
              : usual;
        }
      }
    }
    if (plain) return;
    // One layer at a time, because rock is almost everywhere.
    final int layer = space.width * space.depth;
    for (int from = 0; from < blocks.length; from += layer) {
      rock.paint(blocks, space, Int32List.fromList(<int>[
        for (int cell = from; cell < from + layer; cell++)
          if (!CaveSpace.isOpen(space.cells[cell])) cell,
      ]), 1);
    }
  }

  void _paint() {
    final _Coats coats = _Coats(blocks.length);
    final int w = space.width, d = space.depth, layer = w * d;
    final Uint8List cells = space.cells;
    for (int cell = 0; cell < cells.length; cell++) {
      if (!CaveSpace.isOpen(cells[cell])) continue;
      final int x = cell % w, z = cell % layer ~/ w, sides = _walled(cell, x, z);
      if (sides == 0) continue;
      final CavePalette? wall = _skinOf(cell).wall;
      if (wall == null) continue;
      for (int side = 0; side < _sides.length; side++) {
        if (sides & 1 << side == 0) continue;
        final (String _, int dx, int dz) = _sides[side];
        coats.add(cell + dz * w + dx, wall, 2);
      }
    }
    for (int column = 0; column < layer; column++) {
      final int x = column % w, z = column ~/ w;
      for (int y = 0; y < space.height; y++) {
        final int cell = y * layer + column;
        if (!CaveSpace.isOpen(cells[cell])) continue;
        if (y > 0 && !CaveSpace.isOpen(cells[cell - layer])) _layers(coats, _skinOf(cell).floor, x, y - 1, z, -1);
        if (y + 1 < space.height && !CaveSpace.isOpen(cells[cell + layer])) _layers(coats, _skinOf(cell).ceiling, x, y + 1, z, 1);
      }
    }
    coats.paint(blocks, space);
  }

  /// Layers from the surface into the rock.
  void _layers(_Coats coats, List<CaveLayer> layers, int x, int start, int z, int way) {
    int depth = 0;
    for (final (int i, CaveLayer layer) in layers.indexed) {
      final double share = (rolls.drift(space.east(x), space.south(z), 7, 11 + i) + 1) / 2;
      final int thick = (layer.min + (math.max(layer.min, layer.max) - layer.min) * share).round();
      for (int i = 0; i < thick; i++) {
        final int y = start + depth * way;
        if (depth == IrisCarveModifier.CAVE_LAYERS || !space.solid(x, y, z)) return;
        coats.add(space.at(x, y, z), layer.blocks, 3);
        depth++;
      }
    }
  }

  /// Every block of the space as one volume. Needs a cube of whole chunks.
  RegionVolume get volume => RegionVolume.blocks(space.width, space.y, palette, (int x, int y, int z) => blocks[space.at(x, y, z)]);

  /// The blocks that [shown] keeps.
  Model model(bool Function(int x, int y, int z) shown) {
    final Model out = Model();
    for (int y = 0; y < space.height; y++) {
      for (int z = 0; z < space.depth; z++) {
        for (int x = 0; x < space.width; x++) {
          final int cell = blocks[space.at(x, y, z)];
          if (cell != air && shown(x, y, z)) out.voxels.add((x: x, y: y, z: z, block: palette[cell]));
        }
      }
    }
    return out;
  }
}
