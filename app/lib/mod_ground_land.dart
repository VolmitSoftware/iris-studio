/// The dimensions of a datapack: their rules for the ground, their heights and their biomes.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_captured.dart';
import 'mod_ground_noise.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_values.dart';
import 'vanilla_land.dart';

/// A dimension with all that decides about its ground.
class GroundLand {
  static const Json _stone = <String, dynamic>{'block': 'minecraft:stone'};
  final String key;
  final LandFiles files;

  /// Rules in the order in which Minecraft asks them.
  final List<Object?> rules;
  final HeightLimits limits;

  /// The block where no rule is met.
  final Json rock;

  /// Where its biomes come from.
  final Json source;

  /// Whether the rules are all there are. Mods add more of them in their code.
  final bool complete;

  /// Who keeps a part of it in code that a server could not hand over.
  final List<String> gaps;
  final Map<String, GameNoise?> _noises = <String, GameNoise?>{};
  GroundLand._(this.key, this.files, this.rules, this.limits, this.rock, this.source, this.complete, this.gaps);

  /// [settings] are noise settings, from a file or from a server, which knows the [complete] rules.
  factory GroundLand(
    String key,
    LandFiles files,
    Json settings, {
    Json source = const <String, dynamic>{},
    bool complete = false,
    List<String> gaps = const <String>[],
  }) {
    final Object? rock = settings['default_block'];
    return GroundLand._(
      key,
      files,
      <Object?>[if (!complete) ..._added(files, key), settings['material_rule'] ?? settings['surface_rule']],
      limitsOf(settings),
      rock == null ? _stone : irisBlock(rock),
      source,
      complete,
      gaps,
    );
  }

  /// Whether the source of the dimension places [biome].
  bool names(String biome) => _names(files, source, biome);

  GameNoise? noise(String key) => _noises.putIfAbsent(key, () => GameNoise.read(files.entry('noise', key)));

  /// Rules that Lithostitched puts before those of a dimension.
  static List<Object?> _added(LandFiles files, String key) => <Object?>[
    for (final String each in files.keys('lithostitched/worldgen_modifier'))
      if (files.entry('lithostitched/worldgen_modifier', each) case final Json modifier
          when modifier['type'] == 'lithostitched:add_surface_rule' && asList(modifier['levels']).contains(key))
        modifier['surface_rule'],
  ];
}

/// The heights and the sea of noise settings.
HeightLimits limitsOf(Json settings) {
  final Json noise = asJson(settings['noise']) ?? const <String, dynamic>{};
  return HeightLimits(wholeOf(noise['min_y'], 0), math.max(1, wholeOf(noise['height'], 256)), wholeOf(settings['sea_level'], 63));
}

/// The noise settings of a dimension, which it names or holds itself.
Json? settingsOf(LandFiles files, String dimension, Json generator) => switch (generator['settings'] ?? dimension) {
  final String key => files.entry('noise_settings', fullId(key)),
  final Object? settings => asJson(settings),
};

/// The biomes that a server has besides those in the list of a dimension.
Json? placementOf(LandFiles files, String dimension) {
  final List<String> key = dimension.split(':');
  return files.entry('iris', '${key.first}:biome_placement/${key.last}');
}

/// The dimensions in [files] by their keys. Those of Minecraft come from its normal world.
Map<String, Json> dimensionsOf(LandFiles files) => <String, Json>{
  ...?(asJson(files.entry('world_preset', 'minecraft:normal')?['dimensions'])?.map(
    (String key, Object? value) => MapEntry<String, Json>(fullId(key), asJson(value) ?? const <String, dynamic>{}),
  )),
  for (final String key in files.keys('dimension')) key: files.entry('dimension', key) ?? const <String, dynamic>{},
};

const Map<String, String> _tagged = <String, String>{
  'minecraft:is_nether': 'minecraft:the_nether',
  'minecraft:is_end': 'minecraft:the_end',
};

/// The dimension in which [biome] lies. Mods that place their biomes by code say it with a tag, and a [server] knows it.
GroundLand? landOf(LandFiles files, String biome, {CapturedLand? server}) {
  final Map<String, Json> dimensions = dimensionsOf(files);
  Json generatorOf(String key) => asJson(dimensions[key]?['generator']) ?? const <String, dynamic>{};
  Json sourceOf(String key) => <String, dynamic>{
    'source': generatorOf(key)['biome_source'],
    'more': placementOf(files, key),
  };
  String? found = server?.dimensionOf(biome) ?? dimensions.keys.where((String key) => _names(files, sourceOf(key), biome)).firstOrNull;
  for (final MapEntry<String, String>(key: String tag, value: String key) in _tagged.entries) {
    if (files.members('biome', tag)?.contains(biome) ?? false) found ??= key;
  }
  found ??= 'minecraft:overworld';
  final Json? settings = settingsOf(files, found, generatorOf(found));
  if (settings == null) return null;
  return GroundLand(
    found,
    files,
    settings,
    source: sourceOf(found),
    complete: server?.holds(found) ?? false,
    gaps: server?.gapsOf(found) ?? const <String>[],
  );
}

/// The dimension in which [biome] lies, as a [server] with the mod has it, else out of the files of its jar.
GroundLand? groundLandOf(ModJar jar, VanillaLand? vanilla, String biome, {CapturedLand? server}) => server != null && server.runs(jar.data)
    ? landOf(server.over(jar.data, vanilla), biome, server: server)
    : landOf(LandFiles(<Map<String, Uint8List>>[?vanilla?.files, jar.data]), biome);

bool _names(LandFiles files, Object? value, String biome) => switch (value) {
  final String text => text.startsWith('#') ? files.holders('biome', text).contains(biome) : fullId(text) == biome,
  final List<Object?> list => list.any((Object? each) => _names(files, each, biome)),
  final Json json => json.values.any((Object? each) => _names(files, each, biome)),
  _ => false,
};
