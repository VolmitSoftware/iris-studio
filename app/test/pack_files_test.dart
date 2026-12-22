import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/pack_files.dart';
import 'package:test/test.dart';

Uint8List _bytes(int value) => Uint8List.fromList(<int>[value & 255]);

bool _safe(String path) {
  try {
    checkPath(path);
    return true;
  } on FormatException catch (error) {
    expect(error.message, 'Unsafe pack path: $path');
    return false;
  }
}

// The rules as they were written before the scan.
bool _reference(String path) =>
    !(path.contains(RegExp(r'[\\:\x00-\x1f]')) ||
        path
            .split('/')
            .any(
              (String s) =>
                  s.isEmpty ||
                  s == '.' ||
                  s == '..' ||
                  s.toLowerCase() == '.git' ||
                  s.toLowerCase() == 'service-account.json' ||
                  s.endsWith('.') ||
                  s.endsWith(' '),
            ));

void main() {
  test('accepts the same paths as the plain rules', () {
    const List<String> parts = <String>[
      'a', '.', '..', '.git', '.GiT', '.gitx', 'service-account.json',
      'Service-Account.JSON', 'b.', 'c ', '', r'd\e', 'f:g', 'h\x1f', 'é.json',
    ];
    int refused = 0;
    for (final String a in parts) {
      for (final String b in parts) {
        for (final String path in <String>[a, '$a/$b', 'x/$a/$b', '$a$b']) {
          expect(_safe(path), _reference(path), reason: path);
          if (!_reference(path)) refused++;
        }
      }
    }
    expect(refused, greaterThan(300));
  });

  test('random changes equal a plain map and never alter earlier versions', () {
    final Random random = Random(4);
    final Map<String, Uint8List> plain = <String, Uint8List>{
      for (int i = 0; i < 700; i++) 'base/$i.json': _bytes(i),
    };
    PackFiles files = PackFiles(plain);
    final List<(PackFiles, Map<String, Uint8List>)> versions =
        <(PackFiles, Map<String, Uint8List>)>[];
    for (int turn = 0; turn < 900; turn++) {
      final Map<String, Uint8List?> changes = <String, Uint8List?>{
        for (int n = random.nextInt(4); n >= 0; n--)
          '${random.nextBool() ? "base" : "new"}/${random.nextInt(720)}.json':
              random.nextInt(3) == 0 ? null : _bytes(random.nextInt(256)),
      };
      final PackFiles before = files;
      files = files.change(changes);
      changes.forEach((String path, Uint8List? data) {
        data == null ? plain.remove(path) : plain[path] = data;
      });
      expect(files.length, plain.length);
      final Set<String> moved = files.difference(before);
      expect(before.difference(files), moved);
      expect(
        moved,
        <String>{
          for (final String path in changes.keys)
            if (!identical(before[path], files[path])) path,
        },
      );
      if (turn % 90 == 0) {
        versions.add((files, Map<String, Uint8List>.of(plain)));
      }
    }
    for (final (PackFiles saved, Map<String, Uint8List> expected) in versions) {
      expect(saved.keys.toSet(), expected.keys.toSet());
      expect(saved.keys.length, saved.length);
      for (final String path in expected.keys) {
        expect(saved[path], same(expected[path]));
      }
      expect(files.difference(saved), saved.difference(files));
    }
  });

  test('an edit checks only the path it adds', () {
    final PackFiles files = PackFiles(<String, Uint8List>{
      'biomes/One.json': _bytes(1),
      'biomes/two.json': _bytes(2),
    });
    Matcher duplicate(String name) => throwsA(
      isA<FormatException>().having(
        (FormatException e) => e.message,
        'message',
        'Duplicate path: $name',
      ),
    );
    expect(
      () => files.change(<String, Uint8List?>{'biomes/one.json': _bytes(3)}),
      duplicate('biomes/one.json'),
    );
    final PackFiles added = files.change(<String, Uint8List?>{
      'biomes/three.json': _bytes(3),
    });
    expect(
      () => added.change(<String, Uint8List?>{'biomes/THREE.json': _bytes(3)}),
      duplicate('biomes/THREE.json'),
    );
    expect(
      () => files.change(<String, Uint8List?>{'../x': _bytes(3)}),
      throwsFormatException,
    );
    expect(
      () => PackFiles(<String, Uint8List>{'a': _bytes(1), 'A': _bytes(1)}),
      duplicate('A'),
    );
    final PackFiles renamed = files.change(<String, Uint8List?>{
      'biomes/One.json': null,
      'biomes/one.json': _bytes(1),
    });
    expect(renamed.keys, unorderedEquals(<String>['biomes/one.json', 'biomes/two.json']));
    expect(files.change(const <String, Uint8List?>{}), same(files));
    expect(PackFiles(files), same(files));
    expect(() => files['x'] = _bytes(1), throwsUnsupportedError);
  });
}
