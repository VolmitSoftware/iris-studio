import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/land_files.dart';
import 'package:iris_studio/mod_content.dart';

Json blockRule(String block) => <String, dynamic>{'type': 'minecraft:block', 'result_state': block};
Json oldBlock(String block) => <String, dynamic>{
  'type': 'minecraft:block',
  'result_state': <String, dynamic>{'Name': block},
};
Json sequence(List<Object> rules) => <String, dynamic>{'type': 'minecraft:sequence', 'sequence': rules};
Json when(Object test, Object then) => <String, dynamic>{'type': 'minecraft:condition', 'if_true': test, 'then_run': then};
Json isBiome(Object biomes) => <String, dynamic>{'type': 'minecraft:biome', 'biome_is': biomes};
Json noiseRange(String noise, double least, double most, {bool solid = false}) => <String, dynamic>{
  'type': 'minecraft:noise_threshold', 'noise': noise, 'min_threshold': least, 'max_threshold': most, if (solid) 'is_3d': true, //
};
Json depth(int offset, {bool surface = false, int second = 0, bool ceiling = false}) => <String, dynamic>{
  'type': 'minecraft:stone_depth',
  'offset': offset,
  'add_surface_depth': surface,
  'secondary_depth_range': second,
  'surface_type': ceiling ? 'ceiling' : 'floor',
};
Json water(int offset, {int depths = 0, bool stone = false}) => <String, dynamic>{
  'type': 'minecraft:water', 'offset': offset, 'surface_depth_multiplier': depths, 'add_stone_depth': stone, //
};
Json above(int y, {int depths = 0, bool stone = false}) => <String, dynamic>{
  'type': 'minecraft:y_above',
  'anchor': <String, dynamic>{'absolute': y},
  'surface_depth_multiplier': depths,
  'add_stone_depth': stone,
};
Json not(Object test) => <String, dynamic>{'type': 'minecraft:not', 'invert': test};
const Json steep = <String, dynamic>{'type': 'minecraft:steep'};
const Json upper = <String, dynamic>{'type': 'minecraft:above_preliminary_surface'};
const Json bandlands = <String, dynamic>{'type': 'minecraft:bandlands'};
const double endless = 1.7976931348623157e+308;

const Json surfaceNoise = <String, dynamic>{'firstOctave': -6, 'amplitudes': <double>[1, 1, 1]};

/// The land of a datapack whose overworld names the biomes `a:hills` and `a:shore`.
Map<String, Object> groundPack(Object rules, {bool older = false, Object? source, int sea = 63}) => <String, Object>{
  'data/minecraft/dimension/overworld.json': <String, dynamic>{
    'type': 'minecraft:overworld',
    'generator': <String, dynamic>{
      'type': 'minecraft:noise',
      'settings': 'minecraft:overworld',
      'biome_source': source ?? <String, dynamic>{'type': 'minecraft:fixed', 'biome': 'a:hills'},
    },
  },
  'data/minecraft/worldgen/noise_settings/overworld.json': <String, dynamic>{
    'sea_level': sea,
    'default_block': older ? <String, dynamic>{'Name': 'minecraft:stone'} : 'minecraft:stone',
    'noise': <String, dynamic>{'min_y': -64, 'height': 384},
    older ? 'surface_rule' : 'material_rule': rules,
  },
  'data/minecraft/worldgen/noise/surface.json': surfaceNoise,
  'data/minecraft/worldgen/noise/surface_secondary.json': surfaceNoise,
  'data/a/worldgen/noise/patch.json': <String, dynamic>{'firstOctave': -5, 'amplitudes': <double>[1]},
  'data/a/worldgen/noise/other.json': <String, dynamic>{'firstOctave': -4, 'amplitudes': <double>[1]},
};

Map<String, Uint8List> bytesOf(Map<String, Object> files) => <String, Uint8List>{
  for (final MapEntry<String, Object> file in files.entries) file.key: utf8.encode(jsonEncode(file.value)),
};
LandFiles landFiles(Map<String, Object> files) => LandFiles(<Map<String, Uint8List>>[bytesOf(files)]);

ModBiome groundBiome(String key, {double temperature = .8, double downfall = .4, Set<String> tags = const <String>{}, List<List<String>> features = const <List<String>>[]}) =>
    ModBiome(
      key: key,
      temperature: temperature,
      downfall: downfall,
      precipitation: true,
      tags: tags,
      features: features,
      definition: const <String, dynamic>{},
    );
