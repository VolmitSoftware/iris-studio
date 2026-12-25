/// The land of a server, which the mods of a project that came from there share.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_captured.dart';
import 'mod_climate.dart' show ModClimate;
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_link.dart' show landDigest;
import 'mod_store.dart';

class KeptLand {
  static const String _prefix = '_land.';
  final CapturedLand land;

  /// By biome. Worked out once, because it takes a while.
  final Map<String, ModClimate> climates;
  final StoredMod stored;
  const KeptLand._(this.land, this.climates, this.stored);

  factory KeptLand(CapturedLand land, Map<String, ModClimate> climates) {
    final BytesBuilder archives = BytesBuilder(copy: false);
    land.archives.values.forEach(archives.add);
    return KeptLand._(land, climates, StoredMod(keyOf(land.list), archives.takeBytes(), jsonEncode(<String, dynamic>{
      'list': land.list,
      'archives': <String, int>{for (final MapEntry<String, Uint8List> each in land.archives.entries) each.key: each.value.length},
      'climates': climatesToJson(climates),
    })));
  }

  /// Names the state of the land that a server has.
  static String keyOf(Json list) => '$_prefix${landDigest(list).substring(0, 32)}';

  /// Mods have other keys, because the store holds both.
  static bool isOne(StoredMod stored) => stored.key.startsWith(_prefix);

  /// Null when it is damaged. The mods then ask for it again.
  static KeptLand? again(StoredMod stored) {
    try {
      final Json said = jsonDecode(stored.server) as Json;
      int end = 0;
      final Map<String, Uint8List> archives = <String, Uint8List>{
        for (final MapEntry<String, dynamic> each in (said['archives'] as Json).entries)
          each.key: Uint8List.sublistView(stored.archive, end, end += each.value as int),
      };
      final CapturedLand land = CapturedLand(said['list'] as Json, archives);
      return keyOf(land.list) == stored.key ? KeptLand._(land, climatesFromJson(said['climates'] as Json), stored) : null;
    } on Object {
      return null;
    }
  }

  /// [jar] with this land, whose climates go before those that its own files tell.
  ModJar under(ModJar jar) => ModJar(
    id: jar.id,
    mods: <ModContent>[for (final ModContent mod in jar.mods) mod.land.biomes.isEmpty ? mod : _placed(mod)],
    media: jar.media,
    data: jar.data,
    archive: jar.archive,
    format: jar.format,
    game: jar.game,
    filter: jar.filter,
    server: land,
  );

  ModContent _placed(ModContent mod) => ModContent(
    id: mod.id,
    name: mod.name,
    version: mod.version,
    source: mod.source,
    blocks: mod.blocks,
    items: mod.items,
    entities: mod.entities,
    titles: mod.titles,
    land: ModLand(
      biomes: mod.land.biomes.map((String key, ModBiome biome) => MapEntry<String, ModBiome>(key, ModBiome(
        key: key,
        temperature: biome.temperature,
        downfall: biome.downfall,
        precipitation: biome.precipitation,
        tags: biome.tags,
        features: biome.features,
        definition: biome.definition,
        climate: climates[key] ?? biome.climate,
      ))),
      features: mod.land.features,
      structures: mod.land.structures,
      blockTags: mod.land.blockTags,
    ),
  );
}

Json climatesToJson(Map<String, ModClimate> climates) => climates.map((String key, ModClimate climate) => MapEntry<String, dynamic>(key, climate.toJson()));
Map<String, ModClimate> climatesFromJson(Json json) => <String, ModClimate>{
  for (final MapEntry<String, dynamic> each in json.entries) each.key: ?ModClimate.read(each.value),
};
