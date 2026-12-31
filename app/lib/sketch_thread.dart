import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Atlas, Json;
import 'block_request.dart';
import 'cave_scene.dart';
import 'cave_water.dart';
import 'caves.dart';
import 'host.dart';
import 'live_region.dart';
import 'land_map.dart';
import 'land_source.dart';
import 'leaf_fix.dart' show LeafFix;
import 'map_drawing.dart';
import 'noise_meter.dart' show CostRequest, OnCost;
import 'noise_grid.dart';
import 'object_build.dart';
import 'object_jobs.dart';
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
  final Atlas? atlas;
  final Parcel Function() parcel;
  final T Function(Parcel) read;
  final SketchJob<T> Function() page;
  final void Function(Parcel)? part;
  final Completer<T> _result = Completer<T>();
  late final SketchJob<T> handle;
  int crashes = 0;
  bool sent = false;
  void Function()? _stopPage;
  _Job(this.op, this.pack, this.atlas, this.parcel, this.read, this.page, this.part);

  Future<T> get result => _result.future;

  void done(Parcel answer) {
    try {
      if (answer.meta['reads'] case final Json reads?) {
        handle.inputs = PreviewInputs.read(reads, pack!);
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

  /// How often a job gets another thread.
  static const int _restarts = 2;
  final OpenPort _open;
  final void Function()? onRefused;
  final Duration idle, beat;
  final Map<int, _Job<Object?>> _jobs = <int, _Job<Object?>>{};
  final LinkedHashMap<Pack, int> _packs = LinkedHashMap<Pack, int>.identity();
  SketchPort? _port;

  /// Where the land from other dimensions comes from.
  LandSource? lands;

  /// The atlas that the thread has.
  Atlas? _atlas;
  bool _starting = false, _ready = false, _refused = false;
  int _next = 0, _life = 0, _quiet = 0;
  Timer? _rest, _pulse;
  SketchThread(this._open,
      {this.onRefused, this.idle = const Duration(minutes: 2), this.beat = const Duration(seconds: 5)});

  bool get refused => _refused;

  /// How many jobs run or wait here.
  int get load => _jobs.length;

  void prepare() {
    if (_refused || _starting || _port != null) return;
    _start();
    _settle();
  }

  /// [part] gets what the job sends before its result. One that draws blocks needs an [atlas].
  SketchJob<T> run<T>(String op, Pack? pack, Parcel Function() parcel, T Function(Parcel) read,
      SketchJob<T> Function() page, {void Function(Parcel)? part, Atlas? atlas}) {
    if (_refused) return page();
    final _Job<T> job = _Job<T>(op, pack, atlas, parcel, read, page, part);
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
    _atlas = null;
    _packs.clear();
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
    // A busy computer is slow and not broken, so every new thread may be silent for longer than the last.
    final int patience = 1 + (_jobs.values.firstOrNull?.crashes ?? 0);
    if (!_ready) {
      if (_quiet >= _startBeats * patience) _broken();
      return;
    }
    if (_quiet > _quietBeats * patience) return _broken();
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
    final bool guilty = first != null && ++first.value.crashes > _restarts;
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
    }
    if (job.atlas case final Atlas atlas? when !identical(atlas, _atlas)) {
      _port!.post('atlas', 0, atlasParcel(_atlas = atlas));
    }
    job.sent = true;
    _port!.post(job.op, id, parcel);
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
      case 'lands':
        unawaited(_hand(id, parcel.meta['name']));
      case 'part':
        _jobs[id]?.part?.call(parcel);
      default:
        final _Job<Object?>? job = _jobs.remove(id);
        if (job == null) return;
        if (op == 'done') {
          job.done(parcel);
        } else {
          job.fail(parcel.toFailure());
        }
        _settle();
    }
  }

  Future<void> _hand(int id, String name) async {
    final SketchPort port = _port!;
    Parcel answer;
    try {
      answer = Parcel.files(<String, Uint8List>{name: ?await lands?.call(name)});
    } catch (error) {
      answer = Parcel.failure(error);
    }
    if (identical(port, _port)) port.post('lands', id, answer);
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
      'key': pack.key, 'lands': pack.lands, 'base': base?.value, 'drop': drop, 'gone': gone, 'stale': stale,
    }));
    return _packs[pack] = revision;
  }
}

/// Regions have a thread of their own, because the next one shares their tiles. So do quick pictures, because dragging
/// a slider should never wait. Maps and large noise go to all threads that have nothing to do.
class RemoteSketches with MapDrawing implements Sketches {
  final LocalSketches page;
  final SketchThread terrain, quick;
  final List<SketchThread> _threads;
  RemoteSketches(LocalSketches page, SketchThread Function() thread, {int threads = 2})
      : this._(page, <SketchThread>[for (int i = 0; i < math.max(2, threads); i++) thread()]);
  RemoteSketches._(this.page, this._threads) : terrain = _threads[0], quick = _threads[1];

  /// The threads without work, or the quick one.
  List<SketchThread> _free(int most) {
    final List<SketchThread> free = <SketchThread>[
      for (final SketchThread thread in _threads.reversed)
        if (thread.load == 0) thread,
    ];
    return free.isEmpty ? <SketchThread>[quick] : free.sublist(0, math.min(most, free.length));
  }

  SketchThread get _next {
    if (quick.load == 0) return quick;
    return _threads.reduce((SketchThread a, SketchThread b) => b.load < a.load || b.load == a.load && b == quick ? b : a);
  }

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) => terrain.run<RegionSketch>(
    'region', input.pack,
    () => Parcel(<String, dynamic>{'seed': input.seed, 'x': input.x, 'z': input.z, 'land': onLand != null}),
    (Parcel p) => p.toRegion(), () => page.region(input, onLand: onLand),
    part: onLand == null ? null : (Parcel p) => onLand(p.toRegion().volume));

  // The region that comes next needs the same world.
  @override
  SketchJob<(int, int)> nearestLand(Pack pack, int seed, int x, int z) => terrain.run<(int, int)>(
    'nearestLand', pack, () => Parcel(<String, dynamic>{'seed': seed, 'x': x, 'z': z}),
    (Parcel p) => (p.meta['x'], p.meta['z']), () => page.nearestLand(pack, seed, x, z));

  @override
  SketchJob<List<StartChunk>> land(Pack pack, int seed, MapRequest request,
      {required bool rough, required void Function(MapHead head) onHead, required void Function(MapRows rows) onRows}) {
    final List<SketchThread> free = _free((request.size / 128).ceil());
    return SketchJob.all(<SketchJob<List<StartChunk>>>[
      for (final (int lane, SketchThread thread) in free.indexed)
        if ((lane: lane, lanes: free.length) case final MapShare share)
          thread.run<List<StartChunk>>(
            'land', pack, () => Parcel.mapRequest(seed, request, share: share, rough: rough),
            (Parcel p) => p.toStarts(),
            () => page.land(pack, seed, request, rough: rough, share: share, onHead: onHead, onRows: onRows),
            part: (Parcel p) {
              final MapRows? rows = p.toMapRows();
              rows == null ? onHead(p.toMapHead()) : onRows(rows);
            }),
    ], (List<List<StartChunk>> starts) => starts.first);
  }

  @override
  SketchJob<MapWater> water(Pack pack, int seed, MapRequest request, {CaveWater? pools}) =>
      (request.scale <= 1 ? terrain : _next).run<MapWater>(
        'water', pack, () => Parcel.mapRequest(seed, request, pools: pools),
        (Parcel p) => p.toWater(), () => page.water(pack, seed, request, pools: pools));

  @override
  SketchJob<WorldMap> rivers(Pack pack, int seed, MapRequest request, {CaveWater? pools}) => terrain.run<WorldMap>(
    'rivers', pack, () => Parcel.mapRequest(seed, request, pools: pools),
    (Parcel p) => p.toMap(request), () => page.rivers(pack, seed, request, pools: pools));

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) {
    final int size = request.size;
    final List<SketchThread> threads = size < 256 ? <SketchThread>[_next] : _free(4);
    int row(int part) => size * part ~/ threads.length;
    return SketchJob.all(<SketchJob<Float32List>>[
      for (final (int i, SketchThread thread) in threads.indexed)
        thread.run<Float32List>(
          'noise', pack, () => Parcel.samplesRequest(seed, request, row(i), row(i + 1), solo, override),
          (Parcel p) => p.toValues(),
          () => page.samples(pack, seed, request, row(i), row(i + 1), solo: solo, override: override)),
    ], (List<Float32List> parts) {
      if (parts.length == 1) return NoiseGrid(parts.single, size);
      final Float32List values = Float32List(size * size);
      for (final (int i, Float32List part) in parts.indexed) {
        values.setAll(row(i) * size, part);
      }
      return NoiseGrid(values, size);
    });
  }

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) => _next.run<Pixels>(
    'shade', null, () => Parcel.shade(grid, look), (Parcel p) => p.toPixels(), () => page.shade(grid, look));

  // The other jobs prefer a thread that is not measuring.
  @override
  SketchJob<bool> costs(Pack pack, CostRequest request, OnCost onCost) => _threads.last.run<bool>(
    'costs', pack, () => Parcel.costRequest(request), (Parcel p) => p.meta['done'], () => page.costs(pack, request, onCost),
    part: (Parcel p) => onCost(p.meta['source'], p.meta['cost'], p.meta['done']));

  @override
  SketchJob<BlockSketch> blocks(Pack pack, int seed, BlockRequest request) => _next.run<BlockSketch>(
    'ground', pack, () => Parcel.blockRequest(seed, request),
    (Parcel p) => p.toBlockSketch(), () => page.blocks(pack, seed, request));

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) => _next.run<CaveVolume>(
    'cave', pack, () => Parcel.caveRequest(seed, at, doc),
    (Parcel p) => p.toCave(), () => page.cave(pack, seed, at, doc));

  @override
  SketchJob<Pixels?> cavePicture(Pack pack, int seed, String file, Json doc, int pixels) => _next.run<Pixels?>(
    'cavePicture', pack, () => Parcel(<String, dynamic>{'seed': seed, 'file': file, 'doc': doc, 'pixels': pixels}),
    parcelImage, () => page.cavePicture(pack, seed, file, doc, pixels));

  @override
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home}) => _next.run<CaveScene>(
    'dress', pack, () => Parcel.dressRequest(seed, cave, home),
    (Parcel p) => p.toScene(), () => page.dress(pack, seed, cave, home: home));

  @override
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas) => terrain.run<Parcel?>(
    'survey', pack, () => Parcel.files(schemas.files),
    (Parcel p) => p, () => page.survey(pack, schemas));

  @override
  SketchJob<Uint8List> variant(Pack pack, String file, int number) => _next.run<Uint8List>(
    'variant', pack, () => Parcel(<String, dynamic>{'file': file, 'number': number}),
    (Parcel p) => p.arrays.single as Uint8List, () => page.variant(pack, file, number));

  @override
  SketchJob<Pixels?> objectPicture(Uint8List object, Atlas atlas, int pixels) => _next.run<Pixels?>(
    'object', null, () => bytesParcel(object, <String, dynamic>{'pixels': pixels}),
    parcelImage, () => page.objectPicture(object, atlas, pixels), atlas: atlas);

  @override
  SketchJob<Uint8List> schematic(Uint8List object) => _next.run<Uint8List>(
    'schematic', null, () => bytesParcel(object),
    (Parcel p) => p.arrays.single as Uint8List, () => page.schematic(object));

  @override
  SketchJob<LeafFix> leaves(String key, Uint8List object, int reach) => _next.run<LeafFix>(
    'leaves', null, () => bytesParcel(object, <String, dynamic>{'key': key, 'reach': reach}),
    (Parcel p) => parcelLeaves(p, object), () => page.leaves(key, object, reach));

  @override
  SketchJob<ObjectBuild> build(String name, Uint8List bytes, {required bool air, Map<String, String> renamed = const <String, String>{}}) => _next.run<ObjectBuild>(
    'build', null, () => bytesParcel(bytes, <String, dynamic>{'name': name, 'air': air, 'renamed': renamed}),
    parcelBuild, () => page.build(name, bytes, air: air, renamed: renamed));

  @override
  SketchJob<Int32List> chests(Pack pack, String file, int from, int to, List<int> sizes) => _next.run<Int32List>(
    'chests', pack, () => Parcel(<String, dynamic>{'file': file, 'from': from, 'to': to, 'sizes': sizes}),
    (Parcel p) => p.toValues(), () => page.chests(pack, file, from, to, sizes));

  @override
  void prepare() => terrain.prepare();

  @override
  set lands(LandSource? source) {
    page.lands = source;
    for (final SketchThread thread in _threads) {
      thread.lands = source;
    }
  }

  @override
  void stop() {
    page.stop();
    for (final SketchThread thread in _threads) {
      thread.stop();
    }
  }
}
