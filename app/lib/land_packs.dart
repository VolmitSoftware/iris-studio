/// Writes the land of a dimension for the previews: the datapacks that it is made of in one text, which Iris reads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_files.dart' show PackFilter;
import 'mod_ground_land.dart' show dimensionsOf;
import 'mod_jar.dart';
import 'pack_files.dart' show checkPath;
import 'vanilla_land.dart';
import 'zip.dart';

const String _meta = 'pack.mcmeta';

/// The land of [dimension] from Minecraft and the [mods] of a project, or null when none of them has it.
Uint8List? projectLand(String dimension, VanillaLand vanilla, Iterable<ModJar> mods) {
  final String file = 'data/${dimension.replaceFirst(':', '/dimension/')}.json';
  final Iterable<ModJar> packs = mods.where((ModJar mod) => mod.data.isNotEmpty);
  if (!dimensionsOf(vanilla.land).containsKey(dimension) && !packs.any((ModJar mod) => mod.data.containsKey(file))) return null;
  return _write(<Json>[
    _pack('Minecraft', vanilla.files, meta: _metaOf(vanilla.dataFormat)),
    for (final ModJar mod in packs)
      _pack(mod.id, mod.data, meta: mod.format == null ? null : _metaOf(mod.format!, mod.filter), game: mod.game),
  ]);
}

/// The land in an [archive] that a server handed over.
Uint8List serverLand(String dimension, Uint8List archive) {
  String? meta;
  final Map<String, Uint8List> files = <String, Uint8List>{};
  for (final ZipEntry entry in zipDirectory(archive)) {
    if (entry.folder || entry.link) continue;
    checkPath(entry.name);
    if (entry.name == _meta) {
      meta = utf8.decode(entry.inflate());
    } else if (_shapes(entry.name)) {
      files[entry.name] = entry.inflate();
    }
  }
  return _write(<Json>[_pack(dimension, files, meta: meta)]);
}

final RegExp _read = RegExp(r'^data/[^/]+/(?:dimension|dimension_type|worldgen|iris|tags/blocks?|tags/worldgen)/.+\.json$');

/// What only decorates the ground, which previews leave to the game.
final RegExp _placed = RegExp(r'^data/[^/]+/(?:tags/)?worldgen/(?:feature|configured_feature|placed_feature|structure|structure_set|template_pool|'
    r'processor_list|block_state_provider|flat_level_generator_preset)/');

bool _shapes(String path) => _read.hasMatch(path) && !_placed.hasMatch(path);

String _metaOf(int format, [List<PackFilter> filter = const <PackFilter>[]]) => jsonEncode(<String, dynamic>{
  'pack': <String, dynamic>{'description': '', 'pack_format': format},
  if (filter.isNotEmpty)
    'filter': <String, dynamic>{
      'block': <Json>[
        for (final PackFilter each in filter)
          <String, dynamic>{'namespace': ?each.namespace, 'path': ?each.path},
      ],
    },
});

Json _pack(String name, Map<String, Uint8List> files, {String? meta, String? game}) => <String, dynamic>{
  'name': name,
  'meta': ?meta,
  if (meta == null) 'game': ?game,
  'files': <String, String>{
    for (final MapEntry<String, Uint8List> file in files.entries)
      if (_shapes(file.key)) file.key: utf8.decode(file.value, allowMalformed: true),
  },
};

Uint8List _write(List<Json> packs) => utf8.encode(jsonEncode(<String, dynamic>{'packs': packs}));
