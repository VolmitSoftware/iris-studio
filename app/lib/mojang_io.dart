import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'atlas.dart';
import 'bundle_io.dart';
import 'iris_release.dart';
import 'mojang_assets.dart';
import 'vanilla_land.dart';

/// Range requests through dart:io.
class IoRangeReader implements RangeReader {
  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    final HttpClient http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest request = await http.getUrl(url);
      request.followRedirects = false;
      if (start != null) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end ?? ''}');
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 30));
      final int expected = start == null ? HttpStatus.ok : HttpStatus.partialContent;
      if (response.statusCode != expected) {
        throw HttpException('${url.host} returned ${response.statusCode}', uri: url);
      }
      final BytesBuilder data = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.timeout(const Duration(seconds: 30))) {
        data.add(chunk);
      }
      return data.takeBytes();
    } finally {
      http.close(force: true);
    }
  }
}

/// One folder per Minecraft version, written atomically.
class DirectoryStore implements AssetStore {
  final Directory root;
  DirectoryStore(this.root);

  File _file(String key) {
    final String path = '${root.absolute.path}/$key';
    if (key.split('/').any((String part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException('Unsafe cache key $key');
    }
    return File(path);
  }

  @override
  Future<Uint8List?> read(String key) async {
    final File file = _file(key);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    final File file = _file(key);
    await file.parent.create(recursive: true);
    // Isolates share a pid and may fetch the same file at once.
    final File temp = File('${file.path}.$pid-${Random().nextInt(1 << 32)}.part');
    await temp.writeAsBytes(value, flush: true);
    await temp.rename(file.path);
  }
}

/// The media of [index], cached under `cache/<version>/spans`.
Future<MojangMedia> openMojangMedia(Directory cache, MediaIndex index) =>
    MojangAssets.load(index, IoRangeReader(), DirectoryStore(Directory('${cache.path}/${index.version}/spans')));

/// The land of [bundle] from the same cache.
Future<VanillaLand> openVanillaLand(Directory cache, Map<String, Uint8List> bundle) => VanillaLand.load(
  bundle,
  IoRangeReader(),
  DirectoryStore(Directory('${cache.path}/${MediaIndex.read(bundle).version}/spans')),
);

/// Minecraft media for command-line tools and tests in this repository,
/// cached in `<repository>/.cache/mojang`.
Future<MojangMedia> repositoryMedia(String repository) => openMojangMedia(
  Directory('$repository/.cache/mojang'),
  MediaIndex.read(repositoryBundle(repository, 'media')),
);

Future<Atlas> repositoryAtlas(String repository) async {
  final MojangMedia media = await repositoryMedia(repository);
  return Atlas(
    repositoryBundle(repository, 'iris/shapes'),
    media.textures,
    modelFiles: media.models,
    sourceLabel: 'Minecraft $minecraftVersion',
  );
}
