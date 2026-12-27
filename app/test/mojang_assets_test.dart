import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/entity_textures.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:test/test.dart';

import '../tool/mojang_index.dart';

final Uri _client = Uri.parse('https://piston-data.mojang.com/v1/objects/abc/client.jar');
const String _textures = 'assets/minecraft/textures/';
const String _chest = '${_textures}entity/chest/normal.png';

Uint8List _png(int red, {int width = 16, int height = 16, int alpha = 255}) => im.encodePng(
  im.Image(width: width, height: height, numChannels: 4)..clear(im.ColorRgba8(red, 70, 90, alpha)),
);

Map<String, Uint8List> _files() => <String, Uint8List>{
  '${_textures}block/stone.png': _png(40),
  '${_textures}block/clear.png': _png(40, alpha: 0),
  '${_textures}block/quartz_pillar_side.png': _png(90),
  'assets/minecraft/blockstates/stone.json': utf8.encode('{"variants":{"é":1}}'),
  'net/minecraft/Main.class': Uint8List.fromList(List<int>.generate(90000, (int i) => i * 31 & 255)),
  _chest: _png(10, width: 64, height: 64),
  '${_textures}entity/pig.png': _png(10, width: 64, height: 64),
  '${_textures}item/clock.png': _png(20),
  '${_textures}item/old/clock.png': _png(21),
  'assets/minecraft/models/block/stone.json': utf8.encode('{"parent":"block/cube_all"}'),
  'assets/minecraft/models/item/clock.json': utf8.encode('{}'),
  'assets/minecraft/models/item/iron_boots_gold_trim.json': utf8.encode('{}'),
  'assets/minecraft/models/entity/pig.json': utf8.encode('{}'),
  'assets/minecraft/items/clock.json': utf8.encode('{"model":1}'),
};

Uint8List _jar({required bool stored}) {
  final Archive archive = Archive();
  for (final MapEntry<String, Uint8List> file in _files().entries) {
    final ArchiveFile entry = ArchiveFile.bytes(file.key, file.value);
    if (stored) entry.compression = CompressionType.none;
    archive.add(entry);
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

class _Mojang implements RangeReader {
  final Uint8List jar;
  int reads = 0, bytes = 0;
  bool offline = false;
  Completer<void>? gate;
  _Mojang(this.jar);

  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    reads++;
    expect(url, _client);
    await gate?.future;
    if (offline) throw const SocketException('offline');
    bytes += end! - start! + 1;
    return Uint8List.sublistView(jar, start, end + 1);
  }
}

class _Store implements AssetStore {
  final Map<String, Uint8List> data = <String, Uint8List>{};
  bool broken = false;
  @override
  Future<Uint8List?> read(String key) async => broken ? throw StateError('blocked') : data[key];
  @override
  Future<void> write(String key, Uint8List value) async => broken ? throw StateError('full') : data[key] = value;
}

void main() {
  test('the pinned index belongs to the Minecraft version Studio draws', () {
    final MediaIndex index = MediaIndex.read(repositoryBundle('..', 'media'));
    expect(index.version, minecraftVersion, reason: 'Run app/tool/mojang_index.dart');
    expect(index.url.host, endsWith('.mojang.com'));
    expect(index.spans.length, lessThan(12));
    expect(index.spans.fold<int>(0, (int sum, MediaSpan span) => sum + span.length), lessThan(2500000));
  });

  test('vanilla media has every block, item, entity sheet and model that Studio draws', () async {
    final MojangMedia media = await repositoryMedia('..');
    expect(media.textures.keys.where((String name) => name.startsWith('${_textures}block/')).length, greaterThan(900));
    expect(media.textures.keys.where((String name) => name.startsWith('${_textures}item/')).length, greaterThan(800));
    expect(media.textures.keys, containsAll(entityFiles));
    // The checks for resource packs would keep every file of the index.
    expect(Atlas.gameImages(Map<String, Uint8List>.of(media.textures)).keys, unorderedEquals(media.textures.keys));
    expect(media.models.length, greaterThan(2000));
    expect(jsonDecode(media.models['assets/minecraft/blockstates/stone.json']!), isA<Map<String, dynamic>>());
  });

  for (final bool stored in <bool>[false, true]) {
    group(stored ? 'stored files' : 'deflated files', () {
      late Uint8List jar;
      late MediaIndex index;
      setUp(() {
        jar = _jar(stored: stored);
        index = MediaIndex.read(indexClient(version: '9.9', url: _client, jar: jar));
      });

      test('only usable media is indexed, under the names Studio looks up', () async {
        final _Mojang mojang = _Mojang(jar);
        final MojangMedia media = await MojangAssets.load(index, mojang, _Store());
        final Map<String, Uint8List> files = _files();
        expect(media.textures.keys, unorderedEquals(<String>[
          '${_textures}block/stone.png',
          '${_textures}block/quartz_pillar_side.png',
          '${_textures}block/quartz_pillar.png',
          '${_textures}item/clock.png',
          _chest,
        ]));
        expect(media.textures['${_textures}block/stone.png'], files['${_textures}block/stone.png']);
        expect(media.textures['${_textures}block/quartz_pillar.png'], files['${_textures}block/quartz_pillar_side.png']);
        expect(media.textures['${_textures}block/clear.png'], isNull);
        expect(media.models, <String, String>{
          'assets/minecraft/blockstates/stone.json': '{"variants":{"é":1}}',
          'assets/minecraft/models/block/stone.json': '{"parent":"block/cube_all"}',
          'assets/minecraft/models/item/clock.json': '{}',
          'assets/minecraft/items/clock.json': '{"model":1}',
        });
        if (stored) expect(mojang.bytes, lessThan(files['net/minecraft/Main.class']!.length));
        expect(mojang.reads, index.spans.length);
      });

      test('spans are requested at the same time', () async {
        final _Mojang mojang = _Mojang(jar)..gate = Completer<void>();
        final Future<MojangMedia> media = MojangAssets.load(index, mojang, _Store());
        await pumpEventQueue();
        expect(mojang.reads, index.spans.length);
        mojang.gate!.complete();
        await media;
      });

      test('a warm cache makes no requests and a damaged span is fetched again', () async {
        final _Store store = _Store();
        await MojangAssets.load(index, _Mojang(jar), store);
        expect(store.data.keys, unorderedEquals(<String>[for (final MediaSpan span in index.spans) span.digest]));
        final _Mojang second = _Mojang(jar)..offline = true;
        final MojangMedia media = await MojangAssets.load(index, second, store);
        expect(second.reads, 0);
        expect(media.textures, hasLength(5));
        store.data[index.spans.first.digest] = Uint8List(8);
        final _Mojang third = _Mojang(jar);
        await MojangAssets.load(index, third, store);
        expect(third.reads, 1);
        expect(store.data[index.spans.first.digest], hasLength(index.spans.first.length));
      });

      test('changed remote bytes are refused and never stored', () async {
        final Uint8List changed = Uint8List.fromList(jar);
        changed[index.spans.first.start + 20] ^= 1;
        final _Store store = _Store();
        await expectLater(MojangAssets.load(index, _Mojang(changed), store), throwsFormatException);
        expect(store.data.keys, isNot(contains(index.spans.first.digest)));
      });

      test('an unreachable host fails and a blocked cache does not', () async {
        await expectLater(
          MojangAssets.load(index, _Mojang(jar)..offline = true, _Store()),
          throwsA(isA<SocketException>()),
        );
        final MojangMedia media = await MojangAssets.load(index, _Mojang(jar), _Store()..broken = true);
        expect(media.textures, hasLength(5));
      });
    });
  }

  test('an index may only point at Mojang', () {
    expect(
      () => MediaIndex.read(indexClient(version: '9.9', url: Uri.parse('https://example.com/client.jar'), jar: _jar(stored: true))),
      throwsFormatException,
    );
  });
}
