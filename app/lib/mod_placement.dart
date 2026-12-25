/// The placement of a feature, read once and told to deposits, decorators and objects in their own settings.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_natural.dart' as natural;
import 'mod_shape_parts.dart' show inTheSky;
import 'mod_values.dart';

enum ModSpot {
  /// On the ground of the land, see [ModPlacement.water].
  ground,

  /// On the floor or at the ceiling of a cave.
  floor, ceiling,

  /// Anywhere between its heights, in rock and in air.
  anywhere,
}

enum ModWater { dry, shallow, under, surface }

/// What plants of Minecraft grow on. The tags for it changed too often to be named in a pack.
const Set<String> plantable = <String>{
  'minecraft:grass_block', 'minecraft:dirt', 'minecraft:coarse_dirt', 'minecraft:podzol', 'minecraft:rooted_dirt', 'minecraft:mycelium',
  'minecraft:moss_block', 'minecraft:pale_moss_block', 'minecraft:mud', 'minecraft:muddy_mangrove_roots', 'minecraft:farmland',
};

/// What Biome.BIOME_INFO_NOISE stays under for 0, 5, 10 and so on percent of the land, measured.
const List<double> _spread = <double>[
  -0.998, -0.676, -0.584, -0.512, -0.442, -0.371, -0.296, -0.222, -0.15, -0.078, 0,
  0.075, 0.148, 0.22, 0.293, 0.37, 0.442, 0.515, 0.589, 0.678, 0.998,
];

class ModPlacement {
  static const int columns = 256, _maxCount = 2048;

  /// How much of the rock is cave, for features that look for one from any height.
  static const double _hollow = 0.1;

  /// The least and the most in a chunk that has any, and the chance that a chunk has any.
  final int least, most;
  final double chance;

  /// How many a chunk gets on average, and how many of them stand exactly at their [spot].
  final double perChunk, standing;

  /// A patch tries this often within [reach] blocks of its middle. 1 and 0 without patches.
  final double tries;
  final int reach;
  final ModSpot spot;
  final ModWater water;

  /// Whether every ground of a column counts, not only the highest.
  final bool layers;

  /// Whether leaves are ground as well, so that a canopy catches what falls.
  final bool leaves;

  /// The heights in the world, or null when all are fine.
  final Band? band;

  /// How many heights its range has in the dimension that it is made for.
  final double heights;

  /// How many blocks of ground have to be above it at least.
  final int depth;

  /// How far above its spot it begins, where 0 is the free block at the ground.
  final Spread lift;

  /// The blocks that it needs or refuses to stand on or to hang from, and the ones it needs in its own place. A tag
  /// that nobody describes keeps its #.
  final Set<String> ground, notGround, inside;

  /// Plants that have to be able to stand there, such as the sapling of a tree.
  final Set<String> plants;

  /// Tags of biomes without the #. Only biomes with all of them get the feature.
  final Set<String> biomeTags;

  /// What no setting of Iris can say, one short fact each.
  final List<String> notes;

  /// The conditions on the blocks around it.
  final List<natural.Condition> asked;

  /// Why its conditions never hold in a pack, or null. An ore is in [rock], where others look for a cave.
  String? unnatural({bool rock = false}) => natural.unnatural(asked, switch (spot) {
    ModSpot.ground => water == ModWater.dry ? natural.Natural.land : natural.Natural.sea,
    ModSpot.floor => natural.Natural.floor,
    ModSpot.ceiling => natural.Natural.ceiling,
    ModSpot.anywhere => rock ? natural.Natural.rock : natural.Natural.open,
  });

  /// Marks a count by noise that gives one at most.
  static const String once = 'iris:once';

  /// How many heights a range of heights has in the dimension that the feature is made for.
  static const String levels = 'iris:levels';

  /// A step of our own: the free block above a patch, which has found the ground itself.
  static const String onPatch = 'iris:on_patch';

  const ModPlacement._({
    required this.least,
    required this.most,
    required this.chance,
    required this.perChunk,
    required this.standing,
    required this.tries,
    required this.reach,
    required this.spot,
    required this.water,
    required this.layers,
    required this.leaves,
    required this.band,
    required this.heights,
    required this.depth,
    required this.lift,
    required this.ground,
    required this.notGround,
    required this.inside,
    required this.plants,
    required this.biomeTags,
    required this.notes,
    required this.asked,
  });

  /// Reads [placement]. For a feature inside another one, give the placements of both in one list
  /// and as [share] the chance that the outer one picks it. [blockTags] has the blocks of tags
  /// without their #. Throws a [Refusal].
  factory ModPlacement.read(
    List<Json> placement,
    HeightLimits limits, {
    Map<String, List<String>> blockTags = const <String, List<String>>{},
    double share = 1,
  }) => (_Reader(limits, blockTags)..share = share.clamp(0, 1).toDouble()).read(placement);

  /// What Biome.BIOME_INFO_NOISE is where [share] of the land has less.
  static double noiseAt(double share) {
    final double at = share.clamp(0, 1) * (_spread.length - 1);
    final int below = math.min(at.floor(), _spread.length - 2);
    return _spread[below] + (_spread[below + 1] - _spread[below]) * (at - below);
  }

  /// The chance of each column of blocks to get one, for a decorator. [canopy] and [taken] are the
  /// shares of the land under leaves and under earlier plants.
  double column({double canopy = 0, double taken = 0}) {
    final double free = (1 - taken.clamp(0, 1)) * (leaves ? 1 - canopy.clamp(0, 1) : 1);
    return 1 - math.exp(-standing * free / columns);
  }

  /// The settings of a deposit that say where and how often, without its size and its blocks.
  Json deposit(HeightLimits limits) {
    final Band? heights = band;
    if (heights == null || spot != ModSpot.anywhere) throw const Refusal('Its height depends on the ground');
    return <String, dynamic>{
      'minHeight': heights.least + lift.least - limits.floor,
      'maxHeight': heights.most + lift.most - limits.floor,
      'heightDistribution': heights.distribution,
      'surfaceClearance': depth,
      'placementScope': 'FULL_HEIGHT',
      'minPerChunk': least,
      'maxPerChunk': most,
      if (chance < 1) 'spawnChance': rounded(chance),
    };
  }

  /// [entry] with the settings of an object placement that say where and how often. Gives two for
  /// what goes on dry land and into water. [exact] leaves out those that miss the ground, as for a
  /// tree, while others such as boulders take whatever height they get.
  List<Json> objects(Json entry, HeightLimits limits, {bool exact = false}) {
    final double all = (exact ? standing : perChunk) / math.max(chance, 1e-9);
    if (all <= 0) throw const Refusal('It never appears');
    final int density = math.max(1, all - all.floor() <= all * 0.1 ? all.floor() : all.ceil());
    final double hit = math.min(1, chance * all / density);
    final int up = exact ? 0 : lift.least, more = exact ? 0 : lift.most - lift.least;
    final Band? heights = band;
    final Json placed = <String, dynamic>{
      ...entry,
      if (hit < 1) 'chance': rounded(hit),
      if (density > 1) 'density': density,
      if (allowed.isNotEmpty && spot != ModSpot.anywhere) 'groundWhitelist': allowed,
      if (notGround.isNotEmpty && spot != ModSpot.anywhere) 'groundBlacklist': notGround.toList()..sort(),
    };
    switch (spot) {
      case ModSpot.anywhere:
        if (heights == null) throw const Refusal('Its height is not known');
        placed['mode'] = 'FLOATING';
        placed['translate'] = <String, dynamic>{
          'y': heights.least + up - limits.floor,
          if (heights.most > heights.least || more > 0) 'yRandom': heights.most - heights.least + more,
        };
        return <Json>[placed];
      case ModSpot.floor || ModSpot.ceiling:
        placed['carvingSupport'] = 'CARVING_ONLY';
        placed['caveAnchorMode'] = spot == ModSpot.floor ? 'FLOOR' : 'CEILING';
      case ModSpot.ground:
        if (layers) placed['carvingSupport'] = 'ANYWHERE';
    }
    if (heights != null) {
      placed['clamp'] = <String, dynamic>{'minimumHeight': heights.least - limits.floor, 'maximumHeight': heights.most - limits.floor};
    }
    if (up != 0 || more != 0) placed['translate'] = <String, dynamic>{'y': up, if (more != 0) 'yRandom': more};
    if (spot != ModSpot.ground) return <Json>[placed];
    return switch (water) {
      ModWater.dry => <Json>[placed],
      ModWater.under => <Json>[<String, dynamic>{...placed, 'underwater': true}],
      ModWater.surface => <Json>[<String, dynamic>{...placed, 'onwater': true}..remove('groundWhitelist')],
      ModWater.shallow => <Json>[placed, <String, dynamic>{...placed, 'underwater': true}],
    };
  }

  /// Whether it takes the place of the ground itself.
  bool get sinks => spot != ModSpot.anywhere && spot != ModSpot.ceiling && lift.least == -1 && lift.most == -1;

  /// The blocks it may stand on, sorted. Empty when all are fine or when only its mod knows.
  List<String> get allowed {
    final bool known = plants.isNotEmpty && plants.every((String each) => namespaceOf(each) == 'minecraft' && !_choosy.hasMatch(each));
    if (plants.isNotEmpty && !known) return const <String>[];
    return <String>{...ground, if (known) ...plantable}.toList()..sort();
  }

  /// Plants with a ground of their own.
  static final RegExp _choosy = RegExp(
    r'cactus|dead_bush|bush|lily_pad|sugar_cane|bamboo|mushroom|fungus|nether|wither|crimson|warped|nylium|roots|vine|kelp|sea|coral|dripleaf|spore|chorus',
  );
}

/// Where a chain of modifiers has got to.
class _Reader {
  final HeightLimits limits;
  final Map<String, List<String>> tags;
  double chance = 1, count = 1, tries = 1, share = 1;
  double least = 1, most = 1;
  bool square = false, layers = false, leaves = false, wet = false, onWater = false;

  /// Whether a count came, and whether one came for each place in the chunk.
  bool counted = false, spreads = false;

  /// What the conditions say of a place at any height: that it is free, and has a block under or above it.
  bool open = false, stands = false, hangs = false;
  int reach = 0, depth = 0;
  int? deepest;
  String heightmap = '';
  ModSpot? spot;
  Band? band;
  Map<int, double> lift = <int, double>{0: 1};

  /// The part of [lift] that came after the last condition, and how many heights [band] has.
  Map<int, double> since = <int, double>{0: 1};
  double heights = 1;

  /// How many times as many heights the pack has for it.
  double taller = 1;
  final List<natural.Condition> asked = <natural.Condition>[];

  /// The counts that follow one noise, by how wide it is.
  final Map<double, List<double Function(double noise)>> noises = <double, List<double Function(double noise)>>{};
  final Set<String> ground = <String>{}, above = <String>{}, notGround = <String>{}, inside = <String>{}, plants = <String>{}, biomeTags = <String>{}, notes = <String>{};
  _Reader(this.limits, this.tags);

  static const Set<String> _tops = <String>{'MOTION_BLOCKING', 'MOTION_BLOCKING_NO_LEAVES', 'WORLD_SURFACE', 'WORLD_SURFACE_WG'};
  static const Set<String> _bottoms = <String>{'OCEAN_FLOOR', 'OCEAN_FLOOR_WG'};

  ModPlacement read(List<Json> placement) {
    placement.forEach(_modifier);
    if (this.spot == ModSpot.anywhere && (hangs || plants.isNotEmpty || stands && open)) {
      // One height of many has the floor or the ceiling of a cave, whatever moved it there.
      share /= heights;
      lift = since;
      this.spot = hangs ? ModSpot.ceiling : ModSpot.floor;
    } else if (this.spot == ModSpot.anywhere) {
      _grow(taller);
    }
    final double mean = count * share;
    if (mean <= 0 || chance <= 0) throw const Refusal('It never appears');
    final ModSpot spot = this.spot ?? (throw const Refusal('Its height is not known'));
    int low = least.round(), high = most.round();
    double some = chance;
    // A list with weights can lie far from the middle of its limits.
    if (share < 1 || ((low + high) / 2 - mean).abs() > 0.1 * mean) {
      low = high = math.max(1, mean - mean.floor() <= mean * 0.1 ? mean.floor() : mean.ceil());
      some = math.min(1, chance * mean / high);
    }
    final Iterable<int> steps = lift.keys;
    return ModPlacement._(
      least: low,
      most: high,
      chance: some,
      perChunk: chance * mean,
      standing: spot == ModSpot.anywhere ? chance * mean : chance * mean * (lift[0] ?? 0),
      tries: reach == 0 ? 1 : tries,
      reach: reach,
      spot: spot,
      water: onWater
          ? ModWater.surface
          : wet
          ? ModWater.under
          : _bottoms.contains(heightmap) && (deepest ?? 1) > 0
          ? ModWater.shallow
          : ModWater.dry,
      layers: layers,
      leaves: leaves,
      band: band,
      heights: heights,
      depth: depth,
      lift: (
        least: steps.reduce(math.min),
        most: steps.reduce(math.max),
        mean: lift.entries.fold<double>(0, (double sum, MapEntry<int, double> each) => sum + each.key * each.value),
      ),
      ground: spot == ModSpot.ceiling ? above : ground,
      notGround: notGround,
      inside: inside,
      plants: plants,
      biomeTags: biomeTags,
      notes: notes.toList(),
      asked: asked,
    );
  }

  void _times(double mean, int low, int high) {
    count *= math.max(0, mean);
    least = math.min(ModPlacement._maxCount.toDouble(), least * math.max(0, low));
    most = math.min(ModPlacement._maxCount.toDouble(), most * math.max(0, high));
    if (square) tries *= math.max(0, mean);
    counted = true;
    spreads |= square;
  }

  /// Makes it [more] times as many, first in more of the chunks and then more in each.
  void _grow(double more) {
    final double often = math.min(1, chance * more), many = chance * more / often;
    chance = often;
    count *= many;
    least = math.min(ModPlacement._maxCount.toDouble(), least * many);
    most = math.min(ModPlacement._maxCount.toDouble(), most * many);
  }

  /// After a count each one has the chance for itself, before it the chunk has it for all.
  void _rare(double part) {
    if (!counted) {
      chance *= part;
      return;
    }
    count *= part;
    if (spreads) tries = math.max(1, tries * part);
  }

  void _provided(Object? provider) {
    final Spread spread = spreadOf(provider);
    _times(spread.mean, spread.least, spread.most);
  }

  void _modifier(Json modifier) {
    final String type = typeOf(modifier);
    switch (type) {
      case 'count':
        _provided(modifier['count']);
      case 'count_on_every_layer':
        _provided(modifier['count']);
        square = layers = true;
        spot = ModSpot.ground;
        heightmap = 'MOTION_BLOCKING';
      case 'rarity_filter':
        _rare(1 / math.max(1, numberOf(modifier['chance'])));
      case 'random_chance':
        _rare(numberOf(modifier['chance']).clamp(0, 1).toDouble());
      case 'noise_threshold_count':
        final double level = numberOf(modifier['noise_level']), low = numberOf(modifier['below_noise']), high = numberOf(modifier['above_noise']);
        _noise(modifier, (double noise) => noise < level ? low : high);
      case 'noise_based_count':
        final double ratio = numberOf(modifier['noise_to_count_ratio']), offset = numberOf(modifier['noise_offset'], 0);
        _noise(modifier, (double noise) => ((noise + offset) * ratio).ceilToDouble());
      case 'lithostitched:noise_slope':
        final double slope = numberOf(modifier['slope']), offset = numberOf(modifier['offset'], 0);
        _noise(modifier, (double noise) => noise * slope + offset);
      case 'in_square':
        square = true;
      case 'biome' || 'create:config_filter':
        break;
      case 'heightmap':
        heightmap = '${modifier['heightmap']}';
        if (!_tops.contains(heightmap) && !_bottoms.contains(heightmap)) throw Refusal('Unknown map of heights: $heightmap');
        leaves = heightmap != 'MOTION_BLOCKING_NO_LEAVES' && _tops.contains(heightmap);
        spot = ModSpot.ground;
        band = null;
        lift = <int, double>{0: 1};
        asked.clear();
      case 'height_range':
        spot = ModSpot.anywhere;
        final Band range = band = bandOf(modifier['height'], limits);
        heights = numberOf(modifier[ModPlacement.levels], range.most - range.least + 1);
        taller = (range.most - range.least + 1) / heights;
        lift = <int, double>{0: 1};
        asked.clear();
      case 'offset' || 'lithostitched:offset':
        _shift(modifier['x'] ?? modifier['xz_spread'], modifier['y'] ?? modifier['y_spread'] ?? 0);
        if (modifier.containsKey('z')) reach = math.max(reach, _far(modifier['z']));
      case 'random_offset':
        _shift(modifier['xz_spread'] ?? 0, modifier['y_spread'] ?? 0);
      case 'randomly_selected':
        final List<Object?> choices = asList(modifier['placements']);
        final Map<int, double> before = lift, since = this.since, sum = <int, double>{};
        for (final Object? choice in choices) {
          final Json step = asJson(choice) ?? const <String, dynamic>{};
          if (typeOf(step) != 'offset') throw const Refusal('It chooses between ways to place it');
          lift = <int, double>{0: 1};
          _modifier(step);
          lift.forEach((int y, double part) => sum[y] = (sum[y] ?? 0) + part / choices.length);
        }
        lift = before;
        this.since = since;
        _convolve(sum);
      case 'cuboid':
        _cuboid(modifier);
      case 'environment_scan':
        _scan(modifier);
      case ModPlacement.onPatch:
        lift = <int, double>{0: 1};
      case 'surface_water_depth_filter':
        deepest = wholeOf(modifier['max_water_depth']);
      case 'surface_relative_threshold_filter':
        final int? top = asNumber(modifier['max_inclusive'])?.round(), bottom = asNumber(modifier['min_inclusive'])?.round();
        if (top != null && top < 0) {
          depth = math.max(depth, -top);
        } else if (bottom != null && bottom > -64) {
          notes.add('Its distance to the ground is not kept');
        }
      case 'surface_level_filter':
        _within(modifier['min_inclusive'], modifier['max_inclusive']);
      case 'block_predicate_filter':
        final Json? predicate = asJson(modifier['predicate']);
        if (predicate != null) asked.add((predicate: predicate, heights: lift.keys.toSet()));
        _predicate(predicate);
        since = <int, double>{0: 1};
      default:
        final String name = type.split(':').last;
        if (name == 'biome_tag' && modifier['tag'] is String) {
          biomeTags.add(fullId('${modifier['tag']}'.replaceFirst('#', '')));
        } else if (name.contains('config') || name == 'condition') {
          notes.add('Leaves out the condition $type');
        } else {
          throw Refusal(type.isEmpty ? 'Its placement cannot be read' : 'Unknown rule of placement: $type');
        }
    }
  }

  void _noise(Json modifier, double Function(double noise) counted) {
    final List<double Function(double)> same = noises[numberOf(modifier['noise_factor'], 200)] ??= <double Function(double)>[];
    double mean() {
      final int steps = 20 * (_spread.length - 1);
      double total = 0;
      for (int i = 0; i < steps; i++) {
        final double noise = ModPlacement.noiseAt((i + 0.5) / steps);
        total += same.fold<double>(1, (double all, double Function(double) each) => all * math.max(0, each(noise)));
      }
      return total / steps;
    }

    final double before = mean();
    same.add(modifier[ModPlacement.once] == true ? (double noise) => counted(noise) > 0 ? 1 : 0 : counted);
    final double more = before == 0 ? 0 : mean() / before;
    _times(more, more.round(), more.round());
  }

  int _far(Object? provider) {
    final Spread spread = spreadOf(provider);
    return math.max(spread.least.abs(), spread.most.abs());
  }

  void _shift(Object? across, Object? up) {
    if (across != null) reach = math.max(reach, _far(across));
    final Spread spread = spreadOf(up);
    if (spread.least == 0 && spread.most == 0) return;
    _convolve(<int, double>{
      for (final MapEntry<int, double> each in chancesOf(up).entries)
        if (each.key.abs() <= 64) each.key: each.value,
    });
  }

  void _convolve(Map<int, double> step) {
    Map<int, double> moved(Map<int, double> heights) {
      final Map<int, double> next = <int, double>{};
      heights.forEach((int from, double part) {
        step.forEach((int y, double chance) {
          if (chance > 0) next[from + y] = (next[from + y] ?? 0) + part * chance;
        });
      });
      return next;
    }

    lift = moved(lift);
    since = moved(since);
  }

  void _cuboid(Json modifier) {
    final double wide = spreadOf(modifier['xz_size']).mean, high = spreadOf(modifier['y_size']).mean;
    final double inner = math.max(0, wide - 2) * math.max(0, wide - 2) * math.max(0, high - 2);
    double cells = wide * wide * high;
    if (modifier['include_interior'] == false) cells -= inner;
    if (modifier['include_edges'] == false) cells = 2 * math.max(0, wide - 2) * math.max(0, wide - 2) + 4 * math.max(0, wide - 2) * math.max(0, high - 2);
    square = true;
    _times(cells, cells.round(), cells.round());
    reach = math.max(reach, wide.ceil());
    final int layers = math.max(1, high.round());
    _convolve(<int, double>{for (int y = 0; y < layers; y++) y: 1 / layers});
  }

  void _scan(Json modifier) {
    final String way = '${modifier['direction_of_search']}'.toLowerCase();
    if (way != 'down' && way != 'up') throw const Refusal('It looks for a wall');
    final Json? target = asJson(modifier['target_condition']);
    final bool solid = _wantsSolid(target);
    if (spot == ModSpot.ground && !solid) {
      final int far = wholeOf(modifier['max_steps'], 32);
      if (target != null) {
        asked.add((predicate: target, heights: <int>{
          for (final int from in lift.keys)
            for (int i = 0; i <= far; i++) way == 'down' ? from - i : from + i,
        }));
      }
      return;
    }
    // Beside the ground the search is short, from any height it needs a cave to begin in.
    if (spot != ModSpot.ground) {
      if ((band?.least ?? limits.bottom) <= limits.sea + inTheSky) share *= ModPlacement._hollow;
      // What looks for air goes through the rock and comes out on the other side.
      final bool out = !solid && _wantsAir(target) && !_wantsSolid(target, way == 'down' ? -1 : 1);
      spot = (way == 'down') != out ? ModSpot.floor : ModSpot.ceiling;
    }
    // The search ends in the ground itself, one block past the free one.
    lift = <int, double>{solid ? (way == 'down' ? -1 : 1) : 0: 1};
    if (target != null) asked.add((predicate: target, heights: <int>{-1, 0, 1}));
    _predicate(target);
  }

  /// Whether [target] asks for a solid block [y] above the place it finds.
  bool _wantsSolid(Json? target, [int y = 0]) => switch (typeOf(target)) {
    'solid' || 'has_sturdy_face' => _above(target!) == y,
    'matching_block_tag' || 'matching_blocks' => _above(target!) == y && !_air(target) && !_water(target),
    'all_of' || 'any_of' => asList(target!['predicates']).any((Object? each) => _wantsSolid(asJson(each), y)),
    'not' => switch (asJson(target!['predicate'])) {
      final Json inner => _air(inner) && _above(inner) == y,
      _ => false,
    },
    _ => false,
  };

  bool _wantsAir(Json? target) => switch (typeOf(target)) {
    'replaceable' => _above(target!) == 0,
    'matching_block_tag' || 'matching_blocks' => _above(target!) == 0 && _air(target),
    'all_of' || 'any_of' => asList(target!['predicates']).any((Object? each) => _wantsAir(asJson(each))),
    _ => false,
  };

  void _within(Object? low, Object? high) {
    final int least = low == null ? -4096 : limits.resolve(low), most = high == null ? 4096 : limits.resolve(high);
    final Band? now = band;
    band = (
      least: math.max(least, now?.least ?? least),
      most: math.min(most, now?.most ?? most),
      distribution: now?.distribution ?? 'UNIFORM',
    );
    if (band!.most < band!.least) throw const Refusal('Its range of heights is empty');
  }

  static bool _air(Json predicate) {
    final List<Object?> names = <Object?>[...asList(predicate['blocks']), ...asList(predicate['tag'])];
    return names.isNotEmpty && names.every((Object? each) => const <String>{'air', 'cave_air', 'void_air'}.contains('$each'.split(':').last));
  }

  static bool _water(Json predicate) => <Object?>[
    ...asList(predicate['blocks']), ...asList(predicate['fluids']), ...asList(predicate['tag']),
  ].any((Object? each) => const <String>{'water', 'flowing_water', '#minecraft:water'}.contains('$each'.replaceFirst('minecraft:', '')));

  /// What stands [y] above the feature itself, or null for a place beside it.
  static int? _above(Json predicate) {
    final List<Object?> offset = asList(predicate['offset']);
    if (offset.isEmpty) return 0;
    if (offset.length != 3) return null;
    return asNumber(offset[0]) == 0 && asNumber(offset[2]) == 0 ? asNumber(offset[1])?.round() : null;
  }

  Set<String> _blocks(Json predicate) => <String>{
    for (final Object? each in <Object?>[...asList(predicate['blocks']), if (predicate['tag'] case final String tag) '#${tag.replaceFirst('#', '')}'])
      if (each is String)
        if (!each.startsWith('#'))
          fullId(each)
        else if (tags[fullId(each.substring(1))] case final List<String> members)
          ...members
        else
          '#${fullId(each.substring(1))}',
  };

  void _predicate(Json? predicate) {
    if (predicate == null) return;
    final String type = typeOf(predicate);
    final int? y = _above(predicate);
    switch (type) {
      case 'all_of':
        for (final Object? each in asList(predicate['predicates'])) {
          _predicate(asJson(each));
        }
      case 'any_of':
        _choice(<Json>[for (final Object? each in asList(predicate['predicates'])) ?asJson(each)]);
      case 'not':
        final Json inner = asJson(predicate['predicate']) ?? const <String, dynamic>{};
        final Set<String> blocks = typeOf(inner).startsWith('matching_block') ? _blocks(inner) : const <String>{};
        if (_air(inner)) {
          if (_above(inner) == 1) hangs = true;
          if (_above(inner) == -1) stands = true;
        } else if (blocks.isNotEmpty && _above(inner) == -1) {
          notGround.addAll(blocks);
        } else if (!_water(inner)) {
          _beside();
        }
      case 'would_survive':
        if (irisBlock(predicate['state'])['block'] case final String plant when y == 0) {
          plant.endsWith('lily_pad') ? onWater = true : plants.add(plant);
        }
      case 'matching_blocks' || 'matching_block_tag' || 'matching_fluids':
        if (y == null) return _beside();
        if (_water(predicate)) {
          if (y == 0 || y == 1) wet = true;
          if (y == -1) onWater = true;
        } else if (type == 'matching_fluids') {
          if (y == 0 && '${predicate['fluids']}'.contains('lava')) inside.add('minecraft:lava');
        } else if (_air(predicate)) {
          if (y == 0) open = true;
        } else {
          if (y == -1) ground.addAll(_blocks(predicate));
          if (y == 0) inside.addAll(_blocks(predicate));
          if (y == 1) {
            above.addAll(_blocks(predicate));
            hangs = true;
          }
          if (y == -1) stands = true;
          if (y != -1 && y != 0 && y != 1) _beside();
        }
      case 'height_range':
        _within(predicate['min_inclusive'], predicate['max_inclusive']);
      case 'below_heightmap':
        if (spot == ModSpot.ground) notes.add('Its need for shade is not kept');
      case 'solid' || 'has_sturdy_face':
        if (y == 1) hangs = true;
        if (y == -1) stands = true;
      case 'replaceable':
        if (y == 0) open = true;
      case 'inside_world_bounds' || 'true' || 'unobstructed':
        break;
      default:
        _beside();
    }
  }

  /// One of several conditions is enough, which Iris only knows for the ground.
  void _choice(List<Json> choices) {
    if (choices.length == 1) return _predicate(choices.single);
    final Set<String> blocks = <String>{}, stands = <String>{};
    for (final Json choice in choices) {
      final String type = typeOf(choice);
      if (type == 'would_survive') {
        stands.add('${irisBlock(choice['state'])['block']}');
      } else if (type.startsWith('matching_block') && _above(choice) == -1 && !_air(choice) && !_water(choice)) {
        blocks.addAll(_blocks(choice));
      } else if (_above(choice) == 0 && (_air(choice) || type == 'replaceable')) {
        // Free of anything, or something it can replace.
        return;
      } else {
        return _beside();
      }
    }
    ground.addAll(blocks);
    plants.addAll(stands);
  }

  void _beside() => notes.add('The blocks around it are not checked');
}
