import 'dart:math' as math;

import 'atlas.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'water_config.dart';

/// Only cells that reached the final generated volume are projected back
/// onto Rivers. Keep this snapshot with its owning preview and seed.
class CaveWater {
  final int x, z;
  final columns = <int, String>{};
  CaveWater(this.x, this.z);

  /// Project occupied columns into a zoomed-out map. A single lava
  /// column must remain visible even when the pixel also contains water.
  Map<int, String> overview(double left, double top, int size, double step) {
    assert(step > 1);
    final result = <int, String>{};
    final dx = x - left, dz = z - top;
    if (dx >= size * step || dz >= size * step || dx <= -512 || dz <= -512) {
      return result;
    }
    columns.forEach((column, block) {
      final i = ((dx + column % 512) / step).floor();
      final j = ((dz + column ~/ 512) / step).floor();
      if (i < 0 || i >= size || j < 0 || j >= size) return;
      final key = j * size + i;
      if (block == 'minecraft:lava' || !result.containsKey(key)) {
        result[key] = block;
      }
    });
    return result;
  }

  String? at(int worldX, int worldZ) {
    final u = worldX - x, v = worldZ - z;
    if (u < 0 || v < 0 || u >= 512 || v >= 512) return null;
    return columns[v * 512 + u];
  }
}

typedef CaveRun = (int, int, int);

/// Estimate standing pools from the offline cave sketch. One sampled
/// column covers four by four blocks. Grow a level surface from the
/// lowest floor until a spill, open boundary or configured limit.
Map<int, CaveRun> fillCavePools(
  Map<int, List<CaveRun>> gaps,
  Pack pack,
  Json dimension,
  int worldFloor,
  int seed,
  int Function(String) register,
  String? Function(int) policy,
) {
  final placed = <int, CaveRun>{};
  final hydro = objectOrEmpty(dimension['hydrology']);
  final pools = objectOrEmpty(objectOrEmpty(hydro['underground'])['cavePools']);
  final density =
      numberOr(hydro['density'], IrisHydrology.density) *
      numberOr(pools['density'], IrisCavePools.density);
  if (gaps.isEmpty ||
      !flagOr(hydro['enabled'], IrisHydrology.enabled) ||
      density <= 0 ||
      !flagOr(pools['enabled'], IrisCavePools.enabled) ||
      !mantleWaterEnabled(dimension)) {
    return placed;
  }
  final maxArea = numberOr(pools['maxArea'], IrisCavePools.maxArea);
  final minArea = numberOr(pools['minArea'], IrisCavePools.minArea);
  final depth = numberOr(pools['maxDepth'], IrisCavePools.maxDepth)
      .round()
      .clamp(IrisCavePools.maxDepthRange.min, IrisCavePools.maxDepthRange.max)
      .toInt();
  final radius = numberOr(
    pools['radius'],
    IrisCavePools.radius,
  ).clamp(IrisCavePools.radiusRange.min, IrisCavePools.radiusRange.max);
  const List<num> usual = IrisCavePools.freeboard;
  final List<dynamic> freeboard = switch (pools['freeboard']) {
    final List<dynamic> pair when pair.length == 2 => pair,
    _ => usual,
  };
  // Iris wants the freeboard below the depth.
  final int driest = depth - 1;
  final int low = numberOr(freeboard.first, usual.first).round().clamp(0, driest);
  final int high = numberOr(freeboard.last, usual.last).round().clamp(low, driest);
  final cutoff =
      numberOr(pools['deepFluidMaxY'], IrisCavePools.deepFluidMaxY) -
      worldFloor;
  final blocks = <String, int>{};
  for (final profile in waterRows(hydro, 'fluids')) {
    final palette = resolveMaterial(pack, profile['palette'])?['palette'];
    if (palette is! List || palette.isEmpty) continue;
    final row = resolveMaterial(pack, palette.first);
    if (row == null || row['block'] is! String) continue;
    final key = resolveBlock(pack, blockWithState(row)).key.split('[').first;
    if (profile['name'] != null && profile['name'] is! String) continue;
    if (key == 'minecraft:water' || key == 'minecraft:lava') {
      blocks[profile['name'] ?? IrisFluidProfile.name] = register(key);
    }
  }
  if (blocks.isEmpty) return placed;
  // Do not select a second site on the same flat floor.
  final visited = <(int, int)>{};
  for (final entry in gaps.entries) {
    final site = entry.key;
    for (final (base, ceiling, material) in entry.value) {
      if (material != 0 ||
          ceiling <= base + 1 ||
          placed.containsKey(site) ||
          visited.contains((site, base))) {
        continue;
      }
      final override = policy(site);
      final deep =
          override == null && pools['deepFluid'] != null && base <= cutoff;
      final fluid =
          blocks[override ??
              (deep
                  ? pools['deepFluid']
                  : pools['fluid'] ?? IrisCavePools.fluid)];
      if (fluid == null) continue;
      final layers = <Map<int, CaveRun>>[];
      for (var level = base; level < base + depth; level++) {
        if (deep && level > cutoff) break;
        final cells = <int, CaveRun>{};
        final pending = [site], seen = <int>{};
        bool spill = false;
        while (pending.isNotEmpty && !spill) {
          final i = pending.removeLast();
          if (!seen.add(i)) continue;
          final run = gaps[i]
              ?.where((r) => r.$1 <= level && r.$2 > level)
              .firstOrNull;
          if (run == null) continue;
          if (level == base && run.$1 == base) visited.add((i, base));
          final x = i % 128, z = i ~/ 128;
          if (run.$1 < base ||
              run.$3 != 0 ||
              run.$2 <= level + 1 ||
              placed.containsKey(i) ||
              x == 0 ||
              x == 127 ||
              z == 0 ||
              z == 127 ||
              (x - site % 128).abs() * 4 > radius ||
              (z - site ~/ 128).abs() * 4 > radius ||
              (cells.length + 1) * 16 > maxArea) {
            spill = true;
            break;
          }
          cells[i] = run;
          pending.addAll([i - 1, i + 1, i - 128, i + 128]);
        }
        if (spill || cells.isEmpty) break;
        layers.add(cells);
      }
      if (layers.isEmpty) continue;
      final random = math.Random(seed ^ site * 65537 ^ base);
      final height = layers.length - low - random.nextInt(high - low + 1);
      if (height <= 0) continue;
      final pool = layers[height - 1];
      if (pool.length * 16 < minArea ||
          random.nextDouble() >= density * pool.length) {
        continue;
      }
      for (final cell in pool.entries) {
        final runs = gaps[cell.key]!;
        final (y, end, _) = cell.value;
        final wet = placed[cell.key] = (y, base + height, fluid);
        final index = runs.indexOf(cell.value);
        runs[index] = (base + height, end, 0);
        runs.insert(index, wet);
      }
      break;
    }
  }
  return placed;
}
