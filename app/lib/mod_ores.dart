/// Ores of Minecraft and mods as deposits.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_values.dart';

const int _maxSize = 8192;

/// The members of tags of Minecraft while its land is not loaded.
const Map<String, List<String>> _stones = <String, List<String>>{
  'minecraft:stone_ore_replaceables': <String>['minecraft:stone', 'minecraft:granite', 'minecraft:diorite', 'minecraft:andesite'],
  'minecraft:deepslate_ore_replaceables': <String>['minecraft:deepslate'],
  'minecraft:height_specific_ore_replaceables': <String>['minecraft:tuff'],
  'minecraft:base_stone_overworld': <String>[
    'minecraft:stone', 'minecraft:granite', 'minecraft:diorite', 'minecraft:andesite', 'minecraft:tuff', 'minecraft:deepslate',
  ],
  'minecraft:base_stone_nether': <String>['minecraft:netherrack', 'minecraft:basalt', 'minecraft:blackstone'],
};

/// Features that replace blocks of the ground.
const Set<String> oreTypes = <String>{'ore', 'scattered_ore', 'replace_single_block'};

/// One of the [oreTypes]: one deposit for each block that it leaves.
ModBuild modOre(ModFeature feature, ModPlacement place, HeightLimits limits, Map<String, List<String>> tags) {
  final String type = typeOf(<String, dynamic>{'type': feature.type});
  final int size = type == 'replace_single_block' ? 1 : wholeOf(feature.config['size']);
  if (size <= 0) throw const Refusal('Its size is 0');
  final double discard = numberOf(feature.config['discard_chance_on_air_exposure'], 0).clamp(0, 1);
  final Json where = place.deposit(limits);
  // What becomes of each block, and how often. The first rule that accepts a block decides about it.
  final Map<String, Map<String, double>> fates = <String, Map<String, double>>{};
  Json? rest;
  for (final Object? each in asList(feature.config['targets'] ?? feature.config['replacements'])) {
    final Json target = asJson(each) ?? const <String, dynamic>{};
    final Json block = irisBlock(target['state']);
    final Set<String>? hosts = hostsOf(target['target'], tags);
    if (hosts == null) {
      if (fates.isNotEmpty) throw const Refusal('It replaces any block after some blocks of its own');
      rest = block;
      break;
    }
    final double chance = numberOf(asJson(target['target'])?['probability'], 1).clamp(0, 1).toDouble();
    for (final String host in hosts) {
      final Map<String, double> fate = fates[host] ??= <String, double>{};
      final double left = 1 - fate.values.fold<double>(0, (double sum, double part) => sum + part);
      if (left > 1e-6 && chance > 0) fate[jsonEncode(block)] = (fate[jsonEncode(block)] ?? 0) + left * chance;
    }
  }
  final Map<String, (Set<String>, List<Json>)> groups = <String, (Set<String>, List<Json>)>{};
  fates.forEach((String host, Map<String, double> fate) {
    final double left = 1 - fate.values.fold<double>(0, (double sum, double part) => sum + part);
    final List<Json> palette = _picks(<String, double>{...fate, if (left > 1e-6) jsonEncode(<String, dynamic>{'block': host}): left});
    (groups[jsonEncode(palette)] ??= (<String>{}, palette)).$1.add(host);
  });
  Json deposit(List<Json> palette, Set<String>? hosts) => <String, dynamic>{
    ...where,
    'minSize': math.min(size, _maxSize),
    'maxSize': math.min(size, _maxSize),
    if (type != 'replace_single_block') 'shape': type == 'scattered_ore' ? 'VANILLA_SCATTERED' : 'VANILLA_ELLIPSOID',
    if (discard > 0) 'discardChanceOnAirExposure': rounded(discard),
    if (hosts != null) 'replaceableBlocks': hosts.toList()..sort(),
    'palette': palette,
  };
  final List<Json> deposits = <Json>[
    if (rest != null) deposit(<Json>[rest], null),
    for (final (Set<String> hosts, List<Json> palette) in groups.values) deposit(palette, hosts),
  ];
  if (deposits.isEmpty) throw const Refusal('It replaces no block');
  return ModBuild(list: 'deposits', entries: deposits, notes: <String>[
    ...place.notes,
    // The game changes the ground first, Iris grows the trees first.
    if (fates.containsKey('minecraft:grass_block')) 'Trees can stand on it',
  ]);
}

/// A deposit picks every entry equally often, so a block with more [chances] comes more often.
List<Json> _picks(Map<String, double> chances) {
  const int most = 20;
  if (chances.length == 1) return <Json>[jsonDecode(chances.keys.single) as Json];
  int count = 2;
  while (count < most && chances.values.any((double each) => (each * count - (each * count).round()).abs() > 0.01 * count || each * count < 0.5)) {
    count++;
  }
  return <Json>[
    for (final MapEntry<String, double> each in chances.entries)
      for (int i = 0; i < math.max(1, (each.value * count).round()); i++) jsonDecode(each.key) as Json,
  ];
}

/// The blocks that a rule accepts, or null for any.
Set<String>? hostsOf(Object? rule, Map<String, List<String>> tags) {
  final Json test = asJson(rule) ?? const <String, dynamic>{};
  final List<Object?> parts = asList(test['rules'] ?? test['predicates']);
  switch (typeOf(test, 'predicate_type')) {
    case 'always_true':
      return null;
    case 'tag_match':
      final String tag = fullId('${test['tag']}');
      return (tags[tag] ?? _stones[tag] ?? (throw Refusal('Nobody told which blocks #$tag has'))).toSet();
    case 'block_match' || 'random_block_match':
      return <String>{fullId('${test['block']}')};
    case 'blockstate_match' || 'random_blockstate_match':
      return <String>{'${irisBlock(test['block_state'])['block']}'};
    case 'any_of':
      final Set<String> all = <String>{};
      for (final Object? part in parts) {
        final Set<String>? hosts = hostsOf(part, tags);
        if (hosts == null) return null;
        all.addAll(hosts);
      }
      return all;
    case 'all_of':
      Set<String>? both;
      bool known = false;
      final Set<String> never = <String>{};
      for (final Object? part in parts) {
        final String type = typeOf(part, 'predicate_type');
        // The heights of the deposit say that already.
        if (type == 'height_match') continue;
        if (type == 'not') {
          never.addAll(hostsOf(asJson(part)?['rule'], tags) ?? (throw const Refusal('It replaces no block')));
          continue;
        }
        final Set<String>? hosts = hostsOf(part, tags);
        known = true;
        both = hosts == null ? both : both?.intersection(hosts) ?? hosts;
      }
      if (!known) throw const Refusal('It does not say which blocks it replaces');
      if (both == null && never.isNotEmpty) throw const Refusal('It replaces everything but some blocks');
      return both?.difference(never);
    case final String type:
      throw Refusal(type.isEmpty ? 'It does not say which blocks it replaces' : 'Unknown rule for the blocks it replaces: $type');
  }
}
