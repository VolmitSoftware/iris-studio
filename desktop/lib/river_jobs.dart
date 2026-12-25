import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/pack.dart';

import 'engine.dart';

/// Coalesce pointer movement while one short water batch finishes. Only the
/// latest camera can request the next frame.
class RiverJobs {
  final Engine engine;
  RiverJobs(this.engine);

  int _revision = 0;
  ({Pack pack, int seed, Future<void> ready})? _batch;

  void cancelPreview() {
    _revision++;
    if (_batch == null) engine.cancel();
  }

  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) async {
    final revision = ++_revision;
    final batch = _batch;
    if (batch != null) {
      if (batch.pack != pack || batch.seed != seed) engine.cancel();
      await batch.ready;
    }
    if (revision != _revision) throw const PreviewCancelled();
    final done = Completer<void>();
    _batch = (pack: pack, seed: seed, ready: done.future);
    try {
      final frame = await engine.map(
        pack,
        seed,
        request,
        report: report,
        progressive: true,
      );
      if (revision != _revision) throw const PreviewCancelled();
      return frame;
    } finally {
      _batch = null;
      done.complete();
    }
  }
}

/// A resource window owns both its map and its streamed terrain.
class GeographyWorker implements RegionWorker, MapWorker {
  final Engine engine;
  late final jobs = RiverJobs(engine);
  GeographyWorker(Engine parent) : engine = Engine.beside(parent);
  @override
  bool get hasEngine => engine.installed;
  @override
  void cancelLiveRegion() => cancel();
  @override
  void cancel() {
    jobs.cancelPreview();
    engine.cancel();
  }

  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    if (settles(request)) {
      return jobs.map(pack, seed, request, report: report);
    }
    return engine.map(pack, seed, request, report: report);
  }

  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) => engine.generateRegion(pack, seed, x, z, report: report, chunks: chunks);
}
