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

import 'textures.dart';

/// App data packed with the app, unpacked away from the UI isolate.
class DesktopAssets implements AssetSource {
  final TextureSource textures;

  /// Receives the archive for the Java preview window.
  final void Function(File archive) archived;
  DesktopAssets(this.textures, this.archived);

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

  late final Future<Map<String, Uint8List>> _noise = open('iris/noise');

  @override
  Future<Map<String, Uint8List>> bundle(String name) => open(name);

  @override
  Future<Map<String, Uint8List>> noise(String style) => _noise;

  StudioMedia _use(DesktopTextures found) {
    archived(found.file);
    return found.media;
  }

  @override
  Future<StudioMedia> media() async => _use(await textures.automatic());

  Future<StudioMedia> choose(File pack) async => _use(await textures.choose(pack));

  @override
  Future<void> sketchCode() async {}
}
