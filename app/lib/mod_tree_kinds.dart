/// The trees that a feature of a mod picks from, each with its share and its place.
library;

import 'atlas.dart' show Json;
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_tree_crowns.dart';
import 'mod_tree_extras.dart';
import 'mod_tree_growth.dart';
import 'mod_tree_trims.dart';
import 'mod_tree_trunks.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';

/// What grows at one spot.
class TreeKind {
  final Json tree;

  /// The chance that the feature picks it.
  final double share;
  final List<Json> placement;

  /// Placed features of single blocks that come right after the tree.
  final List<Json> extras;
  final List<String> notes;
  const TreeKind(this.tree, this.share, this.placement, {this.extras = const <Json>[], this.notes = const <String>[]});
}

/// Every tree of [feature], in the order of its description. Throws a [Refusal] when one cannot be grown.
List<TreeKind> treeKinds(ModFeature feature, ModLand land) {
  final _Kinds kinds = _Kinds(land);
  List<Json> placement = feature.placement;
  // Its mod puts it into other features, so nothing says where it stands by itself.
  if (feature.biomes.isEmpty && !placement.any((Json rule) => _heights.contains(typeOf(rule)))) {
    placement = <Json>[..._onLand, ...placement];
    kinds._notes.add('Its mod only puts it into other features');
  }
  kinds._walk(<String, dynamic>{...feature.config, 'type': feature.type}, 1, placement, 0);
  if (kinds.found.isEmpty) throw const Refusal('It places nothing');
  return kinds.found;
}

const List<Json> _onLand = <Json>[
  <String, dynamic>{'type': 'minecraft:in_square'},
  <String, dynamic>{'type': 'minecraft:heightmap', 'heightmap': 'MOTION_BLOCKING_NO_LEAVES'},
];

const Set<String> _heights = <String>{'heightmap', 'height_range', 'count_on_every_layer'};

class _Kinds {
  final ModLand land;
  final List<TreeKind> found = <TreeKind>[];
  final Set<String> _notes = <String>{};
  int _left = 512;
  _Kinds(this.land);

  void _walk(Object? feature, double share, List<Json> placement, int depth, [List<Json> extras = const <Json>[]]) {
    if (share <= 0) return;
    if (depth > 16 || _left-- == 0) throw const Refusal('It has too many parts');
    void next(Object? inner, double part) => _walk(inner, share * part, placement, depth + 1, extras);
    if (feature is String) {
      final ModFeature? named = land.features[fullId(feature)];
      if (named == null) throw Refusal('It needs ${fullId(feature)}, which no file describes');
      return _walk(<String, dynamic>{...named.config, 'type': named.type}, share, <Json>[...placement, ...named.placement], depth + 1, extras);
    }
    final Json json = asJson(feature) ?? (throw Refusal(unknownTree('')));
    final String type = typeOf(json);
    if ((type.isEmpty || type == 'lithostitched:placed') && json.containsKey('feature')) {
      final List<Json> own = <Json>[for (final Object? each in asList(json['placement'])) ?asJson(each)];
      return _walk(json['feature'], share, <Json>[...placement, ...own], depth + 1, extras);
    }
    if (json['config'] case final Json config) return _walk(<String, dynamic>{...config, 'type': json['type']}, share, placement, depth + 1, extras);
    switch (type) {
      case 'no_op':
        break;
      case 'random_selector':
        double left = 1;
        for (final Object? each in asList(json['features'])) {
          final Json entry = asJson(each) ?? const <String, dynamic>{};
          final double chance = numberOf(entry['chance']).clamp(0, 1).toDouble();
          next(entry['feature'], left * chance);
          left *= 1 - chance;
        }
        next(json['default'], left);
      case 'weighted_random_selector' || 'lithostitched:weighted_selector':
        final List<Json> entries = <Json>[for (final Object? each in asList(json['features'])) ?asJson(each)];
        final double all = entries.fold<double>(0, (double sum, Json entry) => sum + numberOf(entry['weight'], 1));
        for (final Json entry in entries) {
          next(entry['data'] ?? entry, numberOf(entry['weight'], 1) / all);
        }
      case 'simple_random_selector':
        final List<Object?> entries = asList(json['features']);
        for (final Object? each in entries) {
          next(each, 1 / entries.length);
        }
      case 'random_boolean_selector':
        next(json['feature_true'], .5);
        next(json['feature_false'], .5);
      case 'sequence' || 'lithostitched:composite':
        _together(asList(json['features']), share, placement, depth, extras);
      case 'root_system':
        throw const Refusal('It grows from a cave up to the surface');
      default:
        checkTree(json);
        found.add(TreeKind(json, share, placement, extras: extras, notes: _notes.toList()));
    }
  }

  /// Blocks that hang on the tree before them grow with it. Everything else stands for itself.
  void _together(List<Object?> features, double share, List<Json> placement, int depth, List<Json> extras) {
    final List<Object?> trees = <Object?>[];
    final List<Json> added = <Json>[...extras];
    for (final Object? each in features) {
      final Json? json = asJson(each), inner = asJson(json?['feature']);
      final Set<String> rules = <String>{for (final Object? rule in asList(json?['placement'])) typeOf(rule)};
      if (trees.isEmpty || inner == null || typeOf(inner) != 'simple_block' || rules.any(_heights.contains)) {
        trees.add(each);
      } else if (rules.difference(localRules) case final Set<String> unknown when unknown.isNotEmpty) {
        _notes.add('Leaves out blocks with the rule ${unknown.first}');
      } else {
        _checkProvider(inner['to_place'], 0);
        added.add(json!);
      }
    }
    for (final Object? each in trees) {
      _walk(each, share, placement, depth + 1, trees.length == 1 ? added : extras);
    }
  }
}

/// Throws a [Refusal] that names the first part of [tree] whose rules only a mod has.
void checkTree(Json tree) {
  final String type = typeOf(tree);
  if (!knownTrees.contains(type)) throw Refusal(unknownTree(type));
  if (type == 'tree') {
    final String trunk = trunkName(tree['trunk_placer']), crown = crownName(tree['foliage_placer']);
    if (!knownTrunks.contains(trunk)) throw Refusal(unknownTrunk(trunk));
    if (!knownCrowns.contains(crown)) throw Refusal(unknownCrown(crown));
    if (tree['root_placer'] case final Json roots when !knownRoots.contains(typeOf(roots))) throw Refusal(unknownRoots(typeOf(roots)));
  }
  _checkBlocks(tree, 0);
}

void _checkBlocks(Object? value, int depth) {
  if (depth > 64) throw const Refusal('It has too many parts');
  if (value is List) {
    for (final Object? each in value) {
      _checkBlocks(each, depth + 1);
    }
  } else if (value is Json) {
    value.forEach((String key, Object? each) {
      if (key.endsWith('decorators')) {
        for (final Object? trim in asList(each)) {
          if (!knownTrims.contains(typeOf(trim))) throw Refusal(unknownTrim(typeOf(trim)));
        }
      } else if (key.endsWith('provider')) {
        _checkProvider(each, 0);
      }
      _checkBlocks(each, depth + 1);
    });
  }
}

void _checkProvider(Object? provider, int depth) {
  final String type = providerType(provider);
  if (!knownProviders.contains(type)) throw Refusal(unknownProvider(type));
  final Json? json = asJson(provider);
  if (json == null || depth > 8) return;
  for (final Object? inner in <Object?>[json['source'], json['fallback'], if (json['state'] case final Json state when state.containsKey('type')) state]) {
    if (inner != null) _checkProvider(inner, depth + 1);
  }
  for (final Object? entry in <Object?>[...asList(json['entries']), ...asList(json['rules'])]) {
    final Object? inner = asJson(entry)?['data'] ?? asJson(entry)?['then'];
    if (inner != null) _checkProvider(inner, depth + 1);
  }
}
