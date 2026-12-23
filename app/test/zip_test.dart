import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

/// One hand-made entry. The defaults describe a valid archive and each test
/// damages a single field.
class _Entry {
  final String name;
  final Uint8List data;
  final int method, mode, flags;
  final int? crc, size;
  final bool descriptor, zip64;
  final Uint8List? packed, rawName;
  _Entry(
    this.name,
    List<int> data, {
    this.method = 8,
    this.mode = 0x81a4,
    this.flags = 0,
    this.crc,
    this.size,
    this.descriptor = false,
    this.zip64 = false,
    this.packed,
    this.rawName,
  }) : data = Uint8List.fromList(data);
}

Uint8List _number(int value, int bytes) => Uint8List.fromList(<int>[
  for (int i = 0; i < bytes; i++) i < 6 ? (value ~/ math.pow(256, i)) & 255 : 0,
]);

Uint8List _archive(
  List<_Entry> entries, {
  List<int> prefix = const <int>[],
  String comment = '',
  bool zip64 = false,
}) {
  final BytesBuilder out = BytesBuilder()..add(prefix);
  final BytesBuilder directory = BytesBuilder();
  for (final _Entry e in entries) {
    final Uint8List name = e.rawName ?? utf8.encode(e.name);
    final Uint8List body =
        e.packed ??
        (e.method == 0
            ? e.data
            : Uint8List.fromList(Deflate(e.data).getBytes()));
    final int crc = e.crc ?? getCrc32(e.data), size = e.size ?? e.data.length;
    final int flags = e.flags | (e.descriptor ? 8 : 0);
    final int offset = out.length - prefix.length;
    out
      ..add(_number(0x04034b50, 4))
      ..add(_number(20, 2))
      ..add(_number(flags, 2))
      ..add(_number(e.method, 2))
      ..add(_number(0, 4))
      ..add(_number(e.descriptor ? 0 : crc, 4))
      ..add(_number(e.descriptor ? 0 : body.length, 4))
      ..add(_number(e.descriptor ? 0 : size, 4))
      ..add(_number(name.length, 2))
      ..add(_number(3, 2))
      ..add(name)
      ..add(<int>[1, 2, 3])
      ..add(body);
    if (e.descriptor) {
      out
        ..add(_number(0x08074b50, 4))
        ..add(_number(crc, 4))
        ..add(_number(body.length, 4))
        ..add(_number(size, 4));
    }
    final List<int> extra = e.zip64
        ? <int>[
            ..._number(1, 2),
            ..._number(24, 2),
            ..._number(size, 8),
            ..._number(body.length, 8),
            ..._number(offset, 8),
          ]
        : const <int>[];
    directory
      ..add(_number(0x02014b50, 4))
      ..add(_number(0x0314, 2))
      ..add(_number(20, 2))
      ..add(_number(flags, 2))
      ..add(_number(e.method, 2))
      ..add(_number(0, 4))
      ..add(_number(crc, 4))
      ..add(_number(e.zip64 ? 0xffffffff : body.length, 4))
      ..add(_number(e.zip64 ? 0xffffffff : size, 4))
      ..add(_number(name.length, 2))
      ..add(_number(extra.length, 2))
      ..add(_number(0, 6))
      ..add(_number(0, 2))
      ..add(_number(e.mode, 2))
      ..add(_number(e.zip64 ? 0xffffffff : offset, 4))
      ..add(name)
      ..add(extra);
  }
  final int start = out.length - prefix.length, length = directory.length;
  out.add(directory.takeBytes());
  if (zip64) {
    final int record = out.length - prefix.length;
    out
      ..add(_number(0x06064b50, 4))
      ..add(_number(44, 8))
      ..add(_number(45, 2))
      ..add(_number(45, 2))
      ..add(_number(0, 8))
      ..add(_number(entries.length, 8))
      ..add(_number(entries.length, 8))
      ..add(_number(length, 8))
      ..add(_number(start, 8))
      ..add(_number(0x07064b50, 4))
      ..add(_number(0, 4))
      ..add(_number(record, 8))
      ..add(_number(1, 4));
  }
  out
    ..add(_number(0x06054b50, 4))
    ..add(_number(0, 4))
    ..add(_number(zip64 ? 0xffff : entries.length, 2))
    ..add(_number(zip64 ? 0xffff : entries.length, 2))
    ..add(_number(zip64 ? 0xffffffff : length, 4))
    ..add(_number(zip64 ? 0xffffffff : start, 4))
    ..add(_number(comment.length, 2))
    ..add(utf8.encode(comment));
  return out.takeBytes();
}

Matcher _fails(String message) => throwsA(
  isA<FormatException>().having((FormatException e) => e.message, 'message', message),
);

void main() {
  final Uint8List text = utf8.encode('{"name": "${'forest ' * 90}"}');
  final Uint8List noise = Uint8List.fromList(
    List.generate(70000, (int i) => (i * i * 31 + i ~/ 7) & 255),
  );

  test('reads stored, deflated, empty and nested entries', () {
    final Uint8List bytes = _archive(<_Entry>[
      _Entry('pack/', const <int>[], method: 0, mode: 0x41ed),
      _Entry('pack/a.json', text),
      _Entry('pack/b/c.iob', noise, method: 0),
      _Entry('pack/empty', const <int>[], method: 0),
      _Entry('pack/empty-deflated', const <int>[]),
    ]);
    final Map<String, Uint8List> files = unzip(bytes);
    expect(files.keys, <String>[
      'pack/a.json',
      'pack/b/c.iob',
      'pack/empty',
      'pack/empty-deflated',
    ]);
    expect(files['pack/a.json'], text);
    expect(files['pack/b/c.iob'], noise);
    expect(files['pack/empty'], isEmpty);
    expect(files['pack/empty-deflated'], isEmpty);
  });

  test('takes sizes from the directory when a data descriptor follows', () {
    final Map<String, Uint8List> files = unzip(
      _archive(<_Entry>[
        _Entry('a.json', text, descriptor: true),
        _Entry('b.iob', noise, descriptor: true),
      ]),
    );
    expect(files['a.json'], text);
    expect(files['b.iob'], noise);
  });

  test('reads zip64 records, a comment and bytes before the archive', () {
    final Map<String, Uint8List> files = unzip(
      _archive(
        <_Entry>[_Entry('a.json', text, zip64: true), _Entry('b.iob', noise)],
        prefix: utf8.encode('#!/bin/sh\n'),
        comment: 'made by hand',
        zip64: true,
      ),
    );
    expect(files['a.json'], text);
    expect(files['b.iob'], noise);
  });

  test('decodes UTF-8 names and falls back to the DOS code page', () {
    final Map<String, Uint8List> files = unzip(
      _archive(<_Entry>[
        _Entry('notes/é.txt', text, flags: 0x800),
        _Entry('', text, rawName: Uint8List.fromList(<int>[0x82, 0x2e, 0x74])),
      ]),
    );
    expect(files.keys, <String>['notes/é.txt', 'é.t']);
  });

  test('rejects a wrong checksum and a wrong size', () {
    for (final int method in <int>[0, 8]) {
      expect(
        () => unzip(_archive(<_Entry>[_Entry('a', text, method: method, crc: 7)])),
        _fails('zip: CRC32 of a does not match'),
      );
      for (final int size in <int>[text.length - 1, text.length + 1, 0]) {
        expect(
          () =>
              unzip(_archive(<_Entry>[_Entry('a', text, method: method, size: size)])),
          _fails('zip: uncompressed size of a does not match'),
        );
      }
    }
  });

  test('stops inflating at the declared size', () {
    final Uint8List bomb = Uint8List.fromList(Deflate(Uint8List(40 << 20)).getBytes());
    final Stopwatch watch = Stopwatch()..start();
    expect(
      () => unzip(
        _archive(<_Entry>[
          _Entry(
            'a',
            const <int>[],
            size: 100,
            packed: bomb,
          ),
        ]),
      ),
      _fails('zip: uncompressed size of a does not match'),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('rejects links, duplicates, unsafe paths and an oversized pack', () {
    expect(
      () => unzip(_archive(<_Entry>[_Entry('a', text, mode: 0xa1ff)])),
      _fails('Links are not supported'),
    );
    expect(
      () => unzip(_archive(<_Entry>[_Entry('a', text), _Entry('a', text)])),
      _fails('Duplicate file: a'),
    );
    for (final String name in <String>[
      '../a',
      '/a',
      'a\\b',
      'C:/a',
      'a/.git/config',
      'a//b',
    ]) {
      expect(
        () => unzip(_archive(<_Entry>[_Entry(name, text)])),
        _fails('Unsafe pack path: $name'),
      );
    }
    expect(
      () => unzip(
        _archive(<_Entry>[
          _Entry('a', text, size: 300 << 20),
          _Entry('b', text, size: 300 << 20),
        ]),
      ),
      _fails('Expanded pack exceeds 512 MiB'),
    );
  });

  test('rejects other methods, encrypted entries and damaged archives', () {
    expect(
      () => unzip(_archive(<_Entry>[_Entry('a', text, method: 12)])),
      _fails('zip: unsupported compression method for a'),
    );
    expect(
      () => unzip(_archive(<_Entry>[_Entry('a', text, flags: 1)])),
      _fails('zip: wrong or missing password for a'),
    );
    for (final Uint8List junk in <Uint8List>[Uint8List(0), Uint8List(21), Uint8List(4000)]) {
      expect(
        () => unzip(junk),
        _fails('zip: end of central directory not found'),
      );
    }
    final Uint8List whole = _archive(<_Entry>[_Entry('a', text), _Entry('b', noise)]);
    for (int cut = 1; cut < whole.length; cut += 997) {
      expect(() => unzip(whole.sublist(cut)), throwsFormatException);
      expect(() => unzip(whole.sublist(0, cut)), throwsFormatException);
    }
    final math.Random random = math.Random(4);
    for (int i = 0; i < 400; i++) {
      final Uint8List copy = Uint8List.fromList(whole);
      copy[random.nextInt(copy.length)] ^= 1 + random.nextInt(255);
      try {
        unzip(copy);
      } on FormatException {
        // Any damage has to surface as a readable failure.
      }
    }
  });

  test('gives the same files as the archive package for its own output', () {
    final Archive archive = Archive()
      ..add(ArchiveFile.bytes('a.json', text))
      ..add(ArchiveFile.bytes('b/c.iob', noise));
    final Map<String, Uint8List> files = unzip(ZipEncoder().encodeBytes(archive));
    expect(files['a.json'], text);
    expect(files['b/c.iob'], noise);
  });

  test('writes archives that Python and the archive package can read', () {
    final Map<String, Uint8List> files = <String, Uint8List>{
      'pack/a.json': text,
      'pack/é/n.iob': noise,
      'pack/empty': Uint8List(0),
      'pack/random': Uint8List.fromList(
        List.generate(9000, (_) => math.Random(3).nextInt(256)),
      ),
    };
    final Uint8List bytes = writeZip(files, modified: DateTime(2026, 12, 22, 5, 44, 30));
    expect(unzip(bytes), files);
    final Archive decoded = ZipDecoder().decodeBytes(bytes, verify: true);
    expect(<String, Uint8List>{for (final ArchiveFile f in decoded) f.name: f.content}, files);

    final Directory folder = Directory.systemTemp.createTempSync('studio-zip-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final File source = File('${folder.path}/dart.zip')..writeAsBytesSync(bytes);
    final File target = File('${folder.path}/python.zip');
    final ProcessResult result = Process.runSync('python3', <String>[
      '-I',
      '-c',
      '''
import sys, zipfile
source = zipfile.ZipFile(sys.argv[1])
assert source.testzip() is None
target = zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED)
for item in source.infolist():
    assert item.date_time == (2026, 12, 22, 5, 44, 30), item.date_time
    assert item.external_attr >> 16 == 0o100644, item.external_attr
    target.writestr(item.filename, source.read(item))
with target.open('streamed', 'w', force_zip64=True) as out:
    out.write(b'large')
target.close()
''',
      source.path,
      target.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(unzip(target.readAsBytesSync()), <String, Uint8List>{
      ...files,
      'streamed': utf8.encode('large'),
    });
  });

  test('stores entries that deflate would enlarge', () {
    final math.Random random = math.Random(8);
    final Uint8List data = Uint8List.fromList(
      List.generate(5000, (_) => random.nextInt(256)),
    );
    final List<ZipEntry> entry = zipDirectory(writeZip(<String, Uint8List>{'a': data, 'b': text}));
    expect(<int>[for (final ZipEntry e in entry) e.method], <int>[0, 8]);
    expect(entry.first.packed, data.length);
  });
}
