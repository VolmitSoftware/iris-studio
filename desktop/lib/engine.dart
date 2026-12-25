import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/zip.dart';
import 'iris_java.dart';
import 'iris_worlds.dart';
import 'preview_inputs.dart';

/// Samples a pack with the real Iris. Requests about a world go to a process
/// that views can share. Fields, models and exports get one of their own.
class Engine implements StandaloneNoiseWorker, MapWorker {
  final IrisWorlds worlds;
  final bool _owner;
  Engine(String home, {Directory? cache})
    : worlds = IrisWorlds(IrisJava(home), PreviewInputs(), cache: cache),
      _owner = true;

  /// A view beside [other] that shares its worlds.
  Engine.beside(Engine other) : worlds = other.worlds, _owner = false;

  PreviewInputs get inputs => worlds.inputs;
  bool get installed => worlds.java.installed;
  late final WorldView _view = worlds.view();
  File? textureArchive;
  _Session? _session;
  _Session? _window;
  int _windowId = 0;

  Future<void> closeStudio() async {
    _windowId++;
    final session = _window;
    _window = null;
    if (session != null) {
      session.cancel();
      await session.finished;
    }
  }

  Future<void> openStudio(Pack pack, int seed, StudioWindow options) async {
    final last = closeStudio();
    final id = _windowId;
    await last;
    final dir = await Directory.systemTemp.createTemp('iris-window-');
    if (id != _windowId) {
      await dir.delete();
      throw const PreviewCancelled();
    }
    final window = _window = _Session(
      worlds.java,
      dir,
      pack,
      seed,
      window: options,
      inputs: inputs,
      textureArchive: textureArchive,
    );
    try {
      await window.openWindow().timeout(const Duration(minutes: 5));
    } catch (_) {
      if (id == _windowId) await closeStudio();
      rethrow;
    }
    unawaited(
      window.finished.then((_) {
        if (id != _windowId) return;
        _window = null;
        options.closed();
      }),
    );
  }

  int _generation = 0;
  bool _running = false;
  Timer? _idle;

  @override
  void cancel() {
    _view.stop();
    _generation++;
    _idle?.cancel();
    _running = false;
    final session = _session;
    _session = null;
    session?.cancel();
  }

  /// Ends the processes of a project, so that the next one starts afresh.
  Future<void> release() async {
    // Requests of the next project can come in before these processes have ended.
    await Future.wait(<Future<void>>[worlds.close(), inputs.clear()]);
  }

  Future<void> close() async {
    await Future.wait([closeStudio(), _closePreview()]);
    if (_owner) await release();
  }

  Future<void> _closePreview() async {
    final session = _session;
    cancel();
    await session?.finished;
  }

  /// Starts Iris with the pack before a view asks for it.
  void warm(Pack pack, int seed) => worlds.warm(pack, seed);

  Future<T> _world<T extends Object>(
    Pack pack,
    int seed,
    String command,
    Report? report,
    Future<T> Function(String dir, Uint8List bytes) decode, {
    bool Function(T answer)? partial,
  }) {
    cancel();
    return _view.request(pack, seed, command, report, decode, partial: partial);
  }

  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      _world(pack, seed, 'chunk $x $z', report, (dir, bytes) async {
        final chunk = Chunk.read(Uint8List.fromList(gzip.decode(bytes)));
        if (chunk.x != x || chunk.z != z) {
          throw const FormatException('Iris returned a different chunk');
        }
        return chunk;
      });

  Future<Uint8List> generateRegion(Pack pack, int seed, int x, int z, {Report? report, int chunks = 32}) =>
      _world(pack, seed, 'region $x $z $chunks', report, (_, bytes) async => bytes);

  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
    bool progressive = false,
  }) {
    String encode(String? s) =>
        s == null ? '-' : base64Url.encode(utf8.encode(s));
    final line = [
      'map',
      request.x,
      request.z,
      request.layer,
      request.scale,
      request.size,
      request.shading,
      request.borders,
      request.water,
      request.display,
      encode(request.region),
      encode(request.highlight),
      request.visibleWidth,
      request.visibleHeight,
      if (request.structure != null || progressive) encode(request.structure),
      if (progressive) 'progressive',
    ].join(' ');
    if (line.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Invalid map layer');
    }
    return _world(pack, seed, line, report, (dir, bytes) async {
      final data = await File('$dir/labels.bin').readAsBytes();
      if (data.length != 2 * request.size * request.size) {
        throw const FormatException('Incomplete map');
      }
      final labels =
          jsonDecode(await File('$dir/labels.json').readAsString()) as List;
      final List picks = jsonDecode(
        await File('$dir/picks.json').readAsString(),
      );
      Int16List? heights;
      if (request.layer == 'HEIGHT') {
        final raw = ByteData.sublistView(await File('$dir/heights.bin').readAsBytes());
        if (raw.lengthInBytes != data.length) throw const FormatException('Incomplete elevations');
        heights = Int16List(data.length ~/ 2);
        for (int i = 0; i < heights.length; i++) {
          heights[i] = raw.getInt16(i*2);
        }
      }
      final coverage = jsonDecode(await File('$dir/coverage.json').readAsString());
      WaterMaterials? materials;
      final palette = coverage['materials'];
      if (request.layer == 'RIVER' && palette is List && palette.isNotEmpty) {
        final ids = await File('$dir/water.bin').readAsBytes();
        if (ids.length != data.length) {
          throw const FormatException('Incomplete water material grid');
        }
        materials = WaterMaterials(ByteData.sublistView(ids), palette.cast<String>());
      }
      return WorldMap(
        request,
        PngImage(bytes),
        ByteData.sublistView(data),
        {
          for (final label in labels)
            label['id']: MapSubject(
              label['id'],
              label['color'],
              label["kind"] == "WATER"
                  ? 'water/${label["key"]}'
                  : '${label["kind"] == "REGION" ? "regions" : "biomes"}/${label["key"]}.json',
              label['name'] ?? label['key'],
            ),
        },
        complete: coverage['complete'] == true,
        waterMaterials: materials,
        picks: [for (final section in picks) PickSection.from(section)],
        starts: request.structure == null ? const [] :
            readStarts(request, jsonDecode(await File('$dir/starts.json').readAsString())),
        heights: heights,
      );
    }, partial: (map) => !map.complete && request.layer == 'RIVER');
  }

  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    double? decay,
    Report? report,
  }) {
    final key = base64Url.encode(utf8.encode(loadKey(path)));
    return _world(
      pack,
      seed,
      'assemble 0 0 $key $layoutSeed ${decay ?? '-'}',
      report,
      (dir, bytes) async => jsonDecode(utf8.decode(bytes)) as Json,
    );
  }

  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) {
    final path = position.path;
    final key = path == null
        ? '-'
        : base64Url.encode(
            utf8.encode(path.replaceFirst(RegExp(r'\.json$'), '')),
          );
    return _world(
      pack,
      seed,
      'cave ${position.x} ${position.z} ${position.y} $key ${position.offset}',
      report,
      (dir, bytes) async {
        final meta = jsonDecode(await File('$dir/cave.json').readAsString());
        return CaveVolume.decode(bytes, meta);
      },
    );
  }

  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => _noise(pack, seed, grid, report, standalone: false);

  @override
  Future<Float32List> sampleField(
    Pack dependencies,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => _noise(dependencies, seed, grid, report, standalone: true);

  Future<Float32List> _noise(
    Pack pack, int seed, NoiseRequest grid, Report? report, {required bool standalone}
  ) {
    final key = base64Url.encode(utf8.encode(loadKey(grid.path)));
    final type = switch (grid.path.split('/').first) {
      'expressions' => 'expression',
      'image-maps' => 'image',
      _ => 'generator',
    };
    final command =
        'noise ${grid.x} ${grid.z} $key ${grid.span / grid.size} ${grid.size} $type';
    Future<Float32List> decode(String _, Uint8List bytes) async {
      final n = grid.size * grid.size;
      if (bytes.length != 4 * n) {
        throw const FormatException('Incomplete noise samples');
      }
      final data = ByteData.sublistView(bytes);
      final out = Float32List(n);
      for (int i = 0; i < n; i++) {
        out[i] = data.getFloat32(i * 4);
      }
      return out;
    }

    return standalone
        ? _request(pack, seed, command, report, decode)
        : _world(pack, seed, command, report, decode);
  }

  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      _request(pack, null, key, report, (_, bytes) async => Model.parse(bytes));

  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => _request(source, null, '', report, (dir, bytes) async {
    // Iris words its messages for a server.
    final data = jsonDecode(utf8.decode(bytes).replaceAll('on this server', 'in Studio')) as Json;
    final successful = (data['errors'] as List).isEmpty;
    final product = successful && request.kind != ExportKind.validate
        ? await File('$dir/product').readAsBytes()
        : null;
    return ExportResult(data, product);
  }, export: request);

  /// A process of its own: models and exports without a seed, fields with one.
  Future<T> _request<T>(
    Pack pack,
    int? seed,
    String command,
    Report? report,
    Future<T> Function(String, Uint8List) decode, {
    ExportRequest? export,
  }) async {
    _view.stop();
    _idle?.cancel();
    if (_running || seed == null) cancel();
    _running = true;
    final operation = ++_generation;
    try {
      var session = _session;
      if (session == null) {
        final dir = await Directory.systemTemp.createTemp('iris-preview-');
        if (_generation != operation) {
          await dir.delete();
          throw const PreviewCancelled();
        }
        session = _session = _Session(worlds.java, dir, pack, seed, export: export,
            field: seed == null ? null : FieldInputs('${dir.path}/input'));
      }
      final data = await session
          .run(seed == null ? command : '$command $seed', report, pack)
          .timeout(
            const Duration(minutes: 5),
            onTimeout: () => throw TimeoutException(
              'Iris took longer than five minutes. Try a smaller view or inspect the pack.',
            ),
          );
      if (_generation != operation) throw const PreviewCancelled();
      report?.call(
        export == null ? 'Rendering preview' : 'Reading the export report',
      );
      final T result = await decode(session.dir.path, data);
      if (_generation != operation) throw const PreviewCancelled();
      if (seed == null) {
        await _closePreview();
      } else {
        _idle = Timer(const Duration(minutes: 3), cancel);
      }
      return result;
    } catch (error) {
      if (_generation != operation) throw const PreviewCancelled();
      await _closePreview();
      rethrow;
    } finally {
      if (operation == _generation) _running = false;
    }
  }
}

class _Session {
  final IrisJava java;
  final Directory dir;
  Pack pack;
  final int? seed;
  final _closed = Completer<void>();
  Future<void> get finished => _closed.future;
  bool _cancelled = false, _preparing = false;
  late final _problems = IrisProblems(dir.path);
  Report? status;
  Process? _process;
  Completer<void>? _response;
  final StudioWindow? window;
  final File? textureArchive;
  final ExportRequest? export;
  final PreviewInputs? inputs;
  final FieldInputs? field;
  final _loaded = Completer<void>();
  void _release() {
    if (!_loaded.isCompleted) _loaded.complete();
  }
  _Session(
    this.java,
    this.dir,
    this.pack,
    this.seed, {
    this.window,
    this.inputs,
    this.field,
    this.textureArchive,
    this.export,
  });

  Future<void> openWindow() async {
    final ready = _response = Completer<void>();
    await _prepare('');
    await ready.future;
    _check();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final process = _process;
    if (window != null && process != null && !_preparing) {
      unawaited(process.stdin.close().catchError((Object _) {}));
      unawaited(
        process.exitCode.timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            process.kill(ProcessSignal.sigkill);
            return -1;
          },
        ),
      );
    } else {
      process?.kill(ProcessSignal.sigkill);
    }
    if (!_preparing) unawaited(_dispose());
  }

  Future<void> _dispose() async {
    await _process?.exitCode;
    await removeFolder(dir);
    // The input stays leased until nothing can read it any more.
    _release();
    _closed.complete();
  }

  void _check() {
    if (_cancelled) throw const PreviewCancelled();
  }

  Future<void> _windowEvent(String line) async {
    final callback = window!;
    try {
      if (line.startsWith('STUDIO_EDIT ')) {
        final name = utf8.decode(base64Decode(line.substring(12)));
        if (pack.files.containsKey(name) && !_cancelled) callback.edit(name);
      } else if (line == 'STUDIO_CAPTURE' && callback.capture != null) {
        final image = await File('${dir.path}/window.png').readAsBytes();
        if (!_cancelled) callback.capture!(image);
      } else if (RegExp(r'^STUDIO_REVIEW review-\d+\.zip$').hasMatch(line)) {
        final file = File('${dir.path}/${line.substring(14)}');
        final Map<String, Uint8List> files = unzip(await file.readAsBytes());
        await file.delete();
        for (final entry in files.entries) {
          if (!RegExp(
            r'^(?:(?:dimensions|image-maps|procedural)/.+\.json|images/.+\.png)$',
          ).hasMatch(entry.key)) {
            throw FormatException('Unsupported snapshot file ${entry.key}');
          }
          if (entry.key.endsWith('.json') &&
              jsonDecode(utf8.decode(entry.value)) is! Map) {
            throw FormatException('Invalid snapshot file ${entry.key}');
          }
        }
        if (!_cancelled) callback.review(files);
      }
    } catch (error) {
      if (!_cancelled) callback.error(error.toString());
    }
  }

  void _line(String line) {
    if (_cancelled) return;
    // The window host reports this only after it copied its input.
    if (line == 'STUDIO_PROGRESS Loading ${pack.key} and its generators') {
      _release();
    }
    if (window != null &&
        line.startsWith('STUDIO_') &&
        line != 'STUDIO_READY') {
      unawaited(_windowEvent(line));
    } else if (line.startsWith('STUDIO_PROGRESS ')) {
      status?.call(line.substring(16));
    } else if (line == 'STUDIO_READY') {
      _complete();
    } else {
      _problems.add(line);
    }
  }

  void _complete([Object? problem]) {
    final pending = _response;
    if (pending == null || pending.isCompleted) return;
    if (problem != null) {
      pending.completeError(problem);
    } else {
      pending.complete();
    }
  }

  Future<void> _monitor(Process java) async {
    final code = await readLines(java, _line);
    if (window != null && !_cancelled) {
      final error = _problems.describe() ?? 'Studio closed with code $code';
      if (_response?.isCompleted != true) {
        _complete(StateError(error));
      } else if (code != 0) {
        window!.error(error);
      }
      _cancelled = true;
      if (!_preparing) await _dispose();
      return;
    }
    if (_cancelled) {
      _complete(const PreviewCancelled());
    } else if (code != 0 || seed != null) {
      _complete(StateError(_problems.describe() ?? 'Iris stopped with exit code $code'));
    } else {
      _complete();
    }
  }

  Future<void> _prepare(String command) async {
    _preparing = true;
    try {
      await java.check();
      final root = '${dir.path}/input';
      if (inputs != null) {
        await inputs!.prepare(pack, root, _loaded.future, _check, status);
      } else if (field == null) {
      var done = 0;
      final total = pack.files.length;
      // Report progress while copying. A cancellation never touches the source.
      final created = <String>{};
      for (final entry in pack.files.entries) {
        _check();
        if (done % 100 == 0) {
          status?.call('Copying $done of $total files', done / total);
        }
        final file = File('$root/${entry.key}');
        if (created.add(file.parent.path)) {
          await file.parent.create(recursive: true);
        }
        await file.writeAsBytes(entry.value);
        done++;
      }
      }
      _check();
      status?.call(
        seed == null && export == null
            ? 'Building object variants'
            : 'Starting Iris',
      );
      final (String main, List<String> arguments) = switch (this) {
        _Session(:final window?) => ('StudioWindowHost', [
          pack.key,
          '$seed',
          '${window.x}',
          '${window.z}',
          window.view,
          '${window.dark}',
          if (window.capture != null) 'check',
        ]),
        _Session(:final export?) => ('studio.StudioExport', [pack.key, ...export.arguments]),
        _Session(seed: null) => ('studio.StudioObjects', [root, command, '${dir.path}/preview.bin']),
        _ => ('studio.StudioNoise', const []),
      };
      final process = _process = await java.start(dir, main, arguments,
        headless: window == null,
        options: [
          // This run ends before the optimizing compiler pays off.
          if (seed == null && export == null) '-XX:TieredStopAtLevel=1',
          if (window != null && textureArchive != null)
            '-Diris.studio.textures=${textureArchive!.absolute.path}',
          if (window != null && Platform.isMacOS) '-Xdock:name=Iris Studio',
        ],
      );
      unawaited(_monitor(process).catchError((Object e) => _complete(e)));
      process.stdin.done.catchError((Object e) => _complete(e));
      if (_cancelled) process.kill(ProcessSignal.sigkill);
      _check();
    } finally {
      _preparing = false;
      if (_cancelled) unawaited(_dispose());
    }
  }

  Future<Uint8List> run(String command, Report? report, Pack dependencies) async {
    status = report;
    _check();
    if (field != null) {
      _preparing = true;
      try {
        await field!.prepare(dependencies, report);
        pack = dependencies;
      } finally {
        _preparing = false;
        if (_cancelled) unawaited(_dispose());
      }
      _check();
    }
    if (_process == null) await _prepare(command);
    _check();
    final done = _response = Completer<void>();
    if (seed != null) {
      _process!.stdin.writeln(command);
    }
    await done.future;
    _check();
    status = null;
    return File('${dir.path}/preview.bin').readAsBytes();
  }
}
