import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/turn.dart';
import 'package:iris_studio/zip.dart';
import 'package:web/web.dart' as web;

// Each entry spends most of its time waiting for the browser.
const int _inFlight = 32;
// Starting a stream takes longer than inflating this much without one.
const int _streamed = 1024;
const int _gzipHead = 10, _gzipTail = 8;

/// Whether the first view of a pack reads the file.
bool isDocument(String name) =>
    name.endsWith('.json') && !name.startsWith('.') && !name.contains('/.');

/// Inflates a pack archive into one buffer, or only the [documents] or only
/// the other files.
Future<Parcel> readArchive(Uint8List archive, [bool? documents]) async {
  final List<ZipEntry> entries = <ZipEntry>[
    for (final ZipEntry entry in packEntries(archive))
      if (documents == null || isDocument(entry.name) == documents) entry,
  ];
  final Uint32List ends = Uint32List(entries.length);
  int total = 0;
  for (int i = 0; i < entries.length; i++) {
    ends[i] = total += entries[i].size;
  }
  final Uint8List bytes = Uint8List(total);
  await together(entries.length, (int i) async {
    final ZipEntry entry = entries[i];
    final Uint8List target = Uint8List.sublistView(
      bytes,
      ends[i] - entry.size,
      ends[i],
    );
    if (entry.method == 0 ||
        entry.size < _streamed ||
        !await _inflate(entry, target)) {
      target.setAll(0, entry.inflate());
    }
  });
  return Parcel(<String, dynamic>{
    'names': <String>[for (final ZipEntry entry in entries) entry.name],
  }, <TypedData>[ends, bytes]);
}

Future<Uint8List> writeArchive(Map<String, Uint8List> files) async {
  final List<String> names = files.keys.toList();
  final List<Uint8List?> packed = List<Uint8List?>.filled(names.length, null);
  await together(names.length, (int i) async {
    packed[i] = await _deflate(files[names[i]]!);
  });
  final ZipWriter writer = ZipWriter(DateTime.now());
  final Stopwatch turn = Stopwatch()..start();
  for (int i = 0; i < names.length; i++) {
    final Uint8List data = files[names[i]]!;
    final Uint8List? gzip = packed[i];
    if (gzip == null) {
      writer.deflate(names[i], data);
      if (turn.elapsedMilliseconds >= 8) {
        await nextTurn();
        turn.reset();
      }
    } else {
      final int end = gzip.length - _gzipTail;
      writer.add(
        names[i],
        data,
        Uint8List.sublistView(gzip, _gzipHead, end),
        ByteData.sublistView(gzip, end).getUint32(0, Endian.little),
      );
    }
  }
  return writer.finish();
}

/// Runs [work] for every index, with a pause so that events get their turn.
Future<void> together(int count, Future<void> Function(int index) work) async {
  final Stopwatch turn = Stopwatch()..start();
  int next = 0;
  Future<void> run() async {
    try {
      while (next < count) {
        await work(next++);
        if (turn.elapsedMilliseconds < 8) continue;
        await nextTurn();
        turn.reset();
      }
    } catch (_) {
      next = count;
      rethrow;
    }
  }

  await Future.wait<void>(
    <Future<void>>[for (int i = 0; i < _inFlight; i++) run()],
    eagerError: true,
  );
}

/// False when the entry needs a closer look. The gzip frame makes the browser
/// check the length and the CRC-32.
Future<bool> _inflate(ZipEntry entry, Uint8List target) async {
  final Uint8List frame = Uint8List(_gzipHead + entry.packed + _gzipTail)
    ..setAll(0, const <int>[31, 139, 8, 0, 0, 0, 0, 0, 0, 255])
    ..setAll(_gzipHead, entry.body);
  ByteData.sublistView(frame, _gzipHead + entry.packed)
    ..setUint32(0, entry.crc, Endian.little)
    ..setUint32(4, entry.size, Endian.little);
  final web.DecompressionStream stream = web.DecompressionStream('gzip');
  final web.ReadableStreamDefaultReader reader = _feed(
    stream.writable,
    stream.readable,
    frame,
  );
  int at = 0;
  try {
    while (true) {
      final web.ReadableStreamReadResult part = await reader.read().toDart;
      if (part.done) return at == target.length;
      final Uint8List data = (part.value! as JSUint8Array).toDart;
      // A small entry can expand to gigabytes.
      if (at + data.length > target.length) {
        reader.cancel().toDart.ignore();
        return false;
      }
      target.setAll(at, data);
      at += data.length;
    }
  } catch (_) {
    return false;
  }
}

/// The gzip stream of [data], or null when its frame is not the short one.
Future<Uint8List?> _deflate(Uint8List data) async {
  final web.CompressionStream stream = web.CompressionStream('gzip');
  final web.ReadableStreamDefaultReader reader = _feed(
    stream.writable,
    stream.readable,
    data,
  );
  final BytesBuilder out = BytesBuilder(copy: false);
  while (true) {
    final web.ReadableStreamReadResult part = await reader.read().toDart;
    if (part.done) break;
    out.add((part.value! as JSUint8Array).toDart);
  }
  final Uint8List bytes = out.takeBytes();
  return bytes.length > _gzipHead + _gzipTail && bytes[3] == 0 ? bytes : null;
}

web.ReadableStreamDefaultReader _feed(
  web.WritableStream input,
  web.ReadableStream output,
  Uint8List data,
) {
  final web.WritableStreamDefaultWriter writer = input.getWriter();
  // A failure also reaches the reader.
  writer.write(data.toJS).toDart.ignore();
  writer.close().toDart.ignore();
  return output.getReader() as web.ReadableStreamDefaultReader;
}

/// The gzip stream of [pieces], each made when the browser is ready for it.
Future<Uint8List> gzip(Iterable<Uint8List> pieces) async {
  final web.CompressionStream stream = web.CompressionStream('gzip');
  final web.WritableStreamDefaultWriter writer = stream.writable.getWriter();
  final web.ReadableStreamDefaultReader reader = stream.readable.getReader() as web.ReadableStreamDefaultReader;
  final BytesBuilder out = BytesBuilder(copy: false);
  Future<void> collect() async {
    while (true) {
      final web.ReadableStreamReadResult part = await reader.read().toDart;
      if (part.done) return;
      out.add((part.value! as JSUint8Array).toDart);
    }
  }

  final Future<void> packed = collect();
  final Stopwatch turn = Stopwatch()..start();
  try {
    for (final Uint8List piece in pieces) {
      await writer.ready.toDart;
      writer.write(piece.toJS).toDart.ignore();
      if (turn.elapsedMilliseconds < 8) continue;
      await nextTurn();
      turn.reset();
    }
  } catch (_) {
    packed.ignore();
    writer.abort().toDart.ignore();
    rethrow;
  }
  writer.close().toDart.ignore();
  await packed;
  return out.takeBytes();
}

/// The two archive jobs as messages between the page and its worker.
Future<Parcel> runArchive(String op, Parcel parcel) async {
  if (op == 'unzip') {
    final (Uint8List bytes, bool? documents) = parcel.toArchive();
    return readArchive(bytes, documents);
  }
  return Parcel(const <String, dynamic>{}, <TypedData>[
    await writeArchive(parcel.toFiles()),
  ]);
}
