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
    final List<ZipEntry> entries = packEntries(archive);
    final int size = entries.fold<int>(0, (int sum, ZipEntry entry) => sum + entry.size);
    final int parts = math.max(1, math.min(threads ?? _threads, size ~/ _byteShare));
    if (parts == 1) {
      return Pack.open(<String, Uint8List>{
        for (final ZipEntry entry in entries) entry.name: entry.inflate(),
      }, filename: name);
    }

    // Consecutive groups preserve directory order, including trailing empty files.
    final groups = List.generate(parts, (_) => <ZipSlice>[]);
    int at = 0;
    for (final entry in entries) {
      groups[math.min(at * parts ~/ size, parts - 1)].add(entry.slice);
      at += entry.size;
    }
    final files = await Future.wait([
      for (final group in groups)
        if (group.isNotEmpty) _unpack(memory.address, length, group),
    ]);
    return Pack.open(<String, Uint8List>{for (final part in files) ...part}, filename: name);
  } finally {
    malloc.free(memory);
    file.closeSync();
  }
});

Future<Map<String, Uint8List>> _unpack(int address, int length, List<ZipSlice> entries) => Isolate.run(() {
  final archive = Pointer<Uint8>.fromAddress(address).asTypedList(length);
  return <String, Uint8List>{
    for (final entry in entries) entry.name: entry.inflateFrom(archive),
  };
});
