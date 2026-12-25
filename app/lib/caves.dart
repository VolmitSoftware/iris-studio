import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'iris_noise.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'materials.dart' show resolveMaterial;
import 'pack.dart';
import 'pixels.dart';
import 'region.dart';
import 'water_config.dart';

const Map<String, Json> caveTemplates = <String, Json>{
  'Pillar halls': {
    'depth': {'min': -48, 'max': 30},
    'surfaceClearance': 14,
    'cavern': {
      'size': 80,
      'height': 38,
      'coverage': .12,
      'pillars': {
        'spacing': 23,
        'thickness': {'min': 5, 'max': 8},
        'forms': [
          {'shape': 'HOURGLASS', 'weight': 3},
          {'shape': 'COLUMN', 'weight': 2, 'roughness': .4},
          {
            'shape': 'TIERED',
            'foot': {'min': 1.6, 'max': 2.4},
          },
        ],
      },
    },
  },
  'Flooded chambers': {
    'depth': {'min': -40, 'max': 52},
    'allowFluid': true,
    'fluid': 'WATER',
    'fluidLevel': 5,
    'fluidRequiresFloor': false,
    'allowLava': false,
    'cavern': {'size': 52, 'height': 30, 'coverage': .32, 'roughness': .26},
    'tunnel': {
      'width': 6,
      'spacing': {'horizontal': 54, 'vertical': 48},
    },
  },
  'Dripstone hall': {
    'depth': {'min': -50, 'max': 34},
    'cavern': {
      'size': 88,
      'height': 34,
      'coverage': .2,
      'roughness': .4,
      'pillars': {
        'spacing': 13,
        'thickness': {'min': 2, 'max': 5},
        'chance': .8,
        'forms': [
          {'shape': 'STALAGMITE', 'weight': 3},
          {'shape': 'STALACTITE', 'weight': 3},
          {'shape': 'JAWS', 'weight': 2},
          {'shape': 'COLUMN', 'foot': 2.2, 'head': 2},
        ],
      },
    },
  },
  'Terraced lake': {
    'depth': {'min': -46, 'max': 24},
    'allowFluid': true,
    'fluid': 'WATER',
    'fluidLevel': -16,
    'fluidRequiresFloor': false,
    'cavern': {'size': 110, 'height': 30, 'coverage': .3, 'roughness': .16, 'terraces': 6},
  },
  'Basalt gorge': {
    'depth': {'min': -56, 'max': 26},
    'allowLava': true,
    'lavaLevel': -30,
    'cavern': {
      'size': 72,
      'height': 46,
      'coverage': .18,
      'terraces': 4,
      'pillars': {
        'spacing': 26,
        'thickness': {'min': 6, 'max': 11},
        'forms': [
          {'shape': 'HEXAGONS', 'weight': 4, 'roughness': 0},
          {'shape': 'BROKEN'},
        ],
      },
    },
  },
  'Rock arches': {
    'depth': {'min': -44, 'max': 40},
    'cavern': {
      'size': 104,
      'height': 42,
      'coverage': .24,
      'pillars': {
        'spacing': 34,
        'thickness': {'min': 4, 'max': 7},
        'forms': [
          {'shape': 'ARCH', 'weight': 3},
          {'shape': 'HOODOO', 'weight': 2},
          {'shape': 'CHIMNEY'},
          {
            'shape': 'BLADE',
            'lean': {'min': 0, 'max': .3},
          },
        ],
      },
    },
  },
  'Winding passages': {
    'tunnel': {
      'width': {'min': 4, 'max': 9},
      'height': 8,
      'spacing': {'horizontal': 42, 'vertical': 34},
      'warp': {'style': 'SIMPLEX', 'zoom': 1.2, 'multiplier': 23},
      'verticalWarp': .5,
    },
  },
  'Magma tubes': {
    'depth': {'min': -58, 'max': 12},
    'allowLava': true,
    'lavaLevel': -24,
    'tunnel': {
      'width': 16,
      'height': 11,
      'spacing': {'horizontal': 66, 'vertical': 40},
      'verticalWarp': .22,
    },
  },
  'Fungal caverns': {
    'depth': {'min': -52, 'max': 36},
    'cavern': {
      'size': 95,
      'height': 44,
      'coverage': .23,
      'roughness': .38,
      'pillars': {
        'spacing': 21,
        'thickness': {'min': 3, 'max': 5},
        'forms': [
          {'shape': 'UMBRELLA', 'weight': 3},
          {'shape': 'ROOTED', 'weight': 2},
          {'shape': 'TWISTED'},
        ],
      },
    },
    'tunnel': {'width': 8, 'height': 11},
  },
  'Crystal vaults': {
    'depth': {'min': -46, 'max': 35},
    'allowLava': false,
    'cavern': {
      'size': 67,
      'height': 54,
      'coverage': .27,
      'style': {'style': 'CELLULAR_HEIGHT', 'zoom': 1.4},
      'pillars': {
        'spacing': 24,
        'thickness': {'min': 3, 'max': 6},
        'forms': [
          {'shape': 'SHARDS', 'weight': 3, 'roughness': .1},
          {'shape': 'CLUSTER', 'weight': 2, 'roughness': .1},
          {
            'shape': 'SPIRAL',
            'lean': {'min': 0, 'max': .15},
          },
        ],
      },
    },
  },
  'Noise network': {
    'noise': {
      'enabled': true,
      'verticalRange': {'min': 6, 'max': 120},
      'baseDensityStyle': {'style': 'SIMPLEX', 'zoom': .8},
    },
  },
};

class CavePosition {
  final String? path;
  final int x, y, z, offset;

  /// Whether the place is still to be found, by [caveSpot].
  final bool open;
  const CavePosition(
    this.path, {
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.offset = 0,
  }) : open = false;
  const CavePosition.open(this.path, {this.offset = 0}) : x = 0, y = 0, z = 0, open = true;
}

enum CaveCell {
  rock('Rock', 0x192739),
  open('Opening', 0x83ebcf),
  pillar('Pillar', 0xefb669),
  water('Water', 0x489bff),
  lava('Lava', 0xff6935),
  palette('Palette fluid', 0xc690ff),
  rejected('Rejected pocket', 0xff81ac);

  final String title;
  final int rgb;
  const CaveCell(this.title, this.rgb);
}

enum CavePlane {
  x('Across X'),
  z('Across Z'),
  top('From above'),
  cutaway('3D cutaway');

  final String title;
  const CavePlane(this.title);
  (int, int, int) position(int u, int v, int slice) => switch (this) {
    x => (u, 63 - v, slice),
    z => (slice, 63 - v, u),
    _ => (u, slice, v),
  };
}

class CaveVolume {
  static const n = 64, total = n * n * n;
  final int x, y, z;

  /// The height of the flat ground over it. Null under the terrain of a world.
  final int? ground;
  final String seed;
  final Uint8List cells = Uint8List(total);
  final Uint16List labels = Uint16List(total);
  final List<String> biomes;
  final Float32List? density;
  CaveVolume(
    this.x,
    this.y,
    this.z,
    this.seed,
    this.biomes, {
    this.ground,
    this.density,
  });

  /// The blocks around [at] in [cave], or null once [active] is false.
  static Future<CaveVolume?> carved(IrisCarving cave, CavePosition at, WorldHeight world, bool Function() active, {int step = 1}) async {
    const int half = n ~/ 2;
    final BlockBox box = BlockBox(at.x - half * step, lowest(at.y, world), at.z - half * step,
        width: n, height: n, depth: n, step: step);
    final CaveBlocks? blocks = await cave.blocks(box, active, density: cave.dense && step == 1);
    if (blocks == null) return null;
    final CaveVolume out = CaveVolume(box.x, box.y, box.z, cave.seed, <String>['', ...cave.biomes], ground: flatGround(world), density: blocks.density);
    for (int i = 0; i < total; i++) {
      out.cells[i] = blocks.cells[i] & 15;
      out.labels[i] = blocks.cells[i] >> 4;
    }
    return out;
  }

  /// The lowest layer of a volume around the height [y].
  static int lowest(int y, WorldHeight world) => (y - n ~/ 2).clamp(world.floor, math.max(world.floor, world.ceiling - n));

  static int index(int x, int y, int z) => (y * n + z) * n + x;

  /// The same cave with only the biomes that [doc] paints itself. Iris also
  /// names the ones of the region map.
  CaveVolume painted(Json doc) {
    final Set<String> own = <String>{
      '${doc['biome'] ?? IrisCave.biome}',
      '${objectOrEmpty(objectOrEmpty(doc['cavern'])['pillars'])['biome'] ?? CavePillars.biome}',
    };
    final CaveVolume out = CaveVolume(x, y, z, seed, <String>['', ...own.difference(<String>{''})], ground: ground, density: density);
    final List<int> kept = <int>[for (final String biome in biomes) math.max(0, out.biomes.indexOf(biome))];
    out.cells.setAll(0, cells);
    for (int i = 0; i < total; i++) {
      out.labels[i] = kept[labels[i]];
    }
    return out;
  }

  factory CaveVolume.decode(Uint8List bytes, Json meta) {
    final detailed = meta['density'] == true;
    final stride = detailed ? 7 : 3;
    if (meta['size'] != n || bytes.length != total * stride) {
      throw const FormatException('Incomplete cave sample.');
    }
    final start = meta['origin'];
    final result = CaveVolume(
      start[0],
      start[1],
      start[2],
      meta['seed'],
      ['', ...List<String>.from(meta['biomes'])],
      density: detailed ? Float32List(total) : null,
    );
    final buffer = ByteData.sublistView(bytes);
    for (int i = 0; i < total; i++) {
      final k = i * stride;
      result.cells[i] = bytes[k];
      result.labels[i] = buffer.getUint16(k + 1);
      if (result.cells[i] >= CaveCell.values.length ||
          result.labels[i] >= result.biomes.length) {
        throw const FormatException('Unknown cave cell.');
      }
      if (detailed) result.density![i] = buffer.getFloat32(k + 3);
    }
    return result;
  }
  late final List<int> counts = () {
    final c = List.filled(CaveCell.values.length, 0);
    for (final value in cells) {
      c[value]++;
    }
    return c;
  }();
  late final biomeColors = [
    for (final key in biomes)
      0x535353 |
          (key.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffffff) *
                  22817 &
              0xacaeac),
  ];
  String describe(CavePlane axis, int u, int v, int slice) {
    final (a, b, c) = axis.position(u, v, slice);
    final i = index(a, b, c);
    final biome = biomes[labels[i]];
    return [
      'X ${x + a}   Y ${y + b}   Z ${z + c}',
      CaveCell.values[cells[i]].title,
      if (biome.isNotEmpty) biome,
      if (density != null) 'Density ${density![i].toStringAsFixed(3)}',
    ].join('   ·   ');
  }

  int _color(int i, String kind, CaveVolume? other) {
    if (kind == 'Biome' && labels[i] != 0) return biomeColors[labels[i]];
    if (kind == 'Density' && density != null) {
      final r = ((.5 + density![i]).clamp(0, 1) * 255).round();
      return (r << 16) | 0x4d00 | (255 - r);
    }
    if (kind == 'Difference' && other != null) {
      final here = cells[i] > 0 && cells[i] != 2,
          there = other.cells[i] > 0 && other.cells[i] != 2;
      return (here == there
              ? (here ? CaveCell.open : CaveCell.rock)
              : (here ? CaveCell.pillar : CaveCell.rejected))
          .rgb;
    }
    return CaveCell.values[cells[i]].rgb;
  }

  RegionVolume openings(String channel, {CaveVolume? other}) {
    bool visible(int cell) => cell != CaveCell.rock.index && cell != CaveCell.pillar.index;
    return RegionVolume.field(n, y, (a,b,c) {
      final i = index(a,b,c);
      if (!visible(cells[i]) &&
          !(channel == 'Difference' && other != null && visible(other.cells[i]))) {
        return 0;
      }
      return _color(i,channel,other);
    });
  }

  Pixels render(
    CavePlane axis,
    int slice, {
    String channel = 'Geometry',
    int turn = 0,
    CaveVolume? other,
    int cell = 8,
  }) {
    if (axis == CavePlane.cutaway) return _cut(slice, channel, turn, other);
    final int side = n * cell;
    final canvas = Pixels(side, side);
    final Uint32List rgba = canvas.rgba;
    for (int v = 0; v < n; v++) {
      final int row = v * cell * side;
      for (int u = 0; u < n; u++) {
        final (a, b, c) = axis.position(u, v, slice);
        final int color = Pixels.opaque(_color(index(a, b, c), channel, other));
        for (int i = row + u * cell; i < row + (u + 1) * cell; i++) {
          rgba[i] = color;
        }
      }
      for (int copy = 1; copy < cell; copy++) {
        rgba.setRange(row + copy * side, row + (copy + 1) * side, rgba, row);
      }
    }
    return canvas;
  }

  Pixels _cut(int slice, String channel, int turn, CaveVolume? other) {
    final canvas = Pixels(520, 520);
    for (int y = 0; y <= slice; y++) {
      for (int z = 0; z < n; z++) {
        for (int x = 0; x < n; x++) {
          final (a, c) = switch (turn % 4) {
            1 => (z, 63 - x),
            2 => (63 - x, 63 - z),
            3 => (63 - z, x),
            _ => (x, z),
          };
          final i = index(a, y, c);
          if (cells[i] == 0 &&
              (channel != 'Difference' ||
                  other == null ||
                  other.cells[i] == 0)) {
            continue;
          }
          if (x < 63 &&
              z < 63 &&
              y < slice &&
              cells[index(a, y + 1, c)] == cells[i] &&
              a > 0 &&
              a < 63 &&
              c > 0 &&
              c < 63 &&
              cells[i + 1] == cells[i] &&
              cells[i - 1] == cells[i] &&
              cells[i + n] == cells[i] &&
              cells[i - n] == cells[i]) {
            continue;
          }
          final rgb = _color(i, channel, other);
          int tint(double factor) => Pixels.channels(
              ((rgb >> 16) * factor).round(),
              (((rgb >> 8) & 255) * factor).round(),
              ((rgb & 255) * factor).round());
          final top = tint(1), west = tint(.72), east = tint(.51);
          final px = 260 + 4 * (x - z), py = 259 + 2 * (x + z) - 4 * y;
          for (int u = -4; u < 4; u++) {
            final edge = 2 - u.abs() ~/ 2;
            for (int v = -edge; v <= edge + 4; v++) {
              canvas.rgba[(py + v) * 520 + px + u] =
                  v <= edge ? top : (u < 0 ? west : east);
            }
          }
        }
      }
    }
    return canvas;
  }
}

/// The ground over a cave that is shown on its own.
int flatGround(WorldHeight world) => world.sea + 14;

/// A number, the middle of a range or a share.
double caveNumber(dynamic value, Object fallback) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is Json) {
    if (value.containsKey('share')) return caveNumber(value['share'], fallback);
    return (caveNumber(value['min'], fallback) +
            caveNumber(value['max'], fallback)) /
        2;
  }
  return fallback is num ? fallback.toDouble() : caveNumber(fallback, CaveValue.min);
}

/// The lowest and the highest Y of a cave. A field counts from the floor.
(double, double) caveHeights(Object? depth, Object? noise, int floor, int top) {
  if (noise is Map) {
    final Json range = objectOr(
      noise['verticalRange'],
      IrisCaveProfile.verticalRange,
    );
    return (
      floor + caveNumber(range['min'], IrisRange.min),
      floor + caveNumber(range['max'], IrisRange.max),
    );
  }
  if (depth is Map) {
    return (
      caveNumber(depth['min'], CaveDepth.min),
      caveNumber(depth['max'], CaveDepth.max),
    );
  }
  return (floor.toDouble(), top.toDouble());
}

/// The heights that [design] has under flat ground.
(double, double) caveSpan(Json design, WorldHeight world) {
  final (double from, double to) = caveHeights(design['depth'], design['noise'], world.floor, world.ceiling);
  final double low = from.clamp(world.floor, world.ceiling).toDouble();
  return (low, math.max(low, math.min(to, flatGround(world).toDouble())));
}

/// The middle of what [design] can open under flat ground.
int caveMiddle(Json design, WorldHeight world) {
  final (double low, double high) = caveSpan(design, world);
  return ((low + high) / 2).round();
}

/// The resources with a cave list of their own.
const List<String> caveHosts = <String>['dimensions', 'regions', 'biomes'];

/// A cave with the file it is in.
typedef CaveCut = (String path, Json design);

extension CaveLinks on Pack {
  Iterable<CaveCut> _cavesOf(Json host) => <CaveCut>[
        if (host['caves'] case final List<dynamic> names)
          for (final String name in names.whereType<String>())
            if (files.containsKey('caves/$name.json')) ('caves/$name.json', read('caves/$name.json')),
      ];

  /// The noise that a dimension, region or biome brings, named or inline.
  CaveCut? caveNoise(String host) {
    if (!files.containsKey(host)) return null;
    final Json doc = read(host);
    CaveCut? found;
    for (final (String path, Json design) in _cavesOf(doc)) {
      if (resolveMaterial(this, design['noise']) case final Json noise) found = (path, <String, dynamic>{...design, 'noise': noise});
    }
    if (found == null) {
      if (resolveMaterial(this, doc['caveProfile']) case final Json noise) return (host, <String, dynamic>{'noise': noise});
    }
    return found;
  }

  /// The cavern that [biome] cuts for itself. One that stands alone goes before
  /// the chambers of a tunnel network.
  CaveCut? cavernOf(String biome) {
    final List<CaveCut> caverns = <CaveCut>[
      if (files.containsKey(biome))
        for (final CaveCut cut in _cavesOf(read(biome)))
          if (cut.$2['cavern'] is Json && cut.$2['noise'] == null) cut,
    ];
    return caverns.where((CaveCut cut) => cut.$2['tunnel'] == null).firstOrNull ?? caverns.firstOrNull;
  }

  /// Everything that Iris cuts under [hosts], which come from the widest to
  /// the nearest. Where two of them cross the later one wins.
  List<CaveCut> cavesUnder(List<String> hosts) {
    CaveCut? noise;
    final Map<String, Json> shapes = <String, Json>{};
    for (final String host in hosts) {
      if (!files.containsKey(host)) continue;
      final Json doc = read(host);
      final CaveCut? own = caveNoise(host);
      if (own != null && flagOr(own.$2['noise']['enabled'], IrisCaveProfile.enabled)) noise = own;
      final Object mode = doc['caveMode'] ?? IrisDimension.caveMode;
      if (mode != IrisDimension.caveMode) shapes.clear();
      if (mode == 'DISABLE') continue;
      for (final (String path, Json design) in _cavesOf(doc)) {
        if (design['tunnel'] != null || design['cavern'] != null) shapes.putIfAbsent(path, () => design);
      }
    }
    num rank(Json design) => numberOr(design['priority'], IrisCave.priority);
    final List<(int, String, Json)> ordered = <(int, String, Json)>[
      for (final (int i, MapEntry<String, Json> shape) in shapes.entries.indexed) (i, shape.key, shape.value),
    ]..sort(((int, String, Json) a, (int, String, Json) b) {
        final int by = rank(a.$3).compareTo(rank(b.$3));
        return by == 0 ? b.$1 - a.$1 : by;
      });
    return <CaveCut>[?noise, for (final (int _, String path, Json design) in ordered) (path, design)];
  }

  Pack placeCave(String file, String owner, {String mode = IrisDimension.caveMode}) {
    if (!caveHosts.contains(owner.split('/').first) ||
        !files.containsKey(owner) ||
        !owner.endsWith('.json') ||
        !file.startsWith('caves/') ||
        !file.endsWith('.json') ||
        !files.containsKey(file) ||
        !IrisEnums.Mode.contains(mode)) {
      throw const FormatException(
        'Choose an existing cave, a valid host and a cave mode.',
      );
    }
    final target = read(owner);
    final key = file.substring('caves/'.length, file.length - 5);
    final list = target.putIfAbsent('caves', () => <dynamic>[]);
    if (list is! List) throw const FormatException('Expected a cave list.');
    final design = read(file);
    if (design.containsKey('noise')) {
      if (design['noise'] is! Json ||
          !flagOr(design['noise']['enabled'], IrisCaveProfile.enabled) ||
          design.keys.any((String key) => !const <String>{'noise', 'biome', r'$schema'}.contains(key))) {
        throw const FormatException(
          'A named noise profile must be enabled and in its own file.',
        );
      }
      if (target.containsKey('caveProfile')) {
        throw const FormatException(
          'This host already has a caveProfile setting.',
        );
      }
      for (final other in list) {
        if (other != key &&
            files.containsKey('caves/$other.json') &&
            read('caves/$other.json')['noise'] != null) {
          throw const FormatException(
            'This host already uses a noise profile.',
          );
        }
      }
    } else if (design['tunnel'] is! Json && design['cavern'] is! Json) {
      throw const FormatException(
        'Add a tunnel or cavern before assigning this cave.',
      );
    }
    if (!list.contains(key)) list.add(key);
    target['caveMode'] = mode;
    if (owner.startsWith('dimensions/')) target['carvingEnabled'] = true;
    return write(owner, target);
  }
}
