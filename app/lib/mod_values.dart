/// The numbers, heights and block states in the features of Minecraft, in all their written forms.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_blocks.dart';
import 'mod_json.dart';
import 'pack.dart';
import 'vanilla_land.dart';

/// Why a feature cannot become a part of the pack, in words for its page.
class Refusal implements Exception {
  final String reason;
  const Refusal(this.reason);
  @override
  String toString() => reason;
}

/// The type of [value] without its namespace. Types of mods keep theirs.
String typeOf(Object? value, [String key = 'type']) {
  final Object? type = asJson(value)?[key];
  if (type is! String) return '';
  final String full = fullId(type);
  return full.startsWith('minecraft:') ? full.substring(10) : full;
}

double numberOf(Object? value, [double? otherwise]) =>
    asNumber(value) ?? otherwise ?? (throw const Refusal('A number is missing in its description'));

int wholeOf(Object? value, [int? otherwise]) {
  final double? number = asNumber(value);
  return number != null && number.isFinite ? number.round() : otherwise ?? (throw const Refusal('A number is missing in its description'));
}

double rounded(double value) => math.max(0.000001, (value * 1000000).round() / 1000000);

/// What a number provider gives on average, and its limits.
typedef Spread = ({double mean, int least, int most});

const int _maxListed = 4096;

(int, int) _limits(Json provider) {
  final Json holder = provider.containsKey('min_inclusive') ? provider : asJson(provider['value']) ?? provider;
  final int least = wholeOf(holder['min_inclusive']), most = wholeOf(holder['max_inclusive']);
  if (most < least) throw const Refusal('A range in its description is empty');
  return (least, most);
}

Spread spreadOf(Object? provider) {
  if (provider is num) return (mean: provider.toDouble(), least: provider.round(), most: provider.round());
  final Json json = asJson(provider) ?? const <String, dynamic>{};
  switch (typeOf(json)) {
    case 'constant':
      return spreadOf(json['value']);
    case 'uniform':
      final (int least, int most) = _limits(json);
      return (mean: (least + most) / 2, least: least, most: most);
    case 'biased_to_bottom':
      final (int least, int most) = _limits(json);
      return (mean: least + (most - least) / 4, least: least, most: most);
    case 'very_biased_to_bottom':
      final (int least, int most) = _limits(json);
      return (mean: least + (most - least) / 8, least: least, most: most);
    case 'trapezoid':
      final int a = wholeOf(json['min']), b = wholeOf(json['max']);
      return (mean: (a + b) / 2, least: math.min(a, b), most: math.max(a, b));
    case 'clamped' || 'clamped_normal':
      final Map<int, double> chances = chancesOf(json);
      return (
        mean: chances.entries.fold<double>(0, (double sum, MapEntry<int, double> each) => sum + each.key * each.value),
        least: chances.keys.reduce(math.min),
        most: chances.keys.reduce(math.max),
      );
    case 'weighted_list':
      double sum = 0, weights = 0;
      int? least, most;
      for (final Object? entry in asList(json['distribution'])) {
        final double weight = numberOf(asJson(entry)?['weight'], 1);
        final Spread inner = spreadOf(asJson(entry)?['data']);
        sum += inner.mean * weight;
        weights += weight;
        least = math.min(least ?? inner.least, inner.least);
        most = math.max(most ?? inner.most, inner.most);
      }
      if (weights <= 0 || least == null || most == null) throw const Refusal('A list of numbers in its description is empty');
      return (mean: sum / weights, least: least, most: most);
    case final String type:
      throw Refusal(type.isEmpty ? 'A number is missing in its description' : 'Unknown kind of number: $type');
  }
}

/// How likely [provider] gives each of its values.
Map<int, double> chancesOf(Object? provider) {
  if (provider is num) return <int, double>{provider.round(): 1};
  final Json json = asJson(provider) ?? const <String, dynamic>{};
  final Map<int, double> chances = <int, double>{};
  void add(int value, double chance) {
    if (chance > 0) chances[value] = (chances[value] ?? 0) + chance;
  }

  final String type = typeOf(json);
  switch (type) {
    case 'constant':
      return chancesOf(json['value']);
    case 'uniform' || 'biased_to_bottom' || 'very_biased_to_bottom':
      final (int least, int most) = _limits(json);
      if (most - least >= _maxListed) throw const Refusal('A range in its description is too long');
      List<double> even = List<double>.filled(most - least + 1, 1 / (most - least + 1));
      for (int again = type == 'uniform' ? 0 : type == 'biased_to_bottom' ? 1 : 2; again > 0; again--) {
        double above = 0;
        even = <double>[for (int i = even.length - 1; i >= 0; i--) above += even[i] / (i + 1)].reversed.toList();
      }
      for (final (int i, double chance) in even.indexed) {
        add(least + i, chance);
      }
    case 'trapezoid':
      final int least = wholeOf(json['min']), most = wholeOf(json['max']), range = most - least;
      if (range <= 0) return <int, double>{least: 1};
      if (range >= _maxListed) throw const Refusal('A range in its description is too long');
      // Two dice that make the slopes and the flat part between them.
      final int second = math.max(0, (range - wholeOf(json['plateau'], 0)) ~/ 2), first = range - second;
      for (int offset = 0; offset <= range; offset++) {
        final int pairs = math.max(0, math.min(first, offset) - math.max(0, offset - second) + 1).toInt();
        add(least + offset, pairs / ((first + 1) * (second + 1)));
      }
    case 'clamped':
      final int low = wholeOf(json['min_inclusive']), high = wholeOf(json['max_inclusive']);
      chancesOf(json['source']).forEach((int value, double chance) => add(value.clamp(low, high), chance));
    case 'clamped_normal':
      final int low = wholeOf(json['min_inclusive']), high = wholeOf(json['max_inclusive']);
      final double mean = numberOf(json['mean']), deviation = numberOf(json['deviation']);
      if (high - low >= _maxListed) throw const Refusal('A range in its description is too long');
      if (deviation <= 0) return <int, double>{mean.clamp(low, high).toInt(): 1};
      double below(int value) => (1 + _erf((value - mean) / (deviation * math.sqrt2))) / 2;
      for (int value = low; value <= high; value++) {
        add(value, (value == high ? 1 : below(value < 0 ? value : value + 1)) - (value == low ? 0 : below(value > 0 ? value : value - 1)));
      }
    case 'weighted_list':
      final List<Object?> entries = asList(json['distribution']);
      double weight(Object? entry) => math.max(0, numberOf(asJson(entry)?['weight'], 1));
      final double all = entries.fold<double>(0, (double sum, Object? each) => sum + weight(each));
      if (all <= 0) throw const Refusal('A list of numbers in its description is empty');
      for (final Object? entry in entries) {
        chancesOf(asJson(entry)?['data']).forEach((int value, double chance) => add(value, chance * weight(entry) / all));
      }
    case final String type:
      throw Refusal(type.isEmpty ? 'A number is missing in its description' : 'Unknown kind of number: $type');
  }
  return chances;
}

/// How much of a normal spread lies within [x], after Abramowitz and Stegun 7.1.26.
double _erf(double x) {
  final double t = 1 / (1 + 0.3275911 * x.abs());
  final double tail = t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429)))) * math.exp(-x * x);
  return x < 0 ? tail - 1 : 1 - tail;
}

/// One value of [provider], as the game rolls it.
int rollOf(Object? provider, math.Random random) {
  if (provider is num) return provider.round();
  final Json json = asJson(provider) ?? const <String, dynamic>{};
  int between(int least, int most) => most <= least ? least : least + random.nextInt(math.min(1 << 20, most - least + 1));
  switch (typeOf(json)) {
    case 'constant':
      return rollOf(json['value'], random);
    case 'uniform':
      final (int least, int most) = _limits(json);
      return between(least, most);
    case 'biased_to_bottom':
      final (int least, int most) = _limits(json);
      return least + random.nextInt(random.nextInt(math.min(1 << 20, most - least + 1)) + 1);
    case 'very_biased_to_bottom':
      final (int least, int most) = _limits(json);
      return least + random.nextInt(random.nextInt(random.nextInt(math.min(1 << 20, most - least + 1)) + 1) + 1);
    case 'trapezoid':
      final int least = wholeOf(json['min']), most = wholeOf(json['max']), range = most - least;
      if (range <= 0) return least;
      final int second = math.max(0, (range - wholeOf(json['plateau'], 0)) ~/ 2);
      return least + between(0, range - second) + between(0, second);
    case 'clamped':
      return rollOf(json['source'], random).clamp(wholeOf(json['min_inclusive']), wholeOf(json['max_inclusive']));
    case 'clamped_normal':
      return _normal(json, 'min_inclusive', 'max_inclusive', random).toInt();
    case 'weighted_list':
      return rollOf(rollWeighted(asList(json['distribution']), random)['data'], random);
    default:
      return spreadOf(provider).least;
  }
}

double _normal(Json json, String least, String most, math.Random random) {
  final double wave = math.sqrt(-2 * math.log(1 - random.nextDouble())) * math.cos(2 * math.pi * random.nextDouble());
  return (numberOf(json['mean']) + wave * numberOf(json['deviation'])).clamp(numberOf(json[least]), numberOf(json[most])).toDouble();
}

/// One of [entries], which have a `weight` each.
Json rollWeighted(List<Object?> entries, math.Random random) {
  double weight(Object? entry) => math.max(0, numberOf(asJson(entry)?['weight'], 1));
  double left = random.nextDouble() * entries.fold<double>(0, (double sum, Object? each) => sum + weight(each));
  for (final Object? entry in entries) {
    left -= weight(entry);
    if (left < 0) return asJson(entry) ?? const <String, dynamic>{};
  }
  return asJson(entries.lastOrNull) ?? (throw const Refusal('A list in its description is empty'));
}

/// A number with a fraction, such as a radius.
double rollNumber(Object? provider, math.Random random) {
  if (provider is num) return provider.toDouble();
  final Json json = asJson(provider) ?? const <String, dynamic>{};
  final Json holder = json.containsKey('min_inclusive') || json.containsKey('min') ? json : asJson(json['value']) ?? json;
  switch (typeOf(json)) {
    case 'constant':
      return rollNumber(json['value'], random);
    case 'uniform':
      final double least = numberOf(holder['min_inclusive']), most = numberOf(holder['max_exclusive'] ?? holder['max_inclusive']);
      return least + random.nextDouble() * (most - least);
    case 'trapezoid':
      final double least = numberOf(holder['min']), range = numberOf(holder['max']) - least;
      final double slope = (range - numberOf(holder['plateau'], 0)) / 2;
      return least + random.nextDouble() * (range - slope) + random.nextDouble() * slope;
    case 'clamped_normal':
      return _normal(json, 'min', 'max', random);
    default:
      return rollOf(provider, random).toDouble();
  }
}

/// The heights that a description counts from.
class HeightLimits {
  /// The bottom of the pack, from which its deposits and objects count.
  final int floor;

  /// The lowest block, the height and the sea of the dimension type that the feature sees.
  final int bottom, height, sea;
  const HeightLimits(this.bottom, this.height, this.sea, {int? floor}) : floor = floor ?? bottom;

  /// What the generators of Minecraft fill.
  static const HeightLimits overworld = HeightLimits(-64, 384, 63), nether = HeightLimits(0, 128, 32), end = HeightLimits(0, 128, 0);

  factory HeightLimits.of(Pack pack, {VanillaLand? vanilla}) {
    final Json dimension = pack.read(pack.dimension);
    final WorldHeight own = WorldHeight.read(dimension, pack);
    final Object? borrowed = dimension['borrowedDimensionType'];
    final Json? type = borrowed is String && borrowed.isNotEmpty ? vanilla?.land.entry('dimension_type', fullId(borrowed)) : null;
    return HeightLimits(
      wholeOf(type?['min_y'], own.floor),
      math.max(1, wholeOf(type?['height'], own.span)),
      own.sea,
      floor: own.floor,
    );
  }

  int resolve(Object? anchor) => switch (anchor) {
    final num y => y.round(),
    {'absolute': final Object? y} => wholeOf(y),
    {'above_bottom': final Object? up} => bottom + wholeOf(up),
    {'below_top': final Object? down} => bottom + height - 1 - wholeOf(down),
    {'relative_to_sea_level': final Object? up} => sea + wholeOf(up),
    _ => throw const Refusal('Its height depends on something Iris does not know'),
  };
}

/// Heights in the world, spread as a deposit names it: UNIFORM or TRIANGLE.
typedef Band = ({int least, int most, String distribution});

Band bandOf(Object? provider, HeightLimits limits) {
  final Json json = asJson(provider) ?? const <String, dynamic>{};
  Band flat(int y) => (least: y, most: y, distribution: 'UNIFORM');

  /// [part] is how much of the range gets nearly all of it, from the bottom.
  Band range(String distribution, [double part = 1]) {
    final int least = limits.resolve(json['min_inclusive']), most = limits.resolve(json['max_inclusive']);
    if (most < least) throw const Refusal('Its range of heights is empty');
    return (least: least, most: least + ((most - least) * part).ceil(), distribution: distribution);
  }

  return switch (typeOf(json)) {
    '' => flat(limits.resolve(json)),
    'constant' => flat(limits.resolve(json['value'])),
    'uniform' => range('UNIFORM'),
    'trapezoid' => range(wholeOf(json['plateau'], 0) == 0 ? 'TRIANGLE' : 'UNIFORM'),
    'biased_to_bottom' => range('UNIFORM', 0.5),
    'very_biased_to_bottom' => range('UNIFORM', 0.25),
    final String type => throw Refusal('Unknown spread of heights: $type'),
  };
}

/// A block state as an entry of a palette.
Json irisBlock(Object? state) {
  if (state is String && state.contains('[')) {
    final int bracket = state.indexOf('[');
    if (!state.endsWith(']')) throw Refusal('Unreadable block $state');
    return irisBlock(<String, dynamic>{
      'id': state.substring(0, bracket).trim(),
      'properties': <String, dynamic>{
        for (final String pair in state.substring(bracket + 1, state.length - 1).split(','))
          if (pair.contains('=')) pair.split('=').first.trim(): pair.split('=').last.trim(),
      },
    });
  }
  final String? id = blockId(state);
  if (id == null) throw const Refusal('A block is missing in its description');
  final Map<String, String> values = blockValues(state);
  return <String, dynamic>{'block': id, if (values.isNotEmpty) 'data': values};
}

/// Every block that a block state provider gives, with weights.
List<Json> irisPalette(Object? provider) {
  final List<Json> found = <Json>[];
  final List<double> weights = <double>[];
  void add(Json block, double weight) {
    if (weight <= 0) return;
    final String text = '$block';
    final int at = found.indexWhere((Json each) => '$each' == text);
    if (at >= 0) {
      weights[at] += weight;
    } else {
      found.add(block);
      weights.add(weight);
    }
  }

  void collect(Object? provider, double weight, int depth) {
    if (depth > 8) throw const Refusal('Its blocks refer to themselves');
    final Json? json = asJson(provider);
    void all(Object? states, double weight) {
      final List<Object?> list = asList(states);
      for (final Object? state in list) {
        collect(state, weight, depth + 1);
      }
    }

    switch (typeOf(json)) {
      case '':
        if (json != null && blockId(json) == null && json.containsKey('state')) return collect(json['state'], weight, depth + 1);
        add(irisBlock(provider), weight);
      case 'simple_state_provider' || 'simple' || 'rotated_block_provider' || 'rotated':
        add(irisBlock(json!['state']), weight);
      case 'weighted_state_provider' || 'weighted':
        final List<Object?> entries = asList(json!['entries']);
        for (final Object? entry in entries) {
          collect(asJson(entry)?['data'], weight * numberOf(asJson(entry)?['weight'], 1), depth + 1);
        }
      case 'noise_provider' || 'noise' || 'dual_noise_provider' || 'dual_noise':
        all(json!['states'], weight);
      case 'random_block' || 'lithostitched:random_block':
        all(json!['blocks'], weight);
      case 'noise_threshold_provider' || 'noise_threshold':
        collect(json!['default_state'], weight, depth + 1);
        all(json['low_states'], weight);
        all(json['high_states'], weight);
      case 'randomized_int_state_provider' || 'randomized_int':
        final String property = '${json!['property']}';
        final Map<int, double> chances = chancesOf(json['values']);
        for (final Json block in irisPalette(json['source'])) {
          chances.forEach((int value, double chance) => add(<String, dynamic>{
            'block': block['block'],
            'data': <String, String>{...?(block['data'] as Map<dynamic, dynamic>?)?.cast<String, String>(), property: '$value'},
          }, weight * numberOf(block['weight'], 1) * chance));
        }
      case 'rule_based_state_provider' || 'rule_based':
        final List<Object?> rules = asList(json!['rules']);
        final Object? first = json['fallback'] ?? asJson(rules.firstOrNull)?['then'];
        if (first == null) throw const Refusal('Its block depends on its surroundings');
        collect(first, weight, depth + 1);
      case 'copy_properties':
        collect(json!['source'] ?? json['block'], weight, depth + 1);
      case final String type:
        // The mod only turns or fills this one block.
        final Object? only = json!['block'];
        if (!type.contains(':') || only is! String || only.startsWith('#')) throw Refusal('Unknown choice of blocks: $type');
        add(irisBlock(only), weight);
    }
  }

  if (provider is String && !provider.contains(':')) collect(fullId(provider), 1, 0);
  if (found.isEmpty) collect(provider, 1, 0);
  if (found.isEmpty) throw const Refusal('It places no block');
  // Weights are whole and at most 1000.
  final double least = weights.reduce(math.min), most = weights.reduce(math.max);
  final bool whole = weights.every((double each) => (each - each.roundToDouble()).abs() < 1e-9);
  final double scale = whole && most <= 1000 ? 1 : math.min(1000 / most, whole ? 1 : 10 / least);
  return <Json>[
    for (int i = 0; i < found.length; i++)
      <String, dynamic>{...found[i], if (math.max(1, (weights[i] * scale).round()) case final int weight when weight != 1) 'weight': weight},
  ];
}
