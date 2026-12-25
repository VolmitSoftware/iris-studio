import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle.dart' show bundled;
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/zip.dart';

/// Vanilla block textures from Mojang's client download, with a chosen
/// resource pack used when Mojang is unreachable.
class TextureSource {
  static const String version = minecraftVersion;

  /// Holds one folder per Minecraft version.
  final Directory cache;
  final Future<StudioMedia> Function(Directory cache) vanilla;

  TextureSource(Directory support, this.vanilla) : cache = Directory('${support.path}/textures');

  Directory get directory => Directory('${cache.path}/$version');

  File get pack => File('${directory.path}/resource-pack.zip');

  Future<StudioMedia> automatic() async {
    try {
      return await vanilla(cache);
    } on Exception catch (error) {
      if (await pack.exists()) return _open(pack);
      if (error is! FileSystemException) rethrow;
      throw const MediaProblem(_disk);
    }
  }

  static const String _disk =
      'Studio could not read or save the texture files. Check folder access and free space.';

  /// Use [source] now and whenever Mojang is unreachable.
  Future<StudioMedia> choose(File source) async {
    try {
      return await _choose(source);
    } on FileSystemException {
      throw const MediaProblem(_disk);
    } on FormatException catch (error) {
      throw MediaProblem(error.message);
    } on Exception {
      throw const MediaProblem('The selected resource pack could not be read.');
    }
  }

  Future<StudioMedia> _choose(File source) async {
    if (!source.path.toLowerCase().endsWith('.zip')) {
      throw const FormatException('Select a ZIP resource pack.');
    }
    if (await source.length() > 256 * 1024 * 1024) {
      throw const FormatException('Choose a resource pack under 256 MiB.');
    }
    final Uint8List bytes = await source.readAsBytes();
    final StudioMedia result = await _decode(bytes);
    await _write(pack, bytes);
    return result;
  }

  Future<StudioMedia> _open(File file) async => _decode(await file.readAsBytes());

  static Future<StudioMedia> _decode(Uint8List bytes) async {
    final Map<String, Uint8List> images = await Isolate.run(
      () => bundled(Atlas.blockImages(<String, Uint8List>{
        for (final ZipEntry entry in zipDirectory(bytes))
          if (!entry.folder && !entry.link && entry.size <= 4 * 1024 * 1024)
            entry.name: entry.inflate(),
      })),
    );
    return StudioMedia(images, const <String, String>{}, 'Resource pack');
  }

  Future<void> _write(File target, Uint8List bytes) async {
    await directory.create(recursive: true);
    final Directory staging = await directory.createTemp('.pending-');
    try {
      final File temp = File('${staging.path}/archive');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
