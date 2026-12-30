part of 'studio.dart';

typedef _FieldTile = (String, int, int);

/// Read the tiles touched by this model. The middle one is also the swatch
/// in the graph. Changing a displacement can use the same samples.
class _RecipeFields {
  static const int _size = 129, _half = _size ~/ 2;
  final _jobs = <_FieldTile, SketchJob<NoiseGrid>>{};
  final _results = <_FieldTile, NoiseGrid>{};
  final _errors = <_FieldTile, String>{};
  final _active = <_FieldTile>{};
  final _pictures = Expando<Pixels>();
  Pack? _source;
  bool _limited = false;
  bool get pending => _active.any((k) => !_results.containsKey(k) && !_errors.containsKey(k));
  String? get error =>
      _limited ? 'Part of this object is outside the sampled area.' : _active.map((k) => _errors[k]).nonNulls.firstOrNull;

  void _forget(_FieldTile key) {
    _jobs.remove(key)?.cancel();
    _errors.remove(key);
    _results.remove(key);
    _active.remove(key);
  }

  void clear() {
    _jobs.keys.toList().forEach(_forget);
    _source = null;
  }

  void follow(Pack pack) {
    if (identical(pack, _source)) return;
    for (final key in _jobs.keys.toList()) {
      if (_jobs[key]!.inputs?.matches(pack) != true) _forget(key);
    }
    _source = pack;
  }

  String _id(Object style, int seed) => '$seed/${jsonEncode(style)}';

  Pixels? swatch(Json warp, int seed) {
    final id = _id(warp['noise'] ?? ProceduralWarp.noise, seed + (warp['salt'] as int? ?? ProceduralWarp.salt));
    final grid = _results[(id, 0, 0)];
    if (grid == null) return null;
    return _pictures[grid] ??= grid.image(colours: NoiseColours.grayscale);
  }

  WarpField reader(_Studio app, _DesignerState ui) {
    _active.clear();
    _limited = false;
    return (Json style, int seed) {
      final String id = _id(style, seed);
      final tiles = <(int, int), NoiseGrid?>{};
      NoiseGrid? tile(int x, int z) => tiles.putIfAbsent((x, z), () {
        final key = (id, x, z);
        _active.add(key);
        if (_jobs.containsKey(key)) return _results[key];
        if (_jobs.length >= 64) {
          final old = _jobs.keys.where((k) => !_active.contains(k)).firstOrNull;
          if (old == null) {
            _active.remove(key);
            _limited = true;
            return null;
          }
          _forget(old);
        }
        final job = _jobs[key] = app.sketches.noise(
          app.pack,
          seed,
          NoiseRequest('procedural/warp.json', span: _size * 1.0, size: _size, x: x, z: z),
          override: style,
        );
        void finish(void Function() record) {
          if (!app.mounted || !identical(job, _jobs[key])) return;
          record();
          if (_active.contains(key) && !ui.exact) {
            app.setState(() => ui.signature = null);
          }
        }

        job.result.then(
          (grid) => finish(() => _results[key] = grid),
          onError: (Object e) => finish(() => _errors[key] = problemText(e)),
        );
        return null;
      });
      final center = tile(0, 0);
      return (int u, int v) {
        if (u.abs() <= _half && v.abs() <= _half) {
          return center?.at(u + _half, v + _half);
        }
        final int x = ((u + _half) / _size).floor() * _size;
        final int z = ((v + _half) / _size).floor() * _size;
        return tile(x, z)?.at(u - x + _half, v - z + _half);
      };
    };
  }
}
