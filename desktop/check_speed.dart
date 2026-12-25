import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/speed_run.dart';

import 'lib/iris_java.dart';
import 'lib/speed_process.dart';

/// Runs the speed test of the real Iris on a pack folder. What it names has to be in the pack, and stopping ends it.
/// Usage: `dart run check_speed.dart pack-folder`
Future<void> main(List<String> args) async {
  final SpeedProcess speed = SpeedProcess(IrisJava(File('../build/engine-path').readAsStringSync().trim()));
  final Directory folder = Directory(args.single);
  final Pack pack = Pack(folder.uri.pathSegments.lastWhere((String part) => part.isNotEmpty), <String, Uint8List>{
    for (final File file in folder.listSync(recursive: true).whereType<File>())
      if (file.path.substring(folder.path.length + 1) case final String path when path.contains('/') && !path.startsWith('.'))
        path: file.readAsBytesSync(),
  });
  final Stopwatch watch = Stopwatch()..start();

  Object? stopped;
  try {
    await speed.speed(pack, pack.key, (String step, [double? done]) {
      if ((done ?? 0) > 0) speed.cancel();
    });
  } on PreviewCancelled catch (error) {
    stopped = error;
  }
  if (stopped == null) throw StateError('The test did not stop');
  stdout.writeln('Stopped after ${watch.elapsed.inSeconds} s');

  watch.reset();
  String shown = '';
  final Json answer = await speed.speed(pack, pack.key, (String step, [double? _]) {
    if (step != shown) stdout.writeln('${watch.elapsed.inSeconds} s  ${shown = step}');
  });
  final SpeedRun run = SpeedRun.measured(answer, at: DateTime.now(), iris: irisCommit);
  stdout.writeln('${millisText(run.cost)} a chunk, ± ${millisText(run.spread)}, ${run.chunks} chunks, ${watch.elapsed.inSeconds} s');
  for (final SpeedKind kind in SpeedKind.values) {
    stdout.writeln('${kind.title}: ${run[kind].take(4).map((SpeedLine line) => '${line.name} ${millisText(line.cost)}').join(', ')}');
    for (final SpeedLine line in run[kind]) {
      if (kind != SpeedKind.stages && !pack.files.containsKey(line.file)) throw StateError('${line.name} is not in the pack');
    }
  }
}
