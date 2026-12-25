/// The land of Minecraft that mods and datapacks build on: tags, biomes, features and what they refer to.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_json.dart';
import 'mojang_assets.dart';

class VanillaLand {
  static const String root = 'data/minecraft/', release = 'release.json';

  /// The file of the bundle with the tags that the mod loaders share, by their path.
  static const String shared = 'shared.json';
  static final VanillaLand none = VanillaLand(const <String, Uint8List>{});

  /// [release], files below [root] and the tags of [shared].
  final Map<String, Uint8List> files;
  VanillaLand(this.files);

  /// Reads the bundle `land.gz`, which only says where the files lie in Mojang's client jar, and
  /// takes the files from [store] or [http] the way the pictures come.
  static Future<VanillaLand> load(Map<String, Uint8List> bundle, RangeReader http, AssetStore store, {Sha256? digest}) async {
    final MediaIndex index = MediaIndex.read(bundle);
    final MojangMedia media = digest == null
        ? await MojangAssets.load(index, http, store)
        : await MojangAssets.load(index, http, store, digest: digest);
    return VanillaLand(<String, Uint8List>{
      ..._bundled(bundle),
      for (final MapEntry<String, String> file in media.models.entries) file.key: utf8.encode(file.value),
    });
  }

  /// What is known without Mojang: the formats and the types, but no tag, biome or feature of the game.
  factory VanillaLand.offline(Map<String, Uint8List> bundle) => VanillaLand(_bundled(bundle));

  static Map<String, Uint8List> _bundled(Map<String, Uint8List> bundle) => <String, Uint8List>{
    release: bundle[release]!,
    for (final MapEntry<String, dynamic> tag in (modJson(bundle[shared]) ?? const <String, dynamic>{}).entries)
      tag.key: utf8.encode(jsonEncode(tag.value)),
  };


  late final Json _release = modJson(files[release]) ?? const <String, dynamic>{};

  /// The pack formats of that version, which choose the overlays of a datapack.
  int get dataFormat => _release['data'] as int? ?? -1;
  int get resourceFormat => _release['resource'] as int? ?? -1;

  /// Every type of feature that the version has.
  List<String> get featureTypes => <String>[for (final Object? type in asList(_release['features'])) '$type'];

  late final LandFiles land = LandFiles(<Map<String, Uint8List>>[files]);
}
