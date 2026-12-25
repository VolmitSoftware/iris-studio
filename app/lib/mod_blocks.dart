/// What a feature is made of: its blocks, its tags and its kind.
library;

import 'atlas.dart' show Json;
import 'land_files.dart' show featureKey;
import 'mod_content.dart';
import 'mod_json.dart';

const int _maxBlocks = 24;

/// Settings that ask about blocks instead of placing them.
final RegExp _asks = RegExp(
  r'^(?:target|predicate|predicates|if_true|allowed_placement|minimum_size|placement|accepted_neighbors|project_through|'
  r'continue_through|replaceable|valid_.*|can_.*|cannot_.*|invalid_.*|hanging_start_blocks|placement_filter|.*_replaceable|source)$',
);
final RegExp _places = RegExp(
  r'^(?:state|states|.*_state|.*_states|block|blocks|.*_block|data|to_place|then|fallback|ground_state|.*provider|fluid|barrier|contents|rim|pillar_state|branch_state)$',
);

/// The id of a block state in any of the forms of Minecraft, or null.
String? blockId(Object? state) => switch (state) {
  final String id when id.isNotEmpty && !id.startsWith('#') => fullId(id),
  {'Name': final String id} || {'id': final String id} => fullId(id),
  _ => null,
};

/// The values of a block state, sorted by their name.
Map<String, String> blockValues(Object? state) {
  final Json values = state is Json ? asJson(state['Properties']) ?? asJson(state['properties']) ?? const <String, dynamic>{} : const <String, dynamic>{};
  return <String, String>{for (final String key in values.keys.toList()..sort()) key: '${values[key]}'};
}

/// The blocks that [feature] places, in the order of its description.
List<String> placedBlocks(Json feature) {
  final Set<String> found = <String>{};
  void walk(Object? value, bool state) {
    if (found.length >= _maxBlocks) return;
    if (value is List) {
      for (final Object? each in value) {
        walk(each, state);
      }
    } else if (value is Json) {
      final String? id = value.containsKey('Name') || value.containsKey('id') ? blockId(value) : null;
      if (id != null) {
        found.add(id);
        return;
      }
      value.forEach((String key, Object? each) {
        if (!_asks.hasMatch(key)) walk(each, _places.hasMatch(key));
      });
    } else if (state) {
      final String? id = blockId(value);
      if (id != null && RegExp(r'^[a-z0-9_.\-]+:[a-z0-9_./\-]+$').hasMatch(id)) found.add(id);
    }
  }

  walk(feature, false);
  return (found..remove('minecraft:air')).toList();
}

/// The block tags that a description names, without the #.
Set<String> blockTagsIn(Object? value) {
  final Set<String> found = <String>{};
  void walk(Object? value) {
    if (value is List) {
      value.forEach(walk);
    } else if (value is Json) {
      value.forEach((String key, Object? each) {
        key == 'tag' && each is String ? found.add(fullId(each.replaceFirst('#', ''))) : walk(each);
      });
    } else if (value is String && value.startsWith('#')) {
      found.add(fullId(value.substring(1)));
    }
  }

  walk(value);
  return found;
}

const Set<String> _ores = <String>{'ore', 'scattered_ore'};
const Set<String> _trees = <String>{
  'tree', 'fallen_tree', 'huge_fungus', 'huge_brown_mushroom', 'huge_red_mushroom', 'root_system', 'chorus_plant',
};
const Set<String> _plants = <String>{
  'simple_block', 'random_patch', 'flower', 'no_bonemeal_flower', 'block_column', 'bamboo', 'vines', 'vegetation_patch',
  'waterlogged_vegetation_patch', 'multiface_growth', 'nether_forest_vegetation', 'kelp', 'seagrass', 'sea_pickle', 'twisting_vines',
  'weeping_vines', 'coral_claw', 'coral_tree', 'coral_mushroom', 'block_pile',
};

ModFeatureKind featureKind(String key, Json feature) => _kind(feature, 0) ?? _named(key) ?? ModFeatureKind.other;

/// Null when the type says nothing. A feature with parts is a tree as soon as one part is.
ModFeatureKind? _kind(Json feature, int depth) {
  final String type = '${feature['type'] ?? ''}';
  final String name = type.split(':').last;
  if (namespaceOf(type) == 'minecraft') {
    if (_ores.contains(name)) return ModFeatureKind.ore;
    if (_trees.contains(name)) return ModFeatureKind.tree;
    if (_plants.contains(name) && !feature.containsKey('feature')) return ModFeatureKind.plant;
  }
  final Set<ModFeatureKind?> parts = depth > 12
      ? <ModFeatureKind?>{}
      : <ModFeatureKind?>{for (final Json part in featureParts(feature)) _kind(part, depth + 1)};
  if (parts.contains(ModFeatureKind.tree)) return ModFeatureKind.tree;
  if (parts.length == 1 && parts.first != null) return parts.first;
  if (parts.contains(ModFeatureKind.plant)) return ModFeatureKind.plant;
  return parts.isEmpty && namespaceOf(type) != 'minecraft' ? _named(name) : null;
}

ModFeatureKind? _named(String name) {
  final Set<String> words = name.split(RegExp('[:/_]')).toSet();
  bool any(List<String> of) => of.any(words.contains);
  if (any(const <String>['ore', 'ores'])) return ModFeatureKind.ore;
  if (any(const <String>['tree', 'trees', 'shrub', 'bush', 'mushroom', 'toadstool', 'fungus', 'log', 'bioshroom', 'glowshroom'])) return ModFeatureKind.tree;
  if (any(const <String>['grass', 'flower', 'flowers', 'crop', 'plant', 'plants', 'vines', 'vine', 'bamboo', 'patch', 'vegetation', 'ivy', 'lily'])) return ModFeatureKind.plant;
  return null;
}

/// The features inside a feature, without their placements.
Iterable<Json> featureParts(Json feature) sync* {
  for (final MapEntry<String, dynamic> field in feature.entries) {
    if (_asks.hasMatch(field.key)) continue;
    for (final Object? value in asList(field.value)) {
      final Json? part = asJson(value);
      if (part == null) continue;
      if (!featureKey.hasMatch(field.key)) continue;
      final Json? inner = innerFeature(part);
      if (inner != null) yield inner;
    }
  }
}

/// The feature that an entry of a selector or a placed feature holds.
Json? innerFeature(Json value) {
  Json? at = value;
  for (int depth = 0; depth < 8 && at != null; depth++) {
    if (at.containsKey('type')) return at;
    at = asJson(at['feature']) ?? asJson(at['data']);
  }
  return null;
}

/// How many features [feature] only names, because nobody told what they are.
int openReferences(Object? feature) {
  int count = 0;
  void walk(Object? value, bool names) {
    if (value is String) {
      if (names) count++;
    } else if (value is List) {
      for (final Object? each in value) {
        walk(each, names);
      }
    } else if (value is Json) {
      value.forEach((String key, Object? each) => walk(each, featureKey.hasMatch(key)));
    }
  }

  walk(feature, false);
  return count;
}
