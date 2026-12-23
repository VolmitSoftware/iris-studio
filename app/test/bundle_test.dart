import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle.dart';
import 'package:test/test.dart';

void main() {
  Uint8List raw(String header, List<int> data) {
    final Uint8List names = utf8.encode(header);
    return Uint8List.fromList(<int>[
      ...(ByteData(4)..setUint32(0, names.length, Endian.little)).buffer.asUint8List(),
      ...names,
      ...data,
    ]);
  }

  test('files keep their names, order and bytes', () {
    final Map<String, Uint8List> files = readBundle(raw('[["b/é.json",2],["empty",0],["a",3]]', <int>[1, 2, 3, 4, 5]));
    expect(files.keys, <String>['b/é.json', 'empty', 'a']);
    expect(files['b/é.json'], <int>[1, 2]);
    expect(files['empty'], isEmpty);
    expect(files['a'], <int>[3, 4, 5]);
  });

  // Packs made from a bundle are compared file by file with identical().
  test('a file is the same object each time', () {
    final Map<String, Uint8List> files = readBundle(raw('[["a",3],["b",1]]', <int>[1, 2, 3, 4]));
    expect(files['a'], same(files['a']));
    expect(files.values.first, same(files['a']));
    expect(files['c'], isNull);
  });

  test('a cut or padded bundle is refused', () {
    final Uint8List whole = raw('[["a",3]]', <int>[1, 2, 3]);
    expect(() => readBundle(Uint8List.sublistView(whole, 0, whole.length - 1)), throwsFormatException);
    expect(() => readBundle(Uint8List.fromList(<int>[...whole, 0])), throwsFormatException);
    expect(() => readBundle(Uint8List(3)), throwsFormatException);
    expect(() => readBundle(raw('[["a",-1]]', <int>[])), throwsFormatException);
    expect(() => readBundle(raw('{"a":1}', <int>[])), throwsFormatException);
  });

  group('tool/bundles.py', () {
    late Directory work;
    setUp(() => work = Directory.systemTemp.createTempSync('bundles-'));
    tearDown(() => work.deleteSync(recursive: true));

    void run(String source, String target) {
      final ProcessResult result = Process.runSync('python3', <String>['-B', '../tool/bundles.py', source, target]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    test('a folder and a ZIP of it give the same bundle', () {
      final Directory source = Directory('${work.path}/source');
      File('${source.path}/deep/name.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"é":1}');
      File('${source.path}/tile').writeAsBytesSync(List<int>.generate(600, (int i) => i & 255));
      expect(
        Process.runSync('python3', <String>[
          '-c',
          'import sys,zipfile,pathlib\n'
              'root=pathlib.Path(sys.argv[1])\n'
              'with zipfile.ZipFile(sys.argv[2],"w",zipfile.ZIP_DEFLATED) as z:\n'
              '  [z.write(root/n,n) for n in ("tile","deep/name.json")]',
          source.path,
          '${work.path}/source.zip',
        ]).exitCode,
        0,
      );
      run(source.path, '${work.path}/folder.gz');
      run('${work.path}/source.zip', '${work.path}/zip.gz');
      final Uint8List folder = File('${work.path}/folder.gz').readAsBytesSync();
      expect(File('${work.path}/zip.gz').readAsBytesSync(), folder);
      final Map<String, Uint8List> files = readBundle(Uint8List.fromList(gzip.decode(folder)));
      expect(files.keys, <String>['deep/name.json', 'tile']);
      expect(utf8.decode(files['deep/name.json']!), '{"é":1}');
      expect(files['tile'], List<int>.generate(600, (int i) => i & 255));
    });
  });
}
