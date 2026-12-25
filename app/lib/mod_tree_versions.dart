/// Splits a tree of a mod into versions that Iris places one by one: the usual one, the rare ones and those on slopes.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_tree_growth.dart' show changesGround;
import 'mod_values.dart';

class TreeVersion {
  final Json tree;

  /// The part of all these trees that come out so.
  final double share;

  /// How many different ones are worth having.
  final int count;

  /// The slopes it stands on, or null for all.
  final Json? slope;

  /// Whether the ground around the trunk belongs to it.
  final bool ground;
  const TreeVersion(this.tree, this.share, this.count, {this.slope, this.ground = false});
}

/// A chance below this would come out far too often, or never, among a dozen variants.
const double _rare = .15;

/// The steepest ground, in blocks of height over three blocks, that a flat patch still lies on.
const double _flat = 1;

/// The versions of [tree]. What lies on the ground is told by [litterOf].
List<TreeVersion> versionsOf(Json tree, int count, {required bool slopes}) {
  double odd = 0;
  final List<Json> kept = <Json>[], rare = <Json>[];
  for (final Json trim in _trims(tree, 'decorators')) {
    if (isLitter(trim)) continue;
    final double? chance = asNumber(trim['probability']);
    if (!_wholeTree.contains(typeOf(trim)) || chance == null || chance >= _rare) {
      kept.add(trim);
    } else if (chance > 0) {
      rare.add(trim);
      odd += chance;
    }
  }
  // Below a twentieth the count of a chunk would be rounded further off than that.
  final double usual = odd > .05 ? 1 - odd : 1;
  Json dressed(List<Json> trims) => tree['decorators'] == null ? tree : <String, dynamic>{...tree, 'decorators': trims};
  final Json plain = dressed(kept);
  return <TreeVersion>[
    if (!changesGround(plain))
      TreeVersion(plain, usual, count)
    else if (!slopes)
      TreeVersion(_undisturbed(plain), usual, count)
    else ...<TreeVersion>[
      TreeVersion(plain, usual, count, slope: const <String, dynamic>{'maximumSlope': _flat}, ground: true),
      TreeVersion(_undisturbed(plain), usual, math.max(4, count ~/ 2), slope: const <String, dynamic>{'minimumSlope': _flat, 'maximumSlope': 1024}),
    ],
    for (final Json trim in rare)
      TreeVersion(
        dressed(<Json>[..._undisturbed(plain)['decorators'] as List<Json>, <String, dynamic>{...trim, 'probability': 1.0}]),
        numberOf(trim['probability']),
        3,
      ),
  ];
}

/// Decorators that roll their chance once for a tree.
const Set<String> _wholeTree = <String>{'beehive', 'cocoa', 'creaking_heart', 'shelf_mushroom'};

bool isLitter(Json trim) => typeOf(trim) == 'place_on_ground';

List<Json> _trims(Json tree, String key) => <Json>[for (final Object? each in asList(tree[key])) ?asJson(each)];

Json _undisturbed(Json tree) => <String, dynamic>{
  ...tree,
  if (tree['decorators'] != null) 'decorators': <Json>[for (final Json each in _trims(tree, 'decorators')) if (typeOf(each) != 'alter_ground') each],
  if (typeOf(tree) == 'bamboo') 'probability': 0.0,
};

/// What [tree] strews over the ground around it, in its order.
List<Json> litterOf(Json tree) => _trims(tree, 'decorators').where(isLitter).toList();
