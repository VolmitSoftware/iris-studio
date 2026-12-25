import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:test/test.dart';

import 'mod_sample.dart';

class _Source implements AssetSource {
  @override
  Future<Map<String, Uint8List>> bundle(String name) async => repositoryBundle('..', name);
  @override
  Future<StudioMedia> media() async {
    final MojangMedia media = await repositoryMedia('..');
    return StudioMedia(media.textures, media.models, 'Minecraft');
  }

  @override
  Future<void> sketchCode() async {}
}

void main() {
  test('mods give their ids and pictures until the project closes', () async {
    final StudioAssets assets = StudioAssets(_Source());
    addTearDown(assets.dispose);
    const List<ModContent> mods = <ModContent>[sampleMod];
    final Map<String, Uint8List> media = sampleMedia();
    // Before the data of the editor, as when a project opens.
    assets.useMods(mods, media);
    await assets.editor();
    await assets.shapes();
    await assets.media();
    expect(assets.schemas.values.registries.ids('block'), contains('tinker:tin_ore'));
    expect(assets.atlas.knows('tinker:tin_ore'), isTrue);

    final Atlas before = assets.atlas;
    assets.useMods(mods, media);
    expect(assets.atlas, same(before));

    // A resource pack often has no models at all.
    assets.useMedia(StudioMedia(<String, Uint8List>{
      'assets/minecraft/textures/block/stone.png': plainPng(copperRed),
    }, const <String, String>{}, 'My pack'));
    expect(assets.atlas.knows('tinker:tin_ore'), isTrue);

    assets.useMods(const <ModContent>[], const <String, Uint8List>{});
    expect(assets.schemas.values.registries.ids('block'), isNot(contains('tinker:tin_ore')));
    expect(assets.atlas.knows('tinker:tin_ore'), isFalse);
  });
}
