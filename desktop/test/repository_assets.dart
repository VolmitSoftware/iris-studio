import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/studio_assets.dart';

/// App data of this checkout. It answers without a timer, so one pump shows it.
class RepositoryAssets implements AssetSource {
  final StudioMedia _media;
  RepositoryAssets._(this._media);

  /// Call from tester.runAsync, because the first run downloads the media.
  static Future<RepositoryAssets> load() async {
    final MojangMedia media = await repositoryMedia('..');
    return RepositoryAssets._(StudioMedia(media.textures, media.models, 'Minecraft $minecraftVersion'));
  }

  static Future<StudioAssets> open() async => StudioAssets(await load());

  @override
  Future<Map<String, Uint8List>> bundle(String name) async => repositoryBundle('..', name);
  late final Map<String, Uint8List> _noise = repositoryBundle('..', 'iris/noise');
  @override
  Future<Map<String, Uint8List>> noise(String style) async => _noise;
  @override
  Future<StudioMedia> media() async => _media;
  @override
  Future<void> sketchCode() async {}
}
