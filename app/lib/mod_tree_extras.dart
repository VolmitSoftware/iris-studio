/// Single blocks that a feature adds to a tree that has just grown, such as mushrooms at its cap.
library;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';

/// The rules of placement that lead from the foot of a tree to places around it.
const Set<String> localRules = <String>{
  'count', 'offset', 'random_offset', 'lithostitched:offset', 'block_predicate_filter', 'rarity_filter', 'random_chance', 'environment_scan',
};

/// Puts the block of [feature] where its placement leads to.
void addExtra(Json feature, TreeWorld world) {
  final List<Json> rules = <Json>[for (final Object? each in asList(feature['placement'])) ?asJson(each)];
  final Object? provider = asJson(feature['feature'])?['to_place'];
  void follow(Spot at, int step) {
    if (step == rules.length) {
      final String? state = world.some(provider, at);
      if (state != null && state != air) world.blocks[at] = state;
      return;
    }
    final Json rule = rules[step];
    void next(Spot at) => follow(at, step + 1);
    final Dice dice = world.dice;
    switch (typeOf(rule)) {
      case 'count':
        for (int left = rollOf(rule['count'], dice); left > 0; left--) {
          next(at);
        }
      case 'offset' || 'random_offset' || 'lithostitched:offset':
        final Object? across = rule['xz_spread'];
        final int x = rollOf(rule['x'] ?? rule['x_offset'] ?? across ?? 0, dice);
        final int y = rollOf(rule['y'] ?? rule['y_offset'] ?? rule['y_spread'] ?? 0, dice);
        next(at.by(x, y, rollOf(rule['z'] ?? rule['z_offset'] ?? across ?? 0, dice)));
      case 'block_predicate_filter':
        if (world.test(rule['predicate'], at)) next(at);
      case 'rarity_filter':
        if (dice.nextFloat() < 1 / numberOf(rule['chance'], 1)) next(at);
      case 'random_chance':
        if (dice.nextFloat() < numberOf(rule['chance'], 1)) next(at);
      case 'environment_scan':
        final Spot? found = _scan(rule, world, at);
        if (found != null) next(found);
    }
  }

  follow(Spot.origin, 0);
}

Spot? _scan(Json rule, TreeWorld world, Spot at) {
  final Way way = '${rule['direction_of_search']}' == 'up' ? Way.up : Way.down;
  bool open(Spot at) => rule['allowed_search_condition'] == null || world.test(rule['allowed_search_condition'], at);
  if (!open(at)) return null;
  for (int left = wholeOf(rule['max_steps'], 1); left > 0; left--) {
    if (world.test(rule['target_condition'], at)) return at;
    at = at.to(way);
    if (!open(at)) break;
  }
  return world.test(rule['target_condition'], at) ? at : null;
}
