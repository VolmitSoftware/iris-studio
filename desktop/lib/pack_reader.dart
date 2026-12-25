import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/zip.dart';

// Less work than this is done before another thread has started.
const int _byteShare = 8 << 20;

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
