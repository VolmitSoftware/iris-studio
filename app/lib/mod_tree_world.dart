/// A flat piece of land in which the trees of Minecraft grow by its own rules, with the same dice.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_blocks.dart';
import 'mod_json.dart';
import 'mod_values.dart';

const String air = 'minecraft:air';

final Float32List _single = Float32List(1);

/// [value] with the precision that Minecraft reckons trees in.
double narrow(double value) => (_single..[0] = value)[0];

enum Way {
  down(0, -1, 0, 'y'),
  up(0, 1, 0, 'y'),
  north(0, 0, -1, 'z'),
  south(0, 0, 1, 'z'),
  west(-1, 0, 0, 'x'),
  east(1, 0, 0, 'x');

  final int x, y, z;
  final String axis;
  const Way(this.x, this.y, this.z, this.axis);

  /// In the order in which Minecraft goes through them.
  static const List<Way> around = <Way>[north, east, south, west];
  static Way? of(Object? name) => values.where((Way each) => each.name == name).firstOrNull;

  Way get opposite => values[index ^ 1];
  Way get clockwise => switch (this) {
    north => east,
    east => south,
    south => west,
    west => north,
    _ => this,
  };
}

/// A place within 512 blocks of the middle. The free block on the ground is 0, 0, 0.
extension type const Spot._(int key) {
  static const Spot origin = Spot._((512 << 20) + (512 << 10) + 512);
  factory Spot(int x, int y, int z) => origin.by(x, y, z);

  int get x => (key >> 20) - 512;
  int get y => (key >> 10 & 1023) - 512;
  int get z => (key & 1023) - 512;
  Spot by(int x, int y, int z) => Spot._(key + x * 1048576 + y * 1024 + z);
  Spot to(Way way, [int steps = 1]) => by(way.x * steps, way.y * steps, way.z * steps);
  int distance(Spot other) => (x - other.x).abs() + (y - other.y).abs() + (z - other.z).abs();
}

/// The dice of Minecraft, which are those of java.util.Random.
class Dice implements math.Random {
  static const int _half = 0x1000000, _high = 0x5de, _low = 0xece66d;
  int _top, _bottom;
  Dice(int seed) : _top = (seed ~/ _half % _half) ^ _high, _bottom = (seed % _half) ^ _low;

  /// Halves of 24 bits, since the web has no whole numbers of 64.
  void _turn() {
    final int bottom = _bottom * _low + 11;
    _top = (_top * _low + _bottom * _high + bottom ~/ _half) % _half;
    _bottom = bottom % _half;
  }

  int _next31() {
    _turn();
    return _top * 128 + _bottom ~/ 131072;
  }

  @override
  int nextInt(int max) {
    if (max < 1) throw const Refusal('A range in its description is empty');
    if (max & (max - 1) == 0) return _next31() ~/ (0x80000000 ~/ max);
    while (true) {
      final int bits = _next31(), value = bits % max;
      if (bits - value + max - 1 < 0x80000000) return value;
    }
  }

  /// One roll, so that a list with weights gives what the game picks where their sum is a power of two.
  @override
  double nextDouble() => _next31() / 0x80000000;

  @override
  bool nextBool() => _next31() >= 0x40000000;

  double nextFloat() {
    _turn();
    return _top / _half;
  }

  T pick<T>(List<T> from) => from.isEmpty ? throw const Refusal('A list in its description is empty') : from[nextInt(from.length)];

  List<T> shuffled<T>(Iterable<T> from) {
    final List<T> list = from.toList();
    for (int i = list.length; i > 1; i--) {
      final int other = nextInt(i);
      final T last = list[i - 1];
      list[i - 1] = list[other];
      list[other] = last;
    }
    return list;
  }
}

/// The seed of the trees of the feature with this [key].
int treeSeed(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x193 + (hash % 0x100) * 0x1000000) % 0x100000000;
  }
  return hash;
}

String stateText(String id, Map<String, String> values) {
  if (values.isEmpty) return id;
  final List<String> names = values.keys.toList()..sort();
  return '$id[${<String>[for (final String name in names) '$name=${values[name]}'].join(',')}]';
}

/// A block state in one of the forms of Minecraft as `id[name=value]`.
String stateOf(Object? state) {
  final Json block = irisBlock(state);
  return stateText('${block['block']}', (block['data'] as Map<String, String>?) ?? const <String, String>{});
}

String idOf(String state) {
  final int bracket = state.indexOf('[');
  return bracket < 0 ? state : state.substring(0, bracket);
}

Map<String, String> valuesOf(String state) {
  final int bracket = state.indexOf('[');
  if (bracket < 0) return <String, String>{};
  return <String, String>{
    for (final String pair in state.substring(bracket + 1, state.length - 1).split(',')) pair.split('=').first: pair.split('=').last,
  };
}

final Map<(String, String, String), String> _changed = <(String, String, String), String>{};

/// [state] with another value, also when it does not say that it has [name].
String withValue(String state, String name, String value) {
  if (_changed.length > 4096) _changed.clear();
  return _changed[(state, name, value)] ??= stateText(idOf(state), valuesOf(state)..[name] = value);
}

bool isTreeLog(String state) {
  final String id = idOf(state);
  return id.endsWith('_log') || id.endsWith('_wood') || id.endsWith('_hyphae') || id.endsWith('_stem') && !id.endsWith('mushroom_stem');
}

/// [state] lying along [axis], where it is a block that can.
String lying(String state, String axis) =>
    state.contains('axis=') || !state.contains('[') && isTreeLog(state) ? withValue(state, 'axis', axis) : state;

/// Whether a leaf says how far its log is. A state of a mod without any value goes by its name.
bool isTreeLeaf(String state) => state.contains('distance=') || !state.contains('[') && state.endsWith('_leaves');

bool _isLeaves(String state) => idOf(state).endsWith('_leaves') || state.contains('persistent=');

class TreeWorld {
  final Map<Spot, String> blocks = <Spot, String>{};
  final Dice dice;

  /// What the ground is made of.
  final String ground;

  /// Whether the ground lies at an odd height, which moves the rings of large spruces.
  final int odd;

  /// The members of the block tags that the feature names.
  final Map<String, List<String>> tags;
  late final double _drift = treeSeed('$ground${dice._top}${dice._bottom}') % 4096 * 1.0;
  TreeWorld(this.dice, {this.ground = 'minecraft:grass_block', this.odd = 0, this.tags = const <String, List<String>>{}});

  String before(Spot at) => at.y >= 0 ? air : at.y == -1 ? ground : at.y > -4 ? 'minecraft:dirt' : 'minecraft:stone';
  String at(Spot at) => blocks[at] ?? before(at);
  bool isAir(Spot at) => this.at(at) == air;

  static const Set<String> _soft = <String>{
    'minecraft:vine', 'minecraft:glow_lichen', 'minecraft:leaf_litter', 'minecraft:hanging_roots', 'minecraft:shelf_mushroom',
    'minecraft:pale_moss_carpet', 'minecraft:water', 'minecraft:short_grass', 'minecraft:fern',
  };

  /// Whether a tree grows through it.
  bool isFree(Spot at) {
    final String state = this.at(at);
    if (state == air) return true;
    final String id = idOf(state);
    return _isLeaves(state) || _soft.contains(id) || (tags['minecraft:replaceable_by_trees']?.contains(id) ?? false);
  }

  bool isLog(Spot at) => isTreeLog(this.at(at));

  /// Whether a mushroom at a trunk or a fungus takes its place.
  bool isReplaceable(Spot at) {
    final String state = this.at(at);
    return state == air || _soft.contains(idOf(state));
  }

  /// Whether nothing can be seen past it.
  bool isSolid(Spot at) {
    final String state = this.at(at);
    if (state == air || _isLeaves(state)) return false;
    return at.y < 0 || isTreeLog(state) || state.contains('_mushroom_block') || state.contains('mushroom_stem');
  }

  /// The first free block above everything but leaves.
  int top(int x, int z) {
    int found = 0;
    blocks.forEach((Spot at, String state) {
      if (at.x == x && at.z == z && at.y >= found && isSolid(at)) found = at.y + 1;
    });
    return found;
  }

  /// The members of a tag. Without files of Minecraft its name has to do.
  bool _tagged(String tag, String id) {
    final List<String>? members = tags[tag];
    if (members != null) return members.contains(id);
    final String name = tag.split(':').last;
    if (name == 'air') return id == air;
    if (name == 'leaves') return id.endsWith('_leaves');
    if (name == 'logs') return isTreeLog(id);
    if (name.contains('grow_through')) return false;
    return name.contains('cannot_replace') ? id == 'minecraft:dirt' : id != air && (id == ground || id == 'minecraft:dirt');
  }

  bool _names(Object? blocks, String id) => asList(blocks).any(
    (Object? each) => each is String && (each.startsWith('#') ? _tagged(fullId(each.substring(1)), id) : fullId(each) == id),
  );

  /// Whether the block at a place is one that [holders] name, as ids or as tags.
  bool holds(Object? holders, Spot at) => _names(holders, idOf(this.at(at)));

  /// Asks what a rule of Minecraft asks. Rules that nobody knows are met.
  bool test(Object? predicate, Spot at) {
    final Json json = asJson(predicate) ?? const <String, dynamic>{};
    final List<Object?> offset = asList(json['offset']);
    final Spot there = offset.length == 3 ? at.by(wholeOf(offset[0]), wholeOf(offset[1]), wholeOf(offset[2])) : at;
    final String id = idOf(this.at(there));
    return switch (typeOf(json)) {
      'matching_blocks' => _names(json['blocks'], id),
      'matching_block_tag' => _tagged(fullId('${json['tag']}'.replaceFirst('#', '')), id),
      'matching_fluids' => asList(json['fluids']).any((Object? each) => '$each'.endsWith('empty')),
      'not' => !test(json['predicate'], at),
      'all_of' => asList(json['predicates']).every((Object? each) => test(each, at)),
      'any_of' => asList(json['predicates']).any((Object? each) => test(each, at)),
      'solid' => id != air,
      'replaceable' => isReplaceable(there),
      _ => true,
    };
  }

  /// What [provider] puts at a place, or null when it leaves the block there.
  String? some(Object? provider, Spot at, [int depth = 0]) {
    if (depth > 8) throw const Refusal('Its blocks refer to themselves');
    final Json? json = asJson(provider);
    String? inner(Object? provider) => some(provider, at, depth + 1);
    switch (providerType(provider)) {
      case '':
        if (json != null && blockId(json) == null && json.containsKey('state')) return inner(json['state']);
        return stateOf(provider);
      case 'soil_beneath_tree':
        return _tagged('minecraft:cannot_replace_below_tree_trunk', idOf(this.at(at))) ? null : 'minecraft:dirt';
      case 'podzol_beneath_tree':
        return _tagged('minecraft:beneath_tree_podzol_replaceable', idOf(this.at(at))) ? 'minecraft:podzol[snowy=false]' : null;
      case 'simple':
        return inner(json!['state']);
      case 'weighted':
        final Json entry = rollWeighted(asList(json!['entries']), dice);
        return inner(entry['data'] ?? entry);
      case 'rotated':
        final Way way = Way.of(json!['direction']) ?? dice.pick(Way.values);
        String state = inner(json['state'])!;
        final Map<String, String> has = valuesOf(state);
        if (has.containsKey('axis') || isTreeLog(state)) state = withValue(state, 'axis', way.axis);
        if (has.containsKey('facing')) state = withValue(state, 'facing', way.name);
        return state;
      case 'randomized_int':
        final String? state = inner(json!['source']);
        return state == null ? null : withValue(state, '${json['property']}', '${rollOf(json['values'], dice)}');
      case 'copy_properties':
        final String? state = inner(json!['source'] ?? json['block']);
        return state == null ? null : stateText(idOf(state), valuesOf(state)..addAll(valuesOf(this.at(at))));
      case 'random_block':
        return stateOf(dice.pick(asList(json!['blocks'])));
      case 'rule_based':
        for (final Object? each in asList(json!['rules'])) {
          final Json rule = asJson(each) ?? const <String, dynamic>{};
          if (!test(rule['if_true'], at)) continue;
          final String? state = inner(rule['then']);
          if (state != null) return state;
        }
        return json['fallback'] == null ? null : inner(json['fallback']);
      case 'noise':
        return stateOf(_wave(asList(json!['states']), at, numberOf(json['scale'], 1)));
      case 'dual_noise':
        final List<Object?> states = asList(json!['states']), variety = asList(json['variety']);
        final int least = wholeOf(variety.firstOrNull, 1), most = wholeOf(variety.lastOrNull, least);
        final int count = least + ((_noise(at, numberOf(json['slow_scale'], 1)) + 1) / 2 * (most + 1 - least)).floor().clamp(0, most - least);
        return stateOf(_wave(<Object?>[
          for (int i = 0; i < count; i++) _wave(states, at.by(i * 37, 0, i * 23), numberOf(json['slow_scale'], 1)),
        ], at, numberOf(json['scale'], 1)));
      case 'noise_threshold':
        if (_noise(at, numberOf(json!['scale'], 1)) < numberOf(json['threshold'])) return stateOf(dice.pick(asList(json['low_states'])));
        return stateOf(dice.nextFloat() < numberOf(json['high_chance']) ? dice.pick(asList(json['high_states'])) : json['default_state']);
      case final String type:
        throw Refusal(unknownProvider(type));
    }
  }

  String state(Object? provider, Spot at) => some(provider, at) ?? this.at(at);

  /// Neighbours get alike blocks. Where in the world a tree stands is not known, so each one is somewhere else.
  Object? _wave(List<Object?> states, Spot at, double scale) {
    if (states.isEmpty) throw const Refusal('A list in its description is empty');
    return states[((1 + _noise(at, scale)) / 2 * states.length).floor().clamp(0, states.length - 1)];
  }

  double _noise(Spot at, double scale) {
    double corner(int x, int y, int z) => (treeSeed('$x $y $z') % 65536) / 32768 - 1;
    double smooth(double t) => t * t * (3 - 2 * t);
    final double x = at.x * scale + _drift + .5, y = at.y * scale + .5, z = at.z * scale + _drift * 3 + .5;
    final int lowX = x.floor(), lowY = y.floor(), lowZ = z.floor();
    double sum = 0;
    for (int i = 0; i < 8; i++) {
      final int dx = i & 1, dy = i >> 1 & 1, dz = i >> 2;
      double part(double t, int side) => side == 1 ? smooth(t) : 1 - smooth(t);
      sum += corner(lowX + dx, lowY + dy, lowZ + dz) * part(x - lowX, dx) * part(y - lowY, dy) * part(z - lowZ, dz);
    }
    return sum;
  }
}

/// Why a part of a tree with this [type] cannot be grown. Types of mods have a namespace.
String unknownPart(String what, String type) =>
    type.contains(':') ? "Only the mod's own code describes the $what $type" : 'Iris has nothing like the $what $type';

String unknownProvider(String type) => unknownPart('choice of blocks', type);

/// The type of a block state provider by its present name. Empty for a plain block.
String providerType(Object? provider) {
  if (provider is String) {
    return const <String>{'minecraft:soil_beneath_tree', 'minecraft:podzol_beneath_tree'}.contains(fullId(provider)) ? fullId(provider).substring(10) : '';
  }
  final String type = typeOf(provider);
  return switch (type) {
    'simple_state_provider' => 'simple',
    'weighted_state_provider' || 'lithostitched:weighted' => 'weighted',
    'rotated_block_provider' => 'rotated',
    'randomized_int_state_provider' => 'randomized_int',
    'rule_based_state_provider' => 'rule_based',
    'noise_provider' => 'noise',
    'dual_noise_provider' => 'dual_noise',
    'noise_threshold_provider' => 'noise_threshold',
    'lithostitched:random_block' => 'random_block',
    _ => type,
  };
}

const Set<String> knownProviders = <String>{
  '', 'simple', 'weighted', 'rotated', 'randomized_int', 'rule_based', 'noise', 'dual_noise', 'noise_threshold', 'random_block',
  'copy_properties', 'soil_beneath_tree', 'podzol_beneath_tree',
};
