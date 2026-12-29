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

  /// The libraries in the order of the cache that tool/engine.sh makes. In another order Java starts without it.
  List<File> _libraries() => <File>[
    for (final FileSystemEntity file in Directory('$home/lib').listSync())
      if (file is File && file.path.endsWith('.jar')) file,
  ]..sort((File a, File b) => a.path.compareTo(b.path));

  Future<void> check() async {
    final RegExp core = RegExp(r'^core-(\d[0-9A-Za-z.+-]*)\.jar$');
    String? version;
    final List<File> libraries = _libraries();
    for (final File file in libraries) {
      version ??= core.firstMatch(file.uri.pathSegments.last)?.group(1);
    }
    if (version != irisVersion) throw EngineMismatch(version);
    if (Platform.isWindows) await _keepTimes(libraries);
  }

  // A ZIP has no time zone, but the cache only holds for libraries with the times of tool/engine.sh.
  static Future<void> _keepTimes(List<File> libraries) async {
    final DateTime built = DateTime.utc(2026);
    try {
      for (final File file in libraries) {
        if (!(await file.lastModified()).isAtSameMomentAs(built)) await file.setLastModified(built);
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Java starts without its cache: $error');
    }
  }

  /// Runs [main] of the probe with [folder] as its home, working and temporary folder.
  Future<Process> start(
    Directory folder,
    String main,
    List<String> arguments, {
    List<String> options = const <String>[],
  }) => launch(folder, <String>[
    '-XX:AOTCache=$home/runtime/lib/studio.aot',
    '--enable-native-access=ALL-UNNAMED',
    '-Djava.awt.headless=true',
    // Windows gives a program its own character set instead.
    '-Dstdout.encoding=UTF-8',
    '-Dstderr.encoding=UTF-8',
    if (Platform.isMacOS && Directory('$home/native').existsSync()) ...<String>[
      '-Djava.library.path=$home/native',
      '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
    ],
    '-Duser.home=${folder.path}',
    '-Djava.io.tmpdir=${folder.path}',
    '-Diris.studio.registries=$home/lib/registries.json',
    ...options,
    '-cp',
    _libraries().map((File file) => file.path).join(Platform.isWindows ? ';' : ':'),
    'art.arcane.iris.probe.$main',
    ...arguments,
  ]);

  Future<Process> launch(Directory folder, List<String> arguments) =>
      Process.start(_program, arguments, workingDirectory: folder.path);
}

/// The lines in which Iris names a problem. A failed preview shows them.
class IrisProblems {
  static const String _refusal = ' pack error: ';
  static final RegExp _problem = RegExp('Error|exception|failed|Caused by', caseSensitive: false),
      _frame = RegExp(r'^\s*(at |\.\.\. \d+ more|Suppressed: )'),
      // The marks of a log line, the package of an exception, and its class where only the message counts.
      _marks = RegExp(
        r'^(?:\s*\[[^\]]*\]:?\s*|Caused by: |(?:[a-z][\w$]*\.)+(?=[A-Z])|(?:IllegalState|IllegalArgument|Runtime|Completion|Execution|IO|UncheckedIO|JsonParse)Exception: )+',
      );
  // Java's own log, such as a cache that it cannot use.
  static final RegExp _log = RegExp(r'^\[[\d.,]+s\]\[');
  final String folder;
  // Iris can stumble over a broken pack before its check names the reason.
  final Set<String> _refusals = <String>{}, _lines = <String>{};
  IrisProblems(this.folder);

  void add(String line) {
    final int at = line.indexOf(_refusal);
    if (at >= 0) {
      _refusals.add(line.substring(at + _refusal.length).trim());
    } else if (_lines.length < 12 && _problem.hasMatch(line) && !_frame.hasMatch(line) && !_log.hasMatch(line)) {
      _lines.add(_words(line));
    }
  }

  /// [trace] without the failures that Java met while it cleaned up after the problem. They stand deeper, with causes of their own.
  static Iterable<String> _causes(String trace) sync* {
    int? cleaning;
    for (final String line in const LineSplitter().convert(trace)) {
      final String text = line.trimLeft();
      final int depth = line.length - text.length;
      if (cleaning != null && depth >= cleaning) continue;
      cleaning = text.startsWith('Suppressed: ') ? depth : null;
      if (cleaning == null) yield line;
    }
  }

  String _words(String line) => line.replaceAll('$folder/', '').replaceFirst(_marks, '').trim();

  void clear() {
    _refusals.clear();
    _lines.clear();
  }

  /// What is wrong, one problem to a line: what Iris has against the pack, or else what it logged and the cause of [trace].
  String? describe([String trace = '']) {
    if (_refusals.isNotEmpty) return _refusals.join('\n');
    final String? cause = _causes(trace).where((String line) => _problem.hasMatch(line) && !_frame.hasMatch(line)).lastOrNull;
    final Set<String> all = <String>{..._lines, if (cause != null) _words(cause)};
    return all.isEmpty ? null : all.join('\n');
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
