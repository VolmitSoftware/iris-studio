/// Reads a mod away from the page: what goes to a worker, what it does and what comes back.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_captured.dart';
import 'mod_climate.dart' show ModClimate;
import 'mod_codec.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_kept_land.dart';
import 'mod_server.dart';
import 'sketch_codec.dart' show Parcel;
import 'vanilla_land.dart';

/// What a server said about the land of its mods, and the namespaces of the one to read.
class ServerLand {
  final Json worldgen;
  final Set<String> namespaces;

  /// The data format of its files.
  final int? format;
  const ServerLand._(this.worldgen, this.namespaces, this.format);

  /// [worldgen] speaks of every mod. The biomes of the others stay without their definitions, because tags name them.
  factory ServerLand.of(Json worldgen, Set<String> namespaces, {int? format}) {
    bool own(Object? key) => key is String && namespaces.contains(key.split(':').first);
    List<Json> entries(String list) => <Json>[
      if (worldgen[list] case final List<dynamic> all) ...all.whereType<Json>(),
    ];
    return ServerLand._(<String, dynamic>{
      ...worldgen,
      'biomes': <Json>[
        for (final Json biome in entries('biomes')) own(biome['key']) ? biome : (<String, dynamic>{...biome}..remove('definition')),
      ],
      for (final String list in const <String>['placedFeatures', 'structures'])
        list: <Json>[for (final Json entry in entries(list)) if (own(entry['key'])) entry],
    }, namespaces, format);
  }
}

/// The tags of all biomes that a server names with its mods, or of those of [mods] when it names none.
Map<String, Iterable<String>> biomeTags(Json worldgen, List<ModContent> mods) => <String, Iterable<String>>{
  for (final ModContent mod in mods)
    for (final ModBiome biome in mod.land.biomes.values) biome.key: biome.tags,
  if (worldgen['biomes'] case final List<dynamic> all)
    for (final Object? each in all)
      if (each case {'key': final String key, 'tags': final List<dynamic> tags}) key: tags.whereType<String>(),
};

/// The land of the server takes the place of what [file] says.
Future<ModJar> openMod(Uint8List file, VanillaLand land, {ServerLand? server}) async {
  final ModJar jar = await readModJar(file, vanilla: land);
  if (server == null) return jar;
  final Set<String> own = <String>{...server.namespaces, for (final ModContent mod in jar.mods) mod.id};
  return ModJar(
    id: jar.id,
    mods: <ModContent>[
      for (final ModContent mod in withWorldgen(jar.mods, server.worldgen, vanilla: land))
        if (own.contains(mod.id)) mod,
    ],
    media: jar.media,
    data: jar.data,
    archive: jar.archive,
    format: server.format ?? jar.format,
    game: jar.game,
    filter: jar.filter,
  );
}

const String _file = 'file', _worldgen = 'worldgen', _land = 'land/', _mods = 'mods', _archive = 'archive', _captured = 'captured/';

/// The [tags] of the biomes come from the list of mods, because the land names only some.
Parcel climateRequest(CapturedLand captured, Map<String, Iterable<String>> tags, VanillaLand land) => Parcel.files(<String, Uint8List>{
  for (final MapEntry<String, Uint8List> each in captured.archives.entries) '$_captured${each.key}': each.value,
  for (final MapEntry<String, Uint8List> each in land.files.entries) '$_land${each.key}': each.value,
}, <String, dynamic>{
  'list': captured.list,
  'tags': tags.map((String biome, Iterable<String> all) => MapEntry<String, dynamic>(biome, all.toList())),
});

Parcel runClimates(Parcel parcel) {
  final Map<String, Uint8List> files = parcel.toFiles();
  return Parcel(climatesToJson(CapturedLand(parcel.meta['list'] as Json, _below(files, _captured)).climates(
    vanilla: VanillaLand(_below(files, _land)),
    tags: (parcel.meta['tags'] as Json).map((String biome, Object? all) => MapEntry<String, List<String>>(biome, List<String>.from(all! as List<dynamic>))),
  )));
}

Map<String, ModClimate> climateAnswer(Parcel parcel) => climatesFromJson(parcel.meta);

Map<String, Uint8List> _below(Map<String, Uint8List> files, String folder) => <String, Uint8List>{
  for (final MapEntry<String, Uint8List> each in files.entries)
    if (each.key.startsWith(folder)) each.key.substring(folder.length): each.value,
};

Parcel modRequest(Uint8List file, VanillaLand land, {ServerLand? server}) => Parcel.files(<String, Uint8List>{
  _file: file,
  if (server != null) _worldgen: utf8.encode(jsonEncode(server.worldgen)),
  for (final MapEntry<String, Uint8List> each in land.files.entries) '$_land${each.key}': each.value,
}, <String, dynamic>{'namespaces': server?.namespaces.toList(), 'format': server?.format});

Future<Parcel> runMod(Parcel parcel) async {
  final Map<String, Uint8List> files = parcel.toFiles();
  final Uint8List? worldgen = files[_worldgen];
  final ModJar jar = await openMod(
    files[_file]!,
    VanillaLand(_below(files, _land)),
    server: worldgen == null
        ? null
        : ServerLand._(jsonDecode(utf8.decode(worldgen)) as Json, Set<String>.from(parcel.meta['namespaces'] as List<dynamic>), parcel.meta['format'] as int?),
  );
  return Parcel.files(<String, Uint8List>{
    _mods: utf8.encode(jsonEncode(jar.mods.map(modToJson).toList())),
    _archive: jar.archive,
    ...jar.media,
    ...jar.data,
  }, headToJson(jar));
}

ModJar modAnswer(Parcel parcel) {
  final Map<String, Uint8List> files = parcel.toFiles();
  Map<String, Uint8List> below(String folder) => <String, Uint8List>{
    for (final MapEntry<String, Uint8List> each in files.entries)
      if (each.key.startsWith(folder)) each.key: each.value,
  };
  return jarFromJson(
    parcel.meta,
    mods: <ModContent>[for (final Object? mod in jsonDecode(utf8.decode(files[_mods]!)) as List<dynamic>) modFromJson(mod! as Json)],
    media: below('assets/'),
    data: below('data/'),
    archive: Uint8List.fromList(files[_archive]!),
  );
}
