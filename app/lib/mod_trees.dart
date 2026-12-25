/// Turns the trees of a mod into trees that Iris grows itself.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_blocks.dart';
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_tree_bake.dart';
import 'mod_tree_growth.dart' show changesGround;
import 'mod_tree_kinds.dart';
import 'mod_tree_recipe.dart';
import 'mod_tree_versions.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';
import 'pack.dart';

/// Builds [feature], which holds only trees. [share] is the chance that a feature around it picks it.
/// The same input gives the same bytes.
ModBuild modTree(ModFeature feature, ModLand land, {required Pack pack, required ModJar jar, double share = 1}) {
  try {
    return _build(feature, land, HeightLimits.of(pack), share);
  } on Refusal catch (refusal) {
    return ModBuild(refusal: refusal.reason);
  }
}

/// Why [modTree] cannot build [feature], as far as its description says it. Grows nothing.
String? treeRefusal(ModFeature feature, ModLand land) {
  try {
    for (final TreeKind kind in treeKinds(feature, land)) {
      _placeOf(kind, land, const HeightLimits(-64, 384, 63), 1).objects(const <String, dynamic>{}, const HeightLimits(-64, 384, 63), exact: true);
    }
    return null;
  } on Refusal catch (refusal) {
    return refusal.reason;
  }
}

Json _standsOn(List<String> blocks) => <String, dynamic>{
  'type': 'minecraft:block_predicate_filter',
  'predicate': <String, dynamic>{'type': 'minecraft:matching_blocks', 'blocks': blocks, 'offset': <int>[0, -1, 0]},
};

/// What the game asks of the ground by itself, without a word in the placement.
Json? _groundOf(Json tree) => switch (typeOf(tree)) {
  'huge_red_mushroom' || 'huge_brown_mushroom' => switch (tree['can_place_on']) {
    final Json rule => <String, dynamic>{
      'type': 'minecraft:block_predicate_filter',
      'predicate': <String, dynamic>{...rule, 'offset': <int>[0, -1, 0]},
    },
    _ => _standsOn(const <String>['minecraft:mycelium', 'minecraft:podzol', 'minecraft:dirt', 'minecraft:grass_block', 'minecraft:coarse_dirt']),
  },
  'huge_fungus' when blockId(tree['valid_base_block']) != null => _standsOn(<String>[blockId(tree['valid_base_block'])!]),
  'chorus_plant' => _standsOn(const <String>['minecraft:end_stone']),
  _ => null,
};

ModPlacement _placeOf(TreeKind kind, ModLand land, HeightLimits limits, double share) =>
    ModPlacement.read(<Json>[...kind.placement, ?_groundOf(kind.tree)], limits, blockTags: land.blockTags, share: kind.share * share);

final RegExp _wood = RegExp(r'_(log|wood|stem|hyphae|leaves|block|cap)$');

/// Names a tree after its wood, `oak` for minecraft:oak_log.
String _nameOf(Json tree) {
  final List<String> blocks = placedBlocks(tree);
  final String? block = blocks.where(isTreeLog).firstOrNull ?? blocks.firstOrNull;
  return (block ?? typeOf(tree)).split(':').last.replaceFirst('stripped_', '').replaceFirst(_wood, '');
}

ModBuild _build(ModFeature feature, ModLand land, HeightLimits limits, double share) {
  final _Builder builder = _Builder(feature, land, limits);
  final List<TreeKind> kinds = treeKinds(feature, land);
  final int count = kinds.length > 6 ? 8 : kinds.length > 2 ? 10 : 12;
  for (final TreeKind kind in kinds) {
    builder.add(kind, count, share);
  }
  return ModBuild(files: builder.files, entries: builder.entries, list: 'objects', notes: builder.notes.toList());
}

class _Builder {
  final ModFeature feature;
  final ModLand land;
  final HeightLimits limits;
  final Map<String, Object> files = <String, Object>{};
  final List<Json> entries = <Json>[];
  final Set<String> notes = <String>{}, _names = <String>{};
  late final String _path = 'trees/${namespaceOf(feature.key)}/${feature.key.split(':').last}';
  late int _seed = treeSeed(feature.key);
  _Builder(this.feature, this.land, this.limits);

  void add(TreeKind kind, int count, double share) {
    final ModPlacement place = _placeOf(kind, land, limits, share);
    notes
      ..addAll(kind.notes)
      ..addAll(place.notes);
    final List<Json>? cover = groundCover(litterOf(kind.tree));
    if (cover == null) notes.add('Leaves out what lies on the ground around it');
    if (asList(kind.tree['decorators']).any((Object? each) => typeOf(each) == 'pale_moss' && numberOf(asJson(each)?['ground_probability'], 0) > 0)) {
      notes.add('Leaves out the patch of moss under it');
    }
    final String ground = _groundUnder(place);
    final List<TreeVersion> versions = versionsOf(kind.tree, count, slopes: place.spot == ModSpot.ground);
    if (changesGround(kind.tree)) {
      notes.add(versions.any((TreeVersion each) => each.ground) ? 'On slopes it leaves the ground as it is' : 'It leaves the ground as it is');
    }
    for (final TreeVersion version in versions) {
      final TreeSource source = TreeSource(version.tree, extras: kind.extras, ground: ground, tags: land.blockTags);
      final String name = _nameFor(kind.tree);
      _seed = (_seed + 104729) % 0x100000000;
      final (List<String> keys, int depth) = _write(name, source, version, cover ?? const <Json>[]);
      for (final Json entry in _placeOf(kind, land, limits, share * version.share).objects(<String, dynamic>{'place': keys}, limits, exact: true)) {
        final Json up = asJson(entry['translate']) ?? const <String, dynamic>{};
        final int y = wholeOf(up['y'], 0) + (place.spot == ModSpot.anywhere ? -depth : 1 - depth);
        final Json placed = <String, dynamic>{...entry, 'slopeCondition': ?version.slope};
        if (y == 0 && up['yRandom'] == null) {
          placed.remove('translate');
        } else {
          placed['translate'] = <String, dynamic>{...up, 'y': y};
        }
        entries.add(placed);
      }
    }
  }

  /// The block to grow it on. Grass where that is fine.
  static String _groundUnder(ModPlacement place) {
    final List<String> stands = place.allowed.where((String each) => !each.startsWith('#')).toList();
    return stands.isEmpty || stands.contains('minecraft:grass_block') ? 'minecraft:grass_block' : stands.first;
  }

  String _nameFor(Json tree) {
    final String first = _names.isEmpty ? _path : '${_path}_${_nameOf(tree)}';
    String name = first;
    for (int i = 2; !_names.add(name); i++) {
      name = '$first$i';
    }
    return name;
  }

  /// Writes the files of one version. Gives what to place, and how many layers of it lie under the free block.
  (List<String>, int) _write(String name, TreeSource source, TreeVersion version, List<Json> cover) {
    final Json? plain = version.ground ? null : plainRecipe(source, cover, _seed);
    if (plain != null) {
      files['procedural/$name.json'] = plain;
      return (<String>['procedural/$name'], 1);
    }
    final List<GrownTree> trees = source.bake(_seed, version.count < 8 || source.isPlain ? version.count : version.count + 4);
    final Map<GrownTree, GrownTree> laid = <GrownTree, GrownTree>{
      for (final GrownTree each in trees) each: version.ground ? source.bedded(each) : each,
    };
    final int depth = laid.values.fold<int>(1, (int most, GrownTree each) => math.max(most, -each.lowest));
    final Map<GrownTree, String> names = <GrownTree, String>{};
    laid.forEach((GrownTree each, GrownTree whole) {
      final String key = names[each] = '${name}_${names.length + 1}';
      files['objects/$key.iob'] = whole.encode(depth);
    });
    final List<String> keys = <String>[for (final GrownTree each in trees) names[each]!];
    if (cover.isEmpty) return (keys, depth);
    files['procedural/$name.json'] = coveredTrees(keys, trees, cover, _seed);
    return (<String>['procedural/$name'], 1);
  }
}
