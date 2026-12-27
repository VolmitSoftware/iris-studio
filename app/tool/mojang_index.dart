import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/entity_textures.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';

import 'bundle.dart';
import 'land_index.dart';

const List<String> _pictures = <String>['assets/minecraft/textures/block/', 'assets/minecraft/textures/item/'];
const List<String> _looks = <String>[
  'assets/minecraft/blockstates/', 'assets/minecraft/items/', 'assets/minecraft/models/block/', 'assets/minecraft/models/item/', //
];
const int _gap = 65536;

/// A file of the client jar and where its packed bytes lie.
typedef ClientFile = ({int start, int end, bool stored, Uint8List bytes});

/// The files of [jar] that [wanted] takes, unpacked and checked.
Map<String, ClientFile> clientFiles(Uint8List jar, bool Function(String name) wanted) {
  final ByteData data = ByteData.sublistView(jar);
  final Map<String, ClientFile> files = <String, ClientFile>{};
  final InputMemoryStream input = InputMemoryStream(jar);
  for (final ZipFileHeader entry in ZipDirectory().headers(input)) {
    final String name = entry.filename;
    if (!wanted(name)) continue;
    final int header = entry.localHeaderOffset;
    if (data.getUint32(header, Endian.little) != 0x04034b50) throw FormatException('Bad local header for $name');
    final int start =
        header + 30 + data.getUint16(header + 26, Endian.little) + data.getUint16(header + 28, Endian.little);
    final Uint8List raw = Uint8List.sublistView(jar, start, start + entry.compressedSize);
    final bool stored = entry.compressionMethod == 0;
    if (!stored && entry.compressionMethod != 8) throw FormatException('Unsupported compression for $name');
    final Uint8List bytes =
        stored ? raw : Uint8List.fromList(Inflate(raw, uncompressedSize: entry.uncompressedSize).getBytes());
    if (bytes.length != entry.uncompressedSize || getCrc32(bytes) != entry.crc32) {
      throw FormatException('Checksum mismatch for $name');
    }
    files[name] = (start: start, end: start + raw.length, stored: stored, bytes: bytes);
  }
  return files;
}

/// Where [wanted] files lie, joined into spans wherever fewer than 64 KiB of other data lie
/// between two of them. Names lose [root].
List<Object> clientSpans(Uint8List jar, Map<String, ClientFile> files, Iterable<String> wanted, String root) {
  final List<String> order = wanted.toList()
    ..sort((String a, String b) => files[a]!.start.compareTo(files[b]!.start));
  final List<List<String>> groups = <List<String>>[];
  for (final String name in order) {
    if (groups.isNotEmpty && files[name]!.start - files[groups.last.last]!.end <= _gap) {
      groups.last.add(name);
    } else {
      groups.add(<String>[name]);
    }
  }
  final List<Object> spans = <Object>[];
  for (final List<String> group in groups) {
    final int start = files[group.first]!.start, end = files[group.last]!.end;
    int at = start;
    final List<Object> rows = <Object>[];
    for (final String name in group) {
      final ClientFile file = files[name]!;
      rows.add(<Object>[name.substring(root.length), file.start - at, file.end - file.start, if (file.stored) 1]);
      at = file.end;
    }
    spans.add(<String, Object>{
      'start': start,
      'end': end,
      'sha256': sha256.convert(Uint8List.sublistView(jar, start, end)).toString(),
      'files': rows,
    });
  }
  return spans;
}

/// The media files of a client jar.
Map<String, Uint8List> indexClient({required String version, required Uri url, required Uint8List jar}) {
  final Map<String, ClientFile> files = clientFiles(jar, (String name) {
    if (entityFiles.contains(name)) return true;
    final String folder = name.substring(0, name.lastIndexOf('/') + 1);
    // Iris cannot trim armour.
    return name.endsWith('.png') && _pictures.contains(folder) ||
        name.endsWith('.json') && !name.endsWith('_trim.json') && _looks.contains(folder);
  });

  // Empty images are left out and renamed blocks point at the same bytes.
  final Map<String, Uint8List> images = Atlas.gameImages(<String, Uint8List>{
    for (final MapEntry<String, ClientFile> file in files.entries)
      if (file.key.endsWith('.png')) file.key: file.value.bytes,
  });
  String short(String name) => name.substring(MediaIndex.root.length);
  final Map<String, String> aliases = <String, String>{};
  final Set<String> wanted = <String>{for (final String name in files.keys) if (name.endsWith('.json')) name};
  for (final MapEntry<String, Uint8List> image in images.entries) {
    final String source = files.keys.firstWhere(
      (String name) => identical(files[name]!.bytes, image.value),
    );
    wanted.add(source);
    if (source != image.key) aliases[short(image.key)] = short(source);
  }

  final Map<String, Object> index = <String, Object>{
    'version': version,
    'url': '$url',
    'aliases': aliases,
    'spans': clientSpans(jar, files, wanted, MediaIndex.root),
  };
  return <String, Uint8List>{'index.json': utf8.encode(jsonEncode(index))};
}

/// Index the client of [minecraftVersion]. A matching jar in
/// .cache/mojang is used when there is one.
Future<void> main() async {
  const String version = minecraftVersion;
  if (!neoforgeVersion.startsWith('$version.')) {
    throw StateError('Set neoforgeVersion in tool/land_index.dart to a release for Minecraft $version');
  }
  final IoRangeReader http = IoRangeReader();
  Future<Map<String, dynamic>> json(Uri url) async => jsonDecode(utf8.decode(await http.get(url))) as Map<String, dynamic>;
  final Map<String, dynamic> manifest =
      await json(Uri.https('piston-meta.mojang.com', '/mc/game/version_manifest_v2.json'));
  final Map<String, dynamic> release = (manifest['versions'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((Map<String, dynamic> entry) => entry['id'] == version);
  final Map<String, dynamic> meta = await json(Uri.parse(release['url'] as String));
  final Map<String, dynamic> client = (meta['downloads'] as Map<String, dynamic>)['client'] as Map<String, dynamic>;
  final Uri url = Uri.parse(client['url'] as String);
  final File local = File('../.cache/mojang/$version/minecraft-client-$version.jar');
  final Uint8List jar = local.existsSync() ? local.readAsBytesSync() : await http.get(url);
  if (jar.length != client['size'] || sha1.convert(jar).toString() != client['sha1']) {
    throw FormatException('Not the Minecraft $version client');
  }
  final Map<String, Uint8List> media = indexClient(version: version, url: url, jar: jar);
  final Map<String, Uint8List> land = indexLand(version: version, url: url, jar: jar, loader: await http.get(neoforgeJar));
  saveBundle('media', media);
  saveBundle('land', land);
}
