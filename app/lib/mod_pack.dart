/// What a pack takes from a mod, and the edits that change it.
library;

import 'atlas.dart' show Json;
import 'mod_biomes.dart';
import 'mod_build.dart';
import 'mod_builds.dart';
import 'mod_content.dart';
import 'mod_control.dart';
import 'mod_draft.dart';
import 'mod_home.dart';
import 'mod_json.dart';
import 'mod_land.dart' show decorationSteps;
import 'mod_mix.dart';
import 'mod_sky.dart' show SkyRole;
import 'mod_structures.dart' show structureRefusal;
import 'mod_trace.dart';
import 'mod_use.dart';
import 'mod_values.dart';
import 'pack.dart';
import 'pack_kinds.dart';
import 'schema.dart';
import 'vanilla_land.dart';

export 'mod_biomes.dart' show ModBiomeSpot;
export 'mod_mix.dart' show BlockSpot;
export 'mod_trace.dart' show ModTrace;
export 'mod_use.dart' show ModNeed;

/// Who places a feature or a structure of a mod.
enum ModUse { off, mod, iris }

class ModPack {
  final Pack pack;
  final ModContent mod;
  final VanillaLand vanilla;
  ModPack(this.pack, this.mod, {VanillaLand? vanilla}) : vanilla = vanilla ?? VanillaLand.none;

  late final Json _dimension = asJson(documentIn(pack, pack.dimension)) ?? const <String, dynamic>{};
  late final PackHome _home = PackHome(pack);
  late final ModBiomes _biomes = ModBiomes(pack, mod, _home, vanilla);
  late final PackBlocks _blocks = PackBlocks(pack);
  late final HeightLimits _limits = HeightLimits.of(pack, vanilla: vanilla);
  late final ModControl _features = ModControl(ModControl.features, _dimension);
  late final ModControl _structures = ModControl(ModControl.structures, _dimension);
  late final FeatureBuilds _builds = FeatureBuilds(mod.land, _home, vanilla);
  final Map<(ModPart, String), String?> _refusals = <(ModPart, String), String?>{};

  /// The step of each feature that the mod and Minecraft have.
  late final Map<String, String?> _steps = () {
    final Map<String, String?> steps = <String, String?>{for (final String key in mod.land.features.keys) key: null};
    for (final ModBiome biome in mod.land.biomes.values) {
      for (int i = 0; i < biome.features.length && i < decorationSteps.length; i++) {
        for (final String key in biome.features[i]) {
          steps[key] = decorationSteps[i];
        }
      }
    }
    if (mod.id == 'minecraft') {
      for (final String key in vanilla.land.keys('placed_feature')) {
        steps.putIfAbsent(key, () => null);
      }
    }
    return steps;
  }();

  ModUse feature(String key) => filesOfFeature(pack, key).isNotEmpty
      ? ModUse.iris
      : _features.allows(key, step: _steps[key])
      ? ModUse.mod
      : ModUse.off;

  ModUse structure(String key) => pack.files.containsKey(structureFile(key))
      ? ModUse.iris
      : _structures.allows(key)
      ? ModUse.mod
      : ModUse.off;

  /// Null when Iris can build [key], otherwise why not. What the pack lacks for it is a [need].
  String? refusal(ModPart part, String key) => _refusals.putIfAbsent((part, key), () => switch (part) {
    ModPart.feature => switch (mod.land.features[key]) {
      null => 'The mod does not have it',
      final ModFeature feature => _builds.refusal(feature),
    },
    ModPart.structure => switch (mod.land.structures[key]) {
      null => 'The mod does not have it',
      final ModStructure structure => structureRefusal(structure, mod.land),
    },
    ModPart.biome => null,
  });

  final Map<(ModPart, String), ModPlaces?> _places = <(ModPart, String), ModPlaces?>{};
  ModPlaces? _placesOf(ModPart part, String key) => _places.putIfAbsent((part, key), () => switch (part) {
    ModPart.feature => switch (mod.land.features[key]) {
      null => null,
      final ModFeature feature => placesOf(_home, feature, mod.land, _limits, vanilla),
    },
    ModPart.structure => switch (mod.land.structures[key]) {
      null => null,
      final ModStructure structure => ModPlaces.of(_home, structure.biomes, land: mod.land, vanilla: vanilla),
    },
    ModPart.biome => null,
  });

  /// The biomes of the pack that a feature or a structure goes into by itself, by their path.
  List<String> places(ModPart part, String key) => _placesOf(part, key)?.fitting ?? const <String>[];

  /// What the pack lacks for a feature or a structure, or null when it has [places]. The user can add
  /// one of the biomes, or name others for [take].
  ModNeed? need(ModPart part, String key) => _placesOf(part, key)?.need;

  /// Whether [key] has to be built away from the page and comes with [take].
  bool bakes(ModPart part, String key) => switch (part) {
    ModPart.feature => switch (mod.land.features[key]) {
      null => false,
      final ModFeature feature => _builds.bakes(feature),
    },
    ModPart.structure || ModPart.biome => true,
  };

  /// The pack with what Iris built for [key], in the place of the original. It goes into the biomes
  /// [places], or into its own. A biome goes to [spots], or to the best one.
  Pack take(ModPart part, String key, ModBuild build, {List<String>? places, List<ModBiomeSpot>? spots}) {
    if (build.refusal != null) return pack;
    final ModPlaces? to = places == null ? _placesOf(part, key) : ModPlaces.chosen(_home, places);
    if (part != ModPart.biome && (to == null || to.fitting.isEmpty)) return pack;
    try {
      switch (part) {
        case ModPart.feature:
          final ModFeature? feature = mod.land.features[key];
          if (feature == null) return pack;
          return _controlled(
            placeFeature(dropFeatures(pack, <String>[key]), feature, build, to!),
            (Json dimension) => _replace(dimension, ModControl.features, key, this.feature(key)),
          );
        case ModPart.structure:
          final ModStructure? structure = mod.land.structures[key];
          if (structure == null) return pack;
          return _controlled(
            placeStructure(dropStructures(pack, <String>[key]), build, to!),
            (Json dimension) => _replace(dimension, ModControl.structures, key, this.structure(key)),
          );
        case ModPart.biome:
          final Pack next = (spots ?? this.spots(key).take(1)).fold(
            pack,
            (Pack now, ModBiomeSpot spot) => ModBiomes(now, mod, PackHome(now), vanilla).add(key, spot, _featuresIn(key), build: build),
          );
          return hasSky(pack, pathOf(key)) || !hasSky(next, pathOf(key)) ? next : _islands(next, key, ModControl.replace);
      }
    } on Refusal {
      return pack;
    }
  }

  /// What Iris has to bake goes through [take], like structures.
  Pack setFeature(String key, ModUse use) {
    final ModFeature? feature = mod.land.features[key];
    if (feature == null) return pack;
    if (use == ModUse.iris) return _builds.bakes(feature) ? pack : take(ModPart.feature, key, _builds.build(feature));
    return _set(dropFeatures(pack, <String>[key]), ModControl.features, key, this.feature(key), use, _steps);
  }

  /// Iris needs the file of the mod to build a structure, so that way goes through [take].
  Pack setStructure(String key, ModUse use) {
    if (use == ModUse.iris || !mod.land.structures.containsKey(key)) return pack;
    return _set(dropStructures(pack, <String>[key]), ModControl.structures, key, structure(key), use, <String, String?>{
      for (final String each in mod.land.structures.keys) each: null,
    });
  }

  static void _replace(Json dimension, String setting, String key, ModUse before) {
    if (before != ModUse.iris || !ModControl(setting, dimension).names(key)) ModControl.replace(dimension, setting, key);
  }

  static Pack _set(Pack from, String setting, String key, ModUse before, ModUse use, Map<String, String?> others) =>
      _controlled(from, (Json dimension) {
        if (use == ModUse.mod) return ModControl.allow(dimension, setting, key, others: others);
        if (before == ModUse.iris) ModControl.release(dimension, setting, key);
        ModControl.deny(dimension, setting, key, step: others[key]);
      });

  static Pack _controlled(Pack pack, void Function(Json dimension) change) {
    final PackDraft draft = PackDraft(pack);
    final Json? dimension = draft.object(pack.dimension);
    if (dimension != null) change(dimension);
    return draft.finish();
  }

  /// The file that says what Iris places for [key], or null when it does not.
  String? fileOf(ModPart part, String key) {
    final String? file = switch (part) {
      ModPart.biome => ModBiomes.fileOf(key),
      ModPart.structure => structureFile(key),
      ModPart.feature => switch (filesOfFeature(pack, key).firstOrNull) {
        null => null,
        final String placed => pack.files.containsKey(recipeFile(key)) ? recipeFile(key) : placed,
      },
    };
    return file != null && pack.files.containsKey(file) ? file : null;
  }

  /// The regions that hold a biome of the mod.
  List<ModBiomeSpot> biome(String key) => _biomes.placed[pathOf(key)] ?? const <ModBiomeSpot>[];

  /// The places for a biome, best first.
  List<ModBiomeSpot> spots(String key) => _biomes.spots(key);

  /// Puts a biome into one more region. A new one comes with [take], which knows its ground.
  Pack addBiome(String key, ModBiomeSpot spot) => _biomes.add(key, spot, _featuresIn(key));

  /// What Iris places in a biome of the mod, as the lists and the names of their files.
  List<(String, String, SkyRole)> _featuresIn(String biome) => <(String, String, SkyRole)>[
    for (final ModFeature feature in mod.land.features.values)
      if (feature.biomes.contains(biome))
        for (final String file in filesOfFeature(pack, feature.key))
          if (listOfFile(file) case (final String list, final String reference)) (list, reference, skyRole(feature, mod.land)),
  ];

  /// [from] with a [change] to each feature that the islands of [biome] are made of, so that the mod does not build them again.
  Pack _islands(Pack from, String biome, void Function(Json dimension, String setting, String key) change) => _controlled(from, (Json dimension) {
    for (final ModFeature feature in mod.land.features.values) {
      if (feature.biomes.contains(biome) && skyRole(feature, mod.land) == SkyRole.builds) change(dimension, ModControl.features, feature.key);
    }
  });

  Pack removeBiome(String key) {
    final Pack next = _biomes.remove(<String>[key]);
    return hasSky(pack, pathOf(key)) ? _islands(next, key, ModControl.release) : next;
  }

  /// Where the pack has [block], in the order of the pack's sidebar.
  List<BlockSpot> holding(String block) => _blocks.holding(block, (String file) => PackKind.ofType(Schemas.forPath(file)).index);

  /// Every block that [holding] finds, with the number of its places.
  Map<String, int> held() => _blocks.held;

  /// Gives [block] a [share] between 0 and 1 of what [spots] have of their block.
  Pack mix(String block, List<BlockSpot> spots, double share) =>
      _blocks.mix(ModMix(fullId(block), mod.blocks[fullId(block)] ?? const <String, List<String>>{}), spots, share.clamp(0, 1).toDouble());

  Pack addLoot(String item, List<String> tables, {required int rarity, required int least, required int most}) {
    final PackDraft draft = PackDraft(pack);
    for (final String table in tables) {
      final Json? json = draft.object(table);
      if (json == null) continue;
      final List<Object?> loot = listIn(json, 'loot');
      final Json added = <String, dynamic>{'type': item, 'rarity': rarity, 'minAmount': least, 'maxAmount': most};
      final int at = loot.indexWhere((Object? each) => asJson(each)?['type'] == item);
      at < 0 ? loot.add(added) : loot[at] = <String, dynamic>{...loot[at]! as Json, ...added};
    }
    return draft.finish();
  }

  /// The keys that the pack has as files.
  Iterable<String> _placed(ModPart part, Iterable<String> keys) => keys.where((String key) => fileOf(part, key) != null);

  late final List<String> _placedFeatures = _placed(ModPart.feature, mod.land.features.keys).toList();
  late final List<String> _placedStructures = _placed(ModPart.structure, mod.land.structures.keys).toList();

  /// In the namespace of Minecraft only what the pack took from here tells it from the game.
  late final Set<String> _own = <String>{
    if (mod.id == 'minecraft') ...<String>[..._placedFeatures, ..._placedStructures],
  };
  bool _mine(String id) => mod.id == 'minecraft' ? _own.contains(id) : id.startsWith('${mod.id}:');

  late final Pack _without = () {
    Pack next = dropFeatures(pack, _placedFeatures);
    next = dropStructures(next, _placedStructures);
    next = ModBiomes(next, mod, PackHome(next), vanilla).remove(_placed(ModPart.biome, mod.land.biomes.keys));
    if (mod.id != 'minecraft') return ModStrip(_mine).from(next, mod.id);
    return _controlled(next, (Json dimension) {
      for (final String key in _placedFeatures) {
        ModControl.release(dimension, ModControl.features, key);
      }
      for (final String key in _placedStructures) {
        ModControl.release(dimension, ModControl.structures, key);
      }
    });
  }();

  /// Everything of the pack that names the mod.
  List<ModTrace> traces() => _traces;
  late final List<ModTrace> _traces = tracesBetween(pack, _without, mod.id, _mine);

  /// The pack without the mod. Traces that are the only entry of their owner take the owner along.
  Pack without() => _without;
}
