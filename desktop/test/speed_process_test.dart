import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/iris_java.dart';
import 'package:iris_studio_desktop/speed_process.dart';

final Pack _pack = (Creation(Foundation.blank)
      ..key = 'test'
      ..name = 'Test')
    .build();

/// An engine whose Java is [script]. It runs in the folder of the test and tells where that is.
Future<(SpeedProcess, File)> _engine(String script) async {
  final Directory home = Directory((await Directory.systemTemp.createTemp('iris-speed-test-')).resolveSymbolicLinksSync());
  addTearDown(() => home.delete(recursive: true));
  final File java = File('${home.path}/runtime/bin/java'), place = File('${home.path}/place');
  await java.create(recursive: true);
  await java.writeAsString('#!/bin/sh\npwd > "${place.path}"\necho "\$@" >> "${place.path}"\n$script\n');
  expect((await Process.run('chmod', <String>['+x', java.path])).exitCode, 0);
  await File('${home.path}/lib/core-$irisVersion.jar').create(recursive: true);
  return (SpeedProcess(IrisJava(home.path)), place);
}

void main() {
  test('Iris measures the dimension and tells how far it is', () async {
    final (SpeedProcess speed, File place) = await _engine(
      'test -f input/dimensions/test.json || exit 3\n'
      'echo "STUDIO_PROGRESS 0.25 Warm-up"\n'
      'echo "STUDIO_PROGRESS 0.5 Round 1 of 3"\n'
      "echo '{\"dimension\":\"test\"}' > preview.bin",
    );
    final List<(String, double?)> told = <(String, double?)>[];
    final Json answer = await speed.speed(_pack, 'test', (String step, [double? done]) => told.add((step, done)));

    expect(answer, <String, dynamic>{'dimension': 'test'});
    expect(told.where(((String, double?) each) => each.$2 != null), containsAllInOrder(<(String, double?)>[('Warm-up', .25), ('Round 1 of 3', .5)]));
    final List<String> lines = const LineSplitter().convert(await place.readAsString());
    expect(lines.last, allOf(contains('-Diris.generation.meter=true'), endsWith('art.arcane.iris.probe.SpeedTest test')));
    expect(await Directory(lines.first).exists(), isFalse);
  });

  test('a pack that Iris refuses says why', () async {
    final (SpeedProcess speed, File _) = await _engine('echo "[speed] pack error: regions/nowhere.json is missing"\nexit 1');
    await expectLater(
      speed.speed(_pack, 'test', (String _, [double? _]) {}),
      throwsA(isA<StateError>().having((StateError error) => error.message, 'message', 'regions/nowhere.json is missing')),
    );
  });

  test('stopping ends the process and removes its folder', () async {
    final (SpeedProcess speed, File place) = await _engine('echo "STUDIO_PROGRESS 0.1 Warm-up"\nexec sleep 60');
    final Future<Json> running = speed.speed(_pack, 'test', (String _, [double? done]) {
      if (done == .1) speed.cancel();
    });
    await expectLater(running, throwsA(isA<PreviewCancelled>()));
    expect(await Directory(const LineSplitter().convert(await place.readAsString()).first).exists(), isFalse);
  });
}
