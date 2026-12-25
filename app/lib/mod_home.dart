/// The regions and biomes of a pack, as far as the land of a mod has to find its place in them.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisBlockData, IrisRegion;
import 'mod_draft.dart';
import 'mod_facts.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'pack.dart';

enum BiomeRole {
  land('landBiomes'),
  sea('seaBiomes'),
  shore('shoreBiomes'),
  cave('caveBiomes');

  /// The list of a region.
  final String list;
  const BiomeRole(this.list);
}

/// The keys that a list names, as texts or as `{name: key}`.
List<String> referencesIn(Object? list, String name) => <String>[
  for (final Object? each in asList(list))
    if (each is String) each else if (asJson(each)?[name] case final String key) key,
];

class HomeBiome {
  static final Expando<HomeBiome> _known = Expando<HomeBiome>();

  /// The biome of Minecraft or a mod that it stands for, and the one that a client without the mod sees.
  final String derivative, vanilla;
  final List<String> children;

  /// The biomes on its floating islands, and in the caves of these.
  final List<String> islands, hollows;

  /// How much of its highest layer plants can grow on.
  final double planted;
  const HomeBiome._(this.derivative, this.vanilla, this.children, this.islands, this.hollows, this.planted);

  static HomeBiome? of(Pack pack, String file) {
    final Uint8List? bytes = pack.files[file];
    if (bytes == null) return null;
    return _known[bytes] ??= _read(pack, documentIn(pack, file));
  }

  static HomeBiome _read(Pack pack, Object? document) {
    final Json biome = asJson(document) ?? const <String, dynamic>{};
    String id(String field) => switch (biome[field]) {
      final String key when key.trim().isNotEmpty => fullId(key.trim().toLowerCase()),
      _ => '',
    };
    final Object? top = asList(biome['layers']).firstOrNull;
    final Json? layer = top is String ? asJson(documentIn(pack, '$top.json')) : asJson(top);
    double all = 0, good = 0;
    for (final Object? entry in asList(layer?['palette'])) {
      final double weight = asNumber(asJson(entry)?['weight']) ?? IrisBlockData.weight.toDouble();
      all += weight;
      if (plantable.contains(paletteBlock(entry))) good += weight;
    }
    final Object? islands = biome['floatingChildBiomes'];
    return HomeBiome._(
      id('derivative'), id('vanillaDerivative'), referencesIn(biome['children'], 'biome'),
      referencesIn(islands, 'biome'), referencesIn(islands, 'carving'), all <= 0 ? 1 : good / all,
    );
  }

  bool standsFor(Set<String> biomes) => biomes.contains(derivative) || biomes.contains(vanilla);
}

class HomeRegion {
  final String file;
  final double rarity;
  final Map<BiomeRole, List<String>> biomes;
  const HomeRegion(this.file, this.rarity, this.biomes);
}

class PackHome {
  final Pack pack;
  PackHome(this.pack);

  late final Json _dimension = asJson(documentIn(pack, pack.dimension)) ?? const <String, dynamic>{};

  static String biomeFile(String key) => 'biomes/$key.json';

  /// The regions of the dimension, in its order.
  late final List<HomeRegion> regions = <HomeRegion>[
    for (final String key in referencesIn(_dimension['regions'], 'region').toSet())
      if (asJson(documentIn(pack, 'regions/$key.json')) case final Json region)
        HomeRegion('regions/$key.json', asNumber(region['rarity']) ?? IrisRegion.rarity.toDouble(), <BiomeRole, List<String>>{
          for (final BiomeRole role in BiomeRole.values)
            role: <String>[
              for (final String biome in referencesIn(region[role.list], 'biome').toSet())
                if (pack.files.containsKey(biomeFile(biome))) biome,
            ],
        }),
  ];

  /// The biomes that settings of caves name.
  static Iterable<String> _caves(Object? settings) sync* {
    if (settings is List<Object?>) yield* settings.expand(_caves);
    for (final MapEntry<String, Object?> each in (asJson(settings) ?? const <String, dynamic>{}).entries) {
      if (each.value case final String biome when each.key == 'biome' || each.key == 'childBiome') {
        yield biome;
      } else {
        yield* _caves(each.value);
      }
    }
  }

  /// What each biome of the pack is used for. One without a use has none, a child has that of its parents.
  Map<String, Set<BiomeRole>> get roles => _uses.roles;

  /// The biomes that are only on floating islands.
  Set<String> get islands => _uses.islands;
  late final ({Map<String, Set<BiomeRole>> roles, Set<String> islands}) _uses = () {
    final Map<String, Set<BiomeRole>> found = <String, Set<BiomeRole>>{
      for (final String file in pack.files.keys)
        if (file.startsWith('biomes/') && file.endsWith('.json')) file.substring(7, file.length - 5): <BiomeRole>{},
    };
    void spread(String key, BiomeRole role) {
      if (!(found[key]?.add(role) ?? false)) return;
      for (final String child in HomeBiome.of(pack, biomeFile(key))?.children ?? const <String>[]) {
        spread(child, role);
      }
    }

    for (final HomeRegion region in regions) {
      region.biomes.forEach((BiomeRole role, List<String> keys) {
        for (final String key in keys) {
          spread(key, role);
        }
      });
    }
    for (final Object? settings in <Object?>[
      _dimension['carving'], _dimension['subterrainFeatures'],
      for (final String file in pack.files.keys) if (file.startsWith('caves/')) documentIn(pack, file),
    ]) {
      for (final String key in _caves(settings)) {
        spread(key, BiomeRole.cave);
      }
    }
    final Set<String> below = <String>{for (final MapEntry<String, Set<BiomeRole>> each in found.entries) if (each.value.isNotEmpty) each.key};
    for (final String key in found.keys) {
      final HomeBiome? biome = HomeBiome.of(pack, biomeFile(key));
      for (final String island in biome?.islands ?? const <String>[]) {
        spread(island, BiomeRole.land);
      }
      for (final String hollow in biome?.hollows ?? const <String>[]) {
        spread(hollow, BiomeRole.cave);
      }
    }
    return (
      roles: found,
      islands: <String>{for (final String key in found.keys) if (found[key]!.contains(BiomeRole.land) && !below.contains(key)) key},
    );
  }();

  /// The biomes of the pack that stand for one of [declared], or all of them without any. [use] says
  /// whether the uses of a biome fit.
  List<String> standing(Set<String> declared, bool Function(Set<BiomeRole> roles) use) => <String>[
    for (final MapEntry<String, Set<BiomeRole>> each in roles.entries)
      if ((each.value.isEmpty || use(each.value)) &&
          (declared.isEmpty || (HomeBiome.of(pack, biomeFile(each.key))?.standsFor(declared) ?? false)))
        each.key,
  ];
}
