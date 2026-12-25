/// Block states as older versions of Minecraft saved them. The game renews them when it reads a file, but in the palette
/// of an object Iris only finds the names of today.
library;

/// The changes in the game's own upgrade since 1.13, without names that no release had.
const Map<String, String> _renamed = <String, String>{
  'minecraft:sign': 'minecraft:oak_sign',
  'minecraft:wall_sign': 'minecraft:oak_wall_sign',
  'minecraft:grass_path': 'minecraft:dirt_path',
  'minecraft:grass': 'minecraft:short_grass',
  'minecraft:chain': 'minecraft:iron_chain',
};

/// The versions of the data from which a stone slab is not the smooth one, and from which redstone wire connects as today.
const int _roughSlabs = 1802, _wires = 2531;
const List<String> _sides = <String>['east', 'north', 'south', 'west'];

/// [state] from a file with the data [version] as the current game writes it. Without a version, only what the game does
/// not have any more changes.
String currentBlock(String state, [int? version]) {
  if (!state.startsWith('minecraft:')) return state;
  final int open = state.indexOf('[');
  final String block = open < 0 ? state : state.substring(0, open), rest = open < 0 ? '' : state.substring(open);
  if (_renamed[block] case final String name) return '$name$rest';
  if (block == 'minecraft:stone_slab') return version != null && version < _roughSlabs ? 'minecraft:smooth_stone_slab$rest' : state;
  if (open < 0) return state;
  final Map<String, String> values = <String, String>{
    for (final String pair in state.substring(open + 1, state.length - 1).split(',')) pair.split('=').first: pair.split('=').last,
  };
  switch (block) {
    case 'minecraft:cauldron':
      return values['level'] == null || values['level'] == '0' ? block : 'minecraft:water_cauldron$rest';
    case 'minecraft:creaking_heart' when values.containsKey('active'):
      values['creaking_heart_state'] = values.remove('active') == 'true' ? 'awake' : 'uprooted';
    case 'minecraft:redstone_wire' when version != null && version < _wires:
      bool leads(String side) => (values[side] ?? 'none') != 'none';
      final bool across = leads('east') || leads('west'), along = leads('north') || leads('south');
      for (final (String side, bool other) in <(String, bool)>[('east', along), ('west', along), ('north', across), ('south', across)]) {
        if (!leads(side)) values[side] = other ? 'none' : 'side';
      }
    case final String wall when wall.endsWith('_wall'):
      for (final String side in _sides) {
        if (values[side] case 'true' || 'false') values[side] = values[side] == 'true' ? 'low' : 'none';
      }
    default:
      return state;
  }
  return '$block[${<String>[for (final MapEntry<String, String> each in values.entries) '${each.key}=${each.value}'].join(',')}]';
}
