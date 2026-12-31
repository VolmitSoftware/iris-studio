import 'dart:async';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'host.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'problem.dart';
import 'resources.dart';

/// The files that a field is made from, also those that are missing.
class NoiseInputs {
  final String path, project;
  final Map<String, Uint8List?> _files;

  /// Whether the field reads an image, which only Iris does. One that also reads a world has no picture at all.
  final bool needsIris;

  factory NoiseInputs(ResourceIndex index, String path) {
    final Pack pack = index.pack;
    final Map<String, Uint8List?> files = <String, Uint8List?>{
      for (final String file in index.dependencies(path)) file: pack.files[file],
    };
    return NoiseInputs._(path, pack.key, files, files.keys.any((String file) => file.startsWith('image-maps/')) &&
        !files.keys.any((String file) => file.startsWith('expressions/') && _readsWorld(pack, file)));
  }
  NoiseInputs._(this.path, this.project, this._files, this.needsIris);

  static bool _readsWorld(Pack pack, String file) {
    if (!pack.files.containsKey(file)) return false;
    try {
      final Json document = pack.read(file);
      return <Object?>[document['variables'], document['functions']].whereType<List<dynamic>>().any((List<dynamic> rows) =>
          rows.any((Object? row) => row is Json && (row['engineValue'] ?? row['engineStreamValue']) != null));
    } on FormatException {
      return false;
    }
  }

  bool matches(Pack pack, String file) =>
      path == file &&
      project == pack.key &&
      _files.entries.every((MapEntry<String, Uint8List?> each) => identical(pack.files[each.key], each.value));
}

/// Samples a field with Iris. One visible field owns one sampler. Changes to palette, layout or selection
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
        error = problemText(e);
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
