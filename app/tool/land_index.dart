import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/vanilla_land.dart';

import 'mojang_index.dart';

/// The NeoForge whose shared tags come along. It belongs to the Minecraft of the app.
const String neoforgeVersion = '26.4.1.4-beta';
final Uri neoforgeJar = Uri.https(
  'maven.neoforged.net', '/releases/net/neoforged/neoforge/$neoforgeVersion/neoforge-$neoforgeVersion-universal.jar', //
);

const String _types = 'net/minecraft/world/level/levelgen/feature/FeatureTypes.class', _version = 'version.json';
final RegExp _shared = RegExp(r'^data/c/tags/(?:block|worldgen/biome)/.+\.json$');
final RegExp _land = RegExp(r'^data/minecraft/(?:worldgen|dimension_type|tags/block|tags/worldgen)/.+\.json$');

/// Where the files that describe the land of Minecraft lie in a client jar, with its pack formats,
/// its types of features and the shared tags of [loader], a jar of NeoForge.
Map<String, Uint8List> indexLand({required String version, required Uri url, required Uint8List jar, required Uint8List loader}) {
  final Map<String, ClientFile> files = clientFiles(jar, (String name) => name == _types || name == _version || _land.hasMatch(name));
  final Json formats = (jsonDecode(utf8.decode(files[_version]!.bytes)) as Json)['pack_version'] as Json;
  final List<String> types = <String>[for (final String type in classTexts(files[_types]!.bytes)) 'minecraft:$type']..sort();
  if (!types.contains('minecraft:tree') || !types.contains('minecraft:ore')) throw const FormatException('No feature types in the client');
  return <String, Uint8List>{
    VanillaLand.release: utf8.encode(jsonEncode(<String, Object>{
      'data': formats['data_major'] as Object,
      'resource': formats['resource_major'] as Object,
      'features': types,
    })),
    'index.json': utf8.encode(jsonEncode(<String, Object>{
      'version': version,
      'url': '$url',
      'root': VanillaLand.root,
      'spans': clientSpans(jar, files, files.keys.where(_land.hasMatch), VanillaLand.root),
    })),
    VanillaLand.shared: _sharedTags(loader),
  };
}

/// The tags of blocks and biomes in a jar of NeoForge that mods of every loader use, by their path.
Uint8List _sharedTags(Uint8List jar) {
  final Map<String, ClientFile> files = clientFiles(jar, _shared.hasMatch);
  if (files.isEmpty) throw const FormatException('No shared tags in the loader');
  return utf8.encode(jsonEncode(<String, Object>{
    for (final String path in files.keys.toList()..sort())
      path: <String, Object?>{'values': (jsonDecode(utf8.decode(files[path]!.bytes)) as Json)['values']},
  }));
}

/// The texts that the code of a class uses.
List<String> classTexts(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  final Map<int, String> texts = <int, String>{};
  final List<int> used = <int>[];
  final int count = data.getUint16(8);
  int at = 10;
  for (int i = 1; i < count; i++) {
    final int tag = bytes[at];
    switch (tag) {
      case 1:
        final int length = data.getUint16(at + 1);
        texts[i] = utf8.decode(Uint8List.sublistView(bytes, at + 3, at + 3 + length), allowMalformed: true);
        at += 3 + length;
      case 8:
        used.add(data.getUint16(at + 1));
        at += 3;
      case 7 || 16 || 19 || 20:
        at += 3;
      case 15:
        at += 4;
      case 5 || 6:
        at += 9;
        i++;
      case 3 || 4 || 9 || 10 || 11 || 12 || 17 || 18:
        at += 5;
      default:
        throw FormatException('Unknown constant $tag');
    }
  }
  return <String>[for (final int text in used) texts[text]!];
}
