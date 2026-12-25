/// Builds a thing of a mod away from the page: what goes to a worker, what it does and what comes back.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_builds.dart';
import 'mod_captured.dart';
import 'mod_codec.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'pack.dart';
import 'sketch_codec.dart' show Parcel;
import 'vanilla_land.dart';

/// Everything that a build may depend on, as plain data that an isolate can take.
class ModJob {
  final ModPart part;
  final String key, _pack;
  final Json _jar;
  final List<ModContent> _mods;

  /// The land files of the jar, the JSON files of the pack and the land files of the game.
  final Map<String, Uint8List> _data, _files, _land;

  /// The land of the server, which only the ground of a biome is made from: its list and its archives.
  final (Json, Map<String, Uint8List>)? _server;
  const ModJob._(this.part, this.key, this._pack, this._jar, this._mods, this._data, this._files, this._land, this._server);

  factory ModJob(ModPart part, String key, ModJar jar, Pack pack, VanillaLand land) => ModJob._(
    part,
    key,
    pack.key,
    headToJson(jar),
    jar.mods,
    jar.data,
    <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in pack.files.entries)
        if (file.key.endsWith('.json')) file.key: file.value,
    },
    land.files,
    switch (jar.server) {
      final CapturedLand server when part == ModPart.biome => (server.list, server.archives),
      _ => null,
    },
  );

  ModBuild build() => buildMod(
    part,
    key,
    jarFromJson(_jar, mods: _mods, media: const <String, Uint8List>{}, data: _data, archive: Uint8List(0), server: switch (_server) {
      (final Json list, final Map<String, Uint8List> archives) => CapturedLand(list, archives),
      null => null,
    }),
    pack: Pack(_pack, _files),
    vanilla: VanillaLand(_land),
  );

  static const String _content = 'mods', _inPack = 'pack/', _inLand = 'land/', _inJar = 'data/', _inServer = 'server/', _json = 'json/', _bytes = 'bytes/';

  Parcel get parcel => Parcel.files(<String, Uint8List>{
    _content: utf8.encode(jsonEncode(_mods.map(modToJson).toList())),
    ..._data,
    for (final MapEntry<String, Uint8List> file in _files.entries) '$_inPack${file.key}': file.value,
    for (final MapEntry<String, Uint8List> file in _land.entries) '$_inLand${file.key}': file.value,
    for (final MapEntry<String, Uint8List> file in (_server?.$2 ?? const <String, Uint8List>{}).entries) '$_inServer${file.key}': file.value,
  }, <String, dynamic>{'part': part.name, 'key': key, 'jar': _jar, 'pack': _pack, 'server': _server?.$1});

  factory ModJob.of(Parcel parcel) {
    final Map<String, Uint8List> files = parcel.toFiles();
    Map<String, Uint8List> below(String folder, [int cut = 0]) => <String, Uint8List>{
      for (final MapEntry<String, Uint8List> each in files.entries)
        if (each.key.startsWith(folder)) each.key.substring(cut): each.value,
    };
    return ModJob._(
      ModPart.values.byName(parcel.meta['part'] as String),
      parcel.meta['key'] as String,
      parcel.meta['pack'] as String,
      parcel.meta['jar'] as Json,
      <ModContent>[for (final Object? mod in jsonDecode(utf8.decode(files[_content]!)) as List<dynamic>) modFromJson(mod! as Json)],
      below(_inJar),
      below(_inPack, _inPack.length),
      below(_inLand, _inLand.length),
      switch (parcel.meta['server']) {
        final Json list => (list, below(_inServer, _inServer.length)),
        _ => null,
      },
    );
  }

  static Parcel _answer(ModBuild build) => Parcel.files(<String, Uint8List>{
    for (final MapEntry<String, Object>(:String key, :Object value) in build.files.entries)
      if (value is Uint8List) '$_bytes$key': value else '$_json$key': utf8.encode(jsonEncode(value)),
  }, <String, dynamic>{'entries': build.entries, 'list': build.list, 'notes': build.notes, 'refusal': build.refusal});

  static ModBuild _read(Parcel parcel) => ModBuild(
    files: <String, Object>{
      for (final MapEntry<String, Uint8List>(:String key, :Uint8List value) in parcel.toFiles().entries)
        if (key.startsWith(_bytes))
          key.substring(_bytes.length): Uint8List.fromList(value)
        else
          key.substring(_json.length): jsonDecode(utf8.decode(value)) as Object,
    },
    entries: List<Json>.from(parcel.meta['entries'] as List<dynamic>),
    list: parcel.meta['list'] as String,
    notes: List<String>.from(parcel.meta['notes'] as List<dynamic>),
    refusal: parcel.meta['refusal'] as String?,
  );
}

// A library that is loaded later cannot name its types at the place that waits for it.
Parcel modJob(ModPart part, String key, ModJar jar, Pack pack, VanillaLand land) => ModJob(part, key, jar, pack, land).parcel;
Parcel runJob(Parcel job) => ModJob._answer(ModJob.of(job).build());
ModBuild modBuild(Parcel answer) => ModJob._read(answer);
