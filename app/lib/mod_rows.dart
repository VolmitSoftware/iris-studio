/// What the page of a mod lists.
library;

import 'mod_content.dart';
import 'mod_home.dart';
import 'mod_json.dart' show titleOf;
import 'mod_use.dart' show ModNeed;
import 'pack.dart';

enum ModSection {
  ores('Ores'),
  plants('Plants'),
  trees('Trees'),
  features('Other features'),
  biomes('Biomes'),
  structures('Structures'),
  blocks('Blocks'),
  items('Items');

  final String title;
  const ModSection(this.title);

  /// What the keys of the rows name. Null for blocks and items, which nothing in the land is.
  ModPart? get part => switch (this) {
    ores || plants || trees || features => ModPart.feature,
    biomes => ModPart.biome,
    structures => ModPart.structure,
    blocks || items => null,
  };

  /// Whether several rows can be chosen together.
  bool get selects => this == blocks || this == items;
}

/// One thing of a mod. A file with several namespaces has things of several [mod]s.
class ModRow {
  final ModContent mod;
  final String id, title;
  late final String _text = '$title $id'.toLowerCase();
  ModRow(this.mod, this.id) : title = modTitle(mod, id);
}

/// The English name of [id], or what the id says: "Cave Gem Ore" for `gems:cave/gem_ore`. A biome has the name that it
/// gets in the pack, which leaves the folder out.
String modTitle(ModContent mod, String id) =>
    mod.titles[id] ?? titleOf(id.substring(id.lastIndexOf(mod.land.biomes.containsKey(id) ? RegExp('[:/]') : ':') + 1));

class ModRows {
  /// Only sections with something in them.
  final Map<ModSection, List<ModRow>> sections;
  (ModSection, String, List<ModRow>)? _found;
  ModRows._(this.sections);

  factory ModRows(List<ModContent> contents) {
    final Map<ModSection, List<ModRow>> rows = <ModSection, List<ModRow>>{};
    for (final ModSection section in ModSection.values) {
      final List<ModRow> found = <ModRow>[
        for (final ModContent mod in contents)
          for (final String id in _ids(section, mod)) ModRow(mod, id),
      ]..sort((ModRow a, ModRow b) => a._text.compareTo(b._text));
      if (found.isNotEmpty) rows[section] = found;
    }
    return ModRows._(rows);
  }

  static Iterable<String> _ids(ModSection section, ModContent mod) => switch (section) {
    ModSection.biomes => mod.land.biomes.keys,
    ModSection.structures => mod.land.structures.keys,
    ModSection.blocks => mod.blocks.keys,
    ModSection.items => mod.items,
    _ => mod.land.features.values.where((ModFeature feature) => _sectionOf(feature.kind) == section).map((ModFeature feature) => feature.key),
  };

  static ModSection _sectionOf(ModFeatureKind kind) => switch (kind) {
    ModFeatureKind.ore => ModSection.ores,
    ModFeatureKind.plant => ModSection.plants,
    ModFeatureKind.tree => ModSection.trees,
    ModFeatureKind.other => ModSection.features,
  };

  /// The section called [title], or the first.
  ModSection? section(String title) =>
      sections.keys.where((ModSection section) => section.title == title).firstOrNull ?? sections.keys.firstOrNull;

  /// The rows of [section] with every word of [query].
  List<ModRow> search(ModSection section, String query) {
    final List<ModRow> all = sections[section] ?? const <ModRow>[];
    final String wanted = query.trim().toLowerCase();
    if (wanted.isEmpty) return all;
    if (_found case (final ModSection last, final String text, final List<ModRow> rows) when last == section && text == wanted) return rows;
    final List<String> parts = wanted.split(RegExp(r'\s+'));
    final List<ModRow> rows = all.where((ModRow row) => parts.every(row._text.contains)).toList();
    _found = (section, wanted, rows);
    return rows;
  }
}

/// The block that a feature is known by: one of the mod before one of the game, the leaves of a tree, and dirt last.
String? faceOf(ModSection section, List<String> blocks) {
  String? face;
  int best = 0;
  for (final String block in blocks) {
    final int worth = 1 +
        (block.startsWith('minecraft:') ? 0 : 4) +
        (section == ModSection.trees && block.contains('_leaves') ? 2 : 0) +
        (block == 'minecraft:dirt' ? 0 : 1);
    if (worth <= best) continue;
    best = worth;
    face = block;
  }
  return face;
}

/// The biomes of [pack] for something with a [need]: those that are where it can be, or all when there are none.
List<String> biomesFor(Pack pack, ModNeed? need) {
  final Map<String, Set<BiomeRole>> roles = PackHome(pack).roles;
  final List<String> fitting = <String>[
    for (final MapEntry<String, Set<BiomeRole>> biome in roles.entries)
      if (need == null || biome.value.any(need.roles.contains)) biome.key,
  ];
  return fitting.isEmpty ? roles.keys.toList() : fitting;
}

/// How much each of [count] blocks takes of what is left of a block, one after the other, so that all of them together
/// have [share] of it and as much as each other.
List<double> evenShares(int count, double share) => <double>[
  for (int i = 0; i < count; i++) (share / count) / (1 - i * share / count),
];
