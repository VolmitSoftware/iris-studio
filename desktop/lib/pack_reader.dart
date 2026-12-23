import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/zip.dart';

// Less work than this is done before another thread has started.
const int _byteShare = 8 << 20, _fileShare = 500;

/// Every core but the one the interface runs on.
int get _threads => Platform.numberOfProcessors - 1;

/// Reads a pack from a ZIP.
Future<Pack> readPack(String path, String name, {int? threads}) => Isolate.run(() async {
  final RandomAccessFile file = File(path).openSync();
  final int length = file.lengthSync();
  // The threads unpack from the same copy of the archive.
  final Pointer<Uint8> memory = malloc<Uint8>(math.max(1, length));
  try {
    final Uint8List archive = memory.asTypedList(length);
    if (file.readIntoSync(archive) != length) throw FileSystemException('File changed while it was read', path);
    final int size = packEntries(archive).fold<int>(0, (int sum, ZipEntry entry) => sum + entry.size);
    final int parts = math.max(1, math.min(threads ?? _threads, size ~/ _byteShare));
    final List<Map<String, Uint8List>> files = parts == 1
        ? <Map<String, Uint8List>>[unzip(archive)]
        : await Future.wait(<Future<Map<String, Uint8List>>>[
            for (int part = 0; part < parts; part++) _unpack(memory.address, length, part, parts, size),
          ]);
    return Pack.open(
      <String, Uint8List>{for (final Map<String, Uint8List> part in files) ...part}, filename: name);
  } finally {
    malloc.free(memory);
    file.closeSync();
  }
});

Future<Map<String, Uint8List>> _unpack(int address, int length, int part, int parts, int size) => Isolate.run(() {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  int at = 0;
  for (final ZipEntry entry in packEntries(Pointer<Uint8>.fromAddress(address).asTypedList(length))) {
    if (math.min(at * parts ~/ size, parts - 1) == part) files[entry.name] = entry.inflate();
    at += entry.size;
  }
  return files;
});

/// Reads a pack from a folder, with the path of each file by its bytes.
Future<(Pack, Map<Uint8List, String>)> readPackFolder(String path, {int? threads}) => Isolate.run(() async {
  final List<String> names = <String>[];
  void visit(Directory folder) {
    for (final FileSystemEntity item in folder.listSync(followLinks: false)) {
      final String name = item.path.substring(path.length + 1).replaceAll(Platform.pathSeparator, '/');
      if (name.split('/').last == '.git') continue;
      checkPath(name);
      if (item is Directory) visit(item);
      if (item is File) names.add(name);
      if (item is Link) throw FormatException('Linked files are not supported: $name');
    }
  }

  visit(Directory(path));
  final int count = names.length, parts = math.max(1, math.min(threads ?? _threads, count ~/ _fileShare));
  final List<List<Uint8List>> found = await Future.wait(<Future<List<Uint8List>>>[
    for (int part = 0; part < parts; part++)
      _readFiles(path, names.sublist(count * part ~/ parts, count * (part + 1) ~/ parts)),
  ]);
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final Map<Uint8List, String> places = Map<Uint8List, String>.identity();
  for (final Uint8List data in found.expand((List<Uint8List> part) => part)) {
    final String name = names[files.length];
    files[name] = data;
    places[data] = '$path/$name'.replaceAll('/', Platform.pathSeparator);
  }
  return (Pack.open(files), places);
});

Future<List<Uint8List>> _readFiles(String path, List<String> names) =>
    Isolate.run(() => <Uint8List>[for (final String name in names) File('$path/$name').readAsBytesSync()]);
