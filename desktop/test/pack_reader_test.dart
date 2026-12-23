import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/pack_reader.dart';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('iris-pack-'));
  tearDown(() => work.deleteSync(recursive: true));

  /// Three times the size that one thread unpacks alone.
  Pack large() {
    final math.Random random = math.Random(3);
    Uint8List noise(int size) =>
        Uint8List(size)..setAll(0, List<int>.generate(9000, (_) => random.nextInt(256)));
    return Pack('large', <String, Uint8List>{
      'dimensions/large.json': encodeDocument(<String, Object?>{'name': 'Large'}),
      for (int i = 0; i < 24; i++) 'objects/$i.iob': noise(1 << 20),
      'images/empty.png': Uint8List(0),
    });
  }

  String write(Uint8List bytes) => (File('${work.path}/pack.zip')..writeAsBytesSync(bytes)).path;

  test('threads unpack the same files in the same order', () async {
    final Pack pack = large();
    final String path = write(pack.zip());
    for (final int threads in <int>[1, 2, 7]) {
      final Pack read = await readPack(path, 'pack.zip', threads: threads);
      expect(read.key, 'large');
      expect(read.files.keys, pack.files.keys);
      for (final MapEntry<String, Uint8List> file in pack.files.entries) {
        expect(listEquals(read.files[file.key], file.value), isTrue, reason: file.key);
      }
    }
  });

  test('a damaged or empty archive is refused', () async {
    final Uint8List zip = large().zip();
    zip.fillRange(zip.length ~/ 2, zip.length ~/ 2 + 40, 0);
    await expectLater(readPack(write(zip), 'pack.zip', threads: 3), throwsFormatException);
    await expectLater(readPack(write(Uint8List(0)), 'pack.zip'), throwsFormatException);
  });

  test('a folder keeps the place of every file and skips its Git data', () async {
    final Pack pack = Pack('one', <String, Uint8List>{
      'dimensions/one.json': encodeDocument(<String, Object?>{'name': 'One'}),
      'objects/deep/tree.iob': Uint8List.fromList(<int>[1, 2, 3]),
      for (int i = 0; i < 1600; i++) 'objects/$i.iob': Uint8List.fromList(<int>[i & 255, i >> 8]),
    });
    for (final MapEntry<String, Uint8List> file in pack.files.entries) {
      File('${work.path}/${file.key}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(file.value);
    }
    File('${work.path}/.git/objects/a').createSync(recursive: true);
    for (final int threads in <int>[1, 3]) {
      final (Pack read, Map<Uint8List, String> places) = await readPackFolder(work.path, threads: threads);
      expect(read.files, hasLength(pack.files.length));
      read.files.forEach((String name, Uint8List data) {
        expect(data, pack.files[name], reason: name);
        expect(places[data], '${work.path}/$name');
      });
    }
    Link('${work.path}/objects/other').createSync('${work.path}/dimensions');
    await expectLater(readPackFolder(work.path), throwsFormatException);
  }, skip: Platform.isWindows);
}
