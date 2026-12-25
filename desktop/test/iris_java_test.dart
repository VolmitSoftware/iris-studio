import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio_desktop/iris_java.dart';

void main() {
  test('Java gets the cache of tool/engine.sh and the libraries in its order', () async {
    final Directory home = Directory((await Directory.systemTemp.createTemp('iris-java-test-')).resolveSymbolicLinksSync());
    addTearDown(() => home.delete(recursive: true));
    final File java = File('${home.path}/runtime/bin/java');
    await java.create(recursive: true);
    await java.writeAsString('#!/bin/sh\nfor word in "\$@"; do echo "\$word"; done\n');
    expect((await Process.run('chmod', <String>['+x', java.path])).exitCode, 0);
    for (final String name in <String>['shared-1.jar', 'core-$irisVersion.jar', 'asm-9.5.jar', 'registries.json', 'training/dimensions/training.json']) {
      await File('${home.path}/lib/$name').create(recursive: true);
    }

    final IrisJava iris = IrisJava(home.path);
    await iris.check();
    final Process process = await iris.start(home, 'StudioServer', <String>['folder']);
    final List<String> words = const LineSplitter().convert(await process.stdout.transform(utf8.decoder).join());

    expect(words, contains('-XX:AOTCache=${home.path}/runtime/lib/studio.aot'));
    expect(words.sublist(words.indexOf('-cp')), <String>[
      '-cp',
      <String>['asm-9.5.jar', 'core-$irisVersion.jar', 'shared-1.jar'].map((String name) => '${home.path}/lib/$name').join(':'),
      'art.arcane.iris.probe.StudioServer',
      'folder',
    ]);
  }, skip: Platform.isWindows ? 'The recorded Java is a shell script.' : false);

  test("a failed preview shows the problems of Iris and not those of Java's cache", () {
    final IrisProblems problems = IrisProblems('/preview')
      ..add('[0.007s][error  ][aot] An error has occurred while processing the AOT cache. Run with -Xlog:aot for details.')
      ..add('pack error: biomes/plains.json');
    expect(problems.describe(), 'pack error: biomes/plains.json');
    problems.clear();
    problems.add('[0.007s][error][aot] Loading static archive failed.');
    expect(problems.describe(), isNull);
  });
}
