import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/iris_release.dart';

/// An engine linked from another Iris than Studio's own.
class EngineMismatch implements Exception {
  final String? version;
  const EngineMismatch(this.version);
  @override
  String toString() => 'The engine is Iris ${version ?? 'unknown'}. Studio needs Iris $irisVersion.';
}

/// The Java runtime and the Iris libraries that come with Studio.
class IrisJava {
  final String home;
  const IrisJava(this.home);

  // javaw keeps Windows from opening a console next to the editor.
  String get _program => '$home/runtime/bin/${Platform.isWindows ? 'javaw.exe' : 'java'}';
  bool get installed => File(_program).existsSync();

  Future<void> check() async {
    final RegExp core = RegExp(r'^core-(\d[0-9A-Za-z.+-]*)\.jar$');
    String? version;
    await for (final FileSystemEntity file in Directory('$home/lib').list()) {
      version ??= core.firstMatch(file.uri.pathSegments.last)?.group(1);
    }
    if (version != irisVersion) throw EngineMismatch(version);
  }

  /// Runs [main] of the probe with [folder] as its home, working and temporary folder.
  Future<Process> start(
    Directory folder,
    String main,
    List<String> arguments, {
    List<String> options = const <String>[],
    bool headless = true,
  }) => Process.start(_program, <String>[
    '--add-modules',
    'jdk.incubator.vector',
    '--enable-native-access=ALL-UNNAMED',
    '-Djava.awt.headless=$headless',
    if (Platform.isMacOS && Directory('$home/native').existsSync()) ...<String>[
      '-Djava.library.path=$home/native',
      '-Dflatlaf.nativeLibraryPath=$home/native',
      '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
    ],
    '-Duser.home=${folder.path}',
    '-Djava.io.tmpdir=${folder.path}',
    '-Diris.studio.registries=$home/lib/registries.json',
    ...options,
    '-cp',
    '$home/lib/*',
    'art.arcane.iris.probe.$main',
    ...arguments,
  ], workingDirectory: folder.path);
}

/// The lines in which Iris names a problem. A failed preview shows them.
class IrisProblems {
  static final RegExp _problem = RegExp('pack error|Error|exception|failed|Caused by', caseSensitive: false);
  final String folder;
  final List<String> _lines = <String>[];
  IrisProblems(this.folder);

  void add(String line) {
    if (_lines.length < 12 && _problem.hasMatch(line)) _lines.add(line.replaceAll(folder, '<preview>'));
  }

  void clear() => _lines.clear();

  /// The problems so far, with those of [trace] after them.
  String? describe([String trace = '']) {
    final IrisProblems all = IrisProblems(folder);
    // Iris can stumble over a broken pack before its check names the reason.
    final Iterable<String> pack = _lines.where((String line) => line.contains('pack error'));
    all._lines.addAll(pack.isEmpty ? _lines : pack);
    const LineSplitter().convert(trace).forEach(all.add);
    return all._lines.isEmpty ? null : all._lines.join('\n');
  }
}

/// Every line that [java] prints, in both streams, until it ends.
Future<int> readLines(Process java, void Function(String line) read) async {
  final bool trace = Platform.environment['IRIS_STUDIO_TRACE'] == '1';
  Future<void> drain(Stream<List<int>> stream) => stream
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .forEach((String line) {
        if (trace) stderr.writeln(line);
        read(line);
      });
  await Future.wait(<Future<void>>[drain(java.stdout), drain(java.stderr)]);
  return java.exitCode;
}

/// Removes the folder of a Java process that has ended.
Future<void> removeFolder(Directory folder) async {
  try {
    // A helper that Java started can still write into the folder for a moment.
    for (int retry = 0; await folder.exists(); retry++) {
      try {
        await folder.delete(recursive: true);
      } on FileSystemException catch (error) {
        if (retry >= 6 || !<int>[39, 66, 145].contains(error.osError?.errorCode)) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 40 << retry));
      }
    }
  } on FileSystemException catch (error) {
    stderr.writeln('Failed to remove temporary Iris preview: $error');
  }
}
