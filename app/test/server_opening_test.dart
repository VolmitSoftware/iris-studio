import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/server/server_connection.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_opening.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

import 'server_fake.dart';
import 'server_iris.dart';

Uint8List _text(String words) => Uint8List.fromList(utf8.encode(words));

void main() {
  late MemoryIris iris;
  late ServerHub hub;
  late ServerOpening opening;

  setUp(() {
    iris = MemoryIris(<String, Map<String, Uint8List>>{
      'pine-coast': <String, Uint8List>{
        'dimensions/pine-coast.json': _text('{}'),
        for (int i = 0; i < 1200; i++)
          'biomes/b$i.json': _text('{"name":"$i"}'),
      },
    });
    hub = pairedHub(iris);
    addTearDown(hub.dispose);
    opening = ServerOpening(
      hub,
      bothPaths.id,
      'pine-coast',
      read: (Uint8List bytes) async => unzip(bytes),
    );
  });

  test('a pack comes with its hashes and tells how far it is', () async {
    final List<(int, int)?> steps = <(int, int)?>[];
    opening = ServerOpening(
      hub,
      bothPaths.id,
      'pine-coast',
      read: (Uint8List bytes) async => unzip(bytes),
      changed: () => steps.add(opening.progress),
    );
    final (PackFiles files, Map<String, String> hashes) = await opening.run();
    expect(files.length, 1201);
    expect(hashes['biomes/b7.json'], hashOf(files['biomes/b7.json']!));
    expect(steps.last, (1201, 1201));
    expect(steps.length, greaterThan(2));
  });

  test('a break in the middle is waited for', () async {
    int asked = 0;
    iris.before = (int _, ApiRequest request) {
      if (!request.path.endsWith('/files') || ++asked != 2) return;
      unawaited(
        iris.network.serverLeaves().then(
          (void _) => Timer(
            const Duration(milliseconds: 5),
            iris.network.serverReturns,
          ),
        ),
      );
    };
    final (PackFiles files, Map<String, String> _) = await opening.run();
    expect(iris.network.streams.length, greaterThan(1));
    expect(files.length, 1201);
  });

  test('another press goes on with what has come', () async {
    int asked = 0;
    iris.before = (int _, ApiRequest request) {
      if (request.path.endsWith('/files') && ++asked == 3) opening.cancel();
    };
    await expectLater(opening.run(), throwsA(isA<NotWanted>()));
    final int here = opening.held.length;
    expect(here, greaterThan(0));
    final (PackFiles files, Map<String, String> _) = await opening.run();
    expect(files.length, 1201);
    expect(asked, lessThan(7));
  });

  test('a server that does not answer is not waited for', () async {
    await iris.network.serverLeaves();
    await expectLater(opening.run(), throwsFormatException);
  });

  test('a pack that is gone says so', () async {
    opening = ServerOpening(
      hub,
      bothPaths.id,
      'old',
      read: (Uint8List bytes) async => unzip(bytes),
    );
    await expectLater(
      opening.run(),
      throwsA(
        isA<FormatException>().having(
          (FormatException error) => error.message,
          'message',
          'This is no longer on the server.',
        ),
      ),
    );
  });
}
