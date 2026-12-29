import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/land_source.dart';
import 'package:iris_studio/pack.dart';

import 'iris_java.dart';
import 'preview_inputs.dart';
import 'process_noise.dart';

/// The worlds of one project. Views of the same pack and seed share a world,
/// and a process stays warm when the pack or the seed changes. A request
/// without a seed is about the pack alone.
class IrisWorlds {
  final IrisJava java;
  final PreviewInputs inputs;

  /// Where Iris keeps finished tiles and water plans for the next start.
  final Directory? cache;

  /// Where the land from other dimensions comes from.
  LandSource? lands;
  final List<_WorldProcess> _processes = <_WorldProcess>[];
  final Set<Future<void>> _ending = <Future<void>>{};
  final Map<int, _WorldProcess> _maps = <int, _WorldProcess>{};
  Completer<void> _freed = Completer<void>();
  int _views = 0;

  IrisWorlds(this.java, this.inputs, {this.cache});

  WorldView view() => WorldView._(this, 'v${++_views}');

  /// Opens a world ahead of its first view, unless every process is busy or at rest.
  void warm(Pack pack, int seed) {
    if (_processes.isEmpty) {
      _start()
        ..open(pack, seed)
        ..warm();
    } else if (_processes.any((_WorldProcess process) => process.world != null)) {
      _open(pack, seed)?.warm();
    }
  }

  /// Asks for noise or land, which needs no open world. [request] is a line of [ProcessNoise] for [pack]. Null once the
  /// process that knew the pack is gone.
  Future<String?> maps(int pack, Uint8List request) {
    final _WorldProcess? known = _maps[pack];
    if (known == null || !known.over) return (_maps[pack] ??= _processes.firstOrNull ?? _start()).maps(pack, request);
    _maps.remove(pack);
    return Future<String?>.value();
  }

  /// Nobody asks for these packs any more.
  void forget(Iterable<int> packs) {
    for (final int pack in packs) {
      final _WorldProcess? process = _maps.remove(pack);
      if (process != null && !process.over) process.maps(pack, ProcessNoise.forget(pack)).ignore();
    }
  }

  Future<void> close() async {
    for (final _WorldProcess process in List<_WorldProcess>.of(_processes)) {
      process.end();
    }
    await Future.wait(_ending);
  }

  _WorldProcess? get _idle => _processes.where((_WorldProcess process) => process.runs.isEmpty).firstOrNull;

  _WorldProcess? _open(Pack pack, int? seed) =>
      _processes.where((_WorldProcess process) => process.holds(pack, seed)).firstOrNull ??
      (_idle?..open(pack, seed));

  Future<_WorldProcess> _acquire(Pack pack, int? seed) async {
    // After an edit the other views stop a moment after the first one, and
    // their warm process is worth more than a cold one of its own.
    final Stopwatch waited = Stopwatch()..start();
    while (_processes.isNotEmpty) {
      final _WorldProcess? process = _open(pack, seed);
      if (process != null) return process;
      final Duration left = const Duration(milliseconds: 250) - waited.elapsed;
      if (left <= Duration.zero) break;
      await _freed.future.timeout(left, onTimeout: () {});
    }
    return _start()..open(pack, seed);
  }

  _WorldProcess _start() {
    final _WorldProcess process = _WorldProcess(this);
    _processes.add(process);
    final Future<void> end = process.ended;
    _ending.add(end);
    unawaited(end.whenComplete(() => _ending.remove(end)));
    return process;
  }

  void _free() {
    final Completer<void> waiting = _freed;
    _freed = Completer<void>();
    waiting.complete();
  }
}

/// A view asks for one thing at a time. A new request ends the one before.
class WorldView {
  final IrisWorlds _worlds;
  final String name;
  _Run? _run;
  Completer<Never>? _stopped;
  ({_World world, String command, Object frame})? _partial;

  WorldView._(this._worlds, this.name);

  bool get running => _stopped != null;

  /// [partial] marks an answer that Iris may repeat. It then only says so.
  /// [take] gets the parts that come before the answer, one at a time.
  Future<T> request<T extends Object>(
    Pack pack,
    int? seed,
    String command,
    Report? report,
    Future<T> Function(String folder, Uint8List bytes) decode, {
    bool Function(T answer)? partial,
    RegionTake? take,
  }) {
    stop();
    final Completer<Never> stopped = _stopped = Completer<Never>();
    void check() {
      if (!identical(_stopped, stopped)) throw const PreviewCancelled();
    }

    Timer? limit;
    void wait() {
      limit?.cancel();
      limit = Timer(const Duration(minutes: 5), () {
        _run?.world.failed = true;
        if (!stopped.isCompleted) {
          stopped.completeError(TimeoutException('This view took longer than five minutes. Try a smaller one or inspect the pack.'));
        }
      });
    }

    Future<T> answer() async {
      // Iris names answers by view, so the last answer has to be out first.
      await _run?.ended;
      check();
      final _WorldProcess process = await _worlds._acquire(pack, seed);
      check();
      final ({_World world, String command, Object frame})? last = _partial;
      _partial = null;
      final bool known = last != null && last.command == command && identical(last.world, process.world);
      final _Run run = _run = process.run(this, known ? '$command known' : command, report, take == null ? null : (Uint8List part) async {
        wait();
        await take(part);
      });
      final bool changed = await run.answer;
      check();
      final T result;
      if (changed) {
        report?.call('Rendering preview');
        final String folder = '${process.folder.path}/$name';
        result = await decode(folder, await File('$folder/preview.bin').readAsBytes());
        check();
      } else {
        if (last?.frame case final T frame) {
          result = frame;
        } else {
          throw const FormatException('Missing partial water preview');
        }
      }
      if (partial?.call(result) ?? false) _partial = (world: run.world, command: command, frame: result);
      return result;
    }

    wait();
    return Future.any(<Future<T>>[answer(), stopped.future])
        .onError((Object error, StackTrace stack) {
          // The files of a stopped answer can be gone already.
          Error.throwWithStackTrace(identical(_stopped, stopped) ? error : const PreviewCancelled(), stack);
        })
        .whenComplete(() {
          limit?.cancel();
          if (identical(_stopped, stopped)) stop();
        });
  }

  void stop() {
    final Completer<Never>? stopped = _stopped;
    _stopped = null;
    _run?.stop();
    if (stopped != null && !stopped.isCompleted) {
      stopped.future.ignore();
      stopped.completeError(const PreviewCancelled());
    }
  }
}

class _World {
  final String name;
  final Pack pack;
  final int seed;
  final Completer<void> _loaded = Completer<void>();
  late final Future<void> opened;
  bool failed = false;
  String status = '';
  _World(this.name, this.pack, this.seed);

  /// Ends once Iris no longer reads the shared input.
  Future<void> get loaded => _loaded.future;
  void release() {
    if (!_loaded.isCompleted) _loaded.complete();
  }
}

class _Run {
  final _WorldProcess process;
  final WorldView view;
  final _World world;
  final Report? _report;
  final RegionTake? _take;
  final Completer<bool> _answer = Completer<bool>();
  final Completer<void> _ended = Completer<void>();
  bool sent = false, stopped = false;
  _Run(this.process, this.view, this.world, this._report, this._take) {
    _answer.future.ignore();
  }

  /// True for a new answer, false when it equals the last one.
  Future<bool> get answer => _answer.future;

  /// Iris is done with this request, whatever came of it.
  Future<void> get ended => _ended.future;

  void report(String message, [double? fraction]) {
    if (!stopped && message.isNotEmpty) _report?.call(message, fraction);
  }

  /// Iris waits with the next part until this one is taken.
  Future<void> part() async {
    try {
      final Uint8List bytes = await File('${process.folder.path}/${view.name}/preview.bin').readAsBytes();
      if (stopped) return;
      await _take!(bytes);
      if (!stopped) process._process!.stdin.writeln('more ${view.name}');
    } catch (error, stack) {
      if (!_answer.isCompleted) _answer.completeError(error, stack);
    }
  }

  void end({bool changed = true, Object? error}) {
    if (_ended.isCompleted) return;
    _ended.complete();
    if (_answer.isCompleted) return;
    if (error == null) {
      _answer.complete(changed);
    } else {
      _answer.completeError(error);
    }
  }

  void stop() {
    if (stopped || _ended.isCompleted) return;
    stopped = true;
    process.stop(this);
  }
}

class _WorldProcess {
  final IrisWorlds worlds;
  final Map<String, _Run> runs = <String, _Run>{};
  final Map<String, _World> _loading = <String, _World>{};
  final Map<int, Completer<String?>> _asked = <int, Completer<String?>>{};
  final Completer<void> _started = Completer<void>();
  final Completer<void> _ended = Completer<void>();
  late final Future<Process> _java = _launch();
  late IrisProblems _problems;
  Directory? _folder;
  Process? _process;
  _World? world;
  Timer? _rest;
  Timer? _patience;
  int _count = 0;
  bool _over = false;

  _WorldProcess(this.worlds) {
    _started.future.ignore();
    _java.ignore();
    _pause();
  }

  Future<void> get ended => _ended.future;
  bool get over => _over;
  Directory get folder => _folder!;

  bool holds(Pack pack, int? seed) =>
      world != null && !world!.failed && identical(world!.pack, pack) && (seed == null || world!.seed == seed);

  Future<Process> _launch() async {
    try {
      final Directory folder = _folder = await Directory.systemTemp.createTemp('iris-preview-');
      _problems = IrisProblems(folder.path);
      final Directory home = await Directory('${folder.path}/home').create();
      await worlds.java.check();
      _checkAlive();
      final Process java = _process = await worlds.java.start(
        home,
        'StudioServer',
        <String>[folder.path],
        options: <String>[if (worlds.cache case final Directory cache) '-Diris.studio.cache=${cache.path}'],
      );
      java.stdin.done.ignore();
      unawaited(readLines(java, _line).then((int code) => _exit(code)));
      _checkAlive();
      // Iris refuses a folder that already has worlds in it.
      await _started.future;
      return java;
    } catch (error) {
      if (_process == null) _exit(0, error);
      rethrow;
    }
  }

  Future<String?> maps(int pack, Uint8List request) async {
    final Completer<String?> answer = _asked[pack] = Completer<String?>();
    final Process java;
    try {
      java = await _java;
    } on PreviewCancelled {
      return null;
    }
    java.stdin.add(request);
    return answer.future;
  }

  void _checkAlive() {
    if (_over) {
      _quit();
      throw const PreviewCancelled();
    }
  }

  /// Without its input Iris removes its folder and ends, also when Studio is gone by then.
  void _quit() {
    if (_process case final Process java?) {
      java.stdin.close().ignore();
      _patience ??= Timer(const Duration(seconds: 5), () => java.kill(ProcessSignal.sigkill));
    }
  }

  void open(Pack pack, int? seed) {
    final _World next = world = _World('w${++_count}', pack, seed ?? world?.seed ?? 0);
    next.opened = _open(next)..ignore();
  }

  /// Lets Iris get ready for land, which it does for the first view of it otherwise.
  void warm() {
    final _World target = world!;
    target.opened.then((_) {
      if (identical(world, target)) _process!.stdin.writeln('warm');
    }).ignore();
  }

  Future<void> _open(_World next) async {
    void report(String message, [double? fraction]) => _report(next, message, fraction);
    try {
      final Future<Process> starting = _java;
      report('Loading terrain');
      final Process java = await starting;
      final String place = '${folder.path}/${next.name}';
      await Directory(place).create();
      final Map<String, Uint8List> lands = await gatherLands(next.pack, worlds.lands);
      await worlds.inputs.prepare(next.pack, '$place/input', next.loaded, () {
        if (_over || !identical(world, next)) throw const PreviewCancelled();
      }, report, lands: lands);
      if (_over || !identical(world, next)) throw const PreviewCancelled();
      _problems.clear();
      _loading[next.name] = next;
      java.stdin.writeln('open ${next.name} ${base64Url.encode(utf8.encode(next.pack.key))} ${next.seed}');
    } catch (_) {
      next.failed = true;
      next.release();
      rethrow;
    }
  }

  void _report(_World target, String message, [double? fraction]) {
    target.status = message;
    // A progress callback can cancel a view and remove its run immediately.
    for (final _Run run in List<_Run>.of(runs.values)) {
      if (identical(run.world, target)) run.report(message, fraction);
    }
  }

  _Run run(WorldView view, String command, Report? report, RegionTake? take) {
    _rest?.cancel();
    final _Run run = runs[view.name] = _Run(this, view, world!, report, take)..report(world!.status);
    unawaited(_send(run, command));
    return run;
  }

  Future<void> _send(_Run run, String command) async {
    try {
      await run.world.opened;
      final Process java = await _java;
      if (run.stopped) return;
      run.sent = true;
      java.stdin.writeln('run ${run.view.name} $command');
    } catch (error) {
      _finish(run, error: error);
    }
  }

  void stop(_Run run) {
    if (!run.sent) {
      _finish(run, error: const PreviewCancelled());
      return;
    }
    _process!.stdin.writeln('stop ${run.view.name}');
    // Iris answers a stop at once, whatever it generates.
    unawaited(run.ended.timeout(const Duration(seconds: 20), onTimeout: end));
  }

  void _finish(_Run run, {bool changed = true, Object? error}) {
    if (identical(runs[run.view.name], run)) runs.remove(run.view.name);
    run.end(changed: changed, error: error);
    if (runs.isEmpty && !_over) _pause();
    worlds._free();
  }

  /// An unused world gives its memory back. One warm process stays.
  void _pause() {
    _rest?.cancel();
    _rest = Timer(const Duration(minutes: 3), () {
      if (runs.isNotEmpty) return;
      if (worlds._processes.length > 1) {
        end();
      } else if (world != null) {
        world = null;
        _process?.stdin.writeln('close');
      }
    });
  }

  void _line(String line) {
    if (_over) return;
    if (line.startsWith(ProcessNoise.reply)) {
      _asked.remove(ProcessNoise.packOf(line))?.complete(line);
      return;
    }
    final List<String> words = line.split(' ');
    final String target = words.length > 1 ? words[1] : '';
    final _Run? run = runs[target];
    switch (words.first) {
      case 'STUDIO_STARTED':
        _started.complete();
      case 'STUDIO_LOADED':
        _loading.remove(target)?.release();
      case 'STUDIO_PROGRESS':
        final String message = line.substring('STUDIO_PROGRESS $target '.length);
        run?.report(message);
        if (world case final _World current when current.name == target) _report(current, message);
      case 'STUDIO_PART':
        unawaited(run?.part());
      case 'STUDIO_READY':
        if (run != null) _finish(run);
      case 'STUDIO_UNCHANGED':
        if (run != null) _finish(run, changed: false);
      case 'STUDIO_STOPPED':
        if (run != null) _finish(run, error: const PreviewCancelled());
      case 'STUDIO_FAILED':
        final String trace = utf8.decode(base64Decode(words[2]));
        _loading.remove(target)?.release();
        if (world case final _World current when current.name == target) current.failed = true;
        if (run != null) _finish(run, error: StateError(_problems.describe(trace) ?? trace));
      default:
        _problems.add(line);
    }
  }

  void end([Object reason = const PreviewCancelled()]) {
    if (_over) return;
    _over = true;
    worlds._processes.remove(this);
    _rest?.cancel();
    if (!_started.isCompleted) _started.completeError(reason);
    _quit();
    for (final _Run run in List<_Run>.of(runs.values)) {
      _finish(run, error: reason);
    }
    for (final Completer<String?> answer in _asked.values) {
      answer.complete();
    }
  }

  Future<void> _exit(int code, [Object? error]) async {
    end(error ?? StateError(_problems.describe() ?? 'Iris stopped with exit code $code'));
    _patience?.cancel();
    if (_folder case final Directory folder?) await removeFolder(folder);
    // The input stays leased until nothing can read it any more.
    for (final _World world in _loading.values) {
      world.release();
    }
    _ended.complete();
  }
}
