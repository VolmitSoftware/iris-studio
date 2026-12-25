import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/vanilla_land.dart';

import 'textures.dart';

/// App data packed with the app, unpacked away from the UI isolate.
class DesktopAssets implements AssetSource {
  final TextureSource textures;

  DesktopAssets(this.textures);

  /// What [decode] makes of an asset.
  static Future<T> read<T>(String name, FutureOr<T> Function(Uint8List bytes) decode) async {
    final Uint8List packed = Uint8List.sublistView(await rootBundle.load('packages/iris_studio/assets/$name.gz'));
    return Isolate.run(() => decode(Uint8List.fromList(gzip.decode(packed))));
  }

  static Future<Map<String, Uint8List>> open(String name) => read(name, readBundle);

  static Future<StudioMedia> vanilla(Directory cache) => read('media', (Uint8List bytes) async {
    final MojangMedia media = await openMojangMedia(cache, MediaIndex.read(readBundle(bytes)));
    return StudioMedia(media.textures, media.models, 'Minecraft $minecraftVersion');
  });

  /// The land of Minecraft that mods refer to, or what is known without Mojang.
  static Future<VanillaLand> land(Directory cache) => read('land', (Uint8List bytes) async {
    final Map<String, Uint8List> files = readBundle(bytes);
    try {
      return await openVanillaLand(cache, files);
    } on Exception {
      return VanillaLand.offline(files);
    }
  });

  /// Whether Mojang sent the files of the game.
  static bool hasLand(VanillaLand land) => land.files.keys.any((String path) => path.startsWith(VanillaLand.root));

  @override
  Future<Map<String, Uint8List>> bundle(String name) => open(name);

  @override
  Future<StudioMedia> media() => textures.automatic();

  Future<StudioMedia> choose(File pack) => textures.choose(pack);

  @override
  Future<void> sketchCode() async {}
}
