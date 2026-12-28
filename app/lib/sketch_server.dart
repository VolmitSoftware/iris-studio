import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'atlas.dart' show Atlas;
import 'land_map.dart';
import 'leaf_fix.dart' show fixLeaves, leafSeed;
import 'noise_meter.dart';
import 'object_build.dart' show readBuild;
import 'object_jobs.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'resources.dart' show surveyPack;
import 'sketch_codec.dart';
import 'sketch_thread.dart';
import 'sketches.dart';

/// The bytes of object files, by path and the revision that last changed them.
class ObjectStore {
  final int limit;
  final LinkedHashMap<(String, int), Uint8List> _files = LinkedHashMap<(String, int), Uint8List>();
  int bytes = 0;
  ObjectStore({required this.limit});

  Uint8List? take(String path, int version) {
    final Uint8List? file = _files.remove((path, version));
    return file == null ? null : _files[(path, version)] = file;
  }

  /// Copies [file], which is a view into a whole message.
  void add(String path, int version, Uint8List file) {
    final Uint8List own = Uint8List.fromList(file);
    bytes += own.length - (_files.remove((path, version))?.length ?? 0);
    _files[(path, version)] = own;
    while (bytes > limit) {
      bytes -= _files.remove(_files.keys.first)!.length;
    }
  }
}

typedef _Revision = ({Pack pack, Map<String, int> edits});
typedef _Work = ({String op, int id, Parcel parcel, _Revision? revision, Atlas? atlas});

/// The thread's end. Runs one job at a time. Terrain tiles are remembered per
/// [Pack] object, so a revision keeps its snapshot until the page drops it.
class SketchServer {
  final SketchPost _send;
  final Map<int, _Revision> _revisions = <int, _Revision>{};
  // One region of the overworld pack lists at most 2 MB of objects.
  final ObjectStore _objects = ObjectStore(limit: 8 << 20);
  final Set<int> _cancelled = <int>{};
  final Queue<_Work> _queue = Queue<_Work>();
  final LocalSketches _sketches;
  Completer<Map<String, Uint8List>>? _fetch;
  Completer<Parcel>? _land;
  void Function()? _cancel;
  _Work? _running;
  Atlas? _atlas;

  /// Another start of the noise code. How fast a browser runs it depends on what it ran before.
  final OpenNoise? _fresh;
  SketchServer(this._send, OpenNoise open, {this._fresh}) : _sketches = LocalSketches(open) {
    _sketches
      ..models = _need
      ..lands = _borrow;
  }

  void receive(String op, int id, Parcel parcel) {
    switch (op) {
      case 'start':
        _send('ready', id, const Parcel(<String, dynamic>{}));
      case 'ping':
        _send('pong', id, const Parcel(<String, dynamic>{}));
      case 'pack':
        _update(id, parcel);
      case 'atlas':
        _atlas = parcelAtlas(parcel);
      case 'models':
        _fetch?.complete(parcel.toFiles());
        _fetch = null;
      case 'lands':
        _land?.complete(parcel);
      case 'cancel':
        if (id == _running?.id) {
          _cancel?.call();
        } else {
          _cancelled.add(id);
        }
      default:
        // The page may drop the revision while the job waits.
        _queue.add((op: op, id: id, parcel: parcel, revision: _revisions[parcel.meta['pack']], atlas: _atlas));
        if (_running == null) unawaited(_drain());
    }
  }

  void _update(int id, Parcel parcel) {
    final _Revision? base = _revisions[parcel.meta['base']];
    final Map<String, Uint8List> files = <String, Uint8List>{...?base?.pack.files};
    for (final String name in List<String>.from(parcel.meta['gone'])) {
      files.remove(name);
    }
    files.addAll(parcel.toFiles());
    _revisions.remove(parcel.meta['drop']);
    _revisions[id] = (
      pack: Pack(parcel.meta['key'], files, lands: parcel.meta['lands']),
      edits: <String, int>{...?base?.edits, for (final String name in List<String>.from(parcel.meta['stale'])) name: id},
    );
  }

  /// Object files make up most of a pack, so they arrive when a job asks.
  Future<Map<String, Uint8List>> _need(Set<String> paths) async {
    final _Work work = _running!;
    final Map<String, int> edits = work.revision!.edits;
    final Map<String, Uint8List> out = <String, Uint8List>{};
    final List<String> missing = <String>[];
    for (final String path in paths) {
      final Uint8List? file = _objects.take(path, edits[path] ?? 0);
      if (file == null) {
        missing.add(path);
      } else {
        out[path] = file;
      }
    }
    if (missing.isEmpty) return out;
    final Completer<Map<String, Uint8List>> fetch = _fetch = Completer<Map<String, Uint8List>>();
    _send('models', work.id, Parcel(<String, dynamic>{'names': missing}));
    (await fetch.future).forEach((String path, Uint8List file) {
      out[path] = file;
      _objects.add(path, edits[path] ?? 0, file);
    });
    return out;
  }

  Future<Uint8List?> _borrow(String file) async {
    final Completer<Parcel> land = _land = Completer<Parcel>();
    _send('lands', _running!.id, Parcel(<String, dynamic>{'name': file}));
    final Parcel answer = await land.future;
    return answer.arrays.isEmpty ? throw answer.toFailure() : answer.toFiles()[file];
  }

  Future<Parcel> _do<T>(SketchJob<T> job, Parcel Function(T) pack) async {
    _cancel = job.cancel;
    final Parcel answer = pack(await job.result);
    if (job.inputs case final PreviewInputs inputs?) answer.meta['reads'] = inputs.toJson();
    return answer;
  }

  Future<Parcel> _survey(Pack pack, Parcel editor) {
    bool active = true;
    _cancel = () => active = false;
    return surveyPack(pack, editor.toFiles(), () => active);
  }

  Future<Parcel> _work(String op, int id, Parcel parcel, Pack? pack) {
    final int? seed = parcel.meta['seed'];
    return switch (op) {
      // A mesh for the page's 3D view can be built here, before the arrays leave.
      'region' => _do(
        _sketches.region((pack: pack!, seed: seed!, x: parcel.meta['x'], z: parcel.meta['z']),
            onLand: parcel.meta['land'] != true ? null : (RegionVolume land) =>
                _send('part', id, Parcel.region((volume: land, pools: null, sampled: false, missing: const <String>[])))), Parcel.region),
      'nearestLand' => _do(_sketches.nearestLand(pack!, seed!, parcel.meta['x'], parcel.meta['z']),
        ((int, int) square) => Parcel(<String, dynamic>{'x': square.$1, 'z': square.$2})),
      'land' => _do(
        _sketches.land(pack!, seed!, parcel.toMapRequest(),
            rough: parcel.meta['rough'],
            share: parcel.toShare(),
            onHead: (MapHead head) => _send('part', id, Parcel.mapHead(head)),
            onRows: (MapRows rows) => _send('part', id, Parcel.mapRows(rows))),
        Parcel.starts),
      'water' => _do(_sketches.water(pack!, seed!, parcel.toMapRequest(), pools: parcel.toPools()), Parcel.water),
      'rivers' => _do(_sketches.rivers(pack!, seed!, parcel.toMapRequest(), pools: parcel.toPools()), Parcel.map),
      'noise' => _do(
        _sketches.samples(pack!, seed!, parcel.toNoiseRequest(), parcel.meta['from'], parcel.meta['to'],
            solo: (parcel.meta['solo'] as List<dynamic>?)?.cast<int>(), override: parcel.meta['override']),
        Parcel.values),
      'costs' => _do(
        (_fresh == null ? _sketches : LocalSketches(_fresh)).costsWith(pack!, (PackNoise noise, bool Function() active) =>
            measureCosts(noise, pack, parcel.toCostRequest(), active,
                (String source, double? cost, double done) => _send('part', id, Parcel.cost(source, cost, done)))),
        (bool done) => Parcel(<String, dynamic>{'done': done})),
      'ground' => _do(_sketches.blocks(pack!, seed!, parcel.toBlockRequest()), Parcel.blockSketch),
      'shade' => _do(_sketches.shade(parcel.toNoise(), parcel.toLook()), Parcel.pixels),
      'cave' => _do(_sketches.cave(pack!, seed!, parcel.toCavePosition(), parcel.meta['doc']), Parcel.cave),
      'cavePicture' => _do(_sketches.cavePicture(pack!, seed!, parcel.meta['file'], parcel.meta['doc'], parcel.meta['pixels']), imageParcel),
      'dress' => _do(_sketches.dress(pack!, seed!, parcel.arrays.isEmpty ? null : parcel.toCave(), home: parcel.toCaveHome()), Parcel.scene),
      'survey' => _survey(pack!, parcel),
      'variant' => _do(_sketches.variant(pack!, parcel.meta['file'], parcel.meta['number']), bytesParcel),
      'object' => _do(_sketches.objectPicture(parcel.arrays.single as Uint8List, _running!.atlas!, parcel.meta['pixels']), imageParcel),
      'chests' => _do(
        _sketches.chests(pack!, parcel.meta['file'], parcel.meta['from'], parcel.meta['to'], List<int>.from(parcel.meta['sizes'])),
        Parcel.values),
      // Direct calls keep this code in the one file that a worker has.
      'schematic' => Future<Parcel>.sync(() => bytesParcel(objectSchematic(parcel.arrays.single as Uint8List))),
      'leaves' => Future<Parcel>.sync(() => leavesParcel(fixLeaves(parcel.arrays.single as Uint8List, leafSeed(parcel.meta['key']), reach: parcel.meta['reach']))),
      'build' => Future<Parcel>.sync(
        () => buildParcel(readBuild(parcel.meta['name'], parcel.arrays.single as Uint8List, 
          air: parcel.meta['air'], renamed: Map<String, String>.from(parcel.meta['renamed'])))),
      _ => throw StateError('Unknown sketch $op'),
    };
  }

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final _Work work = _queue.removeFirst();
      if (_cancelled.remove(work.id)) continue;
      _running = work;
      try {
        _send('done', work.id, await _work(work.op, work.id, work.parcel, work.revision?.pack));
      } on SketchCancelled {
        // The page has already dropped this job.
      } catch (error) {
        _send('failed', work.id, Parcel.failure(error));
      }
      _running = null;
      _cancel = null;
    }
    // Late cancels of finished jobs.
    _cancelled.clear();
  }
}
