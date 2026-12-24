import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'cave_pillars.dart';
import 'iris_engine.dart' show AquiferPockets, CavernShape, NamedCaveFluid, PillarStand, PillarStands;
import 'iris_options.dart';
import 'iris_values.dart';
import 'materials.dart' show resolveMaterial;
import 'noise.dart' show SmoothNoise;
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
  const CavePosition(
    this.path, {
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.offset = 0,
  });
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
  final bool exact;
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
    this.exact = false,
    this.density,
  });
  static int index(int x, int y, int z) => (y * n + z) * n + x;

  /// The same cave with only the biomes that [doc] paints itself. Iris also
  /// names the ones of the region map.
  CaveVolume painted(Json doc) {
    final Set<String> own = <String>{
      '${doc['biome'] ?? IrisCave.biome}',
      '${objectOrEmpty(objectOrEmpty(doc['cavern'])['pillars'])['biome'] ?? CavePillars.biome}',
    };
    final CaveVolume out = CaveVolume(x, y, z, seed, <String>['', ...own.difference(<String>{''})], exact: exact, density: density);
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
      exact: true,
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

/// The ground that a cave sketch lies under.
int sketchGround(WorldHeight world) => world.sea + 14;

/// A construction sketch shows clearances, relative dimensions, fluids and
/// pillar geometry. Actual spatial distribution comes from CavePreview.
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

/// The height that a sample of [design] is taken around: the middle of the depths that the world has.
int caveMiddle(Json design, WorldHeight world) => _middle(design['depth'], design['noise'], world).round();

double _middle(Object? depth, Object? noise, WorldHeight world) {
  final (double from, double to) = caveHeights(depth, noise, world.floor, world.ceiling);
  final double low = math.max(from, world.floor.toDouble()), high = math.max(low, math.min(to, world.ceiling.toDouble()));
  return (low + (noise is Map || depth == null ? math.min(high, sketchGround(world)) : high)) / 2;
}

CaveVolume caveSketch(
  Json doc,
  Json dimension,
  CavePosition p,
  int seed, {
  Pack? pack,
  int horizontalStep=1,
  bool Function(int x, int z)? within,
}) {
  final world = WorldHeight.read(dimension, pack);
  final floor = world.floor, top = world.ceiling;
  final double surface = sketchGround(world).toDouble();
  final depth = doc['depth'], room = doc['cavern'], tube = doc['tunnel'];
  final noise = doc['noise'];
  final (double low, double high) = caveHeights(depth, noise, floor, top);
  final double center = _middle(depth, noise, world);
  final biome = '${doc['biome'] ?? IrisCave.biome}';
  final salt = seed + p.offset + caveNumber(doc['seed'], 0).round();
  final pillars = room is Map ? room['pillars'] : null;
  final PillarField? field = PillarField.of(pillars, salt);
  final out = CaveVolume(
    p.x - 32*horizontalStep,
    (p.y - 32).clamp(floor, math.max(floor, top - 64)),
    p.z - 32*horizontalStep,
    '$salt',
    ['', biome, if (field != null && field.painted) field.biome],
    density: noise is Map ? Float32List(CaveVolume.total) : null,
  );
  final fade = math.max(.01, caveNumber(doc['fade'], IrisCave.fade));
  final cover = flagOr(doc['opensToSurface'], IrisCave.opensToSurface)
      ? 0
      : caveNumber(doc['surfaceClearance'], IrisCave.surfaceClearance);
  final verticalFade = math.max(.01, caveNumber(doc['ceilingFade'], IrisCave.ceilingFade));
  final spacing = pillars is Map
      ? math.max(1.0, caveNumber(pillars['spacing'], CavePillars.spacing))
      : CavePillars.spacing;
  final thickness = pillars is Map
      ? caveNumber(pillars['thickness'], CavePillars.thickness)
      : CavePillars.thickness;
  final flare = pillars is Map
      ? caveNumber(pillars['flare'], CavePillars.flare)
      : CavePillars.flare;
  final width = room is Map
      ? math.max(2.0, caveNumber(room['size'], CaveCavern.size))
      : CaveCavern.size;
  final roomH = room is Map
      ? caveNumber(room['height'], CaveCavern.height)
      : CaveCavern.height;
  final rough = room is Map ? caveNumber(room['roughness'], CaveCavern.roughness) : 0.0;
  final coverage = room is Map ? caveNumber(room['coverage'], CaveCavern.coverage) : 0.0;
  final int terrace = room is Map ? caveNumber(room['terraces'], CaveCavern.terraces).round() : 0;
  final tubeW = tube is Map ? caveNumber(tube['width'], CaveTunnel.width) : 0.0;
  final tubeH = tube is Map ? caveNumber(tube['height'], tubeW) : 0.0;
  final gap = tube is Map && tube['spacing'] is Map
      ? math.max(1.0, caveNumber(tube['spacing']['horizontal'], CaveTunnelSpacing.horizontal))
      : CaveTunnelSpacing.horizontal.toDouble();
  final level = caveNumber(doc['fluidLevel'], surface - 14);
  final lava = caveNumber(
    doc['lavaLevel'],
    floor + numberOr(dimension['caveLavaHeight'], IrisDimension.caveLavaHeight),
  );
  final fluid = switch (doc['fluid']) {
    'LAVA' => 4,
    'WATER' => 3,
    _ => 5,
  };
  final double bias = noise is Map ? caveNumber(noise['thresholdBias'], IrisCaveProfile.thresholdBias) : 0.0;
  final bool carves = noise is Map && flagOr(noise['enabled'], IrisCaveProfile.enabled);
  final bool burns = flagOr(doc['allowLava'], IrisCave.allowLava);
  final shift = salt * .001;
  double sq(double d) => d * d;
  double dist(double v, double step) => (v + step / 2) % step - step / 2;
  double sway(double x, double z) => math.sin((x + z) * .08 + shift) * 3;
  double rise(double x, double z) => math.sin(x * .095 + shift) * 4 + math.cos(z * .08) * 2;
  double envelope(double y) => math
      .min(math.min((y - low) / fade, (high - y) / fade), (surface - cover - y) / verticalFade)
      .clamp(0.0, 1.0);
  double extentAt(double x, double z) {
    final double dx = dist(x + sway(x, z), width * 1.36), dz = dist(z - sway(x, z), width * 1.36);
    final double basin = 1 - 4 * (sq(dx) + sq(dz)) / (width * width * math.max(.01, .74 + coverage));
    return math.sqrt(basin.clamp(0, 1)) * roomH * .5;
  }

  // A step is level ground: what lies over its riser must be open down to it.
  double groundUnder(int y) {
    if (terrace < 1) return y.toDouble();
    final int above = (y - salt) % terrace;
    return y - above + above * CavernShape.RISER_SHARE;
  }

  bool hollowAt(int y, double middle, double extent) {
    bool open(double y) => (y - middle).abs() < extent * envelope(y);
    return open(y.toDouble()) && (terrace < 1 || open(groundUnder(y)));
  }

  final Uint8List hollow = field == null ? Uint8List(0) : Uint8List(CaveVolume.total);
  for (int k = 0; k < 64; k++) {
    final double z = (out.z + k * horizontalStep).toDouble();
    for (int i = 0; i < 64; i++) {
      if (within?.call(out.x + i * horizontalStep, out.z + k * horizontalStep) == false) continue;
      final double x = (out.x + i * horizontalStep).toDouble();
      final double extent = extentAt(x, z), slope = rise(x, z);
      final double distance = field != null
          ? double.infinity
          : math.sqrt(sq(dist(x + sway(x, z) * .3, spacing)) + sq(dist(z, spacing)));
      final double horizontal = dist(z + math.sin(x * .082 + shift) * 9, gap).abs();
      final double cross = dist(x + math.sin(z * .065 + shift) * 6, gap).abs();
      for (int j = 0; j < 64; j++) {
        final y = out.y + j;
        final n = CaveVolume.index(i, j, k);
        final double fit = envelope(y.toDouble());
        if (fit <= 0) continue;
        final dy = (y - center - slope * rough).abs();
        bool cut = false, pillar = false;
        if (carves) {
          final d =
              (math.sin(x * .167 + shift) +
                  math.cos(y * .27 + z * .12) +
                  math.sin(z * .144 + x * .058)) /
              3;
          out.density![n] = d;
          cut = d * fit > bias;
        }
        bool inRoom = false;
        if (room is Map && coverage > 0 && hollowAt(y, center + slope * rough, extent)) {
          inRoom = true;
          pillar =
              pillars is Map &&
              distance <
                  thickness *
                      .5 *
                      (1 +
                          (flare - 1) * math.pow(dy / math.max(.1, extent), 3));
          cut = !pillar;
        }
        if (tube is Map &&
            tubeW > 0 &&
            tubeH > 0 &&
            (sq(math.min(horizontal, cross) / tubeW) +
                        sq((y - center - slope) / tubeH)) *
                    4 <
                fit) {
          cut = true;
          pillar = inRoom = false;
        }
        if (field != null && inRoom) hollow[n] = 1;
        out.cells[n] = pillar
            ? 2
            : !cut
            ? 0
            : burns && y <= lava
            ? 4
            : 1;
        if (cut && biome.isNotEmpty) out.labels[n] = 1;
      }
    }
  }
  final int bottom = math.max(floor, low.floor()), roof = math.min(top, high.ceil());
  List<CaveRoom> rooms(double x, double z) {
    final double extent = extentAt(x, z), middle = center + rise(x, z) * rough;
    final List<CaveRoom> found = <CaveRoom>[];
    double? start;
    for (int y = bottom; y <= roof; y++) {
      final bool open = y < roof && hollowAt(y, middle, extent);
      if (open) {
        start ??= y - .5;
      } else if (start != null) {
        found.add((start, y - .5));
        start = null;
      }
    }
    return found;
  }

  if (field != null) _stand(out, field, hollow, rooms, salt, horizontalStep);
  if (flagOr(doc['allowFluid'], IrisCave.allowFluid)) {
    final double deepest = surface - caveNumber(doc['fluidMinDepthBelowSurface'], IrisCave.fluidMinDepthBelowSurface);
    _pockets(out, math.min(level, deepest).floor(), level, fluid, salt, horizontalStep,
        settles: flagOr(doc['fluidRequiresFloor'], IrisCave.fluidRequiresFloor));
  }
  return out;
}

/// Sets the pillars of [field] into the open cells marked in [hollow].
void _stand(CaveVolume out, PillarField field, Uint8List hollow, List<CaveRoom> Function(double x, double z) rooms, int salt, int horizontalStep) {
  double sq(double d) => d * d;
  final SmoothNoise roughness = SmoothNoise(salt, PillarStands.UNEVENNESS_BLOCKS);
  final double span = 64.0 * horizontalStep, reach = field.margin;
  for (final PillarStand stand in field.near(out.x.toDouble(), out.z.toDouble(), span, span, rooms)) {
    final double away = stand.reach() + reach;
    int from(double at, int origin) => math.max(0, ((at - away - origin) / horizontalStep).ceil());
    int to(double at, int origin) => math.min(63, ((at + away - origin) / horizontalStep).floor());
    for (int k = from(stand.z(), out.z); k <= to(stand.z(), out.z); k++) {
      final double z = (out.z + k * horizontalStep).toDouble();
      for (int i = from(stand.x(), out.x); i <= to(stand.x(), out.x); i++) {
        final double x = (out.x + i * horizontalStep).toDouble();
        if (sq(x - stand.x()) + sq(z - stand.z()) > away * away) continue;
        for (int j = 0; j < 64; j++) {
          final int n = CaveVolume.index(i, j, k);
          if (hollow[n] == 0) continue;
          final double y = (out.y + j).toDouble();
          final double outside = stand.outside(x, y, z, roughness.at(x, y, z));
          if (outside <= 0) {
            out.cells[n] = CaveCell.pillar.index;
            out.labels[n] = field.painted ? 2 : 0;
          } else if (out.cells[n] != CaveCell.pillar.index && field.paints(stand, outside, y)) {
            out.labels[n] = 2;
          }
        }
      }
    }
  }
}

/// Fills smooth pockets of a cave up to [top]. A fluid that [settles] stays
/// only in small basins with a floor.
void _pockets(CaveVolume out, int top, double level, int fluid, int salt, int horizontalStep, {required bool settles}) {
  const int n = CaveVolume.n;
  final SmoothNoise noise = SmoothNoise(salt ^ fluid);
  final int layers = math.min(n, top - out.y + 1);
  for (int j = 0; j < layers; j++) {
    final double spans = ((level - out.y - j) / AquiferPockets.DEPTH_SPAN_BLOCKS).clamp(0, AquiferPockets.MOST_DEPTH_SPANS);
    final double cutoff = AquiferPockets.CUTOFF_AT_FLUID_HEIGHT + spans * AquiferPockets.CUTOFF_RISE_PER_DEPTH_SPAN;
    for (int k = 0; k < n; k++) {
      for (int i = 0; i < n; i++) {
        final int cell = CaveVolume.index(i, j, k);
        if (out.cells[cell] != CaveCell.open.index) continue;
        final double pocket = noise.at((out.x + i * horizontalStep) / AquiferPockets.POCKET_SPACING_BLOCKS,
            (out.y + j) / AquiferPockets.POCKET_VERTICAL_SPACING_BLOCKS, (out.z + k * horizontalStep) / AquiferPockets.POCKET_SPACING_BLOCKS);
        if (pocket > cutoff) out.cells[cell] = fluid;
      }
    }
  }
  if (!settles) return;
  final int most = NamedCaveFluid.MAX_POOL_CELLS ~/ (horizontalStep * horizontalStep);
  bool solid(int cell) => out.cells[cell] == CaveCell.rock.index || out.cells[cell] == CaveCell.pillar.index;
  final List<int> refused = <int>[];
  for (int j = 0; j < layers; j++) {
    final Uint8List seen = Uint8List(n * n);
    for (int start = 0; start < n * n; start++) {
      if (seen[start] != 0 || out.cells[j * n * n + start] != fluid) continue;
      final List<int> basin = <int>[start];
      bool holds = j > 0;
      seen[start] = 1;
      for (int at = 0; at < basin.length; at++) {
        final int here = basin[at], i = here % n, k = here ~/ n;
        if (holds && !solid((j - 1) * n * n + here)) holds = false;
        for (final (int a, int c) in <(int, int)>[(i - 1, k), (i + 1, k), (i, k - 1), (i, k + 1)]) {
          if (a < 0 || c < 0 || a >= n || c >= n) continue;
          final int next = c * n + a, cell = j * n * n + next;
          if (solid(cell)) continue;
          if (out.cells[cell] != fluid) {
            holds = false;
          } else if (seen[next] == 0) {
            seen[next] = 1;
            basin.add(next);
          }
        }
      }
      if (!holds || basin.length > most) refused.addAll(basin.map((int cell) => j * n * n + cell));
    }
  }
  for (final int cell in refused) {
    out.cells[cell] = CaveCell.rejected.index;
  }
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
