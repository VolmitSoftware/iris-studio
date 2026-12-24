part of 'cave_dressing.dart';

/// How the caves of a biome take objects, from the nearest cave profile.
typedef _Anchoring = ({String anchor, String mode, int step, int attempts, int buried});

/// What the biomes and regions of a cave place in it.
class CaveObjects {
  /// More blocks than this only blur the picture and slow it down.
  static const int _most = 1 << 21;
  final Pack pack;
  final Map<String, List<PlacementRule>> _rules;

  /// The caves below a region end some way under this ground.
  final int Function(int x, int z)? ground;

  /// Gives every object that can find a place at least one.
  final bool staged;
  final Map<(String, String), _Anchoring> _anchoring = <(String, String), _Anchoring>{};
  late PlacedModels _models = PlacedModels(pack, pack.files);
  int _left = _most;

  /// [hosts] are the files of the biomes and the regions.
  CaveObjects(this.pack, Iterable<String> hosts, {this.ground, this.staged = false})
      : _rules = <String, List<PlacementRule>>{
          if (flagOr(pack.read(pack.dimension)['decorate'], IrisDimension.decorate))
            for (final String host in hosts)
              if (pack.files.containsKey(host))
                host: <PlacementRule>[
                  for (final PlacementRule rule in PlacementRule.of(pack, pack.read(host)))
                    if (rule.inCaves && rule.chance > 0) rule,
                ],
        };

  /// Whether the picture leaves some of the objects out.
  bool get sampled => _left < 0;

  /// The block files to [load].
  Set<String> get files => PlacementRule.files(_rules.values.expand((List<PlacementRule> rules) => rules));
  void load(Map<String, Uint8List> files) => _models = PlacedModels(pack, files);

  bool get _none => _rules.values.every((List<PlacementRule> rules) => rules.isEmpty);

  _Anchoring _by(String biome, String region) => _anchoring.putIfAbsent((biome, region), () {
        Json? enabled;
        for (final String host in <String>[biome, region]) {
          final Json? own = pack.caveNoise(host)?.$2['noise'];
          if (flagOr(own?['enabled'], IrisCaveProfile.enabled)) enabled ??= own;
        }
        final Json profile = enabled ?? pack.caveNoise(pack.dimension)?.$2['noise'] ?? const <String, dynamic>{};
        return (
          anchor: '${profile['defaultObjectAnchor'] ?? IrisCaveProfile.defaultObjectAnchor}',
          mode: '${profile['defaultObjectPlaceMode'] ?? IrisObjectPlacement.mode}',
          step: math.max(1, numberOr(profile['anchorScanStep'], IrisCaveProfile.anchorScanStep).round()),
          attempts: math.max(1, numberOr(profile['anchorSearchAttempts'], IrisCaveProfile.anchorSearchAttempts).round()),
          buried: math.max(0, numberOr(profile['objectMinDepthBelowSurface'], IrisCaveProfile.objectMinDepthBelowSurface).round()),
        );
      });
}

/// The blocks at the foot of an object, which seat it on the rock.
class _Foot {
  final int layer;

  /// The entries of the voxels, and the blocks that go under them.
  final List<int> cells;
  final List<String?> under;

  /// The rock that most of them have, for those that are none.
  final String? rock;

  /// Without rock the ground is looked for under the trunks alone.
  final List<bool> searched;
  const _Foot._(this.layer, this.cells, this.under, this.rock, this.searched);

  static _Foot? of(PlacedModel model, Set<String> excluded) {
    final List<String> names = <String>[for (final String block in model.blocks) _named(block.split('[').first)];
    bool seats(int slot) =>
        !excluded.contains(names[slot]) && (seatRock.contains(names[slot]) || seatTrunks.contains(names[slot]) || seatOthers.contains(names[slot]));
    final List<bool> seating = <bool>[for (int slot = 0; slot < names.length; slot++) seats(slot)];
    int? layer;
    for (int i = 0; i < model.voxels.length; i++) {
      if (seating[model.slots[i]]) layer = math.min(layer ?? model.voxels[i].y, model.voxels[i].y);
    }
    if (layer == null) return null;
    final List<int> cells = <int>[
      for (int i = 0; i < model.voxels.length; i++)
        if (model.voxels[i].y == layer && seating[model.slots[i]]) i,
    ];
    String at(int cell) => names[model.slots[cell]];
    final Map<String, int> counts = <String, int>{};
    final List<String?> under = <String?>[
      for (final int cell in cells) seatRock.contains(at(cell)) ? underBlocks[at(cell)] ?? model.voxels[cell].block : null,
    ];
    for (final String block in under.nonNulls) {
      counts[block] = (counts[block] ?? 0) + 1;
    }
    String? rock;
    counts.forEach((String block, int count) {
      if (count > (counts[rock] ?? 0)) rock = block;
    });
    final bool trunks = rock == null && cells.any((int cell) => seatTrunks.contains(at(cell)));
    return _Foot._(layer, cells, under, rock, <bool>[for (final int cell in cells) !trunks || seatTrunks.contains(at(cell))]);
  }
}

enum _CaveBlock { ground, open, fluid, unknown }

typedef _Place = ({int x, int y, int z, String anchor, _Anchoring by});

/// Places objects in single blocks, also where a cell of the space is wider.
class _CaveFurnisher {
  static const int _chunk = 16, _extra = 64;
  final CaveDressing cave;
  final CaveObjects objects;
  final CaveWaterworks works;
  final Map<(int, String, int), List<int>> _anchors = <(int, String, int), List<int>>{};
  final Map<(PlacedModel, PlacementRule), _Foot?> _feet = <(PlacedModel, PlacementRule), _Foot?>{};
  final Map<PlacedModel, List<int>> _materials = <PlacedModel, List<int>>{};
  _CaveFurnisher(this.cave, this.objects, this.works);

  CaveSpace get space => cave.space;

  /// The cave biomes in every chunk, and whether the biome map puts them there.
  late final Map<(int, int), Map<String, bool>> _chunks = _biomes();

  void run() {
    if (objects._none) return;
    final Map<(String, PlacementRule), int> missing = <(String, PlacementRule), int>{};
    final List<(int, int)> order = _chunks.keys.toList()..sort(((int, int) a, (int, int) b) => a.$2 == b.$2 ? a.$1 - b.$1 : a.$2 - b.$2);
    for (final (int, int) chunk in order) {
      final List<String> biomes = <String>[...?_chunks[chunk]?.keys]..sort();
      final String region = _region(chunk);
      for (final (String host, bool recipes) in <(String, bool)>[
        for (final String biome in biomes) (biome, false),
        (region, false),
        (region, true),
        for (final String biome in biomes) (biome, true),
      ]) {
        final Map<String, int> twins = <String, int>{};
        for (final PlacementRule rule in objects._rules[host] ?? const <PlacementRule>[]) {
          final String name = rule.names.join(',');
          final int twin = twins[name] = (twins[name] ?? 0) + 1;
          if (rule.recipe != recipes) continue;
          // An edit moves only the objects of its own row.
          final int salt = _hash('$host $recipes $name $twin');
          final bool found = _scatter(rule, host, region, chunk, salt);
          if (objects.staged && host != region && missing[(host, rule)] != 0) missing[(host, rule)] = found ? 0 : salt;
        }
      }
    }
    missing.forEach(((String, PlacementRule) row, int salt) {
      for (int i = 0; salt != 0 && i < _extra; i++) {
        final (int, int) chunk = order[(cave.rolls.at(i, 1, 0, salt) * order.length).floor()];
        if (_place(row.$2, row.$1, _region(chunk), chunk, _stream(i, 2, 0, salt))) return;
      }
    });
  }

  static int _hash(String text) => text.codeUnits.fold(0x811c9dc5, (int hash, int unit) => _product(hash ^ unit, 0x01000193));
  math.Random _stream(int x, int y, int z, int salt) => math.Random((cave.rolls.at(x, y, z, salt) * 0x100000000).floor());

  String _region((int, int) chunk) {
    int inside(int at, int least, int cells) => (at * _chunk + _chunk ~/ 2).clamp(least, least + cells * space.step - 1);
    return 'regions/${cave.regionAt?.call(inside(chunk.$1, space.x, space.width), inside(chunk.$2, space.z, space.depth)) ?? ''}.json';
  }

  Map<(int, int), Map<String, bool>> _biomes() {
    final Map<(int, int), Map<String, bool>> found = <(int, int), Map<String, bool>>{};
    for (int z = 0; z < space.depth; z++) {
      for (int x = 0; x < space.width; x++) {
        final Map<String, bool> here = found.putIfAbsent(
            ((space.east(x) / _chunk).floor(), (space.south(z) / _chunk).floor()), () => <String, bool>{});
        final String? own = _own(space.east(x), space.south(z));
        int last = -1;
        for (int y = 0; y < space.height; y++) {
          if (!space.open(x, y, z)) continue;
          final int label = space.labels[space.at(x, y, z)];
          if (label != last) {
            final String host = 'biomes/${cave.biome(x, y, z)}.json';
            here[host] = (here[host] ?? false) || own == null || own == host;
          }
          last = label;
        }
      }
    }
    return found;
  }

  String? _own(int blockX, int blockZ) => switch (cave.biomeAt?.call(blockX, blockZ)) {
        final String biome => 'biomes/$biome.json',
        null => null,
      };

  bool _scatter(PlacementRule rule, String host, String region, (int, int) chunk, int salt) {
    if (cave.rolls.at(chunk.$1, 0, chunk.$2, salt) >= rule.chance) return false;
    bool found = false;
    final int count = rule.recipe ? math.max(1, rule.density) : rule.density;
    for (int i = 0; i < count && objects._left >= 0; i++) {
      found |= _place(rule, host, region, chunk, _stream(chunk.$1, i + 1, chunk.$2, salt));
    }
    return found;
  }

  bool _place(PlacementRule rule, String host, String region, (int, int) chunk, math.Random random) {
    final double size = rule.size(random);
    final PlacedModel? model = objects._models.load(rule.names[random.nextInt(rule.names.length)], random, size: size, mirrored: rule.mirrored);
    final _Place? at = model == null ? null : _find(rule, host, region, chunk, random);
    return at != null && _stand(model!, rule, at, random);
  }

  _Place? _find(PlacementRule rule, String host, String region, (int, int) chunk, math.Random random) {
    final _Anchoring by = objects._by(host, region);
    const String profile = IrisObjectPlacement.caveAnchorMode;
    final String own = rule.hangs ? 'CEILING' : rule.anchor == profile ? by.anchor : rule.anchor;
    final String anchor = own == profile ? IrisCaveProfile.defaultObjectAnchor : own;
    final bool painted = host != region && _chunks[chunk]?[host] == false;
    for (int i = 0; i < by.attempts; i++) {
      final int x = chunk.$1 * _chunk + random.nextInt(_chunk) - space.x, z = chunk.$2 * _chunk + random.nextInt(_chunk) - space.z;
      final double pick = random.nextDouble();
      if (!space.holds(cave._cell(x), 0, cave._cell(z))) continue;
      if (host != region && !painted && (_own(space.x + x, space.z + z) ?? host) != host) {
        if (i == 0) return null;
        continue;
      }
      final List<int> rows = _rows(x, z, anchor, by.step);
      if (rows.isEmpty) continue;
      final int y = rows[(pick * rows.length).floor()];
      final _CaveBlock here = _at(x, y, z);
      if (here != _CaveBlock.open && !(rule.underwater && here == _CaveBlock.fluid) || _pooled(x, y, z)) continue;
      if (host != region && 'biomes/${cave.biome(cave._cell(x), y, cave._cell(z))}.json' != host) {
        if (painted) return null;
        continue;
      }
      if (_fits(x, y, z, rule.headroom)) return (x: x, y: y, z: z, anchor: anchor, by: by);
    }
    return null;
  }

  /// The heights in a column with rock where [anchor] wants it.
  List<int> _rows(int x, int z, String anchor, int step) =>
      _anchors.putIfAbsent((cave._cell(z) * space.width + cave._cell(x), anchor, step), () {
        bool rock(int y, int way) {
          for (int away = 1; away <= MantleObjectComponent.ANCHOR_REACH; away++) {
            if (cave._solid(x, y + away * way, z)) return true;
          }
          return false;
        }

        return <int>[
          for (int y = 0; y < space.height; y++)
            if ((space.y + y) % step == 0 && cave._open(x, y, z))
              if (switch (anchor) {
                'CEILING' => rock(y, 1),
                'CENTER' => !rock(y, 1) && !rock(y, -1),
                'ANY' => true,
                'FLOOR' || 'PROFILE_DEFAULT' || _ => rock(y, -1),
              })
                y,
        ];
      });

  _CaveBlock _at(int x, int y, int z) {
    if (!space.holds(cave._cell(x), y, cave._cell(z))) return _CaveBlock.unknown;
    if (!cave._open(x, y, z)) return _CaveBlock.ground;
    final int block = cave._at(x, y, z);
    return block == CaveDressing.air ? _CaveBlock.open : cave._fluids.contains(block) ? _CaveBlock.fluid : _CaveBlock.ground;
  }

  bool _pooled(int x, int y, int z) => works.blocks.containsKey(space.at(cave._cell(x), y, cave._cell(z)));

  /// The first cell from [y] on that is not open.
  int _end(int x, int y, int z, int way) {
    int at = y;
    while (_isOpen(x, at, z)) {
      at += way;
    }
    return at;
  }

  bool _isOpen(int x, int y, int z) => switch (_at(x, y, z)) {
        _CaveBlock.open || _CaveBlock.fluid => true,
        _ => false,
      };

  bool _fits(int x, int y, int z, IrisHeadroomRule headroom) {
    if (headroom.min <= IrisHeadroom.min && headroom.max >= IrisHeadroom.max) return true;
    final int floor = _end(x, y, z, -1), roof = _end(x, y, z, 1);
    // The box can cut a column off. Then its real height is not known.
    return floor >= 0 && roof < space.height && headroom.allows(roof - floor - 1);
  }

  bool _stand(PlacedModel model, PlacementRule rule, _Place at, math.Random random) {
    final String mode = rule.mode == IrisObjectPlacement.mode ? at.by.mode : rule.mode;
    final bool hangs = mode == 'CEILING_HANG';
    final int x = at.x + rule.dx, z = at.z + rule.dz, way = hangs ? 1 : -1;
    int base;
    if (hangs) {
      base = _end(at.x, at.y, at.z, 1) - 1 + model.low;
    } else if (rule.recipe && at.anchor == 'FLOOR') {
      final int floor = math.max(_end(at.x, at.y, at.z, -1) + 1, at.y - MantleObjectComponent.ANCHOR_REACH);
      base = floor - model.low;
    } else {
      base = at.y - model.anchorLayer(bottom: rule.bottom);
    }
    base += rule.dy;
    int level(int layer) => base - way * layer;
    final _Foot? foot = hangs || mode == 'ORGANIC_STILT'
        ? _feet.putIfAbsent((model, rule), () => _Foot.of(model, rule.excluded))
        : null;
    if (foot != null) {
      final int? move = _seat(model, foot, rule, x, level(foot.layer), z, way);
      if (move == null) return false;
      base += way * move;
    }
    final Map<(int, int, int), int> put = <(int, int, int), int>{};
    final Map<(int, int), int> roofs = <(int, int), int>{};
    bool add(int bx, int by, int bz, int block) {
      if (!space.holds(cave._cell(bx), by, cave._cell(bz))) return true;
      final int roof = roofs.putIfAbsent((bx, bz), () => switch (_at(bx, at.y, bz)) {
            _CaveBlock.unknown => space.height,
            _CaveBlock.ground => at.y + 1,
            _ => _end(bx, at.y, bz, 1),
          });
      final int? ground = objects.ground?.call(space.x + bx, space.z + bz);
      if (by >= roof || _pooled(bx, by, bz) || ground != null && space.y + by > ground - at.by.buried) return false;
      put[(bx, by, bz)] = block;
      return true;
    }

    final List<int> materials = _materials.putIfAbsent(model, () => <int>[for (final String block in model.blocks) _dry(block)]);
    for (int i = 0; i < model.voxels.length; i++) {
      final Voxel cell = model.voxels[i];
      final int slot = model.slots[i], by = level(cell.y);
      if (model.empty[slot] || _clings(model.blocks[slot]) && _at(x + cell.x, by, z + cell.z) == _CaveBlock.ground) continue;
      if (!add(x + cell.x, by, z + cell.z, materials[slot])) return false;
    }
    if (foot != null) {
      for (final (int i, int entry) in foot.cells.indexed) {
        final String? filler = foot.under[i] ?? foot.rock;
        final Voxel cell = model.voxels[entry];
        final int bx = x + cell.x, bz = z + cell.z, start = level(foot.layer);
        if (filler == null || _at(bx, start, bz) == _CaveBlock.ground) continue;
        final int depth = _depth(rule, bx, start, bz, way, random);
        for (int step = 1; step <= depth; step++) {
          if (!add(bx, start + step * way, bz, _dry(filler))) return false;
        }
      }
    }
    if (put.isEmpty) return false;
    objects._left -= put.length;
    put.forEach(((int, int, int) cell, int block) => cave._set(cell.$1, cell.$2, cell.$3, block));
    return true;
  }

  static bool _clings(String block) => switch (wallBlocks[_named(block.split('[').first)]) {
        final int turn => wallTurns[turn].manySided,
        null => false,
      };

  int _dry(String block) {
    final BlockAppearance found = resolveBlock(objects.pack, block);
    return cave.id(found.states.containsKey('waterlogged') ? resolveBlock(objects.pack, block, const <String, String>{'waterlogged': 'false'}).key : found.key);
  }

  /// How far the object moves until it touches the rock, or null where there
  /// is none. An object that starts in the rock stays there.
  int? _seat(PlacedModel model, _Foot foot, PlacementRule rule, int x, int start, int z, int way) {
    final int reach = math.max(PlacementModuleStilt.CAVE_SEAT_REACH, rule.scan);
    int? closest;
    bool buried = false, exposed = false;
    for (final (int i, int entry) in foot.cells.indexed) {
      if (!foot.searched[i]) continue;
      final Voxel cell = model.voxels[entry];
      final int bx = x + cell.x, bz = z + cell.z;
      if (_at(bx, start, bz) == _CaveBlock.ground) {
        if (foot.rock != null) return 0;
        buried = true;
        continue;
      }
      exposed = true;
      final int? gap = _gap(bx, start, bz, way, closest ?? reach, rule.underwater);
      if (gap != null && (closest == null || gap < closest)) closest = gap;
    }
    return closest ?? (buried && !exposed ? 0 : null);
  }

  int? _gap(int x, int start, int z, int way, int reach, bool underwater) {
    for (int step = 1; step <= reach; step++) {
      switch (_at(x, start + step * way, z)) {
        case _CaveBlock.ground:
          return step - 1;
        case _CaveBlock.unknown:
          return null;
        case _CaveBlock.fluid when !underwater:
          return null;
        case _CaveBlock.fluid || _CaveBlock.open:
      }
    }
    return null;
  }

  /// How many blocks go under a cell of the foot. A column that meets no rock
  /// frays out.
  int _depth(PlacementRule rule, int x, int start, int z, int way, math.Random random) {
    final int most = math.min(rule.scan, PlacementModuleStilt.CAVE_FILL_REACH);
    final int? gap = _gap(x, start, z, way, most, rule.underwater);
    if (gap != null) return gap;
    int depth = 0;
    while (depth < most) {
      final _CaveBlock next = _at(x, start + (depth + 1) * way, z);
      if (next != _CaveBlock.open && !(next == _CaveBlock.fluid && rule.underwater)) break;
      depth++;
    }
    depth -= random.nextInt(rule.jitter + 1);
    for (int step = 1; step <= depth; step++) {
      final double torn = rule.scratch == 0 ? 0 : (step / depth - 1 + rule.scratch) / rule.scratch;
      if (random.nextDouble() < torn * .7) return step - 1;
    }
    return math.max(0, depth);
  }
}
