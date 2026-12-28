part of 'live_region.dart';

/// The ground under an object that sets its height.
enum Footing { center, lowest, highest }

/// Every placement mode of Iris. The ones on the center also move the object
/// or the ground, which this sketch leaves out.
const Map<String, Footing> placeModes = <String, Footing>{
  'CENTER_HEIGHT': Footing.center,
  'MAX_HEIGHT': Footing.highest,
  'FAST_MAX_HEIGHT': Footing.highest,
  'MIN_HEIGHT': Footing.lowest,
  'FAST_MIN_HEIGHT': Footing.lowest,
  'STILT': Footing.highest,
  'FAST_STILT': Footing.highest,
  'MIN_STILT': Footing.lowest,
  'FAST_MIN_STILT': Footing.lowest,
  'CENTER_STILT': Footing.center,
  'ERODE_STILT': Footing.highest,
  'ORGANIC_STILT': Footing.center,
  'CEILING_HANG': Footing.center,
  'VACUUM': Footing.center,
  'VACUUM_HIGH': Footing.center,
  'VACUUM_FAST': Footing.center,
  'VACUUM_ORGANIC': Footing.center,
  'VACUUM_WAVY': Footing.center,
  'PAINT': Footing.center,
  'FLOATING': Footing.center,
  'STRUCTURE_PIECE': Footing.center,
};

/// A lightweight placement sample. The desktop worker evaluates the full
/// Iris rules, including biome transitions and rotations.
Future<Map<int, List<int>>> _placeObjects(
  RegionInput source,
  Map<String, Uint8List> files,
  bool Function() active,
  Map<int, List<PlacementRule>> placements,
  Uint16List surface,
  Uint16List regions,
  Int32List water,
  int Function(int, int) ground,
  int Function(String) register,
  int top,
  Map<int, int> dryMaterials,
  void Function()? onSampled,
  double Function(PlacementRule rule, int chunk) share,
  bool Function(PlacementRule rule, int u, int v) stands, [
  IslandSheet? islands,
  List<double> shrinks = const <double>[],
]) async {
  final columns = <int, List<int>>{};
  if (placements.values.every((rows) => rows.isEmpty)) return columns;
  final pack = source.pack;
  final PlacedModels models = PlacedModels(pack, files);
  // One material for each block of a model.
  final Map<PlacedModel, Int32List> materials = <PlacedModel, Int32List>{};
  final Map<String, int> memo = <String, int>{};
  final spaced = <String, List<(int, int, int)>>{};
  // The unpaired sketch keeps both sides of a comparison in browser memory.
  // Sample whole objects across the region for exceptionally dense designs.
  // The draft and the engine still receive the original density.
  const targetCells = 512 * 512 * 8;
  var remaining = targetCells * 2;
  var limited = false;
  void sampled() {
    if (!limited) onSampled?.call();
    limited = true;
  }

  // Blocks that can hold water hold the water they stand in.
  int resolve(String block) {
    final BlockAppearance resolved = resolveBlock(pack, block);
    final String name = resolved.id.split(':').last;
    if (resolved.states.containsKey('waterlogged') ||
        const <String>['_stairs', '_slab', '_fence', '_wall', '_leaves', '_trapdoor'].any(name.endsWith)) {
      final int wet = register(
        resolveBlock(pack, block, {'waterlogged': 'true'}).key,
      );
      dryMaterials[wet] = register(
        resolveBlock(pack, block, {'waterlogged': 'false'}).key,
      );
      return wet;
    }
    return register(resolved.key);
  }

  // Keep a separate random stream for each chunk and rule. Adding an object
  // should not shuffle all the existing trees in the comparison.
  final clock = Stopwatch()..start();
  for (int x = 0; x < 512; x += 16) {
    for (int z = 0; z < 512; z += 16) {
      final i = (z + 8) * 512 + x + 8;
      final Map<int, List<int>> aloft = <int, List<int>>{};
      if (islands != null) {
        for (int k = 0; k < 256; k++) {
          final int column = (z + k ~/ 16) * 512 + x + k % 16, kind = islands.kinds[column];
          if (kind != 0) (aloft[kind] ??= <int>[]).add(column);
        }
      }
      for (final id in islands != null ? aloft.keys : [surface[i], if (regions[i] != surface[i]) regions[i]]) {
        final List<int>? spots = aloft[id];
        final rows = placements[id];
        if (rows == null) continue;
        for (final (index, rule) in rows.indexed) {
          if (!rule.onSurface) continue;
          final key = rule.names.join(',');
          final separation = rule.separation;
          final requested = separation > 0 ? 1 : rule.density;
          if (requested < 1) continue;
          final n = math.min(requested, 256);
          final salt =
              source.seed ^
              ((source.x + x ~/ 16) * 73856093) ^
              ((source.z + z ~/ 16) * 19349663) ^
              (index * 83492791) ^
              (id * 65537);
          final random = math.Random(salt);
          final chance = rule.chance * share(rule, z * 2 + x ~/ 16);
          if (random.nextDouble() >= chance) {
            continue;
          }
          if (requested > n) sampled();
          late final thinning = math.Random(salt ^ 0x49a3f);
          final bool under = rule.underwater, afloat = rule.afloat;
          final mode = rule.mode;
          final Footing footing = placeModes[mode] ?? Footing.center;
          for (int j = 0; j < n; j++) {
            if (clock.elapsedMilliseconds >= 9) {
              await nextTurn();
              if (!active()) throw const FormatException('Estimate cancelled');
              clock.reset();
            }
            int u, v;
            if (spots == null) {
              u = x + random.nextInt(16) + rule.dx;
              v = z + random.nextInt(16) + rule.dz;
            } else {
              final int spot = spots[random.nextInt(spots.length)];
              u = spot % 512;
              v = spot ~/ 512;
            }
            if (u < 0 || u >= 512 || v < 0 || v >= 512) continue;
            final base = ground(u, v), wet = water[v * 512 + u];
            if (mode != 'FLOATING' &&
                (base < 0 || (wet > base) != (under || afloat) || !stands(rule, u, v))) {
              continue;
            }
            final anchors = spaced.putIfAbsent(key, () => []);
            if (separation > 0 &&
                anchors.any((a) {
                  final r = math.max(a.$3, separation);
                  final x = u - a.$1, z = v - a.$2;
                  return x * x + z * z < r * r;
                })) {
              continue;
            }
            final object = models.load(
              rule.names[random.nextInt(rule.names.length)],
              random,
              mirrored: rule.mirrored,
              size: spots == null ? 1 : shrinks[id - 1],
            );
            if (object == null) continue;
            // Iris wants the whole object over one island that is nearly flat below it.
            if (spots != null &&
                object.stand.columns.any(((int, int) part) {
                  final int a = u + part.$1, b = v + part.$2;
                  if (a < 0 || a >= 512 || b < 0 || b >= 512) return true;
                  return islands!.kinds[b * 512 + a] != id || (ground(a, b) - base).abs() > 4;
                })) {
              continue;
            }
            final cost = object.voxels.length;
            final span =
                math.min(512, object.right - object.left + 1) *
                math.min(512, object.far - object.near + 1);
            final demand = n * chance * math.max(cost, span) * 1024;
            if (remaining < cost ||
                (demand > targetCells &&
                    thinning.nextDouble() * demand > targetCells)) {
              sampled();
              continue;
            }
            int height(int a, int b) => afloat
                ? math.max(ground(a, b), water[b * 512 + a])
                : ground(a, b);
            var anchor = height(u, v);
            if (spots == null && footing != Footing.center) {
              for (
                int bx = math.max(0, u + object.left);
                bx <= math.min(511, u + object.right);
                bx++
              ) {
                for (
                  int bz = math.max(0, v + object.near);
                  bz <= math.min(511, v + object.far);
                  bz++
                ) {
                  final sample = height(bx, bz);
                  anchor = footing == Footing.lowest
                      ? math.min(anchor, sample)
                      : math.max(anchor, sample);
                }
              }
            }
            if (spots != null) {
              u -= object.stand.x;
              v -= object.stand.z;
            }
            int offset = spots == null ? rule.dy + object.raised : 1 - object.stand.low;
            if (spots == null && rule.lift != 0) offset += random.nextInt(rule.lift.abs() + 1) * rule.lift.sign;
            if (mode == 'FLOATING') {
              anchor = 0;
            } else if (under && anchor + offset + object.high >= wet) {
              continue;
            }
            if (separation > 0) anchors.add((u, v, separation));
            final stilt = spots == null && mode.endsWith('STILT');
            final List<Voxel> voxels = object.voxels;
            final Int32List resolved = materials.putIfAbsent(
              object,
              () => Int32List(object.blocks.length)..fillRange(0, object.blocks.length, -1),
            );
            for (int cell = 0; cell < voxels.length; cell++) {
              final Voxel block = voxels[cell];
              final int slot = object.slots[cell];
              if ((cell + 1) % 4096 == 0 && clock.elapsedMilliseconds >= 9) {
                await nextTurn();
                if (!active()) {
                  throw const FormatException('Estimate cancelled');
                }
                clock.reset();
              }
              final bx = u + block.x, bz = v + block.z;
              if (bx < 0 ||
                  bx >= 512 ||
                  bz < 0 ||
                  bz >= 512 ||
                  object.empty[slot]) {
                continue;
              }
              final level =
                  (mode == 'PAINT' ? height(bx, bz) : anchor) +
                  offset +
                  block.y;
              final floor = ground(bx, bz);
              if (level < 1 || level > top) continue;
              final column = bz * 512 + bx;
              int material = resolved[slot];
              if (material < 0) resolved[slot] = material = memo.putIfAbsent(block.block, () => resolve(block.block));
              final start = stilt && block.y == object.low
                  ? math.min(level, floor + 1)
                  : level;
              remaining -= level - start + 1;
              if (remaining < 0) {
                sampled();
                break;
              }
              final cells = columns[column] ??= [];
              for (var h = start; h <= level; h++) {
                cells.add(h << 16 | material);
              }
            }
          }
        }
      }
    }
  }
  for (final cells in columns.values) {
    cells.sort(_ascending);
  }
  return columns;
}

/// The objects that a dimension puts at fixed places, in the form of [_placeObjects].
class _FixedObjects {
  /// No object reaches farther from its place.
  static const int _farthest = 512;
  final RegionInput _source;
  final List<Json> _rows = <Json>[];

  /// [regionAt] names the region of a block.
  _FixedObjects(this._source, Json dimension, String Function(int x, int z) regionAt) {
    bool near(int block, int chunk) => block > chunk * 16 - _farthest && block < chunk * 16 + 512 + _farthest;
    for (final Object? raw in layersFor(dimension, 'staticObjects')) {
      final Json? row = resolveMaterial(_source.pack, raw);
      if (row == null || row['object'] is! String) continue;
      final int x = _at(row, 'x'), z = _at(row, 'z');
      if (!near(x, _source.x) || !near(z, _source.z)) continue;
      final Object? regions = row['regions'];
      if (regions is List<dynamic> && regions.isNotEmpty && !regions.contains(regionAt(x, z))) continue;
      _rows.add(row);
    }
  }

  static int _at(Json row, String axis) => numberOr(objectOrEmpty(row['position'])[axis], 0).round();

  Set<String> get files => <String>{for (final Json row in _rows) 'objects/${row['object']}.iob'};

  Map<int, List<int>> place(Map<String, Uint8List> files, double usual, int floor, int top, int Function(String block) register) {
    final Map<int, List<int>> columns = <int, List<int>>{};
    final PlacedModels models = PlacedModels(_source.pack, files);
    for (final Json row in _rows) {
      final PlacedModel? object = models.load('${row['object']}', math.Random(0), size: numberOr(row['scale'], usual).toDouble());
      if (object == null) continue;
      final Json angles = objectOrEmpty(row['rotation']);
      (double, double) turn(String axis) {
        final double angle = numberOr(angles[axis], 0) * math.pi / 180;
        return (math.cos(angle), math.sin(angle));
      }

      final (double xc, double xs) = turn('x');
      final (double yc, double ys) = turn('y');
      final (double zc, double zs) = turn('z');
      // Iris turns the other way round.
      final int quarters = -(numberOr(angles['y'], IrisStaticObjectRotation.y) / 90).round();
      final List<int> blocks = <int>[
        for (final String block in object.blocks) register(resolveBlock(_source.pack, turnedBlock(block, quarters)).key),
      ];
      final int west = _at(row, 'x') - _source.x * 16, north = _at(row, 'z') - _source.z * 16, foot = _at(row, 'y') - floor;
      for (final (int i, Voxel cell) in object.voxels.indexed) {
        if (object.empty[object.slots[i]]) continue;
        final double y = cell.y * xc - cell.z * xs, z = cell.y * xs + cell.z * xc;
        final double x = cell.x * zc - y * zs;
        final int u = west + (x * yc + z * ys).round(), v = north + (z * yc - x * ys).round(), at = foot + (cell.x * zs + y * zc).round();
        if (u < 0 || u >= 512 || v < 0 || v >= 512 || at < 0 || at > top) continue;
        (columns[v * 512 + u] ??= <int>[]).add(at << 16 | blocks[object.slots[i]]);
      }
    }
    return columns;
  }
}

/// Puts [over] into [columns]. Where both have a block, the one of [over] stays.
void _putOver(Map<int, List<int>> columns, Map<int, List<int>> over) => over.forEach((int column, List<int> cells) {
      final List<int>? under = columns[column];
      final Set<int> taken = <int>{for (final int cell in cells) cell >> 16};
      columns[column] = <int>[
        ...cells,
        if (under != null)
          for (final int cell in under)
            if (!taken.contains(cell >> 16)) cell,
      ]..sort(_ascending);
    });

/// The default order looks up the comparison for every pair in JavaScript.
int _ascending(int a, int b) => a - b;

/// Merge sorted single-block placements into the original material runs.
/// Generating the unmodified column first preserves its random draws, so
/// placing a tree cannot change every subsequent decorator in the region.
void _overlayObject(
  List<int> runs,
  List<int> cells,
  int top,
  void Function(int, int) emit,
  Set<int> water,
  Map<int, int> dryMaterials,
) {
  int i = 0, j = 0, base = 0, previous = -1, y = 0;
  while (y <= top) {
    while (i < runs.length && runs[i] >> 16 <= y) {
      base = runs[i++] & 65535;
    }
    int id = base;
    final occupied = j < cells.length && cells[j] >> 16 == y;
    if (occupied) {
      id = cells[j] & 65535;
      // Test the actual generated run, including per-channel fluid palettes.
      // Water level alone also includes lava, banks and solid river beds.
      if (!water.contains(base)) id = dryMaterials[id] ?? id;
      while (j < cells.length && cells[j] >> 16 == y) {
        j++;
      }
    }
    if (id != previous) {
      emit(y, id);
      previous = id;
    }
    if (occupied) {
      y++;
    } else {
      y = math.min(
        i < runs.length ? runs[i] >> 16 : top + 1,
        j < cells.length ? cells[j] >> 16 : top + 1,
      );
    }
  }
}

/// Lays [spans] over the [runs] of a column: the lowest block, the highest block and the material of one after the other,
/// from the lowest up.
void _cover(List<int> runs, List<int> spans, int top) {
  final List<int> under = List<int>.of(runs);
  runs.clear();
  void put(int y, int id) {
    if (y > top) return;
    if (runs.isNotEmpty && runs.last >> 16 == y) runs.removeLast();
    if (runs.isEmpty || runs.last & 65535 != id) runs.add(y << 16 | id);
  }

  int next = 0, id = 0;
  for (int i = 0; i < spans.length; i += 3) {
    for (; next < under.length && under[next] >> 16 < spans[i]; next++) {
      put(under[next] >> 16, id = under[next] & 65535);
    }
    put(spans[i], spans[i + 2]);
    for (; next < under.length && under[next] >> 16 <= spans[i + 1] + 1; next++) {
      id = under[next] & 65535;
    }
    put(spans[i + 1] + 1, id);
  }
  for (; next < under.length; next++) {
    put(under[next] >> 16, under[next] & 65535);
  }
}

/// Puts an island into the runs of its column. [paint] lays its blocks from the
/// bottom up and returns the plant on it, which only grows in open air at [end].
void _raise(List<int> runs, int end, int top, int Function(void Function(int y, int id) lay) paint) {
  final List<int> island = <int>[];
  final int plant = paint((int y, int id) => island.add(y << 16 | id));
  if (island.isEmpty) return;
  int above = 0;
  for (final int run in runs) {
    if (run >> 16 <= end) above = run & 65535;
  }
  int close = end;
  if (above == 0 && plant != 0 && end <= top) {
    island.add(end << 16 | plant);
    close++;
  }
  final List<int> higher = <int>[
    for (final int run in runs)
      if (run >> 16 > close) run,
  ];
  if (close <= top) island.add(close << 16 | above);
  final int low = island.first >> 16;
  runs
    ..removeWhere((int run) => run >> 16 >= low)
    ..addAll(island)
    ..addAll(higher);
}
