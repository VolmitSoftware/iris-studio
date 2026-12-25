/// Patches of other ground. On land they are objects that follow the ground, on the floor of a cave cells of a noise.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iob.dart' show objectBlocks;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_json.dart' show asList;
import 'mod_placement.dart';
import 'mod_shape_blocks.dart' show isFluid;
import 'mod_shape_parts.dart' show choicesOf;
import 'mod_shape_run.dart' show configOf, openPlaced;
import 'mod_shapes.dart';
import 'mod_split.dart';
import 'mod_tree_growth.dart' show knownTrees;
import 'mod_trees.dart' show treeRefusal;
import 'mod_values.dart';
import 'pack.dart';

/// Types that change the ground and can bring plants along.
const Set<String> groundTypes = <String>{'disk', 'vegetation_patch', 'waterlogged_vegetation_patch'};

/// How wide a cell of CELLULAR_IRIS is on average, measured along straight lines.
const double _cell = 38.8;

/// The weights of the plants and of the free ground between them add up to about this.
const int _parts = 100;

/// Whether decorators can show [feature]. Everything else is baked.
bool isCells(ModFeature feature, ModLand land, HeightLimits limits) {
  if (typeOf(<String, dynamic>{'type': feature.type}) != 'vegetation_patch' || '${feature.config['surface']}' != 'floor') return false;
  try {
    _plants(feature.config);
    return ModPlacement.read(feature.placement, limits, blockTags: land.blockTags).spot == ModSpot.floor;
  } on Refusal {
    return false;
  }
}

/// A patch or a disk as objects.
ModBuild modPatch(ModFeature feature, ModLand land, {required Pack pack, required ModJar jar, double share = 1}) {
  final ModBuild build = modShape(feature, land, pack: pack, jar: jar, share: share);
  // Water has to stay level.
  bool isWet(Object? place) {
    final Object? file = build.files['objects/$place.iob'];
    return file is Uint8List && objectBlocks(file).any(isFluid);
  }

  return ModBuild(
    files: build.files,
    entries: <Json>[
      for (final Json entry in build.entries)
        entry.containsKey('mode') || entry['onwater'] == true || asList(entry['place']).any(isWet)
            ? entry
            : <String, dynamic>{...entry, 'mode': 'PAINT'},
    ],
    list: build.list,
    notes: build.notes,
    refusal: build.refusal,
  );
}

/// [build] only where one of [ground] is, which it takes the place of.
ModBuild onGround(ModBuild build, List<String> ground) => ground.isEmpty || build.refusal != null
    ? build
    : ModBuild(
        files: build.files,
        entries: <Json>[for (final Json entry in build.entries) <String, dynamic>{...entry, 'groundWhitelist': ground}],
        list: build.list,
        notes: build.notes,
      );

/// The columns that a patch covers on average.
double _areaOf(Json patch) {
  final double side = spreadOf(patch['xz_radius']).mean * 2 + 1;
  return side * side + 4 * side * numberOf(patch['extra_edge_column_chance'], 0);
}

/// A patch without the trees on it, and each of those trees with its share of all of them.
typedef Grove = ({ModFeature patch, List<FeaturePart> trees});

/// Takes the trees off [patch]. One that nobody can grow leaves the patch as it is.
Grove groveOf(ModFeature patch, ModLand land) {
  final Grove bare = (patch: patch, trees: const <FeaturePart>[]);
  final Json config = patch.config;
  if (typeOfFeature(patch) != 'vegetation_patch' || '${config['surface']}' != 'floor') return bare;
  final double tries = _areaOf(config) * numberOf(config['vegetation_chance'], 0).clamp(0, 1);
  if (tries <= 0) return bare;
  final int count = tries.ceil();
  final List<FeaturePart> trees = <FeaturePart>[];
  void look(ModFeature feature, double share) {
    final ModFeature plain = plainFeature(feature);
    if (partsOfFeature(plain) case final List<FeaturePart> parts) {
      for (final FeaturePart part in parts) {
        look(part.feature, share * part.share);
      }
    } else if (_isTree(wholeFeature(plain))) {
      trees.add((feature: plain, share: share));
    }
  }

  try {
    look(
      heldBy(patch, config['vegetation_feature'], <Json>[
        ...patch.placement,
        const <String, dynamic>{'type': ModPlacement.onPatch},
        if (count > 1) <String, dynamic>{'type': 'minecraft:count', 'count': count},
        if (tries < count) <String, dynamic>{'type': 'minecraft:random_chance', 'chance': tries / count},
      ]),
      1,
    );
  } on Refusal {
    return bare;
  }
  if (trees.isEmpty || trees.any((FeaturePart tree) => treeRefusal(tree.feature, land) != null)) return bare;
  final Json bald = <String, dynamic>{...config, 'vegetation_feature': _withoutTrees(config['vegetation_feature'])};
  return (patch: withConfig(patch, bald), trees: trees);
}

/// Datapacks also fill pools with trees of water or of light in water.
bool _isTree(Json feature) {
  if (!knownTrees.contains(typeOf(feature))) return false;
  final Object? trunk = configOf(feature)['trunk_provider'];
  return trunk == null || !irisPalette(trunk).any((Json each) => isFluid('${each['block']}') || each['block'] == 'minecraft:light');
}

Object? _withoutTrees(Object? node) => switch (node) {
  final Json json when json.containsKey('type') && _isTree(json) => const <String, dynamic>{'type': 'minecraft:no_op'},
  final Json json => json.map((String key, Object? each) => MapEntry<String, dynamic>(key, _withoutTrees(each))),
  final List<Object?> list => list.map(_withoutTrees).toList(),
  _ => node,
};

/// The blocks of the plants on a patch, or null for bare ground. Throws a [Refusal] for more than single blocks.
List<Json>? _plants(Json patch) {
  if (numberOf(patch['vegetation_chance'], 0) <= 0) return null;
  final List<(Json, double)> found = <(Json, double)>[];
  void add(Object? holder, double share, int depth) {
    if (depth > 8) throw const Refusal('It has too many parts');
    final (List<Json> placement, Json feature) = openPlaced(holder);
    if (choicesOf(feature) case final List<(Object?, double)> choices) {
      for (final (Object? each, double chance) in choices) {
        if (chance > 0) add(each, share * chance, depth + 1);
      }
      return;
    }
    if (typeOf(feature) == 'no_op') return;
    if (typeOf(feature) != 'simple_block') throw const Refusal('It has more than plants on it');
    if (placement.any((Json each) => const <String>{'count', 'random_offset', 'offset', 'height_range'}.contains(typeOf(each)))) {
      throw const Refusal('Its plants have places of their own');
    }
    final List<Json> palette = irisPalette(configOf(feature)['to_place']);
    final double all = palette.fold(0, (double sum, Json each) => sum + numberOf(each['weight'], 1));
    for (final Json each in palette) {
      found.add((<String, dynamic>{...each}..remove('weight'), share * numberOf(each['weight'], 1) / all));
    }
  }

  add(patch['vegetation_feature'], numberOf(patch['vegetation_chance']).clamp(0, 1).toDouble(), 0);
  final double grown = found.fold(0, (double sum, (Json, double) each) => sum + each.$2);
  if (grown <= 0) return null;
  final double scale = math.max(_parts.toDouble(), math.min(1000, 1 / found.map(((Json, double) each) => each.$2).reduce(math.min)));
  final int free = ((1 - grown) * scale).round();
  return <Json>[
    if (free > 0) <String, dynamic>{'block': 'minecraft:air', 'weight': free},
    for (final (Json block, double chance) in found) <String, dynamic>{...block, 'weight': math.max(1, (chance * scale).round())},
  ];
}

/// A patch on the floor of a cave as a decorator, for what [isCells] accepts.
ModBuild modCells(ModFeature feature, ModLand land, HeightLimits limits, double share) {
  final Json patch = feature.config;
  final ModPlacement place = ModPlacement.read(feature.placement, limits, blockTags: land.blockTags, share: share);
  final double area = _areaOf(patch);
  final double cover = 1 - math.exp(-place.perChunk * area / ModPlacement.columns);
  final List<Json> ground = irisPalette(patch['ground_state'])
    ..sort((Json a, Json b) => numberOf(b['weight'], 1).compareTo(numberOf(a['weight'], 1)));
  final Json decorator = <String, dynamic>{
    'chance': rounded(cover),
    'style': <String, dynamic>{'style': 'CELLULAR_IRIS', 'zoom': rounded(math.sqrt(area) * 0.5 / _cell), 'seed': seedOf(feature.key)},
    'forceBlock': <String, dynamic>{...ground.first}..remove('weight'),
    'palette': _plants(patch) ?? <Json>[<String, dynamic>{'block': 'minecraft:air'}],
  };
  return ModBuild(
    list: 'decorators',
    entries: <Json>[decorator],
    notes: <String>[...place.notes, if (ground.length > 1) 'Its ground has one block only'],
  );
}

/// A number for [text] that is the same every time and in a browser.
int seedOf(String text) {
  int hash = 7;
  for (final int unit in text.codeUnits) {
    hash = (hash * 31 + unit) % 1000003;
  }
  return hash;
}
