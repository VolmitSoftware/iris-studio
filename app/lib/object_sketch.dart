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
  int worldFloor,
  Map<int, int> dryMaterials,
  void Function()? onSampled, [
  IslandSheet? islands,
  List<double> shrinks = const <double>[],
]) async {
  final columns = <int, List<int>>{};
  if (placements.values.every((rows) => rows.isEmpty)) return columns;
  final pack = source.pack;
  final PlacedModels models = PlacedModels(pack, files);
  // One material for each block of a model, dry and wet.
  final Map<PlacedModel, Int32List> materials = <PlacedModel, Int32List>{};
  final memo = <(String, bool), int>{};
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

  int resolve(String block, bool log) {
    final BlockAppearance resolved = resolveBlock(pack, block);
    final String name = resolved.id.split(':').last;
    if ((log || resolved.states['waterlogged'] == 'true') &&
        (resolved.states.containsKey('waterlogged') ||
            const [
              '_stairs',
              '_slab',
              '_fence',
              '_wall',
              '_leaves',
              '_trapdoor',
            ].any(name.endsWith))) {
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
          final chance = rule.chance;
          if (random.nextDouble() >= chance) {
            continue;
          }
          if (requested > n) sampled();
          late final thinning = math.Random(salt ^ 0x49a3f);
          final under = rule.underwater, afloat = rule.afloat, loggable = rule.waterloggable;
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
                (wet > base) != (under || afloat)) {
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
            final offset = spots == null ? rule.dy + object.raised : 1 - object.stand.low;
            if (mode == 'FLOATING') {
              anchor = -worldFloor;
            } else if (under && anchor + offset + object.high >= wet) {
              continue;
            }
            if (separation > 0) anchors.add((u, v, separation));
            final stilt = spots == null && mode.endsWith('STILT');
            final List<Voxel> voxels = object.voxels;
            final Int32List resolved = materials.putIfAbsent(
              object,
              () => Int32List(object.blocks.length * 2)..fillRange(0, object.blocks.length * 2, -1),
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
              if (!under &&
                  !afloat &&
                  !loggable &&
                  floor < water[column] &&
                  level <= water[column]) {
                continue;
              }
              final log = under || loggable;
              final int state = slot * 2 + (log ? 1 : 0);
              int material = resolved[state];
              if (material < 0) {
                material = memo.putIfAbsent((block.block, log), () => resolve(block.block, log));
                resolved[state] = material;
              }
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
