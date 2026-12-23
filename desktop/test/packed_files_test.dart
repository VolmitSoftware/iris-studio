import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/packed_files.dart';

Future<Map<String, Uint8List?>> _echo(PackedFiles files) => Isolate.run(files.open);

void main() {
  test('files, gaps and views arrive in another isolate as they were', () async {
    final Uint8List whole = Uint8List.fromList(List<int>.generate(300, (int i) => i & 255));
    final Map<String, Uint8List?> files = <String, Uint8List?>{
      'a.json': Uint8List.fromList(<int>[1, 2, 3]),
      'removed.json': null,
      'empty': Uint8List(0),
      'objects/tree.iob': Uint8List.sublistView(whole, 40, 290),
      'last': Uint8List.fromList(<int>[9]),
    };
    final Map<String, Uint8List?> arrived = await _echo(PackedFiles(files));
    expect(arrived.keys, files.keys);
    expect(arrived, files);
    expect(whole[41], 41, reason: 'the sender keeps its files');
  });

  test('nothing is a valid set of files', () async {
    expect(await _echo(PackedFiles(const <String, Uint8List?>{})), isEmpty);
  });
}
