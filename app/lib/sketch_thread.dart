import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_scene.dart';
import 'cave_water.dart';
import 'caves.dart';
import 'host.dart';
import 'live_region.dart';
import 'noise.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'schema.dart' show Schemas;
import 'sketch_codec.dart';
import 'sketches.dart';

typedef SketchPost = void Function(String op, int id, Parcel parcel);

/// The page's end of a running thread.
abstract interface class SketchPort {
  void post(String op, int id, Parcel parcel);
  void close();
}

/// Starts a thread, or answers null where the host refuses one.
typedef OpenPort = Future<SketchPort?> Function(SketchPost receive, void Function() broken);

class _Job<T> {
  final String op;
  final Pack? pack;
  final Parcel Function() parcel;
  final T Function(Parcel) read;
  final SketchJob<T> Function() page;
  final void Function(Parcel)? part;
  final Completer<T> _result = Completer<T>();
  late final SketchJob<T> handle;
  int crashes = 0, tiles = 0;
  bool sent = false;
  void Function()? _stopPage;
  _Job(this.op, this.pack, this.parcel, this.read, this.page, this.part);

  Future<T> get result => _result.future;

  void done(Parcel answer, NoiseAtlas noise) {
    try {
      if (answer.meta['reads'] case final Json reads?) {
        handle.inputs = PreviewInputs.read(reads, pack!, noise, tiles);
      }
      _result.complete(read(answer));
    } catch (error, stack) {
      _result.completeError(error, stack);
    }
  }

  void fail(Object error) {
    _stopPage?.call();
    if (!_result.isCompleted) _result.completeError(error);
  }

  Future<void> runOnPage() async {
    final SketchJob<T> job = page();
    _stopPage = job.cancel;
    try {
      final T value = await job.result;
      handle.inputs = job.inputs;
      if (!_result.isCompleted) _result.complete(value);
    } catch (error, stack) {
      if (!_result.isCompleted) _result.completeError(error, stack);
    }
  }
}

/// Runs jobs on one thread, which starts with the first job and closes when it
/// has been idle. A thread that never starts leaves its jobs to the page.
class SketchThread {
  // Undo and comparisons return to recent revisions and their terrain tiles.
  static const int _revisions = 4;
  static const int _startBeats = 2, _quietBeats = 6;
  final OpenPort _open;
  final NoiseAtlas _noise;
  final Set<String> _styles = <String>{};
  List<String>? _names;
  final void Function()? onRefused;
  final Duration idle, beat;
  final Map<int, _Job<Object?>> _jobs = <int, _Job<Object?>>{};
  final LinkedHashMap<Pack, int> _packs = LinkedHashMap<Pack, int>.identity();
  SketchPort? _port;
  bool _starting = false, _ready = false, _refused = false;
  int _next = 0, _life = 0, _quiet = 0;
  Timer? _rest, _pulse;
  SketchThread(this._open, this._noise,
      {this.onRefused, this.idle = const Duration(minutes: 2), this.beat = const Duration(seconds: 5)});

  bool get refused => _refused;

  void prepare() {
    if (_refused || _starting || _port != null) return;
    _start();
    _settle();
  }

  /// [part] gets what the job sends before its result.
  SketchJob<T> run<T>(String op, Pack? pack, Parcel Function() parcel, T Function(Parcel) read,
      SketchJob<T> Function() page, {void Function(Parcel)? part}) {
    if (_refused) return page();
    final _Job<T> job = _Job<T>(op, pack, parcel, read, page, part);
    final int id = ++_next;
    _jobs[id] = job;
    _rest?.cancel();
    if (_ready) {
      _give(id, job);
    } else if (!_starting && _port == null) {
      _start();
    }
    _watch();
    return job.handle = SketchJob<T>(job.result, () {
      if (_jobs.remove(id) != null) {
        if (job.sent) _port!.post('cancel', id, const Parcel(<String, dynamic>{}));
        _settle();
      } else if (job._stopPage == null) {
        return;
      }
      job.fail(const SketchCancelled());
    });
  }

  /// Ends the thread with everything it holds. The next job starts another.
  void stop() {
    _close();
    final List<_Job<Object?>> jobs = <_Job<Object?>>[..._jobs.values];
    _jobs.clear();
    for (final _Job<Object?> job in jobs) {
      job.fail(const SketchCancelled());
    }
  }

  Future<void> _start() async {
    final int life = ++_life;
    _starting = true;
    SketchPort? port;
    try {
      port = await _open((String op, int id, Parcel parcel) {
        if (life == _life) _receive(op, id, parcel);
      }, () {
        if (life == _life) _broken();
      });
    } catch (_) {
      port = null;
    }
    if (life != _life) return port?.close();
    _starting = false;
    if (port == null) return _refuse();
    _port = port;
    _quiet = 0;
    port.post('start', 0, const Parcel(<String, dynamic>{}));
    _watch();
  }

  void _close() {
    _life++;
    _starting = _ready = false;
    _rest?.cancel();
    _pulse?.cancel();
    _pulse = null;
    _port?.close();
    _port = null;
    _packs.clear();
    _styles.clear();
    _names = null;
  }

  void _settle() {
    if (_jobs.isNotEmpty) return;
    _rest?.cancel();
    _rest = Timer(idle, _close);
    if (_ready) {
      _pulse?.cancel();
      _pulse = null;
    }
  }

  void _watch() {
    if (_port == null || _pulse != null) return;
    _quiet = 0;
    _pulse = Timer.periodic(beat, (Timer _) => _listen());
  }

  // Beats are counted, not timed: a sleeping computer or a hidden tab slows
  // this timer down together with the thread.
  void _listen() {
    _quiet++;
    if (!_ready) {
      if (_quiet >= _startBeats) _broken();
      return;
    }
    if (_quiet > _quietBeats) return _broken();
    if (_quiet == 1) _port!.post('ping', 0, const Parcel(<String, dynamic>{}));
  }

  void _broken() {
    final bool started = _ready;
    _close();
    if (!started) return _refuse();
    for (final _Job<Object?> job in _jobs.values) {
      job.sent = false;
    }
    final MapEntry<int, _Job<Object?>>? first = _jobs.entries.firstOrNull;
    final bool guilty = first != null && ++first.value.crashes > 1;
    if (guilty) _jobs.remove(first.key);
    if (_jobs.isNotEmpty) _start();
    if (guilty) first.value.fail(const SketchStopped());
  }

  void _refuse() {
    _refused = true;
    _rest?.cancel();
    onRefused?.call();
    final List<_Job<Object?>> jobs = <_Job<Object?>>[..._jobs.values];
    _jobs.clear();
    for (final _Job<Object?> job in jobs) {
      unawaited(job.runOnPage());
    }
  }

  void _give(int id, _Job<Object?> job) {
    final Parcel parcel = job.parcel();
    if (job.pack case final Pack pack?) {
      parcel.meta['pack'] = _revision(pack);
      _sendNoise();
      job.tiles = _noise.revision;
    }
    job.sent = true;
    _port!.post(job.op, id, parcel);
  }

  void _sendNoise() {
    final Map<String, Uint8List> tiles = <String, Uint8List>{
      for (final MapEntry<String, Uint8List> tile in _noise.tiles.entries)
        if (_styles.add(tile.key)) tile.key: tile.value,
    };
    if (tiles.isEmpty && identical(_names, _noise.names)) return;
    _names = _noise.names;
    _port!.post('noise tiles', 0, Parcel.files(tiles, <String, dynamic>{'styles': _names}));
  }

  void _receive(String op, int id, Parcel parcel) {
    _quiet = 0;
    switch (op) {
      case 'ready':
        _ready = true;
        _jobs.forEach(_give);
        _settle();
      case 'pong':
        return;
      case 'models':
        // A cancelled job still waits for this answer.
        final Map<String, Uint8List>? files = _jobs[id]?.pack?.files;
        _port!.post('models', id, Parcel.files(<String, Uint8List>{
          for (final String name in List<String>.from(parcel.meta['names'])) name: ?files?[name],
        }));
      case 'part':
        _jobs[id]?.part?.call(parcel);
      default:
        final _Job<Object?>? job = _jobs.remove(id);
        if (job == null) return;
        if (op == 'done') {
          job.done(parcel, _noise);
        } else {
          final String text = parcel.meta['message'];
          job.fail(parcel.meta['format'] == true ? FormatException(text) : StateError(text));
        }
        _settle();
    }
  }

  int _revision(Pack pack) {
    final int? known = _packs.remove(pack);
    if (known != null) return _packs[pack] = known;
    final MapEntry<Pack, int>? base = _packs.entries.lastOrNull;
    final Map<String, Uint8List> before = base?.key.files ?? const <String, Uint8List>{};
    final Map<String, Uint8List> changed = <String, Uint8List>{};
    final List<String> stale = <String>[], gone = <String>[];
    pack.files.forEach((String name, Uint8List bytes) {
      // No estimate reads the hidden files, and the schemas of Iris are large.
      if (name.startsWith('.') || identical(before[name], bytes)) return;
      if (!name.startsWith('objects/')) {
        changed[name] = bytes;
      } else if (base != null) {
        stale.add(name);
      }
    });
    for (final String name in before.keys) {
      if (name.startsWith('.') || pack.files.containsKey(name)) continue;
      (name.startsWith('objects/') ? stale : gone).add(name);
    }
    final int? drop = _packs.length < _revisions ? null : _packs.remove(_packs.keys.first);
    final int revision = ++_next;
    _port!.post('pack', revision, Parcel.files(changed, <String, dynamic>{
      'key': pack.key, 'base': base?.value, 'drop': drop, 'gone': gone, 'stale': stale,
    }));
    return _packs[pack] = revision;
  }
}

/// Terrain and maps share one thread because they share sampled tiles. Quick
/// pictures get their own, so dragging a slider never waits for a region.
class RemoteSketches implements Sketches {
  final LocalSketches page;
  final SketchThread terrain, quick;
  RemoteSketches(this.page, SketchThread Function() thread) : terrain = thread(), quick = thread();

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) => terrain.run<RegionSketch>(
    'region', input.pack,
    () => Parcel(<String, dynamic>{'seed': input.seed, 'x': input.x, 'z': input.z, 'land': onLand != null}),
    (Parcel p) => p.toRegion(), () => page.region(input, onLand: onLand),
    part: onLand == null ? null : (Parcel p) => onLand(p.toRegion().volume));

  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
          {CaveWater? pools, Map<String, Json>? overrides}) =>
      (overrides == null ? terrain : quick).run<WorldMap>(
        'map', pack, () => Parcel.mapRequest(seed, request, pools: pools, overrides: overrides),
        (Parcel p) => p.toMap(request),
        () => page.map(pack, seed, request, pools: pools, overrides: overrides));

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) =>
      quick.run<NoiseGrid>(
        'noise', pack, () => Parcel.noiseRequest(seed, request, solo, override),
        (Parcel p) => p.toNoise(),
        () => page.noise(pack, seed, request, solo: solo, override: override));

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) => quick.run<Pixels>(
    'shade', null, () => Parcel.shade(grid, look), (Parcel p) => p.toPixels(), () => page.shade(grid, look));

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) => quick.run<CaveVolume>(
    'cave', pack, () => Parcel.caveRequest(seed, at, doc),
    (Parcel p) => p.toCave(), () => page.cave(pack, seed, at, doc));

  @override
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home}) => quick.run<CaveScene>(
    'dress', pack, () => Parcel.dressRequest(seed, cave, home),
    (Parcel p) => p.toScene(), () => page.dress(pack, seed, cave, home: home));

  @override
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas) => terrain.run<Parcel?>(
    'survey', pack, () => Parcel.files(schemas.files),
    (Parcel p) => p, () => page.survey(pack, schemas));

  @override
  void prepare() => terrain.prepare();

  @override
  void stop() {
    terrain.stop();
    quick.stop();
  }
}
