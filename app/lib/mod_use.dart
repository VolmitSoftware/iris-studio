/// Puts what Iris builds for a feature or a structure of a mod into the pack, and takes it out again.
library;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_draft.dart';
import 'mod_facts.dart';
import 'mod_home.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_sky.dart';
import 'mod_spots.dart';
import 'mod_types.dart';
import 'mod_values.dart';
import 'pack.dart' hide snippetFile;
import 'vanilla_land.dart';

/// The lists whose entries can be a file of their own, and the folder of it.
const Map<String, String> _snippets = <String, String>{'deposits': 'deposit', 'decorators': 'decorator', 'objects': 'object-placer'};

/// The path of [key] in a folder: the mod is the folder in it.
String pathOf(String key) => key.replaceFirst(':', '/');

String _snippet(String list, String key) => 'snippet/${_snippets[list]}/${pathOf(key)}';

/// The file with the entries of a feature for [list].
String featureFile(String list, String key) => '${_snippet(list, key)}.json';
String structureFile(String key) => 'structures/${pathOf(key)}.json';

/// The recipe of a tree that Iris grows itself.
String recipeFile(String key) => 'procedural/trees/${pathOf(key)}.json';

/// The files with the entries of a feature that Iris places.
List<String> filesOfFeature(Pack pack, String key) => <String>[
  for (final String list in _snippets.keys)
    if (pack.files.containsKey(featureFile(list, key))) featureFile(list, key),
];

/// The list of a biome that names [file], and its name there. Null for what the dimension has.
(String, String)? listOfFile(String file) {
  for (final MapEntry<String, String> list in _snippets.entries) {
    if (list.key != 'deposits' && file.startsWith('snippet/${list.value}/')) return (list.key, file.substring(0, file.length - 5));
  }
  return null;
}

String biomeTitle(ModContent mod, String key) => mod.titles[key] ?? titleOf(key.split(RegExp('[:/]')).last);

/// Whether the pack has islands of a mod above [biome].
bool hasSky(Pack pack, String biome) => pack.files.containsKey(PackHome.biomeFile(ModSky.pathOf(biome)));

/// Heights in the sky are those of the original, wherever the sea of the pack is.
SkyRole skyRole(ModFeature feature, ModLand land) => skyRoleOf(feature, land, HeightLimits.overworld);

/// Whether the islands of the pack are made of [feature] in all biomes that have it.
bool isIslands(PackHome home, ModFeature feature, ModLand land) {
  if (feature.biomes.isEmpty) return false;
  final Iterable<String> below = home.standing(feature.biomes.toSet(), (_) => true).where((String key) => !home.islands.contains(key));
  return below.isNotEmpty && below.every((String key) => hasSky(home.pack, key)) && skyRole(feature, land) == SkyRole.builds;
}

/// What the pack has to get before Iris can place something.
class ModNeed {
  /// The biomes that have it. Empty when no file names any.
  final List<String> biomes;

  /// Where the pack can have one of them.
  final Set<BiomeRole> roles;
  const ModNeed(this.biomes, this.roles);
}

/// The biomes of the pack for a feature or a structure.
class ModPlaces {
  /// The biomes of the pack that get it, by key.
  final List<String> fitting;

  /// How a deposit names them.
  final List<String> named;

  /// Whether these are all biomes that the dimension uses, and whether only caves have it.
  final bool everywhere, caves;

  /// Only when there are none.
  final ModNeed? need;
  const ModPlaces._(this.fitting, this.named, {this.everywhere = false, this.caves = false, this.need});

  /// The biomes that the user [chose].
  factory ModPlaces.chosen(PackHome home, List<String> chose) {
    final List<String> known = chose.where(home.roles.containsKey).toList();
    return ModPlaces._(known, known, caves: known.isNotEmpty && _caves(home, known));
  }

  static final String _sky = ModSky.pathOf('');
  static bool _caves(PackHome home, List<String> keys) =>
      keys.every((String key) => home.roles[key]!.length == 1 && home.roles[key]!.first == BiomeRole.cave);

  /// Where a feature with its [places] goes, or a structure without any. [sky] says what a feature has to do with islands.
  factory ModPlaces.of(
    PackHome home,
    List<String> declared, {
    List<ModPlacement> places = const <ModPlacement>[],
    SkyRole Function()? sky,
    required ModLand land,
    required VanillaLand vanilla,
  }) {
    final Set<String> wanted = declared.toSet();
    // Parts can ask for different biomes. Only what all of them ask for keeps the whole out of one.
    final Iterable<Set<String>> asked = places.map((ModPlacement place) => place.biomeTags);
    for (final String tag in asked.isEmpty ? const <String>{} : asked.reduce((Set<String> a, Set<String> b) => a.intersection(b))) {
      final Set<String>? members = vanilla.land.members('biome', tag);
      wanted.removeWhere((String biome) => !(land.biomes[biome]?.tags.contains(tag) ?? members?.contains(biome) ?? true));
    }
    bool fits(ModPlacement place, Set<BiomeRole> roles) => switch (place.spot) {
      ModSpot.anywhere => true,
      ModSpot.floor || ModSpot.ceiling => roles.contains(BiomeRole.cave),
      ModSpot.ground when place.layers && roles.contains(BiomeRole.cave) => true,
      ModSpot.ground when place.water == ModWater.dry => roles.contains(BiomeRole.land) || roles.contains(BiomeRole.shore),
      ModSpot.ground => roles.any((BiomeRole role) => role != BiomeRole.cave),
    };
    bool use(Set<BiomeRole> roles) => places.isEmpty || places.any((ModPlacement place) => fits(place, roles));
    List<String> standing(Set<String> biomes) =>
        home.standing(biomes, use).where((String key) => places.isNotEmpty || !home.islands.contains(key)).toList();
    final List<String> known = declared.isNotEmpty && wanted.isEmpty ? const <String>[] : standing(wanted);
    // The biome below and the one on its islands stand for the same one of the mod.
    late final SkyRole? role = sky?.call();
    final List<String> fitting = <String>[
      for (final String key in known)
        if (hasSky(home.pack, key) ? role == SkyRole.below || role == null : !key.endsWith(_sky) || role == SkyRole.stands) key,
    ];
    if (fitting.isEmpty) {
      return ModPlaces._(fitting, declared, need: ModNeed(wanted.toList()..sort(), BiomeRole.values.where((BiomeRole role) => use(<BiomeRole>{role})).toSet()));
    }
    final Set<String> all = standing(const <String>{}).where((String key) => home.roles[key]!.isNotEmpty).toSet();
    return ModPlaces._(
      fitting,
      declared,
      everywhere: declared.isEmpty || all.difference(known.toSet()).isEmpty,
      caves: _caves(home, fitting),
    );
  }
}

/// Where [feature] goes by itself.
ModPlaces placesOf(PackHome home, ModFeature feature, ModLand land, HeightLimits limits, VanillaLand vanilla) {
  final List<ModPlacement> places = placementsOf(feature, land, limits, origin: originOf(feature, land, home, vanilla));
  final ModPlaces found = ModPlaces.of(home, feature.biomes, places: places, sky: () => skyRole(feature, land), land: land, vanilla: vanilla);
  // An ore without biomes comes everywhere, as mods add most of theirs in their code.
  if (feature.biomes.isNotEmpty || found.need != null || makerOf(feature).$1 == ModMaker.ore) return found;
  return ModPlaces._(const <String>[], const <String>[], need: ModNeed(const <String>[], found.fitting.expand((String key) => home.roles[key]!).toSet()));
}

/// [pack] with [build] for [feature] at [places].
Pack placeFeature(Pack pack, ModFeature feature, ModBuild build, ModPlaces places) {
  final PackDraft draft = PackDraft(pack);
  final Map<String, Object> files = <String, Object>{...build.files};
  if (build.entries.isNotEmpty) files[featureFile(build.list, feature.key)] = build.entries;
  files.forEach(draft.put);
  for (final String list in _snippets.keys) {
    final String reference = _snippet(list, feature.key);
    if (!files.containsKey('$reference.json')) continue;
    if (list == 'deposits') {
      if (!places.everywhere) {
        for (final Object? deposit in asList(draft.open('$reference.json'))) {
          asJson(deposit)?.addAll(<String, dynamic>{'includedBiomes': places.named, if (places.caves) 'biomeScope': 'CAVE'});
        }
      }
      if (draft.object(pack.dimension) case final Json dimension) listIn(dimension, list).add(reference);
      continue;
    }
    for (final String biome in places.fitting) {
      if (draft.object(PackHome.biomeFile(biome)) case final Json json) listIn(json, list).add(reference);
    }
  }
  return draft.finish();
}

/// [pack] without the files of [keys] and what names them.
Pack dropFeatures(Pack pack, Iterable<String> keys) {
  final List<String> files = <String>[for (final String key in keys) ...filesOfFeature(pack, key)];
  if (files.isEmpty) return pack;
  final Set<String> references = <String>{for (final String file in files) file.substring(0, file.length - 5)};
  final PackDraft draft = PackDraft(pack);
  files.forEach(draft.remove);
  for (final String file in filesNaming(pack, references)) {
    final Json? json = draft.object(file);
    if (json == null) continue;
    for (final String list in _snippets.keys) {
      dropFrom(json, list, references.contains);
    }
  }
  return sweep(pack, draft.finish(), files);
}

Pack placeStructure(Pack pack, ModBuild build, ModPlaces places) {
  final PackDraft draft = PackDraft(pack);
  build.files.forEach(draft.put);
  for (final String file in places.everywhere ? <String>[pack.dimension] : places.fitting.map(PackHome.biomeFile)) {
    if (draft.object(file) case final Json json) listIn(json, 'structures').addAll(build.entries.map(copyOf));
  }
  return draft.finish();
}

Pack dropStructures(Pack pack, Iterable<String> keys) {
  final List<String> files = <String>[
    for (final String key in keys)
      if (pack.files.containsKey(structureFile(key))) structureFile(key),
  ];
  if (files.isEmpty) return pack;
  final Set<String> references = <String>{for (final String file in files) file.substring(11, file.length - 5)};
  final PackDraft draft = PackDraft(pack);
  files.forEach(draft.remove);
  for (final String user in filesNaming(pack, references)) {
    if (files.contains(user)) continue;
    final Json? json = draft.object(user);
    if (json == null) continue;
    dropFrom(json, 'structures', (Object? entry) {
      final Json? placed = asJson(entry);
      return placed != null && dropFrom(placed, 'structures', references.contains) && !placed.containsKey('structures') && !placed.containsKey('nativeStructures');
    });
  }
  return sweep(pack, draft.finish(), files);
}

/// The files that name one of [references].
Iterable<String> filesNaming(Pack pack, Set<String> references) =>
    pack.files.keys.where((String file) => FileFacts.of(pack, file).paths.any(references.contains));

/// How other files name [file]. Snippets and recipes are named with their folder.
Set<String> _names(String file) {
  final String path = file.substring(0, file.lastIndexOf('.'));
  return <String>{path, path.substring(path.indexOf('/') + 1)};
}

/// [now] without the files that only [removed] needed. They are looked for in [before], in the
/// folders of the same mod. The files of features stay, because they mean that Iris places them.
Pack sweep(Pack before, Pack now, List<String> removed) {
  final Set<String> mods = <String>{for (final String file in removed) _folder(file)};
  final Map<String, List<String>> byName = <String, List<String>>{};
  for (final String file in now.files.keys) {
    if (!mods.contains(_folder(file))) continue;
    for (final String name in _names(file)) {
      (byName[name] ??= <String>[]).add(file);
    }
  }
  final Set<String> asked = <String>{};
  void ask(Pack pack, String file) {
    for (final String name in FileFacts.of(pack, file).paths) {
      for (final String found in byName[name] ?? const <String>[]) {
        if (asked.add(found)) ask(pack, found);
      }
    }
  }

  for (final String file in removed) {
    ask(before, file);
  }
  final Set<String> candidates = <String>{...asked.where((String file) => !file.startsWith('snippet/'))};
  asked.clear();
  if (candidates.isEmpty) return now;
  for (final String file in now.files.keys) {
    if (!candidates.contains(file)) ask(now, file);
  }
  candidates.removeAll(asked);
  return candidates.isEmpty ? now : now.edit(<String, Null>{for (final String file in candidates) file: null});
}

/// The mod whose folder [file] is in, such as `terralith` for `objects/trees/terralith/oak.iob`.
String _folder(String file) {
  final List<String> steps = file.split('/');
  final int at = steps.length > 3 && (steps[1] == 'trees' || steps[0] == 'snippet') ? 2 : 1;
  return steps.length > at + 1 ? steps[at] : '';
}
