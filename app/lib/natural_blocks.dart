final RegExp _made = RegExp(
      r'^(polished|chiseled|cut|cracked|gilded|smooth_(stone|sandstone|red_sandstone|quartz)|redstone|lodestone|grindstone)|brick|tiles|stonecutter',
    ),
    _grown = RegExp(
      r'_(log|wood|stem|hyphae|leaves|sapling|mushroom|mushroom_block|fungus|roots|tulip|orchid|bush|blossom|sprouts|nylium|coral|coral_block|coral_fan|coral_wall_fan|pickle|nest|wart_block)$'
      r'|^(short_|tall_|dead_|large_|hanging_)?(grass|fern|bush|roots)$|vines?|moss|lichen|kelp|seagrass|dripleaf|cactus|sugar_cane|azalea|petals|litter|flower|propagule|shroomlight|dandelion|poppy|allium|bluet|daisy|lily|rose|lilac|peony|spore'
      r'|^(bamboo|melon|pumpkin|cobweb|bone_block|honey_block|honeycomb_block|cocoa|sponge|wet_sponge|sculk.*)$',
    ),
    _found = RegExp(
      r'(stone|deepslate|tuff|andesite|diorite|granite|basalt|obsidian|sandstone|sand|dirt|ice|_ore)$'
      r'|^(gravel|clay|mud|podzol|mycelium|grass_block|netherrack|calcite|dripstone_block|pointed_dripstone|magma_block|soul_soil|snow|snow_block|powder_snow|prismarine|terracotta|water|lava|raw_.*_block)$|amethyst',
    ),
    _shape = RegExp(r'_(slab|stairs|wall)$'),
    _neither = RegExp(r'(^|_)(air|void|jigsaw|structure_block|barrier|light)$|_fence$');

bool _natural(String block) {
  final String name = block.replaceFirst(_shape, '');
  return !_made.hasMatch(name) && (_grown.hasMatch(name) || _found.hasMatch(name));
}

/// Whether a thing of these [blocks] grew or lay there, like a bush or a boulder. A few
/// others among many do not count, such as the slab that rounds a rock.
bool isNatural(Iterable<String> blocks) {
  final Set<String> names = <String>{
    for (final String block in blocks) block.split('[').first.replaceFirst('minecraft:', ''),
  }..removeWhere(_neither.hasMatch);
  final int natural = names.where(_natural).length;
  return natural > 0 && (names.length - natural) * 4 <= natural;
}
