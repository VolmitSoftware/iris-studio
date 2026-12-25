import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/engine.dart';
import 'package:iris_studio_desktop/iris_java.dart';

void main() {
  late Directory home;
  final Pack pack = Pack('test', <String, Uint8List>{});

  setUp(() async {
    home = await Directory.systemTemp.createTemp('iris-engine-test-');
    await File('${home.path}/runtime/bin/${Platform.isWindows ? 'javaw.exe' : 'java'}').create(recursive: true);
    await Directory('${home.path}/lib').create();
  });
  tearDown(() => home.delete(recursive: true));

  Future<Object> start() async {
    final Engine engine = Engine(home.path);
    expect(engine.installed, isTrue);
    try {
      await engine.models(pack, 'object');
    } catch (error) {
      return error;
    } finally {
      await engine.close();
    }
    return 'started';
  }

  test('an engine from another Iris is not started', () async {
    await File('${home.path}/lib/core-4.3.9.jar').create();
    expect(
      await start(),
      isA<EngineMismatch>().having(
        (EngineMismatch error) => '$error',
        'text',
        'The engine is Iris 4.3.9. Studio needs Iris $irisVersion.',
      ),
    );
  });

  test('an engine without an Iris version is not started', () async {
    expect('${await start()}', 'The engine is Iris unknown. Studio needs Iris $irisVersion.');
  });

  test("Studio's own Iris is started", () async {
    await File('${home.path}/lib/core-$irisVersion.jar').create();
    await File('${home.path}/lib/core-services-1.0.jar').create();
    // The empty file is no program, so starting it is what fails.
    expect(await start(), isA<ProcessException>());
  });
}
