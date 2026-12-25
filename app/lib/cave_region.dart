import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_dressing.dart';
import 'cave_pools.dart' show CaveWaterworks;
import 'caves.dart';
import 'host.dart' show MapRequest, MapSubject, WorldMap;
import 'iris_values.dart';
import 'noise.dart' show NoiseAtlas;
import 'pack.dart';
import 'resources.dart' show loadKey;
import 'sketch.dart';
import 'sketches.dart' show ModelSource;
import 'turn.dart';
import 'water_config.dart' show flagOr;

/// The caves under a region, dressed like those of a single cave. A cell is
/// four blocks wide, and what grows stands on single blocks.
class RegionCaves {
  static const int step = 4, cells = 128, _tile = CaveVolume.n, _tiles = cells ~/ _tile;
  static const String _rock = 'studio:rock';
  final CaveDressing _cave;

  /// The layer of the region that the lowest cells are in.
  final int _base;
  final Map<int, int> _surfaces;

  /// The object files that the caves ask for, and those that there are.
  final Set<String> files;
  final Map<String, Uint8List> models;

  /// Whether the picture leaves some of the objects out.
  final bool sampled;
  RegionCaves._(this._cave, this._base, this._surfaces, this.files, this.models, this.sampled);

  /// Null where no cave is cut. [x] and [z] are the blocks of the corner.
  static Future<RegionCaves?> sample(Pack pack, int seed, int x, int z, bool Function() active,
      {NoiseAtlas? noise, ModelSource? models, int Function(int x, int z)? ground}) async {
    final Json dimension = pack.read(pack.dimension);
    if (!flagOr(dimension['carvingEnabled'], IrisDimension.carvingEnabled)) return null;
    final Uint16List regions = Uint16List(cells * cells);
    const int half = cells * step ~/ 2;
    final WorldMap map = sketch(
      pack,
      MapRequest('CAVE_LAND', size: cells, scale: step.toDouble(), x: x + half, z: z + half),
      seed,
      styles: noise,
      described: false,
      sampleRegion: (int index, int region) => regions[index] = region,
    );
    final Map<int, String> keys = <int, String>{
      for (final MapEntry<int, MapSubject>(key: int id, value: MapSubject subject) in map.subjects.entries)
        id: loadKey(subject.path),
    };
    String key(int id) => keys[id] ?? '';
    int column(int blockX, int blockZ) => (blockZ - z) ~/ step * cells + (blockX - x) ~/ step;
    final Map<String, Json> designs = <String, Json>{};
    final Map<(int, int), Set<String>> chosen = <(int, int), Set<String>>{};
    final List<Set<String>> caves = <Set<String>>[
      for (int i = 0; i < cells * cells; i++)
        chosen.putIfAbsent((map.labels.getUint16(i * 2), regions[i]), () {
          final (int biome, int region) = (map.labels.getUint16(i * 2), regions[i]);
          final List<CaveCut> cuts = pack.cavesUnder(<String>[pack.dimension, 'regions/${key(region)}.json', 'biomes/${key(biome)}.json']);
          designs.addEntries(<MapEntry<String, Json>>[for (final (String path, Json design) in cuts) MapEntry<String, Json>(path, design)]);
          return <String>{for (final (String path, Json _) in cuts) path};
        }),
    ];
    final WorldHeight world = WorldHeight.read(dimension, pack);
    final Map<(String, int), CaveVolume> volumes = <(String, int), CaveVolume>{};
    for (final MapEntry<String, Json>(key: String cave, value: Json design) in designs.entries) {
      final int middle = caveMiddle(design, world);
      for (int tile = 0; tile < _tiles * _tiles; tile++) {
        final int u = tile % _tiles * _tile, v = tile ~/ _tiles * _tile;
        bool here = false;
        for (int i = 0; i < _tile * _tile && !here; i++) {
          here = caves[(v + i ~/ _tile) * cells + u + i % _tile].contains(cave);
        }
        if (!here) continue;
        await nextTurn();
        if (!active()) throw const FormatException('Estimate cancelled');
        volumes[(cave, tile)] = caveSketch(
          design,
          dimension,
          CavePosition(cave, x: x + (u + _tile ~/ 2) * step, y: middle, z: z + (v + _tile ~/ 2) * step, offset: design['seed'] == null ? _offset(cave) : 0),
          seed,
          pack: pack,
          horizontalStep: step,
          within: (int blockX, int blockZ) => caves[column(blockX, blockZ)].contains(cave),
        );
      }
    }
    if (volumes.isEmpty) return null;
    final CaveSpace space = _joined(volumes, caves, x, z);
    final int underground = sketchGround(world) - world.floor;
    final CaveObjects objects = CaveObjects(
      pack,
      <String>{
        for (final String biome in space.biomes.followedBy(keys.values)) 'biomes/$biome.json',
        for (final String region in keys.values) 'regions/$region.json',
      },
      ground: ground,
    );
    final Set<String> files = objects.files;
    final Map<String, Uint8List> source = await models?.call(files) ?? pack.files;
    final Map<String, Uint8List> found = <String, Uint8List>{for (final String path in files) path: ?source[path]};
    objects.load(found);
    await nextTurn();
    if (!active()) throw const FormatException('Estimate cancelled');
    final Map<int, int> surfaces = <int, int>{};
    final CaveDressing dressed = CaveDressing(
      pack,
      <String, dynamic>{
        'fluidPalette': dimension['fluidPalette'],
        'rockPalette': <String, dynamic>{
          'palette': <Json>[
            <String, dynamic>{'block': _rock},
          ],
        },
      },
      space,
      seed,
      noise: noise,
      share: space.height / math.max(space.height, underground),
      objects: objects,
      biomeAt: (int blockX, int blockZ) => key(map.labels.getUint16(column(blockX, blockZ) * 2)),
      regionAt: (int blockX, int blockZ) => key(regions[column(blockX, blockZ)]),
      flood: (CaveWaterworks works) {
        works.run();
        for (final int cell in works.surfaces.keys) {
          surfaces[cell % (cells * cells)] = cell;
        }
      },
    );
    return RegionCaves._(dressed, space.y - world.floor, surfaces, files, found, objects.sampled);
  }

  /// Caves without a seed of their own do not repeat each other.
  static int _offset(String cave) => cave.codeUnits.fold(0, (int sum, int unit) => (sum * 31 + unit) % 100003);

  /// All of the volumes in one space. The last cave of a column has the last
  /// word on its cells.
  static CaveSpace _joined(Map<(String, int), CaveVolume> volumes, List<Set<String>> caves, int x, int z) {
    final Iterable<int> levels = volumes.values.map((CaveVolume volume) => volume.y);
    final int y = levels.reduce(math.min), height = levels.reduce(math.max) + _tile - y;
    final List<String> biomes = <String>[''];
    int named(String biome) {
      if (!biomes.contains(biome)) biomes.add(biome);
      return biomes.indexOf(biome);
    }

    final Map<CaveVolume, List<int>> names = <CaveVolume, List<int>>{
      for (final CaveVolume volume in volumes.values) volume: <int>[for (final String biome in volume.biomes) named(biome)],
    };
    final Uint8List open = Uint8List(cells * cells * height);
    final CaveSpace space = CaveSpace(cells, height, cells, open, Uint16List(open.length), biomes, x: x, y: y, z: z, step: step);
    for (int v = 0; v < cells; v++) {
      for (int u = 0; u < cells; u++) {
        for (final String cave in caves[v * cells + u]) {
          final CaveVolume volume = volumes[(cave, v ~/ _tile * _tiles + u ~/ _tile)]!;
          final List<int> labels = names[volume]!;
          for (int j = 0; j < _tile; j++) {
            final int from = CaveVolume.index(u % _tile, j, v % _tile), cell = volume.cells[from];
            if (cell == CaveCell.rock.index && volume.labels[from] == 0) continue;
            final int to = space.at(u, j + volume.y - y, v);
            open[to] = cell == CaveCell.rejected.index ? CaveCell.open.index : cell;
            space.labels[to] = labels[volume.labels[from]];
          }
        }
      }
    }
    return space;
  }

  /// What each column of cells holds from the bottom up, -1 for the rock of
  /// the world. Every entry lasts up to the next one.
  Map<int, List<(int, int)>> runs(int Function(String block) register) {
    final List<int> ids = <int>[for (final String block in _cave.palette) block == _rock ? -1 : register(block)];
    final Map<int, List<(int, int)>> found = <int, List<(int, int)>>{};
    for (int i = 0; i < cells * cells; i++) {
      int last = -1;
      for (int y = math.max(0, 1 - _base); y <= _cave.space.height; y++) {
        final int block = y == _cave.space.height ? -1 : ids[_cave.blocks[y * cells * cells + i]];
        if (block != last) (found[i] ??= <(int, int)>[]).add((y + _base, block));
        last = block;
      }
    }
    return found;
  }

  /// The top of each cave pool of water or lava, as its layer and its fluid.
  Map<int, (int, String)> get pools => <int, (int, String)>{
        for (final MapEntry<int, int>(key: int column, value: int cell) in _surfaces.entries)
          if (_fluidUnder(cell) case (final int y, final String fluid) when fluid == 'minecraft:water' || fluid == 'minecraft:lava')
            column: (y + _base, fluid),
      };

  (int, String)? _fluidUnder(int cell) {
    for (final int at in <int>[cell, cell - cells * cells]) {
      if (at >= 0 && CaveSpace.isOpen(_cave.space.cells[at]) && _cave.blocks[at] != CaveDressing.air) {
        return (at ~/ (cells * cells), _cave.palette[_cave.blocks[at]].split('[').first);
      }
    }
    return null;
  }

  /// What stands and grows in the caves, block by block.
  void contents(void Function(int x, int y, int z, String block) place) {
    const int width = cells * step;
    _cave.grown.forEach((int at, int block) =>
        place(at % width, at ~/ (width * width) + _base, at ~/ width % width, _cave.palette[block]));
  }
}
