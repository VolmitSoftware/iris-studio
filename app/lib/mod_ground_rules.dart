/// The rules that lay the ground of a dimension, read for one biome.
library;

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_json.dart';
import 'mod_values.dart';

/// What lies at a place, or nothing where no rule is met.
sealed class GroundRule {
  const GroundRule();
}

final class GroundBlock extends GroundRule {
  /// An entry of a palette.
  final Json block;
  const GroundBlock(this.block);

  String get id => '${block['block']}';
  String get text => '$block';
}

/// The coloured layers of badlands.
final class GroundBands extends GroundRule {
  const GroundBands();
}

final class GroundList extends GroundRule {
  final List<GroundRule> rules;
  const GroundList(this.rules);
}

final class GroundWhen extends GroundRule {
  final GroundTest test;
  final GroundRule then;
  const GroundWhen(this.test, this.then);
}

sealed class GroundTest {
  const GroundTest();
}

final class Always extends GroundTest {
  final bool met;
  const Always(this.met);
}

final class NotTest extends GroundTest {
  final GroundTest test;
  const NotTest(this.test);
}

/// Whether [all] or at least one of the tests are met.
final class GroupTest extends GroundTest {
  final List<GroundTest> tests;
  final bool all;
  const GroupTest(this.tests, {required this.all});
}

final class NoiseTest extends GroundTest {
  final String noise;
  final double least, most;
  const NoiseTest(this.noise, this.least, this.most);
}

/// Every block up to [sure], fewer and fewer up to [none].
final class RollTest extends GroundTest {
  final String name;
  final int sure, none;
  const RollTest(this.name, this.sure, this.none);
}

/// A height, moved by [depths] times the surface depth. With [fromTop] it counts at the top of the ground.
final class HeightTest extends GroundTest {
  final int y, depths;
  final bool fromTop;
  const HeightTest(this.y, this.depths, {required this.fromTop});
}

/// The height of the ground, once everything else about a [HeightTest] is known.
final class AboveTest extends GroundTest {
  final double y;
  const AboveTest(this.y);
}

/// How far below the water a place may lie. It is always met on dry land.
final class WaterTest extends GroundTest {
  final int offset, depths;
  final bool fromTop;
  const WaterTest(this.offset, this.depths, {required this.fromTop});
}

/// How deep in the ground a place lies, from the top or from the ceiling of a cave.
final class DepthTest extends GroundTest {
  final int offset, second;
  final bool surface, ceiling;
  const DepthTest(this.offset, {this.surface = false, this.second = 0, this.ceiling = false});

  @override
  bool operator ==(Object other) =>
      other is DepthTest && offset == other.offset && second == other.second && surface == other.surface && ceiling == other.ceiling;
  @override
  int get hashCode => Object.hash(offset, second, surface, ceiling);
}

/// Ground that falls by [slope] blocks over the distance at which Iris measures.
final class SteepTest extends GroundTest {
  final double slope;
  const SteepTest(this.slope);
}

final class FrozenTest extends GroundTest {
  const FrozenTest();
}

/// The few places without any surface depth.
final class HoleTest extends GroundTest {
  const HoleTest();
}

/// The upper part of the ground, without caves.
final class UpperTest extends GroundTest {
  /// How deep the upper part of the ground reaches in most places, measured on the land of Minecraft.
  static const double least = 13, most = 25;
  const UpperTest();
}

/// Reads rules with [biome] in place of every test for biomes.
class GroundReader {
  static const int _maxNodes = 40000;

  /// The steep ground of Minecraft falls 4 blocks over 2, and Iris measures over 3.
  static const double steep = 6, _measured = 3 / 2;
  final LandFiles land;
  final String biome;
  final HeightLimits limits;

  /// Whether a rule names the biome, and the namespaces of all the biomes that rules name.
  bool named = false;
  final Set<String> namespaces = <String>{};

  /// The water, lava or air that takes the place of ground somewhere. The ground below it stays instead.
  final Set<String> pools = <String>{};

  /// Whether the rule that is read only holds in the few places without any surface depth.
  bool _hole = false;

  /// Noises that change with the height, not only from column to column.
  final Set<String> solid = <String>{};

  /// Types that nothing is known about.
  final Set<String> unknown = <String>{};
  final Set<String> _open = <String>{};
  int _nodes = 0;
  GroundReader(this.land, this.biome, this.limits);

  static const Set<String> _pools = <String>{'minecraft:air', 'minecraft:cave_air', 'minecraft:water', 'minecraft:lava'};
  static const GroundRule _nothing = GroundList(<GroundRule>[]);

  static String _kind(Json json) => '${json['type']}'.split(':').last;

  /// The rule or test under a key of one of [registries].
  T _entry<T>(String name, List<String> registries, T Function(Object? value) read, T otherwise) {
    final String key = fullId(name);
    for (final String registry in registries) {
      final Json? found = land.entry(registry, key);
      if (found == null) continue;
      if (!_open.add('$registry $key')) throw const Refusal('Its rules refer to themselves');
      final T value = read(found);
      _open.remove('$registry $key');
      return value;
    }
    unknown.add(key);
    return otherwise;
  }

  void _count() {
    if (++_nodes > _maxNodes) throw const Refusal('Its rules are too long');
  }

  GroundRule rule(Object? value) {
    _count();
    if (value is String) return _named(value);
    if (value is List) return _list(value);
    final Json? json = asJson(value);
    if (json == null) return _nothing;
    switch (_kind(json)) {
      case 'block':
        final GroundBlock block = GroundBlock(irisBlock(json['result_state']));
        if (!_pools.contains(block.id)) return block;
        if (!_hole) pools.add(block.id);
        return _nothing;
      case 'sequence':
        return _list(asList(json['sequence']));
      case 'condition':
        final GroundTest met = test(json['if_true']);
        if (met is Always) return met.met ? rule(json['then_run']) : _nothing;
        final bool before = _hole;
        _hole |= met is HoleTest;
        final GroundRule then = rule(json['then_run']);
        _hole = before;
        return then is GroundList && then.rules.isEmpty ? _nothing : GroundWhen(met, then);
      case 'bandlands':
        return const GroundBands();
      case 'ore_vein':
        return _nothing;
      case 'reference':
        return _list(asList(json['rules']));
      case _ when json['on_enabled'] != null:
        return rule(json['on_enabled']);
      case _:
        unknown.add('${json['type']}');
        return _nothing;
    }
  }

  static const List<String> _rules = <String>['material_rule', 'lithostitched/surface_rule', 'surface_rule'];

  GroundRule _named(String name) {
    if (name.startsWith('#')) {
      return _list(<Object?>[for (final String registry in _rules) ...land.holders(registry, name)]);
    }
    return _entry<GroundRule>(name, _rules, rule, _nothing);
  }

  GroundRule _list(List<Object?> values) {
    final List<GroundRule> rules = <GroundRule>[];
    for (final Object? value in values) {
      final GroundRule next = rule(value);
      next is GroundList ? rules.addAll(next.rules) : rules.add(next);
      // Whatever follows a block is never reached.
      if (rules.lastOrNull is GroundBlock || rules.lastOrNull is GroundBands) break;
    }
    return rules.length == 1 ? rules.single : GroundList(rules);
  }

  GroundTest test(Object? value) {
    _count();
    if (value is String) {
      return _entry<GroundTest>(value, const <String>['material_condition'], test, const Always(false));
    }
    final Json json = asJson(value) ?? const <String, dynamic>{};
    double limit(String key, double otherwise) {
      final double number = asNumber(json[key]) ?? otherwise;
      return number.abs() > 1e6 ? number.sign * double.infinity : number;
    }

    switch (_kind(json)) {
      case 'biome':
        return Always(_isBiome(json['biome_is'] ?? json['biomes']));
      case 'noise_threshold':
        if (json['is_3d'] == true) solid.add(fullId('${json['noise']}'));
        return NoiseTest(
          fullId('${json['noise']}'),
          limit('min_threshold', double.negativeInfinity),
          limit('max_threshold', double.infinity),
        );
      case 'vertical_gradient':
        return _roll(json);
      case 'y_above':
        return HeightTest(limits.resolve(json['anchor']), wholeOf(json['surface_depth_multiplier'], 0), fromTop: json['add_stone_depth'] == true);
      case 'water':
        return WaterTest(wholeOf(json['offset'], 0), wholeOf(json['surface_depth_multiplier'], 0), fromTop: json['add_stone_depth'] == true);
      case 'stone_depth':
        return DepthTest(
          wholeOf(json['offset'], 0),
          surface: json['add_surface_depth'] == true,
          second: wholeOf(json['secondary_depth_range'], 0),
          ceiling: json['surface_type'] == 'ceiling',
        );
      case 'steep':
        return const SteepTest(steep);
      case 'slope':
        final List<Object?> range = asList(json['height_difference']);
        return SteepTest((asNumber(range.firstOrNull) ?? 4) * _measured);
      case 'temperature':
        return const FrozenTest();
      case 'hole':
        return const HoleTest();
      case 'above_preliminary_surface':
        return const UpperTest();
      case 'not':
        return switch (test(json['invert'])) {
          Always(:final bool met) => Always(!met),
          final GroundTest other => NotTest(other),
        };
      case 'all_of' || 'any_of':
        final bool all = _kind(json) == 'all_of';
        final List<GroundTest> tests = <GroundTest>[];
        for (final Object? each in asList(json['conditions'])) {
          final GroundTest next = test(each);
          if (next is! Always) {
            tests.add(next);
          } else if (next.met != all) {
            return next;
          }
        }
        return tests.isEmpty ? Always(all) : tests.length == 1 ? tests.single : GroupTest(tests, all: all);
      case 'config':
        // A setting of the mod, which is on until someone turns it off.
        return const Always(true);
      // Bedrock of Paper, which can also be flat.
      case _ when json['true_at_and_below'] != null && json['false_at_and_above'] != null:
        return _roll(json);
      case _:
        unknown.add('${json['type']}');
        return const Always(false);
    }
  }

  RollTest _roll(Json json) =>
      RollTest('${json['random_name']}', limits.resolve(json['true_at_and_below']), limits.resolve(json['false_at_and_above']));

  bool _isBiome(Object? value) {
    final Set<String> biomes = land.holders('biome', value);
    namespaces.addAll(biomes.map(namespaceOf));
    final bool found = biomes.contains(biome);
    named |= found;
    return found;
  }
}
