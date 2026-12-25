/// The conditions and block choices of Minecraft, tried at a place of a [ShapeWorld].
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_blocks.dart';
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_random.dart';
import 'mod_values.dart';
import 'nbt.dart' show Nbt;

typedef Spot = (int x, int y, int z);

const Map<String, Spot> directions = <String, Spot>{
  'down': (0, -1, 0), 'up': (0, 1, 0), 'north': (0, 0, -1), 'south': (0, 0, 1), 'west': (-1, 0, 0), 'east': (1, 0, 0),
};
const List<Spot> sides = <Spot>[(0, 0, -1), (1, 0, 0), (0, 0, 1), (-1, 0, 0)];

String opposite(String direction) => const <String, String>{
  'down': 'up', 'up': 'down', 'north': 'south', 'south': 'north', 'west': 'east', 'east': 'west',
}[direction]!;

/// The land around the middle of a shape. Y 0 is where the shape begins.
class ShapeScene {
  /// What a cell holds before anything is built.
  final String Function(int x, int y, int z) land;

  /// Everything from here on is air.
  final int top;

  /// The place of the middle in the world, for noise and for heights.
  final int x, y, z;
  const ShapeScene(this.land, this.top, {this.x = 0, this.y = 70, this.z = 0});
}

/// The land with everything that was built in it.
class ShapeWorld {
  static const int _half = 512, _size = 1024, _mostLooks = 4000000;
  final ShapeScene scene;
  final Map<int, String> _cells = <int, String>{};
  final Map<Spot, Map<String, Nbt>> _tiles = <Spot, Map<String, Nbt>>{};
  int _top, _looks = 0;

  /// The only end of a cave to build at: 1 is its floor, -1 its ceiling, and 0 both.
  final int only;

  /// The end of a cave that is being built at, with the same numbers.
  int side = 0;
  ShapeWorld(this.scene, {this.only = 0}) : _top = scene.top;

  static bool _holds(int value) => value >= -_half && value < _half;
  static int _key(int x, int y, int z) => ((y + _half) * _size + z + _half) * _size + x + _half;

  bool get isEmpty => _cells.isEmpty;

  String at(int x, int y, int z) {
    if (++_looks > _mostLooks) throw const Refusal('It is too large for one object');
    return (_holds(x) && _holds(y) && _holds(z) ? _cells[_key(x, y, z)] : null) ?? scene.land(x, y, z);
  }

  void put(int x, int y, int z, String state) {
    if (only != 0 && side == -only) return;
    if (!_holds(x) || !_holds(y) || !_holds(z)) throw const Refusal('It is too large for one object');
    _cells[_key(x, y, z)] = state;
    if (_tiles.isNotEmpty) _tiles.remove((x, y, z));
    if (y >= _top) _top = y + 1;
  }

  /// Puts a block that remembers something, such as the loot of a chest.
  void putTile(int x, int y, int z, String state, Map<String, Nbt> fields) {
    put(x, y, z, state);
    if (fields.isNotEmpty) _tiles[(x, y, z)] = fields;
  }

  Map<String, Nbt>? tile(int x, int y, int z) => _tiles[(x, y, z)];

  /// Leaves air behind also where the land around the middle had none to remove.
  void carve(int x, int y, int z) => put(x, y, z, carved);

  /// The first free block over the highest one that [counts].
  int height(int x, int z, bool Function(String state) counts) {
    int y = _top;
    while (y > -_half && !counts(at(x, y - 1, z))) {
      y--;
    }
    return y;
  }

  /// Everything that was put, without air and water where there was the same before.
  Iterable<(int x, int y, int z, String state)> get cells sync* {
    for (final MapEntry<int, String> cell in _cells.entries) {
      final int x = cell.key % _size - _half, z = cell.key ~/ _size % _size - _half, y = cell.key ~/ (_size * _size) - _half;
      final String state = cell.value;
      if (state == carved) {
        yield (x, y, z, carved);
      } else if (isAir(state)) {
        if (!isAir(scene.land(x, y, z))) yield (x, y, z, carved);
      } else if (!isFluid(state) || state != scene.land(x, y, z)) {
        yield (x, y, z, state);
      }
    }
  }
}

/// Answers for one world and one stream of random numbers.
class ShapeRules {
  final ShapeWorld world;
  final ShapeBlocks blocks;
  final ShapeRandom random;
  final HeightLimits limits;
  final Set<String> notes;
  final Map<Json, ShapeNoise> _noises;
  ShapeRules(this.world, this.blocks, this.random, this.limits, this.notes, this._noises);

  /// The height in the shape of a height that the world counts.
  int heightOf(Object? anchor) => limits.resolve(anchor) - world.scene.y;

  static Spot offsetOf(Object? offset) => switch (offset) {
    [final num x, final num y, final num z] => (x.round(), y.round(), z.round()),
    _ => (0, 0, 0),
  };

  bool test(Object? predicate, int x, int y, int z) {
    final Json? json = asJson(predicate);
    // A set of blocks can stand for the condition about it.
    if (json == null) return predicate == null || blocks.among(predicate, world.at(x, y, z));
    final (int dx, int dy, int dz) = offsetOf(json['offset']);
    String there() => world.at(x + dx, y + dy, z + dz);
    switch (typeOf(json)) {
      case 'true' || 'always_true' || 'unobstructed' || 'matching_biomes':
        return true;
      case 'not':
        return !test(json['predicate'], x, y, z);
      case 'all_of':
        return asList(json['predicates']).every((Object? each) => test(each, x, y, z));
      case 'any_of':
        return asList(json['predicates']).any((Object? each) => test(each, x, y, z));
      case 'matching_blocks':
        return blocks.among(json['blocks'], there());
      case 'matching_block_tag':
        return blocks.among('#${'${json['tag']}'.replaceFirst('#', '')}', there());
      case 'matching_fluids':
        final String fluid = fluidOf(there()) ?? 'empty';
        return asList(json['fluids']).any((Object? each) {
          final String name = '$each'.replaceFirst('#', '').split(':').last;
          return name == fluid || name == 'flowing_$fluid';
        });
      case 'solid':
        return isSolid(there());
      case 'replaceable':
        return isReplaceable(there());
      case 'has_sturdy_face':
        return isSturdy(there(), '${json['direction']}'.toLowerCase());
      case 'would_survive':
        return survives(stateText(json['state']), x + dx, y + dy, z + dz);
      case 'inside_world_bounds':
        final int at = y + dy + world.scene.y;
        return at >= limits.bottom && at < limits.bottom + limits.height;
      case 'height_range':
        return y >= heightOf(json['min_inclusive']) && y <= heightOf(json['max_inclusive']);
      case 'below_heightmap':
        return y < world.height(x, z, counting('${json['heightmap']}'));
      case 'volume_match':
        final (int x0, int y0, int z0) = offsetOf(json['min']);
        final (int x1, int y1, int z1) = offsetOf(json['max']);
        for (int ox = x0; ox <= x1; ox++) {
          for (int oz = z0; oz <= z1; oz++) {
            for (int oy = y0; oy <= y1; oy++) {
              if (!test(json['match'], x + ox, y + oy, z + oz)) return false;
            }
          }
        }
        return true;
      case final String type:
        throw Refusal('Unknown condition: $type');
    }
  }

  /// What a map of heights stops at.
  static bool Function(String state) counting(String heightmap) => switch (heightmap) {
    'OCEAN_FLOOR' || 'OCEAN_FLOOR_WG' => isSolid,
    'MOTION_BLOCKING' => (String state) => isSolid(state) || fluidOf(state) != null,
    'MOTION_BLOCKING_NO_LEAVES' => (String state) => !isLeaves(state) && (isSolid(state) || fluidOf(state) != null),
    'WORLD_SURFACE' || 'WORLD_SURFACE_WG' => (String state) => !isAir(state),
    _ => throw Refusal('Unknown map of heights: $heightmap'),
  };

  /// Whether [state] could stay here without falling off.
  bool survives(String state, int x, int y, int z) {
    final String below = world.at(x, y - 1, z), name = idOf(state).split(':').last;
    if (name.contains('lily_pad')) return fluidOf(below) == 'water';
    if (RegExp(r'seagrass|kelp|sea_pickle|coral$|coral_fan').hasMatch(name)) return isSturdy(below, 'up') && fluidOf(world.at(x, y, z)) == 'water';
    if (RegExp(r'hanging|vine|spore_blossom').hasMatch(name)) return isSolid(world.at(x, y + 1, z)) || sides.any((Spot side) => isFull(world.at(x + side.$1, y, z + side.$3)));
    if (RegExp(r'pointed_dripstone|_spike$|icicle').hasMatch(name)) {
      final bool down = state.contains('vertical_direction=down');
      final String base = world.at(x, y + (down ? 1 : -1), z);
      return isSturdy(base, down ? 'down' : 'up') || idOf(base) == idOf(state);
    }
    if (RegExp(r'(cluster|_bud)$').hasMatch(name)) {
      final String facing = valuesOf(state)['facing'] ?? 'up';
      final (int dx, int dy, int dz) = directions[opposite(facing)]!;
      return isSturdy(world.at(x + dx, y + dy, z + dz), facing);
    }
    if (RegExp(r'carpet$|^snow$|torch$|petals$|litter$').hasMatch(name)) return isSolid(below);
    if (isPlant(state)) return isSolid(below) && isFull(below);
    return true;
  }

  /// Whether the replacement rule [rule] fits [state].
  bool matches(Object? rule, String state, int y) {
    final Json json = asJson(rule) ?? const <String, dynamic>{};
    final String type = json.containsKey('predicate_type') ? typeOf(json, 'predicate_type') : typeOf(json);
    bool chance() => random.nextDouble() < numberOf(json['probability'], 1);
    bool same(Object? wanted) {
      final String text = stateText(wanted);
      final Map<String, String> values = valuesOf(state);
      return idOf(text) == idOf(state) && valuesOf(text).entries.every((MapEntry<String, String> each) => (values[each.key] ?? each.value) == each.value);
    }

    return switch (type) {
      'always_true' => true,
      'block_match' => blocks.among(json['block'], state),
      'random_block_match' => blocks.among(json['block'], state) && chance(),
      'blockstate_match' => same(json['block_state']),
      'random_blockstate_match' => same(json['block_state']) && chance(),
      'tag_match' => blocks.among('#${'${json['tag']}'.replaceFirst('#', '')}', state),
      'height_match' => y + world.scene.y >= wholeOf(json['min_inclusive'], -4096) && y + world.scene.y <= wholeOf(json['max_inclusive'], 4096),
      'not' => !matches(json['predicate'] ?? json['rule'], state, y),
      'all_of' => asList(json['predicates'] ?? json['rules']).every((Object? each) => matches(each, state, y)),
      'any_of' => asList(json['predicates'] ?? json['rules']).any((Object? each) => matches(each, state, y)),
      _ => throw Refusal('Unknown rule for blocks: $type'),
    };
  }

  /// One noise for all variants of a shape.
  ShapeNoise noise(Json settings, Object? seed) => _noises.putIfAbsent(settings, () => ShapeNoise(settings, seed));

  double _valueOf(Json provider, String settings, double scale, int x, int y, int z) {
    if (provider[settings] is! Json) throw const Refusal('Its noise is described elsewhere');
    return noise(provider[settings] as Json, provider['seed']).sample((x + world.scene.x) * scale, (y + world.scene.y) * scale, (z + world.scene.z) * scale);
  }

  static Object? _spread(List<Object?> states, double value) =>
      states.isEmpty ? throw const Refusal('It places no block') : states[(((1 + value) / 2).clamp(0, 0.9999) * states.length).floor()];

  /// The block that [provider] puts here, or null for none.
  String? pick(Object? provider, int x, int y, int z) {
    final Json? json = asJson(provider);
    if (json == null || !json.containsKey('type')) {
      if (json != null && blockId(json) == null && json.containsKey('state')) return pick(json['state'], x, y, z);
      return stateText(provider);
    }
    switch (typeOf(json)) {
      case 'simple_state_provider' || 'simple':
        return stateText(json['state']);
      case 'weighted_state_provider' || 'weighted':
        return stateText(rollWeighted(asList(json['entries']), random)['data']);
      case 'noise_provider' || 'noise':
        return stateText(_spread(asList(json['states']), _valueOf(json, 'noise', numberOf(json['scale']), x, y, z)));
      case 'dual_noise_provider' || 'dual_noise':
        final double slow = numberOf(json['slow_scale']);
        final (int least, int most) = switch (json['variety']) {
          [final num low, final num high] => (low.round(), high.round()),
          final num one => (one.round(), one.round()),
          final Json range => (wholeOf(range['min_inclusive']), wholeOf(range['max_inclusive'])),
          _ => (1, 1),
        };
        final double place = ((_valueOf(json, 'slow_noise', slow, x, y, z) + 1) / 2).clamp(0, 1).toDouble();
        final int variety = (least + place * (most + 1 - least)).floor().clamp(1, 64);
        final List<Object?> states = asList(json['states']);
        final List<Object?> some = <Object?>[
          for (int i = 0; i < variety; i++) _spread(states, _valueOf(json, 'slow_noise', slow, x + i * 54545, y, z + i * 34234)),
        ];
        return stateText(_spread(some, _valueOf(json, 'noise', numberOf(json['scale']), x, y, z)));
      case 'noise_threshold_provider' || 'noise_threshold':
        final List<Object?> low = asList(json['low_states']), high = asList(json['high_states']);
        if (_valueOf(json, 'noise', numberOf(json['scale']), x, y, z) < numberOf(json['threshold'])) return stateText(low[random.nextInt(low.length)]);
        return stateText(random.nextDouble() < numberOf(json['high_chance']) ? high[random.nextInt(high.length)] : json['default_state']);
      case 'random_block':
        final List<String> members = blocks.members(json['blocks']);
        return members.isEmpty ? null : members[random.nextInt(members.length)];
      case 'randomized_int_state_provider' || 'randomized_int':
        final String? source = pick(json['source'], x, y, z);
        return source == null ? null : withValue(source, '${json['property']}', '${rollOf(json['values'], random)}');
      case 'rotated_block_provider':
        return _along(stateText(json['state']), const <String>['east', 'up', 'south'][random.nextInt(3)], axis: true);
      case 'rotated':
        final String? source = pick(json['state'], x, y, z);
        if (source == null) return null;
        final Object? fixed = json['direction'];
        return _along(source, fixed is String ? fixed.toLowerCase() : directions.keys.elementAt(random.nextInt(6)));
      case 'rule_based_state_provider' || 'rule_based':
        for (final Object? each in asList(json['rules'])) {
          final Json rule = asJson(each) ?? const <String, dynamic>{};
          if (!test(rule['if_true'], x, y, z)) continue;
          final String? found = pick(rule['then'], x, y, z);
          if (found != null) return found;
        }
        return json['fallback'] == null ? null : pick(json['fallback'], x, y, z);
      case 'copy_properties':
        final String? source = pick(json['source'] ?? json['block'], x, y, z);
        if (source == null) return null;
        final Map<String, String> same = valuesOf(world.at(x, y, z))..removeWhere((String key, _) => !blocks.has(source, key));
        return stateOf(idOf(source), <String, String>{...valuesOf(source), ...same});
      case final String type:
        throw Refusal('Unknown choice of blocks: $type');
    }
  }

  String _along(String state, String direction, {bool axis = false}) {
    String turned = state;
    if (blocks.has(state, 'axis')) {
      turned = withValue(turned, 'axis', const <String, String>{'up': 'y', 'down': 'y', 'north': 'z', 'south': 'z'}[direction] ?? 'x');
    }
    if (axis || !blocks.has(state, 'facing')) return turned;
    final bool level = direction != 'up' && direction != 'down';
    return level || blocks.turnsUp(state) ? withValue(turned, 'facing', direction) : turned;
  }

  int roll(Object? provider) => rollOf(provider, random);
  double number(Object? provider) => rollNumber(provider, random);
  /// What the game draws with nextFloat, and with nextDouble.
  double get unit => random.nextDouble();
  double get fine => random.nextFine();
  int within(int least, int most) => random.between(math.min(least, most), math.max(least, most));
}
