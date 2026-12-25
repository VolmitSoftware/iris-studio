import 'dart:async';
import 'dart:typed_data';

import 'host.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'resources.dart';

/// Track the immutable bytes of this field, including missing references.
/// Engine streams can use any part of a dimension, so keep those fields
/// tied to the full revision.
class NoiseInputs {
  final String path, project;
  final _files = <String, Uint8List?>{};
  Pack? _dynamic;

  /// Whether some value of the field comes from a world or an image.
  bool get needsWorld => _dynamic != null || _files.keys.any((String file) => file.startsWith('image-maps/'));

  NoiseInputs(ResourceIndex index, this.path) : project = index.pack.key {
    final pack = index.pack;
    for (final file in index.dependencies(path)) {
      final bytes = _files[file] = pack.files[file];
      if (bytes == null || !file.startsWith('expressions/')) continue;
      try {
        final doc = pack.read(file);
        for (final key in ['variables', 'functions']) {
          final rows = doc[key];
          if (rows != null &&
              (rows is! List ||
                  rows.any(
                    (v) =>
                        v is! Map ||
                        v['engineValue'] != null ||
                        v['engineStreamValue'] != null,
                  ))) {
            _dynamic = pack;
          }
        }
      } on FormatException {
        _dynamic = pack;
      }
    }
  }

  bool matches(Pack pack, String file) =>
      path == file &&
      project == pack.key &&
      (_dynamic == null || _dynamic == pack) &&
      _files.entries.every((e) => identical(pack.files[e.key], e.value));
}

/// Samples a field that needs a world. One visible field owns one sampler. Changes to palette, layout or selection
/// never invalidate the underlying samples or start another engine.
class LiveNoise {
  final NoiseWorker worker;
  final void Function() changed;
  final Duration delay;
  LiveNoise(
    this.worker,
    this.changed, {
    this.delay = const Duration(milliseconds: 260),
  });

  Timer? _timer;
  int _revision = 0;
  bool _running = false;
  Object? _key;
  NoiseGrid? grid;
  String? error;
  bool get pending => _running || _timer?.isActive == true;

  void follow(
    Pack pack,
    int seed,
    NoiseRequest request, {
    NoiseInputs? inputs,
  }) {
    if (inputs?.matches(pack, request.path) != true) inputs = null;
    final key = (
      inputs ?? pack,
      seed,
      request.path,
      request.x,
      request.z,
      request.span,
      request.size,
    );
    if (_key == key) return;
    _key = key;
    final revision = ++_revision;
    _timer?.cancel();
    if (_running) worker.cancel();
    _running = false;
    grid = null;
    error = null;
    _timer = Timer(delay, () async {
      _running = true;
      try {
        final Float32List data = await worker.noise(pack, seed, request);
        if (revision != _revision) return;
        if (data.length != request.size * request.size) {
          throw const FormatException('Incomplete noise samples.');
        }
        grid = NoiseGrid(data, request.size);
      } catch (e) {
        if (revision != _revision) return;
        error = e is FormatException ? e.message : e.toString();
      }
      _running = false;
      changed();
    });
  }

  void dispose() {
    _revision++;
    _timer?.cancel();
    _running = false;
    worker.cancel();
  }
}
