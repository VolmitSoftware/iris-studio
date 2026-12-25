/// Builds a thing of a mod out of what Iris has. It changes nothing, and runs away from the page.
library;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_climate.dart' show placeOf;
import 'mod_content.dart';
import 'mod_ground.dart';
import 'mod_ground_land.dart' show groundLandOf;
import 'mod_growths.dart';
import 'mod_home.dart';
import 'mod_jar.dart';
import 'mod_json.dart' show titleOf;
import 'mod_ores.dart';
import 'mod_patches.dart';
import 'mod_placement.dart';
import 'mod_plants.dart';
import 'mod_shapes.dart';
import 'mod_sky.dart';
import 'mod_split.dart';
import 'mod_spots.dart';
import 'mod_structures.dart';
import 'mod_trees.dart';
import 'mod_types.dart';
import 'mod_use.dart' show biomeTitle, featureFile, isIslands, pathOf;
import 'mod_values.dart';
import 'mod_veins.dart';
import 'pack.dart' hide snippetFile;
import 'vanilla_land.dart';

ModBuild buildMod(ModPart part, String key, ModJar jar, {required Pack pack, VanillaLand? vanilla}) {
  for (final ModContent mod in jar.mods) {
    final ModLand land = mod.land;
    switch (part) {
      case ModPart.feature:
        if (land.features[key] case final ModFeature feature) {
          return FeatureBuilds(land, PackHome(pack), vanilla ?? VanillaLand.none).build(feature, jar: jar);
        }
      case ModPart.structure:
        if (land.structures.containsKey(key)) return modStructure(key, jar, pack: pack, vanilla: vanilla);
      case ModPart.biome:
        if (land.biomes[key] case final ModBiome biome) return _biome(biome, mod, jar, vanilla);
    }
  }
  return const ModBuild(refusal: 'The mod does not have it');
}

/// Only the ground of a biome and its land in the sky. The rest comes from the biome beside which the user puts it.
ModBuild _biome(ModBiome biome, ModContent mod, ModJar jar, VanillaLand? vanilla) {
  final String path = pathOf(biome.key), above = ModSky.pathOf(path);
  final ModSky? sky = skyOf(biome, mod.land, HeightLimits.overworld, folder: above, jar: jar);
  final ModGround ground = groundOf(groundLandOf(jar, vanilla, biome.key, server: jar.server), biome, placeOf(biome.key, biome.tags, biome.climate), folder: path);
  return ModBuild(
    files: <String, Object>{
      PackHome.biomeFile(path): <String, dynamic>{
        ...ground.settings,
        if (sky != null) 'floatingChildBiomes': <Json>[<String, dynamic>{'biome': above, ...sky.island}],
      },
      ...ground.files,
      if (sky != null) ...<String, Object>{
        PackHome.biomeFile(above): <String, dynamic>{
          'name': '${biomeTitle(mod, biome.key)} Islands',
          'derivative': biome.key,
          'layers': sky.layers,
          if (sky.cover.isNotEmpty) 'decorators': sky.cover,
        },
        ...sky.files,
      },
    },
    list: 'decorators',
    entries: ground.snow,
    notes: <String>[...ground.notes, ...?sky?.notes],
  );
}

typedef _Bakery = ({Pack pack, ModJar jar});

/// What all parts of a feature have in common. Without a bakery only the reasons are looked for.
typedef _Job = ({Cover Function() cover, _Bakery? bakery, Origin origin});

/// What became of a feature or of a part of it: its files, and its entries by the list they go into.
class _Parts {
  final Map<String, Object> files;
  final Map<String, List<Json>> lists;
  final Set<String> notes;
  final String? refusal;
  const _Parts(this.files, this.lists, this.notes) : refusal = null;
  const _Parts.refused(this.refusal) : files = const <String, Object>{}, lists = const <String, List<Json>>{}, notes = const <String>{};
  _Parts.both(_Parts a, _Parts b)
    : files = <String, Object>{...a.files, ...b.files},
      lists = <String, List<Json>>{
        for (final String list in <String>{...a.lists.keys, ...b.lists.keys}) list: <Json>[...?a.lists[list], ...?b.lists[list]],
      },
      notes = <String>{...a.notes, ...b.notes},
      refusal = null;
  _Parts.of(ModBuild build)
    : files = build.files,
      lists = <String, List<Json>>{if (build.entries.isNotEmpty) build.list: build.entries},
      notes = build.notes.toSet(),
      refusal = build.refusal;
}

class FeatureBuilds {
  final ModLand land;
  final PackHome home;
  final VanillaLand vanilla;
  final HeightLimits limits;
  FeatureBuilds(this.land, this.home, this.vanilla) : limits = HeightLimits.of(home.pack, vanilla: vanilla);

  static const String _islands = 'Its islands are made of it';
  static Cover _open() => (canopy: 0, taken: 0);

  _Job _job(ModFeature feature, Cover Function() cover, ModJar? jar) =>
      (cover: cover, bakery: jar == null ? null : (pack: home.pack, jar: jar), origin: originOf(feature, land, home, vanilla));

  /// Builds [feature]. Without a [jar] only what does not [bakes] can be built.
  ModBuild build(ModFeature feature, {ModJar? jar}) {
    if (isIslands(home, feature, land)) return const ModBuild(refusal: _islands);
    late final Cover cover = coverBefore(feature, land, limits);
    final _Parts parts = _build(feature, 1, _job(feature, () => cover, jar));
    if (parts.refusal != null) return ModBuild(refusal: parts.refusal);
    if (parts.lists.isEmpty) return const ModBuild(refusal: 'It places nothing');
    // One list comes as entries, the others as the files that they are in the pack.
    final String first = parts.lists.keys.first;
    return ModBuild(
      files: <String, Object>{
        ...parts.files,
        for (final String list in parts.lists.keys.skip(1)) featureFile(list, feature.key): parts.lists[list]!,
      },
      entries: parts.lists[first]!,
      list: first,
      notes: parts.notes.toList(),
    );
  }

  /// Why Iris cannot place [feature] itself, as far as its description tells. Bakes nothing.
  String? refusal(ModFeature feature) => isIslands(home, feature, land) ? _islands : _build(feature, 1, _job(feature, _open, null)).refusal;

  /// Whether [build] takes longer than a page may wait.
  bool bakes(ModFeature feature) {
    try {
      final ModFeature plain = settled(plainFeature(feature), land, limits, origin: originOf(feature, land, home, vanilla));
      return switch (makerOf(feature).$1) {
        ModMaker.ore || ModMaker.growth || ModMaker.none => false,
        ModMaker.vein || ModMaker.tree || ModMaker.shape => true,
        ModMaker.ground => switch (groveOf(plain, land)) {
          final Grove grove => grove.trees.isNotEmpty || !isCells(grove.patch, land, limits),
        },
        ModMaker.plant => _swaps(plain) != null || _isColumn(plain) && _tried(() => modPlant(plain, land, limits, _open)).refusal != null,
        ModMaker.choice => partsOfFeature(plain)!.any((FeaturePart part) => bakes(part.feature)),
      };
    } on Refusal {
      return false;
    }
  }

  static ModBuild _tried(ModBuild Function() build) {
    try {
      return build();
    } on Refusal catch (refusal) {
      return ModBuild(refusal: refusal.reason);
    }
  }

  /// Shapes can build the columns that no decorator can say.
  static bool _isColumn(ModFeature plain) => const <String>{'block_column', 'single_block_pillar'}.contains(typeOfFeature(plain));

  /// The blocks of the ground that [plain] takes the place of, or null when it stands on the ground.
  List<String>? _swaps(ModFeature plain) {
    if (typeOfFeature(plain) != 'simple_block') return null;
    try {
      final ModPlacement place = ModPlacement.read(plain.placement, limits, blockTags: land.blockTags);
      return place.sinks ? (place.inside.where((String each) => !each.startsWith('#')).toList()..sort()) : null;
    } on Refusal {
      return null;
    }
  }

  /// Why nothing of [feature] can be where Iris would place it. Shapes look around themselves.
  String? _unnatural(ModFeature feature, ModMaker maker) {
    if (maker == ModMaker.shape || maker == ModMaker.choice) return null;
    String? why;
    try {
      for (final ModFeature part in leavesOf(feature)) {
        final ModPlacement place = ModPlacement.read(part.placement, limits, blockTags: land.blockTags);
        why = place.unnatural(rock: maker == ModMaker.ore || maker == ModMaker.vein);
        if (why == null) return null;
      }
    } on Refusal {
      return null;
    }
    return why;
  }

  _Parts _build(ModFeature feature, double share, _Job job) {
    final (ModMaker maker, String why) = makerOf(feature);
    if (maker == ModMaker.none) return _Parts.refused(why);
    if (_unnatural(feature, maker) case final String reason) return _Parts.refused(reason);
    final ModFeature plain = settled(plainFeature(feature), land, limits, origin: job.origin);
    ModBuild baked(String? Function() refusal, ModBuild Function(_Bakery bakery) build) => switch (job.bakery) {
      null => ModBuild(refusal: refusal()),
      final _Bakery bakery => build(bakery),
    };
    ModBuild shape(ModBuild Function(ModFeature, ModLand, {required ModJar jar, required Pack pack, double share}) build, [ModFeature? other]) =>
        baked(() => shapeRefusal(other ?? plain, land), (_Bakery by) => build(other ?? plain, land, pack: by.pack, jar: by.jar, share: share));
    ModBuild plant() {
      if (_swaps(plain) case final List<String> ground) return onGround(shape(modPatch), ground);
      final ModBuild stands = _tried(() => modPlant(plain, land, limits, job.cover, share: share));
      if (stands.refusal == null || !_isColumn(plain)) return stands;
      final ModBuild built = shape(modShape);
      return built.refusal == null ? built : stands;
    }

    switch (maker) {
      case ModMaker.choice:
        return _choice(plain, share, job);
      case ModMaker.tree:
        final ModBuild trees = baked(
          () => treeRefusal(plain, land),
          (_Bakery by) => modTree(plain, land, pack: by.pack, jar: by.jar, share: share),
        );
        // One tree that nobody can grow does not have to stop the others.
        return trees.refusal == null || partsOfFeature(plain) == null ? _Parts.of(trees) : _choice(plain, share, job);
      case ModMaker.ground:
        final Grove grove = groveOf(plain, land);
        final _Parts patch = _Parts.of(
          _tried(() => isCells(grove.patch, land, limits) ? modCells(grove.patch, land, limits, share) : shape(modPatch, grove.patch)),
        );
        if (grove.trees.isEmpty) return patch;
        final _Parts trees = _all(<FeaturePart>[for (final FeaturePart tree in grove.trees) (feature: tree.feature, share: tree.share * share)], job);
        if (trees.refusal != null) return patch;
        return patch.refusal == null ? _Parts.both(patch, trees) : trees;
      case ModMaker.ore || ModMaker.vein || ModMaker.growth || ModMaker.plant || ModMaker.shape || ModMaker.none:
        return _Parts.of(
          _tried(() => switch (maker) {
            ModMaker.ore =>
              modOre(plain, ModPlacement.read(plain.placement, limits, blockTags: land.blockTags, share: share), limits, land.blockTags),
            ModMaker.vein => modVein(plain, land, limits, share: share),
            ModMaker.growth => modGrowth(plain, land, limits, share: share),
            ModMaker.plant => plant(),
            _ => shape(modShape),
          }),
        );
    }
  }

  _Parts _choice(ModFeature plain, double share, _Job job) =>
      _all(<FeaturePart>[for (final FeaturePart part in partsOfFeature(plain)!) (feature: part.feature, share: part.share * share)], job);

  /// All of [parts] together, without those that nobody can build.
  _Parts _all(List<FeaturePart> parts, _Job job) {
    final Map<String, Object> files = <String, Object>{};
    final Map<String, List<Json>> lists = <String, List<Json>>{};
    final Set<String> notes = <String>{};
    double all = 0, refused = 0, worst = 0;
    String reason = 'It places nothing';
    for (final FeaturePart part in parts) {
      final _Parts made = _build(part.feature, part.share, job);
      all += part.share;
      if (made.refusal case final String why) {
        refused += part.share;
        if (part.share > worst) (worst, reason) = (part.share, why);
        notes.add('Leaves out ${titleOf(typeOfFeature(part.feature).split(':').last).toLowerCase()}');
        continue;
      }
      files.addAll(made.files);
      notes.addAll(made.notes);
      made.lists.forEach((String list, List<Json> entries) => (lists[list] ??= <Json>[]).addAll(entries));
    }
    // Half of a feature is not the feature.
    return all == 0 || refused * 2 > all ? _Parts.refused(reason) : _Parts(files, lists, notes);
  }
}
