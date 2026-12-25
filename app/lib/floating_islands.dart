import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_styles.dart';
import 'iris_noise.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'placed_objects.dart' show PlacementRule;
import 'surface_layers.dart';
import 'turn.dart';
import 'water_config.dart' show flagOr, numberOr;

/// The noise of a generator, the lowest height it gives and the range above it.
typedef HillNoise = ({FieldReader noise, num low, num range});

/// One entry of `floatingChildBiomes` and the noise that shapes its islands.
class IslandKind {
  final Json row;

  /// The biome of the islands, and the one below them.
  final Json biome, parent;
  final FieldReader footprint, picker, altitude, bottom;
  final FieldReader? edge, top;
  final CaveField? warp;
  final List<HillNoise> hills;
  final int rarity, taper, lowest, highest, rise, shallowest, deepest, thickest;
  final int? floor, ceiling;
  final double threshold, taperPower, taperSway, riseShare, bottomPower, warpReach;
  final bool flat;

  IslandKind._(this.row, this.biome, this.parent, WorldHeight bounds, List<HillNoise> Function(Json biome) hillsOf, CaveStyles styles, FieldReader Function(String key, Object usual, int salt) noise)
      : footprint = noise('footprintStyle', IrisFloatingChildBiomes.footprintStyle, 0x17b),
        picker = noise('pickerStyle', IrisFloatingChildBiomes.pickerStyle, 0x2d1),
        altitude = noise('altitudeStyle', IrisFloatingChildBiomes.altitudeStyle, 0x3eb),
        bottom = noise('bottomStyle', IrisFloatingChildBiomes.bottomStyle, 0x4fe),
        edge = _number(row, 'edgeTaperVariationAmplitude', IrisFloatingChildBiomes.edgeTaperVariationAmplitude) > 0
            ? noise('edgeTaperVariationStyle', IrisFloatingChildBiomes.edgeTaperVariationStyle, 0x5e5)
            : null,
        top = _shape(row) == 'NOISE' ? noise('topShapeStyle', IrisFloatingChildBiomes.topShapeStyle, 0x6ef) : null,
        warp = row['wallWarpStyle'] == null ? null : styles.pattern(row['wallWarpStyle'], seed: 0x70f),
        hills = _shape(row) == 'BIOME' ? hillsOf(biome) : const <HillNoise>[],
        flat = _shape(row) == 'FLAT',
        rarity = math.max(1, _number(row, 'rarity', IrisFloatingChildBiomes.rarity).round()),
        threshold = _number(row, 'footprintThreshold', IrisFloatingChildBiomes.footprintThreshold).clamp(0, 1).toDouble(),
        taper = _taper(row),
        taperPower = _number(row, 'edgeTaperExponent', IrisFloatingChildBiomes.edgeTaperExponent)
            .clamp(IrisFloatingChildBiomes.edgeTaperExponentRange.min, IrisFloatingChildBiomes.edgeTaperExponentRange.max)
            .toDouble(),
        taperSway = math.max(0, math.min(
            _number(row, 'edgeTaperVariationAmplitude', IrisFloatingChildBiomes.edgeTaperVariationAmplitude),
            math.min(_taper(row) - IrisFloatingChildBiomes.edgeTaperWidthRange.min, IrisFloatingChildBiomes.edgeTaperWidthRange.max - _taper(row)))).toDouble(),
        lowest = math.max(0, _number(row, 'minHeightAboveSurface', IrisFloatingChildBiomes.minHeightAboveSurface).round() - bounds.floor),
        highest = _number(row, 'maxHeightAboveSurface', IrisFloatingChildBiomes.maxHeightAboveSurface).round() - bounds.floor,
        floor = row['minAbsoluteY'] is int ? (row['minAbsoluteY'] as int) - bounds.floor : null,
        ceiling = row['maxAbsoluteY'] is int ? (row['maxAbsoluteY'] as int) - bounds.floor : null,
        rise = math.max(0, _number(row, 'maxTopHeight', IrisFloatingChildBiomes.maxTopHeight).round()),
        riseShare = _number(row, 'topShapeAmp', IrisFloatingChildBiomes.topShapeAmp).clamp(0, 1).toDouble(),
        shallowest = math.max(0, _number(row, 'bottomDepthMin', IrisFloatingChildBiomes.bottomDepthMin).round()),
        deepest = _number(row, 'bottomDepthMax', IrisFloatingChildBiomes.bottomDepthMax).round(),
        bottomPower = math.max(.1, _number(row, 'bottomExponent', IrisFloatingChildBiomes.bottomExponent)).toDouble(),
        thickest = math.max(1, _number(row, 'maxThickness', IrisFloatingChildBiomes.maxThickness).round()),
        warpReach = math.max(0, _number(row, 'wallWarpAmplitude', IrisFloatingChildBiomes.wallWarpAmplitude)).toDouble();

  static num _number(Json row, String key, num usual) => numberOr(row[key], usual);
  static String _shape(Json row) => '${row['topShapeMode'] ?? IrisFloatingChildBiomes.topShapeMode}';
  static int _taper(Json row) => _number(row, 'edgeTaperWidth', IrisFloatingChildBiomes.edgeTaperWidth)
      .round()
      .clamp(IrisFloatingChildBiomes.edgeTaperWidthRange.min, IrisFloatingChildBiomes.edgeTaperWidthRange.max)
      .toInt();

  double get shrink => _number(row, 'objectShrinkFactor', IrisFloatingChildBiomes.objectShrinkFactor)
      .clamp(IrisFloatingChildBiomes.objectShrinkFactorRange.min, IrisFloatingChildBiomes.objectShrinkFactorRange.max)
      .toDouble();

  /// What stands on the island. Iris does not hand on the recipes of the biome.
  List<PlacementRule> objects(Pack pack) {
    List<Object?> rows(Object? raw) => raw is List<Object?> ? raw : const <Object?>[];
    final String mode = '${row['topObjectMode'] ?? IrisFloatingChildBiomes.topObjectMode}';
    return PlacementRule.of(pack, <String, dynamic>{
      'objects': <Object?>[
        if (mode != 'REPLACE' && flagOr(row['inheritObjects'], IrisFloatingChildBiomes.inheritObjects)) ...rows(biome['objects']),
        if (mode != 'INHERIT_ONLY') ...rows(row['topObjectOverrides']),
        ...rows(row['extraObjects']),
      ],
    });
  }

  /// How far from its edge an island has its full height, at most.
  int get reach => math.min(IrisFloatingChildBiomes.edgeTaperWidthRange.max.toInt(), (taper + taperSway).ceil());

  /// The share of its full height that an island has [distance] blocks from its edge.
  double _fade(int distance, int x, int z) {
    if (distance <= 1) return 0;
    final double wide = taper + (edge == null ? 0 : (edge!.at(x, z).clamp(0, 1) * 2 - 1) * taperSway);
    final double at = math.min(1.0, (distance - 1) / wide), smooth = at * at * (3 - 2 * at);
    return taperPower == 1 ? smooth : math.pow(smooth, taperPower).toDouble();
  }

  int _rise(int x, int z) => rise == 0 || flat
      ? rise
      : top != null
      ? (top!.at(x, z).clamp(0, 1) * riseShare * rise).round()
      : hills.fold(0.0, (double sum, HillNoise hill) => sum + hill.low + hill.range * hill.noise.at(x, z)).round().clamp(0, rise);
}

/// A plant of the ground, and whether it grows at a place.
typedef GroundCover = ({bool Function(int x, int z) grows, BlockPick pick});

/// The blocks of one kind of island, as FloatingIslandColumnPainter lays them.
class IslandSkin {
  final SurfaceLayers _own, _parent;
  final SurfaceLayers? _under;
  final bool _mirrored;
  final int _stone;
  final List<GroundCover> cover;

  IslandSkin(IslandKind kind, SurfaceLayers Function(Json biome) strata, this._stone, this.cover)
      : _own = strata(kind.biome),
        _parent = strata(kind.parent),
        _mirrored = kind.row['bottomPaletteMode'] == 'MIRROR_TOP',
        _under = kind.row['bottomPaletteMode'] != 'CUSTOM'
            ? null
            : strata(<String, dynamic>{'layers': kind.row['bottomPalette'] ?? const <dynamic>[]});

  bool get sloped => _own.sloped || _parent.sloped || (_under?.sloped ?? false);

  /// The blocks from [low] to [high], one call for every run from the bottom up.
  void paint(int x, int z, int low, int high, double slope, void Function(int y, int id) lay) {
    SurfaceLayers layers = _own;
    int count = layers.lay(x, z, high, slope);
    if (count == 0) count = (layers = _parent).lay(x, z, high, slope);
    // The last layer goes on to the bottom.
    int run(SurfaceLayers of, int count, int depth) {
      for (int i = 0; i < count; i++) {
        if (of.starts[i] <= high - depth) return of.blocks[i];
      }
      return count == 0 ? _stone : of.blocks[count - 1];
    }

    final SurfaceLayers? under = _under;
    if (!_mirrored && under == null) {
      int last = math.max(0, count - 1);
      while (last > 0 && layers.starts[last - 1] <= low) {
        last--;
      }
      lay(low, count == 0 ? _stone : layers.blocks[last]);
      while (--last >= 0) {
        lay(layers.starts[last], layers.blocks[last]);
      }
      return;
    }
    final int beneath = under?.lay(x, z, high, slope) ?? 0;
    int before = -1;
    for (int y = low; y <= high; y++) {
      final int up = y - low, down = high - y;
      final int id = up >= down
          ? run(layers, count, down)
          : beneath > 0
          ? run(under!, beneath, up)
          : run(layers, count, up);
      if (id != before) lay(y, before = id);
    }
  }
}

/// At most one island over every column of a region.
class IslandSheet {
  /// Which kind lies here, counted from 1, and its lowest and highest block above the floor of the world.
  final Uint8List kinds = Uint8List(FloatingIslands.size * FloatingIslands.size);
  final Uint16List low = Uint16List(FloatingIslands.size * FloatingIslands.size), high = Uint16List(FloatingIslands.size * FloatingIslands.size);
}

/// The islands over a region, as FloatingIslandSample shapes them.
class FloatingIslands {
  static const int size = 512;
  final List<IslandKind> kinds = <IslandKind>[];

  /// Merged entries can lie above each other, one in every sheet.
  final List<IslandSheet> sheets = <IslandSheet>[];

  bool over(int column) {
    for (final IslandSheet sheet in sheets) {
      if (sheet.kinds[column] != 0) return true;
    }
    return false;
  }

  /// The islands over a column with their lowest and highest blocks, the one on top last.
  List<(IslandSkin, int, int)> at(int column, List<IslandSkin> skins) => <(IslandSkin, int, int)>[
        for (final IslandSheet sheet in sheets)
          if (sheet.kinds[column] case final int kind when kind != 0) (skins[kind - 1], sheet.low[column], sheet.high[column]),
      ]..sort(((IslandSkin, int, int) a, (IslandSkin, int, int) b) => a.$3 - b.$3);

  /// Null where no biome of the region has islands. [x0] and [z0] are the first block.
  static Future<FloatingIslands?> sample(
    Pack pack,
    int seed,
    int x0,
    int z0,
    WorldHeight bounds,
    PackNoise noise,
    Uint16List surface,
    Map<int, Json> docs,
    bool Function() active,
  ) async {
    final Map<int, List<Json>> rows = <int, List<Json>>{
      for (final MapEntry<int, Json>(key: int id, value: Json doc) in docs.entries)
        if (doc['floatingChildBiomes'] case final List<dynamic> list)
          if (<Json>[for (final Object? raw in list) ?resolveMaterial(pack, raw)] case final List<Json> read when read.isNotEmpty) id: read,
    };
    if (rows.isEmpty) return null;
    final FloatingIslands islands = FloatingIslands();
    List<HillNoise> hills(Json biome) => _hills(pack, noise, biome, seed ^ 0x1c);
    final CaveStyles styles = CaveStyles.seeded(pack, noise, seed);
    for (final MapEntry<int, List<Json>>(key: int id, value: List<Json> entries) in rows.entries) {
      if (!surface.contains(id)) continue;
      final Json parent = docs[id]!;
      final List<IslandKind> kinds = <IslandKind>[
        for (final Json row in entries)
          IslandKind._(row, _target(pack, row, parent), parent, bounds, hills, styles,
              (String key, Object usual, int salt) => styles.flat(row[key], usual, seed ^ salt)),
      ];
      final int first = islands.kinds.length;
      if (first + kinds.length > 255) break;
      islands.kinds.addAll(kinds);
      final bool merged = flagOr(parent['mergeFloatingChildBiomes'], IrisBiome.mergeFloatingChildBiomes);
      while (islands.sheets.length < (merged ? kinds.length : 1)) {
        islands.sheets.add(IslandSheet());
      }
      final int margin = kinds.map((IslandKind kind) => kind.reach).reduce(math.max) + 2;
      for (int i = 0; i < kinds.length; i++) {
        await nextTurn();
        if (!active()) throw const FormatException('Estimate cancelled');
        final Uint8List mask = _mask(kinds, i, merged, margin, surface, id, x0, z0);
        _measure(mask, size + 2 * margin);
        _shape(kinds[i], first + i + 1, islands.sheets[merged ? i : 0], mask, margin, x0, z0, bounds.span);
      }
    }
    return islands.sheets.any((IslandSheet sheet) => sheet.kinds.any((int kind) => kind != 0)) ? islands : null;
  }

  static Json _target(Pack pack, Json row, Json parent) {
    final String path = 'biomes/${row['biome']}.json';
    return pack.files.containsKey(path) ? pack.read(path) : parent;
  }

  /// What the generators of [biome] add up to. Those that Iris cannot draw here are left out.
  static List<HillNoise> _hills(Pack pack, PackNoise noise, Json biome, int seed) {
    final List<HillNoise> found = <HillNoise>[];
    for (final Object? raw in layersFor(biome, 'generators')) {
      final Json? link = resolveMaterial(pack, raw);
      if (link == null || !pack.files.containsKey('generators/${link['generator']}.json')) continue;
      try {
        final num low = numberOr(link['min'], IrisBiomeGeneratorLink.min);
        found.add((
          noise: FieldReader(noise.field(pack, NoiseKind.generator, '${link['generator']}', seed)),
          low: low,
          range: numberOr(link['max'], IrisBiomeGeneratorLink.max) - low,
        ));
      } on NoiseProblem {
        continue;
      }
    }
    return found;
  }

  /// 0 where another biome or another entry has the ground, 1 in open air and 2 on an island.
  static Uint8List _mask(List<IslandKind> kinds, int own, bool merged, int margin, Uint16List surface, int id, int x0, int z0) {
    final int wide = size + 2 * margin;
    final Uint8List mask = Uint8List(wide * wide);
    final IslandKind kind = kinds[own];
    final List<double> stops = <double>[];
    if (!merged && kinds.length > 1) {
      double total = 0;
      for (final IslandKind each in kinds) {
        stops.add(total += 1 / each.rarity);
      }
    }
    final double from = stops.isEmpty || own == 0 ? 0 : stops[own - 1] / stops.last, to = stops.isEmpty ? 1 : stops[own] / stops.last;
    for (int j = 0; j < wide; j++) {
      final int z = z0 + j - margin;
      for (int i = 0; i < wide; i++) {
        final int u = i - margin, v = j - margin;
        // Beyond the region its biomes go on.
        if (u >= 0 && v >= 0 && u < size && v < size && surface[v * size + u] != id) continue;
        final int x = x0 + u;
        if (stops.isNotEmpty) {
          final double pick = kinds.first.picker.at(x, z).clamp(0, 1).toDouble();
          if (pick < from || pick >= to && to < 1) continue;
        }
        mask[j * wide + i] = kind.footprint.at(x, z) > kind.threshold ? 2 : 1;
      }
    }
    // A single hole in an island closes.
    for (int j = 1; j < wide - 1; j++) {
      for (int i = 1; i < wide - 1; i++) {
        final int k = j * wide + i;
        if (mask[k] != 1) continue;
        int sides = 0;
        for (final int step in <int>[-1, 1, -wide, wide]) {
          if (mask[k + step] == 2) sides++;
        }
        if (sides < 3) continue;
        for (final int step in <int>[-wide - 1, -wide + 1, wide - 1, wide + 1]) {
          if (mask[k + step] == 2) sides++;
        }
        if (sides >= 7) mask[k] = 3;
      }
    }
    return mask;
  }

  /// Turns the mask into the number of blocks to the nearest edge.
  static void _measure(Uint8List mask, int wide) {
    for (int i = 0; i < mask.length; i++) {
      mask[i] = mask[i] > 1 ? 255 : 0;
    }
    for (int j = 0; j < wide; j++) {
      for (int i = 0; i < wide; i++) {
        final int k = j * wide + i;
        int near = mask[k];
        if (near == 0) continue;
        if (i > 0) near = math.min(near, mask[k - 1] + 1);
        if (j > 0) {
          near = math.min(near, mask[k - wide] + 1);
          if (i > 0) near = math.min(near, mask[k - wide - 1] + 1);
          if (i < wide - 1) near = math.min(near, mask[k - wide + 1] + 1);
        }
        mask[k] = near;
      }
    }
    for (int j = wide - 1; j >= 0; j--) {
      for (int i = wide - 1; i >= 0; i--) {
        final int k = j * wide + i;
        int near = mask[k];
        if (near == 0) continue;
        if (i < wide - 1) near = math.min(near, mask[k + 1] + 1);
        if (j < wide - 1) {
          near = math.min(near, mask[k + wide] + 1);
          if (i < wide - 1) near = math.min(near, mask[k + wide + 1] + 1);
          if (i > 0) near = math.min(near, mask[k + wide - 1] + 1);
        }
        mask[k] = near;
      }
    }
  }

  static void _shape(IslandKind kind, int number, IslandSheet sheet, Uint8List distance, int margin, int x0, int z0, int span) {
    final int wide = size + 2 * margin;
    for (int v = 0; v < size; v++) {
      for (int u = 0; u < size; u++) {
        final int k = (v + margin) * wide + u + margin, away = distance[k];
        if (away < 2 || away == 2 && !_supported(distance, k, wide)) continue;
        final int x = x0 + u, z = z0 + v;
        final double fade = kind._fade(away, x, z);
        if (fade <= 0) continue;
        final int middle = kind.lowest + (kind.altitude.at(x, z).clamp(0, 1) * math.max(0, kind.highest - kind.lowest)).round();
        final int full = kind._rise(x, z);
        final int spare = math.max(0, kind.deepest - kind.shallowest);
        final double depth = kind.shallowest + math.pow(kind.bottom.at(x, z).clamp(0, 1), kind.bottomPower) * spare.toDouble();
        int above = (full * fade).round(), below = (depth * fade).round();
        if (above == 0 && below == 0) {
          if (depth > 0) {
            below = 1;
          } else if (full > 0) {
            above = 1;
          } else {
            continue;
          }
        }
        int top = middle + above, base = middle - below;
        if (kind.floor case final int floor?) base = math.max(base, floor);
        if (kind.ceiling case final int ceiling?) top = math.min(top, ceiling);
        base = math.max(0, base);
        top = math.min(top, span - 1);
        if (top < base) continue;
        base = math.max(base, top - kind.thickest + 1);
        final int column = v * size + u;
        if (kind.warp case final CaveField warp? when away <= kind.warpReach * fade + 1) {
          bool solid(int y) {
            final double reach = kind.warpReach * fade;
            final double dx = (warp(x, y, z, 0) * 2 - 1) * reach, dz = (warp(x + 1987, y, z + 2341, 0) * 2 - 1) * reach;
            return kind.footprint.near(x + dx, z + dz) > kind.threshold;
          }

          while (base <= top && !solid(base)) {
            base++;
          }
          while (base <= top && !solid(top)) {
            top--;
          }
          if (top < base) continue;
        }
        sheet.kinds[column] = number;
        sheet.low[column] = base;
        sheet.high[column] = top;
      }
    }
  }

  static bool _supported(Uint8List distance, int k, int wide) {
    for (int dz = -wide; dz <= wide; dz += wide) {
      for (int dx = -1; dx <= 1; dx++) {
        if (distance[k + dz + dx] > 2) return true;
      }
    }
    return false;
  }
}
