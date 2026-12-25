/// Places features inside each other, as the game does, in a [ShapeWorld].
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_values.dart';

/// Builds one feature with its middle at a place. False when it could not.
typedef ShapeFeature = bool Function(ShapeRun run, Json config, int x, int y, int z);

/// The settings of a feature. The versions before 26 keep them in a part of their own.
Json configOf(Json feature) => asJson(feature['config']) ?? feature;

/// Whether a condition in [value] asks for a block beside the place itself.
bool asksAside(Object? value) => switch (value) {
  final List<Object?> list => list.any(asksAside),
  final Json json =>
    json['offset'] is List<Object?> && (wholeOf(asList(json['offset']).firstOrNull, 0) != 0 || wholeOf(asList(json['offset']).lastOrNull, 0) != 0) ||
        json.values.any(asksAside),
  _ => false,
};

String titleOfShape(String type) => type.split(':').last.replaceAll('_', ' ');

/// The placement and the feature behind [holder], which can be placed several times over.
(List<Json>, Json) openPlaced(Object? holder) {
  final List<Json> placement = <Json>[];
  Object? at = holder;
  for (int depth = 0; depth < 16; depth++) {
    if (at is String) throw Refusal('It needs $at, which no file describes');
    final Json? json = asJson(at);
    if (json == null) break;
    if (json.containsKey('type')) return (placement, json);
    placement.addAll(<Json>[for (final Object? each in asList(json['placement'])) ?asJson(each)]);
    at = json['feature'];
  }
  throw const Refusal('A feature inside of it cannot be read');
}

class ShapeRun extends ShapeRules {
  static const int _deepest = 24, _most = 400000;
  final Map<String, ShapeFeature> features;

  /// Which part of a choice to take, between 0 and 1, so that a few variants cover all of them.
  double? share;
  int _depth = 0, _steps = 0;

  /// The first type that nothing here can build, and whether a search for something beside it found nothing.
  String? missing;
  bool aside = false;
  ShapeRun(super.world, super.blocks, super.random, super.limits, super.notes, super._noises, this.features, {this.share});

  String at(int x, int y, int z) => world.at(x, y, z);
  void put(int x, int y, int z, String state) => world.put(x, y, z, state);

  /// Puts what [provider] gives here. False when it gives nothing.
  bool place(Object? provider, int x, int y, int z) {
    final String? state = pick(provider, x, y, z);
    if (state == null) return false;
    put(x, y, z, state);
    return true;
  }

  bool placed(Object? holder, int x, int y, int z) {
    final (List<Json> placement, Json feature) = openPlaced(holder);
    return chain(placement, feature, x, y, z);
  }

  /// Where water was put as the trunks of trees, and whether one of them had no room.
  final List<Spot> _posts = <Spot>[];
  bool dry = false;

  /// Whether that water would run away.
  bool get spills => _posts.any((Spot at) => sides.any((Spot way) => isAir(world.at(at.$1 + way.$1, at.$2, at.$3 + way.$3))));

  bool _post(Json tree, int x, int y, int z) {
    final Json placer = asJson(tree['trunk_placer']) ?? const <String, dynamic>{};
    final int high = wholeOf(placer['base_height']) + within(0, wholeOf(placer['height_rand_a'])) + within(0, wholeOf(placer['height_rand_b']));
    for (int dy = 0; dy <= high; dy++) {
      if (!isAir(at(x, y + dy, z)) && !isReplaceable(at(x, y + dy, z))) {
        dry = true;
        return false;
      }
    }
    if (tree['below_trunk_provider'] case final Object below) place(below, x, y - 1, z);
    for (int dy = 0; dy < high; dy++) {
      if (place(tree['trunk_provider'], x, y + dy, z)) _posts.add((x, y + dy, z));
    }
    return true;
  }

  bool feature(Json json, int x, int y, int z) {
    final String type = typeOf(json);
    final ShapeFeature? build = features[type];
    if (build == null) {
      if (type == 'tree' && fluidOf(pick(configOf(json)['trunk_provider'], x, y, z) ?? air) != null) return _post(configOf(json), x, y, z);
      notes.add('Leaves out ${titleOfShape(type)}');
      missing ??= type;
      return false;
    }
    if (_depth >= _deepest || ++_steps > _most) throw const Refusal('It has too many parts');
    _depth++;
    try {
      return build(this, configOf(json), x, y, z);
    } finally {
      _depth--;
    }
  }

  /// Runs [placement] from [from] on and builds [json] at every place it leaves.
  bool chain(List<Json> placement, Json json, int x, int y, int z, [int from = 0]) {
    if (from == placement.length) return feature(json, x, y, z);
    final List<Spot> spots = _modify(placement[from], x, y, z);
    if (spots.isEmpty && !aside) aside = placement.skip(from).any(asksAside);
    if (spots.length > 1) share = null;
    bool any = false;
    for (final Spot spot in spots) {
      if (chain(placement, json, spot.$1, spot.$2, spot.$3, from + 1)) any = true;
    }
    return any;
  }

  List<Spot> _times(int count, Spot spot) => List<Spot>.filled(count.clamp(0, 4096), spot);

  /// The noise of the land by its width. It hardly changes within one body.
  final Map<double, double> _noiseHere = <double, double>{};
  double _noise(double wide) => _noiseHere[wide] ??= ModPlacement.noiseAt(unit);

  List<Spot> _modify(Json modifier, int x, int y, int z) {
    final Spot here = (x, y, z);
    List<Spot> when(bool holds) => holds ? <Spot>[here] : const <Spot>[];
    switch (typeOf(modifier)) {
      case 'count':
        return _times(roll(modifier['count']), here);
      case 'noise_threshold_count':
        return _times(wholeOf(modifier[_noise(200) < numberOf(modifier['noise_level']) ? 'below_noise' : 'above_noise']), here);
      case 'noise_based_count':
        final double noise = _noise(numberOf(modifier['noise_factor'], 200));
        return _times(((noise + numberOf(modifier['noise_offset'], 0)) * numberOf(modifier['noise_to_count_ratio'])).ceil(), here);
      case 'rarity_filter':
        return when(unit * math.max(1, numberOf(modifier['chance'])) < 1);
      case 'random_chance':
        return when(unit < numberOf(modifier['chance']));
      case 'biome':
        return <Spot>[here];
      case 'in_square':
        return <Spot>[(x + random.nextInt(16), y, z + random.nextInt(16))];
      case 'heightmap':
        return <Spot>[(x, world.height(x, z, ShapeRules.counting('${modifier['heightmap']}')), z)];
      case 'height_range':
        final Band band = bandOf(modifier['height'], limits);
        return <Spot>[(x, within(band.least, band.most) - world.scene.y, z)];
      case 'offset' || 'lithostitched:offset':
        return <Spot>[(x + roll(modifier['x'] ?? modifier['xz_spread'] ?? 0), y + roll(modifier['y'] ?? modifier['y_spread'] ?? 0), z + roll(modifier['z'] ?? modifier['xz_spread'] ?? 0))];
      case 'random_offset':
        return <Spot>[(x + roll(modifier['xz_spread'] ?? 0), y + roll(modifier['y_spread'] ?? 0), z + roll(modifier['xz_spread'] ?? 0))];
      case 'randomly_selected':
        final List<Object?> ways = asList(modifier['placements']);
        return _modify(asJson(ways[random.nextInt(ways.length)])!, x, y, z);
      case 'cuboid':
        return _cuboid(modifier, x, y, z);
      case 'environment_scan':
        return _scan(modifier, x, y, z);
      case 'block_predicate_filter':
        return when(test(modifier['predicate'], x, y, z));
      case 'surface_water_depth_filter':
        final int depth = world.height(x, z, ShapeRules.counting('WORLD_SURFACE')) - world.height(x, z, ShapeRules.counting('OCEAN_FLOOR'));
        return when(depth <= wholeOf(modifier['max_water_depth']));
      case 'surface_relative_threshold_filter':
        final int over = y - world.height(x, z, ShapeRules.counting('${modifier['heightmap']}'));
        return when(over >= wholeOf(modifier['min_inclusive'], -4096) && over <= wholeOf(modifier['max_inclusive'], 4096));
      case 'count_on_every_layer':
        final int count = roll(modifier['count']);
        return <Spot>[
          for (int i = 0; i < count; i++)
            if ((random.nextInt(16), random.nextInt(16)) case (final int dx, final int dz))
              (x + dx, world.height(x + dx, z + dz, ShapeRules.counting('MOTION_BLOCKING')), z + dz),
        ];
      case final String type:
        final String name = type.split(':').last;
        // What only the server or its settings can answer, which [ModPlacement] names in its notes.
        if (name == 'biome_tag' || name.contains('config') || name == 'condition') return <Spot>[here];
        throw Refusal('Unknown rule of placement: $type');
    }
  }

  List<Spot> _cuboid(Json modifier, int x, int y, int z) {
    final int high = roll(modifier['y_size']), wide = roll(modifier['xz_size']), long = roll(modifier['xz_size']);
    final bool edges = modifier['include_edges'] != false, interior = modifier['include_interior'] != false;
    final List<Spot> found = <Spot>[];
    for (int dx = 0; dx < wide; dx++) {
      final bool xFace = dx == 0 || dx == wide - 1;
      for (int dy = 0; dy < high; dy++) {
        final bool yFace = dy == 0 || dy == high - 1;
        for (int dz = 0; dz < long; dz++) {
          final bool zFace = dz == 0 || dz == long - 1;
          if ((edges || !(xFace && yFace) && !(zFace && yFace) && !(xFace && zFace)) && (interior || xFace || yFace || zFace)) {
            found.add((x + dx, y + dy, z + dz));
          }
        }
      }
    }
    return found;
  }

  List<Spot> _scan(Json modifier, int x, int y, int z) {
    final (int dx, int dy, int dz) = directions['${modifier['direction_of_search']}'.toLowerCase()]!;
    final Object? target = modifier['target_condition'], allowed = modifier['allowed_search_condition'];
    int px = x, py = y, pz = z;
    if (!test(allowed, px, py, pz)) return const <Spot>[];
    for (int i = 0; i < wholeOf(modifier['max_steps'], 32); i++) {
      if (test(target, px, py, pz)) return <Spot>[(px, py, pz)];
      px += dx;
      py += dy;
      pz += dz;
      if (!test(allowed, px, py, pz)) break;
    }
    return test(target, px, py, pz) ? <Spot>[(px, py, pz)] : const <Spot>[];
  }

  /// The place of one of [weights], by [share] when there is one.
  int choose(List<double> weights) {
    final double sum = weights.fold(0, (double sum, double each) => sum + each);
    if (sum <= 0) return 0;
    final double? asked = share;
    double left = (asked ?? unit) * sum;
    for (int i = 0; i < weights.length; i++) {
      if (left < weights[i]) {
        if (asked != null) share = left / weights[i];
        return i;
      }
      left -= weights[i];
    }
    return weights.length - 1;
  }
}

/// The features that only hold others.
final Map<String, ShapeFeature> gatheringFeatures = <String, ShapeFeature>{
  'no_op': (ShapeRun run, Json config, int x, int y, int z) => true,
  'overlay': (ShapeRun run, Json config, int x, int y, int z) {
    run.share = null;
    bool any = false;
    for (final Object? part in asList(config['features'])) {
      if (run.placed(part, x, y, z)) any = true;
    }
    return any;
  },
  'sequence': (ShapeRun run, Json config, int x, int y, int z) {
    run.share = null;
    return asList(config['features']).every((Object? part) => run.placed(part, x, y, z));
  },
  'simple_random_selector': (ShapeRun run, Json config, int x, int y, int z) {
    final List<Object?> parts = asList(config['features']);
    return parts.isNotEmpty && run.placed(parts[run.choose(List<double>.filled(parts.length, 1))], x, y, z);
  },
  'random_boolean_selector': (ShapeRun run, Json config, int x, int y, int z) =>
      run.placed(config[run.choose(const <double>[1, 1]) == 0 ? 'feature_true' : 'feature_false'], x, y, z),
  'random_selector': (ShapeRun run, Json config, int x, int y, int z) {
    final List<Object?> parts = asList(config['features']);
    final List<double> weights = <double>[];
    double left = 1;
    for (final Object? part in parts) {
      final double chance = numberOf(asJson(part)?['chance'], 0).clamp(0, 1).toDouble();
      weights.add(left * chance);
      left *= 1 - chance;
    }
    final int chosen = run.choose(<double>[...weights, left]);
    return run.placed(chosen < parts.length ? asJson(parts[chosen])!['feature'] : config['default'], x, y, z);
  },
  'weighted_random_selector': _weighted,
  'lithostitched:weighted_selector': _weighted,
  'random_patch': _patch,
  'flower': _patch,
  'no_bonemeal_flower': _patch,
};

bool _weighted(ShapeRun run, Json config, int x, int y, int z) {
  final List<Object?> parts = asList(config['features']);
  if (parts.isEmpty) return false;
  final Json part = asJson(parts[run.choose(<double>[for (final Object? each in parts) math.max(0, numberOf(asJson(each)?['weight'], 1))])])!;
  return run.placed(part['data'] ?? part['feature'], x, y, z);
}

bool _patch(ShapeRun run, Json config, int x, int y, int z) {
  run.share = null;
  final int far = wholeOf(config['xz_spread'], 7) + 1, high = wholeOf(config['y_spread'], 3) + 1;
  bool any = false;
  for (int i = 0; i < wholeOf(config['tries'], 128); i++) {
    final int dx = run.random.nextInt(far) - run.random.nextInt(far), dy = run.random.nextInt(high) - run.random.nextInt(high);
    if (run.placed(config['feature'], x + dx, y + dy, z + run.random.nextInt(far) - run.random.nextInt(far))) any = true;
  }
  return any;
}
