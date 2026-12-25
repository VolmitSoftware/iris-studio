/// Finds a place for a biome of a mod, and makes a biome of the pack out of it.
library;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisBiome, IrisBiomeEntry;
import 'mod_build.dart';
import 'mod_climate.dart';
import 'mod_content.dart';
import 'mod_draft.dart';
import 'mod_ground.dart' show ModGround;
import 'mod_home.dart';
import 'mod_json.dart';
import 'mod_land.dart' show decorationSteps;
import 'mod_sky.dart';
import 'mod_use.dart';
import 'pack.dart';
import 'vanilla_land.dart';

/// Where a biome of a mod can go.
class ModBiomeSpot {
  /// The region file and its list, such as `landBiomes`.
  final String region, list;

  /// The biome file whose land it copies.
  final String basis;
  const ModBiomeSpot(this.region, this.list, this.basis);
}

/// The tags that Minecraft and the loaders share, by what they say about a biome.
const Map<String, Set<String>> _categories = <String, Set<String>>{
  'forest': <String>{'is_forest', 'is_birch_forest', 'is_dark_forest', 'is_flower_forest', 'is_tree/deciduous'},
  'taiga': <String>{'is_taiga', 'is_tree/coniferous', 'is_old_growth'},
  'jungle': <String>{'is_jungle', 'is_tree/jungle'},
  'savanna': <String>{'is_savanna', 'is_tree/savanna'},
  'badlands': <String>{'is_badlands'},
  'desert': <String>{'is_desert', 'is_sandy'},
  'mountain': <String>{
    'is_mountain', 'is_mountain/peak', 'is_mountain/slope', 'is_peak', 'is_slope', 'is_hill', 'is_windswept', 'is_plateau',
  },
  'snowy': <String>{'is_snowy', 'is_icy'},
  'swamp': <String>{'is_swamp'},
  'mushroom': <String>{'is_mushroom'},
  'plains': <String>{'is_plains', 'is_meadow'},
  'beach': <String>{'is_beach', 'is_stony_shores'},
  'ocean': <String>{'is_ocean', 'is_deep_ocean'},
  'cave': <String>{'is_cave', 'is_caves', 'caves', 'is_underground', 'underground'},
};

/// What a biome is like. Without a climate it is only known by its name.
class _Nature {
  final double? temperature, downfall;
  final Set<String> categories;
  const _Nature(this.temperature, this.downfall, this.categories);

  factory _Nature.of(String key, Set<String> tags, {double? temperature, double? downfall}) {
    final Set<String> shared = <String>{
      for (final String tag in tags)
        if (const <String>{'minecraft', 'c'}.contains(namespaceOf(tag))) tag.split(':').last,
    };
    final Set<String> found = <String>{
      for (final MapEntry<String, Set<String>> each in _categories.entries)
        if (each.value.any(shared.contains)) each.key,
    };
    final String name = key.split(':').last;
    return _Nature(
      temperature,
      downfall,
      found.isNotEmpty ? found : <String>{for (final String category in _categories.keys) if (name.contains(category)) category},
    );
  }

  /// The square of how far the climates are apart, or null when one is not known.
  double? far(_Nature other) {
    final double? a = temperature, b = other.temperature, c = downfall, d = other.downfall;
    return a == null || b == null || c == null || d == null ? null : (a - b) * (a - b) + (c - d) * (c - d);
  }

  double unlike(_Nature other) {
    if (categories.isEmpty || other.categories.isEmpty) return 0.5;
    return 1 - categories.intersection(other.categories).length / categories.union(other.categories).length;
  }
}

/// Iris has no list for the biomes of rivers, whose ground is that of a bank.
BiomeRole _roleOf(GroundPlace place) => switch (place) {
  GroundPlace.land => BiomeRole.land,
  GroundPlace.shore || GroundPlace.river => BiomeRole.shore,
  GroundPlace.sea => BiomeRole.sea,
  GroundPlace.cave => BiomeRole.cave,
};

class ModBiomes {
  static const double _regionClimate = 0.25, _regionLikeness = 0.25, _beside = 0.5, _crowd = 0.05, _bare = 3, _otherRole = 1000, _themed = 100;

  /// A region this many times rarer than the middle one is a place of its own, such as an island of mushrooms.
  static const double _rare = 5;
  final Pack pack;
  final ModContent mod;
  final PackHome home;
  final VanillaLand vanilla;
  ModBiomes(this.pack, this.mod, this.home, this.vanilla);

  static String fileOf(String key) => PackHome.biomeFile(pathOf(key));

  late final Map<String, Set<String>> _vanillaTags = () {
    final Map<String, Set<String>> found = <String, Set<String>>{};
    for (final String tag in vanilla.land.tags('biome')) {
      for (final String biome in vanilla.land.members('biome', tag) ?? const <String>{}) {
        (found[biome] ??= <String>{}).add(tag);
      }
    }
    return found;
  }();
  final Map<String, _Nature> _natures = <String, _Nature>{};

  _Nature _nature(String key) => _natures[key] ??= () {
    if (mod.land.biomes[key] case final ModBiome biome) {
      return _Nature.of(key, biome.tags, temperature: biome.temperature, downfall: biome.downfall);
    }
    final Json? biome = vanilla.land.entry('biome', key);
    return _Nature.of(key, _vanillaTags[key] ?? const <String>{}, temperature: asNumber(biome?['temperature']), downfall: asNumber(biome?['downfall']));
  }();

  String _derivative(String biome) => HomeBiome.of(pack, PackHome.biomeFile(biome))?.derivative ?? '';
  _Nature _like(String biome) => _nature(_derivative(biome));

  /// The rarity in the middle of all regions.
  late final double _middle = () {
    final List<double> rarities = <double>[for (final HomeRegion region in home.regions) region.rarity]..sort();
    return rarities.isEmpty ? 1.0 : rarities[rarities.length ~/ 2].clamp(1, double.infinity).toDouble();
  }();

  bool _owns(ModBiome biome) {
    final int step = decorationSteps.indexOf('vegetal_decoration');
    return biome.features.length > step && biome.features[step].any((String each) => namespaceOf(each) == mod.id);
  }

  /// The regions that have a biome of the pack, by its path.
  late final Map<String, List<ModBiomeSpot>> placed = () {
    final Map<String, List<ModBiomeSpot>> found = <String, List<ModBiomeSpot>>{};
    for (final HomeRegion region in home.regions) {
      region.biomes.forEach((BiomeRole role, List<String> keys) {
        for (final String key in keys) {
          (found[key] ??= <ModBiomeSpot>[]).add(ModBiomeSpot(region.file, role.list, PackHome.biomeFile(key)));
        }
      });
    }
    return found;
  }();

  /// The places for [key], best first. Every biome that the regions have can be one.
  List<ModBiomeSpot> spots(String key) {
    final ModBiome? biome = mod.land.biomes[key];
    if (biome == null) return const <ModBiomeSpot>[];
    final _Nature nature = _nature(key);
    final ModClimate? climate = biome.climate;
    final BiomeRole role = _roleOf(placeOf(key, biome.tags, climate));
    final bool owns = _owns(biome);
    final Set<String> taken = <String>{for (final ModBiomeSpot spot in placed[pathOf(key)] ?? const <ModBiomeSpot>[]) spot.region};
    final List<(double, ModBiomeSpot)> ranked = <(double, ModBiomeSpot)>[];
    for (final HomeRegion region in home.regions) {
      if (taken.contains(region.file)) continue;
      region.biomes.forEach((BiomeRole into, List<String> keys) {
        final List<_Nature> natures = <_Nature>[for (final String each in keys) _like(each)];
        final Iterable<_Nature> alike = natures.where((_Nature each) => each.unlike(nature) < 1);
        final List<double> climates = <double>[for (final _Nature each in alike) ?each.far(nature)];
        final double away = climates.isEmpty ? 0 : climates.reduce((double a, double b) => a + b) / climates.length;
        final double penalty =
            _regionClimate * away +
            _regionLikeness * (keys.isEmpty ? 0 : 1 - alike.length / keys.length) +
            (climate == null ? 0 : _beside * (1 - nearness(climate, keys.map(_derivative)))) +
            _crowd * keys.where((String each) => each.startsWith('${mod.id}/')).length +
            (region.rarity >= _rare * _middle ? _themed : 0) +
            (into == role ? 0 : _otherRole);
        for (int i = 0; i < keys.length; i++) {
          final String basis = PackHome.biomeFile(keys[i]);
          ranked.add((
            penalty +
                (natures[i].far(nature) ?? 0) +
                natures[i].unlike(nature) +
                (owns ? _bare * (1 - (HomeBiome.of(pack, basis)?.planted ?? 1)) : 0),
            ModBiomeSpot(region.file, into.list, basis),
          ));
        }
      });
    }
    final List<int> order = <int>[for (int i = 0; i < ranked.length; i++) i]
      ..sort((int a, int b) => switch (ranked[a].$1.compareTo(ranked[b].$1)) {
        0 => a.compareTo(b),
        final int by => by,
      });
    return <ModBiomeSpot>[for (final int i in order) ranked[i].$2];
  }

  /// The pack with [key] at [spot]. A new biome needs the [build] with its ground. [features] are those
  /// that Iris places in it, as the list and the name of their file and what they have to do with islands.
  Pack add(String key, ModBiomeSpot spot, List<(String, String, SkyRole)> features, {ModBuild? build}) {
    final ModBiome? biome = mod.land.biomes[key];
    if (biome == null) return pack;
    final PackDraft draft = PackDraft(pack);
    final Json? region = draft.object(spot.region);
    if (region == null || referencesIn(region[spot.list], 'biome').contains(pathOf(key))) return pack;
    final List<Object?> list = asList(region[spot.list]);
    if (!draft.has(fileOf(key))) {
      final Json? basis = asJson(documentIn(pack, spot.basis));
      if (basis == null || build == null) return pack;
      final Json made = _copy(biome, asJson(copyOf(basis))!);
      build.files.forEach(draft.put);
      final Json ground = asJson(build.files[fileOf(key)]) ?? const <String, dynamic>{};
      if (ground.keys.any(ModGround.replaced.contains)) ModGround.replaced.forEach(made.remove);
      made.addAll(asJson(copyOf(ground))!);
      if (build.entries.isNotEmpty) listIn(made, build.list).addAll(build.entries.map(copyOf));
      final Json? above = draft.object(PackHome.biomeFile(ModSky.pathOf(pathOf(key))));
      for (final (String list, String reference, SkyRole role) in features) {
        final Json? home = switch (role) {
          _ when above == null => made,
          SkyRole.below => made,
          SkyRole.stands => above,
          SkyRole.builds => null,
        };
        if (home != null) listIn(home, list).add(reference);
      }
      if (biome.climate case final ModClimate climate) {
        made['rarity'] = rarityOf(climate, <int>[for (final String each in referencesIn(list, 'biome')) _rarity(each)]);
      }
      draft.put(fileOf(key), made);
    }
    final List<int> weights = <int>[for (final Object? each in list) asNumber(asJson(each)?['weight'])?.round() ?? IrisBiomeEntry.weight]..sort();
    final int weight = weights.isEmpty ? IrisBiomeEntry.weight : weights[weights.length ~/ 2];
    listIn(region, spot.list).add(weight == IrisBiomeEntry.weight ? pathOf(key) : <String, dynamic>{'biome': pathOf(key), 'weight': weight});
    return draft.finish();
  }

  int _rarity(String biome) => asNumber(asJson(documentIn(pack, PackHome.biomeFile(biome)))?['rarity'])?.round() ?? IrisBiome.rarity;

  Json _copy(ModBiome biome, Json json) {
    json
      ..['name'] = biomeTitle(mod, biome.key)
      ..['derivative'] = biome.key;
    <String>['customDerivitives', 'vanillaDerivative', 'biomeScatter', 'biomeSkyScatter', 'children', 'floatingChildBiomes'].forEach(json.remove);
    final RegExp own = RegExp('^snippet/[^/]+/${RegExp.escape(mod.id)}/');
    for (final String list in const <String>['decorators', 'objects', 'deposits']) {
      dropFrom(json, list, (Object? each) => each is String && own.hasMatch(each));
    }
    if (!_owns(biome)) return json;
    json.remove('objects');
    final Object? recipes = json['proceduralObjects'];
    final Json? held = recipes is String ? asJson(copyOf(documentIn(pack, '$recipes.json'))) : asJson(recipes);
    if (held != null && dropFrom(held, 'recipes', _trees)) held.isEmpty ? json.remove('proceduralObjects') : json['proceduralObjects'] = held;
    return json;
  }

  /// Whether a placement only has recipes of trees.
  bool _trees(Object? entry) {
    final Json? placement = entry is String ? asJson(documentIn(pack, '$entry.json')) : asJson(entry);
    final List<Object?> place = asList(placement?['place']);
    return place.isNotEmpty &&
        place.every((Object? key) => key is String && (asJson(documentIn(pack, '$key.json'))?.containsKey('rootRole') ?? false));
  }

  Pack remove(Iterable<String> keys) {
    final Set<String> paths = <String>{for (final String path in keys.map(pathOf)) ...<String>[path, ModSky.pathOf(path)]};
    final List<String> files = paths.map(PackHome.biomeFile).where(pack.files.containsKey).toList();
    if (files.isEmpty) return pack;
    final PackDraft draft = PackDraft(pack);
    files.forEach(draft.remove);
    for (final String user in filesNaming(pack, paths)) {
      if (files.contains(user)) continue;
      final Json? json = draft.object(user);
      if (json == null) continue;
      for (final String list in <String>[for (final BiomeRole role in BiomeRole.values) role.list, 'children']) {
        dropFrom(json, list, (Object? each) => paths.contains(each) || paths.contains(asJson(each)?['biome']));
      }
    }
    return sweep(pack, draft.finish(), files);
  }
}
