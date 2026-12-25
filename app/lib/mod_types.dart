/// Who builds each type of feature.
library;

import 'mod_columns.dart' show standTypes;
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_ores.dart' show oreTypes;
import 'mod_patches.dart' show groundTypes;
import 'mod_shapes.dart' show shapeTakes;
import 'mod_split.dart';
import 'mod_tree_growth.dart' show knownTrees;
import 'mod_values.dart';

enum ModMaker {
  ore, vein, plant, growth, tree, shape,

  /// Disks and patches of other ground.
  ground,

  /// Picks one or all of several features, each with a maker of its own.
  choice,

  /// Stays with the game.
  none,
}

const String _game = 'The game places it for itself', _sight = 'It changes blocks that are there already';

/// Why these types stay with the game, by type without `minecraft:`.
const Map<String, String> keptTypes = <String, String>{
  'bonus_chest': _game, 'end_gateway': _game, 'end_platform': _game, 'end_podium': _game, 'void_start_platform': _game,
  'no_op': 'It places nothing',
  'freeze_top_layer': _sight,
  'fill_layer': 'It fills a whole layer of the world',
  'spring_feature': 'Its water only flows when the game places it',
  'vines': 'It grows on trees and cliffs that are there already',
  'root_system': 'It reaches from a cave up to the surface',
};

/// Who makes [feature]. A type that nobody knows gives the reason.
(ModMaker, String) makerOf(ModFeature feature) {
  try {
    final ModFeature plain = plainFeature(feature);
    final String type = typeOfFeature(plain);
    if (type.isEmpty) return (ModMaker.none, 'Its description is missing');
    if (keptTypes[type] case final String reason) return (ModMaker.none, reason);
    if (oreTypes.contains(type)) return (ModMaker.ore, '');
    if (type == 'create:layered_ore') return (ModMaker.vein, '');
    if (type == 'multiface_growth') return (ModMaker.growth, '');
    if (groundTypes.contains(type)) return (ModMaker.ground, '');
    if (standTypes.contains(type) && plain.config['cap_feature'] == null) return (ModMaker.plant, '');
    if (knownTrees.contains(type)) return (ModMaker.tree, '');
    if (partsOfFeature(plain) case final List<FeaturePart> parts) {
      if (parts.isEmpty) return (ModMaker.none, keptTypes['no_op']!);
      final List<String> leaves = <String>[for (final ModFeature leaf in leavesOf(plain)) typeOfFeature(leaf)];
      if (leaves.every(knownTrees.contains) && leaves.any((String leaf) => leaf != 'bamboo')) return (ModMaker.tree, '');
      return (shapeTakes(plain) ? ModMaker.shape : ModMaker.choice, '');
    }
    if (shapeTakes(plain)) return (ModMaker.shape, '');
    return (ModMaker.none, '${namespaceOf(type) == 'minecraft' ? 'Iris has nothing like' : 'Only its mod knows how to build'} ${titleOf(type.split(':').last).toLowerCase()}');
  } on Refusal catch (refusal) {
    return (ModMaker.none, refusal.reason);
  }
}
