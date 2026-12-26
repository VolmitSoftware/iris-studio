import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/land_source.dart';
import 'package:iris_studio/pack.dart';

import 'iris_java.dart';
import 'preview_inputs.dart';

/// Runs the speed test of Iris in a process of its own, so that no preview waits for it.
class SpeedProcess implements SpeedWorker {
  final IrisJava java;
  final LandSource? lands;
  SpeedProcess(this.java, {this.lands});

  static final RegExp _progress = RegExp(r'^STUDIO_PROGRESS (\d\.\d+) (.+)$');
  Process? _process;

  /// Changes when a test starts or stops.
  Object _current = Object();

  @override
  void cancel() {
    _current = Object();
    _process?.kill(ProcessSignal.sigkill);
    _process = null;
  }

  @override
  Future<Json> speed(Pack pack, String dimension, Report report) async {
    cancel();
    final Object current = _current;
    void check() {
      if (!identical(current, _current)) throw const PreviewCancelled();
    }

    final PreviewInputs inputs = PreviewInputs();
    final Completer<void> ended = Completer<void>();
    final Directory folder = Directory((await Directory.systemTemp.createTemp('iris-speed-')).resolveSymbolicLinksSync());
    try {
      report('Copying files');
      final Map<String, Uint8List> land = await gatherLands(pack, lands);
      await inputs.prepare(pack, '${folder.path}/input', ended.future, check, null, lands: land);
      await java.check();
      check();
      report('Starting Iris');
      final Process process = await java.start(folder, 'SpeedTest', <String>[dimension], options: const <String>['-Diris.generation.meter=true']);
      process.stdin.done.ignore();
      if (identical(current, _current)) {
        _process = process;
      } else {
        process.kill(ProcessSignal.sigkill);
      }
      final IrisProblems problems = IrisProblems(folder.path);
      final int code = await readLines(process, (String line) {
        if (!identical(current, _current)) return;
        if (_progress.firstMatch(line) case final RegExpMatch step?) {
          report(step[2]!, double.parse(step[1]!));
        } else {
          problems.add(line);
        }
      });
      check();
      if (code != 0) throw StateError(problems.describe() ?? 'Iris stopped with exit code $code');
      return jsonDecode(await File('${folder.path}/preview.bin').readAsString()) as Json;
    } finally {
      if (identical(current, _current)) _process = null;
      ended.complete();
      await removeFolder(folder);
      await inputs.clear();
    }
  }
}
