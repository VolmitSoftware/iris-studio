import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import '../tool/land_index.dart';
import 'mod_fixture.dart';

class _Jar implements RangeReader, AssetStore {
  final Uint8List jar;
  int requests = 0;
  final Map<String, Uint8List> kept = <String, Uint8List>{};
  _Jar(this.jar);
  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    requests++;
    return Uint8List.sublistView(jar, start!, end! + 1);
  }

  @override
  Future<Uint8List?> read(String key) async => kept[key];
  @override
  Future<void> write(String key, Uint8List value) async => kept[key] = value;
}

/// A class with [texts] as its constants, and a name that the code does not use.
Uint8List _class(List<String> texts) {
  final BytesBuilder out = BytesBuilder()..add(<int>[0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 65, 0, texts.length * 2 + 4]);
  void name(String text) => out..add(<int>[1, 0, text.length])..add(utf8.encode(text));
  name('unused');
  out.add(<int>[5, 0, 0, 0, 0, 0, 0, 0, 1]);
  for (int i = 0; i < texts.length; i++) {
    name(texts[i]);
    out.add(<int>[8, 0, i * 2 + 4]);
  }
  return out.takeBytes();
}

final Uri _url = Uri.parse('https://piston-data.mojang.com/c.jar');

Uint8List _client() => jarOf(<String, Object>{
  'version.json': <String, Object>{'pack_version': <String, Object>{'data_major': 129, 'data_minor': 0, 'resource_major': 104, 'resource_minor': 0}},
  'net/minecraft/world/level/levelgen/feature/FeatureTypes.class': _class(<String>['tree', 'ore']),
  'data/minecraft/worldgen/biome/plains.json': biomeJson(),
  'data/minecraft/recipe/stick.json': <String, Object>{},
  'data/minecraft/tags/block/stone_ore_replaceables.json': stoneTag,
});

const Map<String, Object> _shared = <String, Object>{
  'data/c/tags/worldgen/biome/is_hot/overworld.json': <String, Object>{'values': <String>['minecraft:desert']},
  'data/c/tags/block/stones.json': <String, Object>{'values': <String>['minecraft:stone']},
};

Uint8List _loader() => jarOf(<String, Object>{
  ..._shared,
  'data/c/tags/item/dusts.json': <String, Object>{'values': <String>['minecraft:sugar']},
  'data/neoforge/tags/block/x.json': <String, Object>{'values': <String>['minecraft:dirt']},
});

void main() {
  test('the index leads to the land files of the client and nothing else', () async {
    final _Jar mojang = _Jar(_client());
    final Map<String, Uint8List> bundle = indexLand(version: '9.9', url: _url, jar: mojang.jar, loader: _loader());
    final VanillaLand land = await VanillaLand.load(bundle, mojang, mojang);
    expect((land.dataFormat, land.resourceFormat), (129, 104));
    expect(land.featureTypes, <String>['minecraft:ore', 'minecraft:tree']);
    expect(land.land.keys('biome'), <String>['minecraft:plains']);
    expect(land.land.members('block', 'minecraft:stone_ore_replaceables'), <String>{'minecraft:stone', 'minecraft:granite'});
    expect(land.files.keys, isNot(contains('data/minecraft/recipe/stick.json')));
    final int requests = mojang.requests;
    await VanillaLand.load(bundle, mojang, mojang);
    expect(mojang.requests, requests);
    expect(VanillaLand.offline(bundle).dataFormat, 129);
  });

  test('Studio reads the shared tags that the index was written with', () async {
    final VanillaLand land = VanillaLand.offline(indexLand(version: '9.9', url: _url, jar: _client(), loader: _loader()));
    expect(<String, Object?>{
      for (final MapEntry<String, Uint8List> file in land.files.entries)
        if (file.key.startsWith('data/')) file.key: jsonDecode(utf8.decode(file.value)),
    }, _shared);
    expect(land.land.members('biome', 'c:is_hot/overworld'), <String>{'minecraft:desert'});
    expect(land.land.members('block', 'c:stones'), <String>{'minecraft:stone'});
  });

  test('the index of the app is for its Minecraft and holds none of its files', () {
    final Map<String, Uint8List> bundle = repositoryBundle('..', 'land');
    expect(bundle.keys, unorderedEquals(<String>['index.json', VanillaLand.release, VanillaLand.shared]));
    expect((jsonDecode(utf8.decode(bundle['index.json']!)) as Json)['version'], minecraftVersion);
    expect(neoforgeVersion, startsWith('$minecraftVersion.'));
    expect(VanillaLand.offline(bundle).land.members('biome', 'c:is_mushroom'), contains('minecraft:mushroom_fields'));
    expect(VanillaLand.offline(bundle).featureTypes, containsAll(<String>['minecraft:tree', 'minecraft:template']));
  });
}
