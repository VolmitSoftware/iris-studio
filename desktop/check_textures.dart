import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/zip.dart';

import 'lib/textures.dart';

void check(bool ok, String condition) {
  if (!ok) throw StateError(condition);
}

Future<void> reject(Future<DesktopTextures> attempt) async {
  try {
    await attempt;
  } on MediaProblem {
    return;
  }
  throw StateError('Invalid input was accepted');
}

Map<String, Uint8List> fixture(int red) {
  final im.Image image = im.Image(width: 16, height: 16, numChannels: 4);
  im.fill(image, color: im.ColorRgba8(red, 70, 90, 255));
  final Uint8List png = im.encodePng(image);
  return <String, Uint8List>{
    'assets/minecraft/textures/block/stone.png': png,
    'assets/minecraft/textures/block/quartz_pillar_side.png': png,
    'assets/minecraft/textures/block/../dirt.png': png,
    'assets/other/textures/block/gold.png': png,
  };
}

Future<StudioMedia> client(Map<String, Uint8List> files) async =>
    StudioMedia(Atlas.blockImages(files), const <String, String>{}, 'Minecraft ${TextureSource.version}');

Future<void> main() async {
  final Directory support = await Directory.systemTemp.createTemp('iris-texture-test-');
  try {
    final Map<String, Uint8List> shapes = repositoryBundle('..', 'shapes');
    int calls = 0;
    final TextureSource source = TextureSource(
      support,
      (_) {
        calls++;
        return client(fixture(42));
      },
    );
    final DesktopTextures first = await source.automatic();
    check(first.media.textures.length == 3, 'Unexpected paths or missing alias');
    check(first.file.path == source.blocks.path && await source.blocks.exists(), 'Preview archive missing');
    final Map<String, Uint8List> preview = unzip(await source.blocks.readAsBytes());
    check(preview.length == 3, 'Preview archive contents');
    final Atlas atlas = Atlas(shapes, first.media.textures, sourceLabel: first.media.label);
    check(atlas.texture('minecraft:block/stone').getPixel(0, 0).r == 42, 'Vanilla stone');
    check(calls == 1, 'Unexpected fetch count');

    const statue = 'assets/minecraft/textures/entity/copper_golem/copper_golem.png';
    final updated = TextureSource(support, (_) => client({
      ...fixture(42), statue:fixture(55).values.first,
    }));
    final current = await updated.automatic();
    final Map<String, Uint8List> repaired = unzip(await current.file.readAsBytes());
    check(repaired.containsKey(statue), 'Missing newly supported statue sheet');
    final existing = DateTime.utc(2024,1,2);
    await current.file.setLastModified(existing);
    await updated.automatic();
    check(await current.file.lastModified() == existing.toLocal(), 'Unchanged preview archive rewritten');

    final TextureSource offline = TextureSource(
      support,
      (_) => throw const SocketException('Offline'),
    );
    await source.blocks.delete();
    try {
      await offline.automatic();
      throw StateError('Offline failure was hidden');
    } on SocketException {
      // The UI offers the resource pack picker after this failure.
    }
    final File pack = File('${support.path}/custom.zip');
    await pack.writeAsBytes(writeZip(<String, Uint8List>{}));
    await reject(offline.choose(pack));
    await reject(offline.choose(File('${support.path}/client.jar')));
    await pack.writeAsBytes(writeZip(fixture(130)));
    await offline.choose(pack);
    await pack.delete();
    final DesktopTextures cached = await offline.automatic();
    final Atlas custom = Atlas(shapes, cached.media.textures, sourceLabel: cached.media.label);
    check(custom.texture('minecraft:block/stone').getPixel(0, 0).r == 130, 'Cached resource pack');
    stdout.writeln('Desktop texture checks passed');
  } finally {
    await support.delete(recursive: true);
  }
}
