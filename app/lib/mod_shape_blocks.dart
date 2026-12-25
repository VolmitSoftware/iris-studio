/// Block states as text, and what a shape has to know about a block to stand on it or to replace it.
library;

import 'atlas.dart' show Json;
import 'iris_data.dart' show PartlyWhole;
import 'iris_options.dart';
import 'mod_blocks.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_values.dart';

const String air = 'minecraft:air';

/// The only air in an object that Iris places. The other two leave a block as it is.
const String carved = 'minecraft:void_air';

String idOf(String state) => state.split('[').first;

/// [id] with [values] in the order of their names.
String stateOf(String id, Map<String, String> values) => values.isEmpty
    ? id
    : '$id[${(values.keys.toList()..sort()).map((String key) => '$key=${values[key]}').join(',')}]';

/// The text of a block state in any of the forms of Minecraft.
String stateText(Object? state) {
  final Json block = irisBlock(state);
  return stateOf(block['block'] as String, (block['data'] as Map<String, String>?) ?? const <String, String>{});
}

Map<String, String> valuesOf(String state) => state.endsWith(']') ? blockValues(irisBlockJson(state)) : const <String, String>{};

/// [state] in the form of a file.
Json irisBlockJson(String state) {
  final Json block = irisBlock(state);
  return <String, dynamic>{'id': block['block'], 'properties': <String, dynamic>{...?(block['data'] as Map<String, String>?)}};
}

String withValue(String state, String key, String value) => stateOf(idOf(state), <String, String>{...valuesOf(state), key: value});

String _name(String state) => idOf(state).split(':').last;

bool isAir(String state) => const <String>{'air', 'cave_air', 'void_air'}.contains(_name(state));

/// `water`, `lava` or null.
String? fluidOf(String state) => switch (_name(state)) {
  'water' || 'bubble_column' || 'kelp' || 'kelp_plant' || 'seagrass' || 'tall_seagrass' => 'water',
  'lava' => 'lava',
  _ => state.contains('waterlogged=true') ? 'water' : null,
};

bool isFluid(String state) => const <String>{'water', 'lava', 'bubble_column'}.contains(_name(state));

/// Iris only knows the blocks of Minecraft, so those of mods go by their name.
final RegExp _plant = RegExp(
      r'(^|_)(sapling|propagule|flower|flowers|tulip|orchid|allium|bluet|daisy|dandelion|poppy|cornflower|rose|lilac|peony|sunflower|violet|lavender|'
      r'bush|fern|sprouts?|roots|fungus|mushroom|toadstool|vines?|lichen|vein|kelp|seagrass|pickle|petals|litter|clover|wheat|crops?|cane|blossom|grass|cattail|reeds?|lily|lilypad|coral|coral_fan|thorns|brambles?|barley)$',
    ),
    _thin = RegExp(
      r'(^|_)(torch|lantern|chain|bars|rail|carpet|button|pressure_plate|lever|sign|banner|candle|ladder|fence|gate|wall|pane|door|trapdoor|rod|bud|cluster|head|skull|pot|cobweb|web|webbing|'
      r'fire|campfire|dripstone|icicle|spike|stalactite|stalagmite|eggs?|chest|cactus|stairs|slab|vertical_slab|snow|portal|pile|bone|pebbles?|rock_pile|shard|crystal)$',
    ),
    _passable = RegExp(r'(^|_)(torch|rail|button|lever|carpet|fire|web|cobweb|webbing|portal|pebbles?)$'),
    _rubble = RegExp(
      r'^(short_grass|grass|tall_grass|fern|large_fern|dead_bush|vine|fire|soul_fire|seagrass|tall_seagrass|hanging_roots|glow_lichen|structure_void|light|'
      r'crimson_roots|warped_roots|nether_sprouts|leaf_litter|short_dry_grass|tall_dry_grass|bush|resin_clump|red_shrub|snow)$',
    ),
    _flatBelow = RegExp(
      r'^((?!pale_).*carpet|snow|farmland|dirt_path|(calibrated_)?sculk_sensor|sculk_shrieker|(soul_)?campfire|repeater|comparator|daylight_detector|enchanting_table|end_portal_frame|'
      r'lectern|stonecutter|composter)$',
    ),
    _turnsUp = RegExp(r'(^|_)(bud|cluster|end_rod|lightning_rod|dispenser|dropper|observer|piston|barrel|shulker_box|command_block)$');

final Set<String> _whole = wholeBlocks.toSet(), _axis = axisBlocks.toSet(), _double = doubleBlocks.toSet();
final Map<String, PartlyWhole> _partly = <String, PartlyWhole>{
  for (final PartlyWhole each in partlyWhole)
    for (final String id in each.blocks) id: each,
};

bool _own(String state) => namespaceOf(idOf(state)) == 'minecraft';

bool isPlant(String state) => _own(state) ? looseBlocks.contains(idOf(state)) && _plant.hasMatch(_name(state)) : _plant.hasMatch(_name(state));

/// Whether a block can be put here without breaking anything.
bool isReplaceable(String state) =>
    isAir(state) || isFluid(state) || _own(state) && _rubble.hasMatch(_name(state));

/// Whether it stops a creature, also when it does not fill its cube.
bool isSolid(String state) {
  final String name = _name(state);
  if (isAir(state) || isFluid(state) || name == 'snow') return false;
  if (!_own(state)) return !isPlant(state) && !_passable.hasMatch(name);
  // Sand and the like is loose since it falls, not since it lets one through.
  return isFull(state) || !looseBlocks.contains(idOf(state)) || name.endsWith('_sign') || name == 'cobweb' || name == 'bamboo_sapling';
}

bool isLeaves(String state) => _name(state).endsWith('leaves');

/// Whether it fills its whole cube.
bool isFull(String state) {
  if (_own(state)) return _whole.contains(idOf(state)) || isLeaves(state) || valuesOf(state)['type'] == 'double' || state.contains('layers=8');
  return !isPlant(state) && (_name(state).endsWith('_block') || !_thin.hasMatch(_name(state)) || valuesOf(state)['type'] == 'double');
}

/// Whether something can stand on or hang from the [face] of it.
bool isSturdy(String state, String face) {
  if (isLeaves(state)) return false;
  if (isFull(state) || face == 'down' && _own(state) && _flatBelow.hasMatch(_name(state))) return true;
  return _partly[idOf(state)]?.of(valuesOf(state)).contains(face) ?? false;
}

/// The tags and block states of a jar, also of tags that only its own files name.
class ShapeBlocks {
  final ModLand land;
  final ModJar? jar;
  final Map<String, bool Function(String id)?> _tags = <String, bool Function(String id)?>{};
  final Set<String> unknown = <String>{};
  ShapeBlocks(this.land, this.jar);

  Map<String, List<String>> _values(String id) {
    final String space = namespaceOf(id);
    for (final ModContent mod in jar?.mods ?? const <ModContent>[]) {
      if (mod.id == space) return mod.blocks[id] ?? const <String, List<String>>{};
    }
    return const <String, List<String>>{};
  }

  bool has(String state, String property) {
    if (state.contains('$property=')) return true;
    final String name = _name(state), id = idOf(state);
    final Map<String, List<String>> own = _values(id);
    if (own.isNotEmpty) return own.containsKey(property);
    return switch (property) {
      'axis' => _axis.contains(id),
      'facing' => _turnsUp.hasMatch(name) || name.endsWith('_stairs') || (wallBlocks[id] != null && wallTurns[wallBlocks[id]!].sides['north']!.containsKey('facing')),
      'waterlogged' => RegExp(r'(_slab|_stairs|_wall|_fence|_bud|_cluster|_leaves|pointed_dripstone|_spike|icicle|_trapdoor|_chain|lantern|_bars|_pane|ladder)$').hasMatch(name),
      _ => false,
    };
  }

  /// Whether it is two blocks high.
  bool isDouble(String state) =>
      _double.contains(idOf(state)) || (_values(idOf(state))['half']?.contains('upper') ?? false) && !_name(state).endsWith('door');

  /// Whether it can face up or down as well.
  bool turnsUp(String state) => _turnsUp.hasMatch(_name(state)) || (_values(idOf(state))['facing']?.contains('up') ?? false);

  /// The members of [tag], given without the #. Null when nobody describes it.
  bool Function(String id)? tag(String tag) => _tags.putIfAbsent(tag, () => _resolve(tag, 0) ?? _known(tag));

  bool Function(String id)? _resolve(String tag, int depth) {
    if (land.blockTags[tag] case final List<String> blocks) return blocks.toSet().contains;
    if (depth > 8) return null;
    final String space = namespaceOf(tag), path = tag.split(':').last;
    final Json? file = modJson(jar?.data['data/$space/tags/block/$path.json'] ?? jar?.data['data/$space/tags/blocks/$path.json']);
    if (file == null) return null;
    final Set<String> blocks = <String>{};
    final List<bool Function(String id)> more = <bool Function(String id)>[if (file['replace'] != true) ?_known(tag)];
    for (final Object? value in asList(file['values'])) {
      final Object? name = value is Json ? value['id'] : value;
      if (name is! String) continue;
      if (!name.startsWith('#')) {
        blocks.add(fullId(name));
      } else {
        final String other = fullId(name.substring(1));
        if (_resolve(other, depth + 1) ?? _known(other) case final bool Function(String id) test) more.add(test);
      }
    }
    return (String id) => blocks.contains(id) || more.any((bool Function(String id) test) => test(id));
  }

  /// Tags of Minecraft that the code of a feature names, not its file.
  static bool Function(String id)? _known(String tag) {
    final RegExp? names = switch (tag) {
      'minecraft:features_cannot_replace' => _keep,
      'minecraft:lava_pool_stone_cannot_replace' => RegExp('${_keep.pattern}|_(leaves|log|wood|stem|hyphae)\$'),
      'minecraft:dirt' || 'minecraft:substrate_overworld' => _dirt,
      'minecraft:base_stone_overworld' || 'minecraft:dripstone_replaceable_blocks' => _stone,
      'minecraft:stone_ore_replaceables' => RegExp(r'^(stone|granite|diorite|andesite)$'),
      'minecraft:deepslate_ore_replaceables' => RegExp(r'^(deepslate|tuff)$'),
      'minecraft:ice_spike_replaceable' => RegExp('${_dirt.pattern}|^(snow_block|ice)\$'),
      'minecraft:cannot_place_basalt_pillar_on' => RegExp(r'^(lava|bedrock|magma_block|soul_sand|nether_bricks|nether_brick_fence|nether_brick_stairs|nether_wart|chest|spawner)$'),
      'minecraft:base_stone_nether' => RegExp(r'^(netherrack|basalt|blackstone)$'),
      'minecraft:forest_rock_can_place_on' => RegExp('${_dirt.pattern}|${_stone.pattern}'),
      'minecraft:geode_invalid_blocks' => RegExp(r'^(bedrock|water|lava|ice|packed_ice|blue_ice)$'),
      'minecraft:sand' => RegExp(r'^(red_|suspicious_)?sand$'),
      'minecraft:ice' => RegExp(r'^(packed_|blue_|frosted_)?ice$'),
      'minecraft:leaves' => RegExp(r'_leaves$'),
      'minecraft:logs' => RegExp(r'_(log|wood|stem|hyphae)$'),
      'minecraft:snow' => RegExp(r'^(snow|snow_block|powder_snow)$'),
      'minecraft:air' => RegExp(r'^(cave_|void_)?air$'),
      'minecraft:sculk_replaceable' => _grown,
      'minecraft:sculk_replaceable_world_gen' => RegExp('${_grown.pattern}|deepslate(_bricks|_tiles)?\$'),
      'minecraft:replaceable' => _rubble,
      _ => null,
    };
    return names == null ? null : (String id) => namespaceOf(id) == 'minecraft' && names.hasMatch(id.split(':').last);
  }

  static final RegExp _grown = RegExp(
    '${_dirt.pattern}|${_stone.pattern}|^((red_)?sand|(red_)?sandstone|gravel|soul_sand|soul_soil|calcite|smooth_basalt|clay|dripstone_block|end_stone|'
    r'netherrack|basalt|blackstone|sulfur|cinnabar)$|_nylium$|terracotta$',
  );
  static final RegExp _keep = RegExp(r'^(bedrock|spawner|chest|end_portal_frame|reinforced_deepslate|trial_spawner|vault)$');
  static final RegExp _dirt = RegExp(r'^(dirt|grass_block|podzol|coarse_dirt|mycelium|rooted_dirt|moss_block|pale_moss_block|mud|muddy_mangrove_roots)$');
  static final RegExp _stone = RegExp(r'^(stone|granite|diorite|andesite|tuff|deepslate)$');

  /// Whether [state] is one of [set], which is a block, a tag or a list of blocks.
  bool among(Object? set, String state) {
    final String id = idOf(state);
    for (final Object? each in asList(set)) {
      if (each is! String) {
        if (blockId(each) == id) return true;
      } else if (!each.startsWith('#')) {
        if (fullId(each) == id) return true;
      } else {
        final String name = fullId(each.substring(1));
        final bool Function(String id)? test = tag(name);
        if (test == null) unknown.add(name);
        if (test != null && test(id)) return true;
      }
    }
    return false;
  }

  /// The blocks of [set], in the order of its tags.
  List<String> members(Object? set) => <String>[
    for (final Object? each in asList(set))
      if (each is String && each.startsWith('#'))
        ...?_listed(fullId(each.substring(1)), 0)
      else if (blockId(each) case final String id)
        id,
  ];

  List<String>? _listed(String tag, int depth) {
    if (land.blockTags[tag] case final List<String> blocks) return blocks;
    final String space = namespaceOf(tag), path = tag.split(':').last;
    final Json? file = modJson(jar?.data['data/$space/tags/block/$path.json'] ?? jar?.data['data/$space/tags/blocks/$path.json']);
    if (file == null || depth > 8) return null;
    return <String>[
      for (final Object? value in asList(file['values']))
        if ((value is Json ? value['id'] : value) case final String name)
          if (name.startsWith('#')) ...?_listed(fullId(name.substring(1)), depth + 1) else fullId(name),
    ];
  }
}
