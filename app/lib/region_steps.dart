import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_region.dart';
import 'live_region.dart' show RegionInput;
import 'preview_inputs.dart';
import 'shaped_ground.dart';
import 'sketches.dart' show ModelSource;
import 'terrain_grid.dart';

/// The land of a region with its bank materials and shore plants by column, its 3D terrain where a biome has any, and the
/// prints of its outline.
typedef RegionLand = ({
  TerrainGrid grid,
  ShapedLand? shape,
  Map<int, (Json, int)> banks,
  Map<int, List<dynamic>> shores,
  Uint32List? prints,
});

/// One step of an estimate, kept until something that it was made from changes.
class KeptStep<T> {
  (Object, PackTrace, T)? _last;

  /// [key] stands for what the step takes from elsewhere than the pack.
  Future<T> of(Object key, PackTrace pack, Future<T> Function(PackTrace pack) make, {Future<bool> Function(T value)? holds}) async {
    if (_last case (final Object old, final PackTrace trace, final T value)
        when old == key && trace.inputs.matches(pack.source) && (holds == null || await holds(value))) {
      return value;
    }
    _last = null;
    final PackTrace trace = PackTrace(pack.source);
    final T value = await make(trace);
    _last = (key, trace, value);
    return value;
  }

  /// Tells [pack] what the step has read so far.
  void report(PackTrace pack) {
    if (_last case (_, final PackTrace trace, _)) pack.absorb(trace.inputs);
  }

  void drop() => _last = null;
}

/// The steps of the last region that most edits leave alone.
class RegionSteps {
  final KeptStep<RegionLand> _land = KeptStep<RegionLand>();
  final KeptStep<RegionCaves?> _caves = KeptStep<RegionCaves?>();

  Future<RegionLand> land(RegionInput source, PackTrace pack, Future<RegionLand> Function(PackTrace pack) make) =>
      _land.of((source.seed, source.x, source.z), pack, (PackTrace trace) {
        _caves.drop();
        return make(trace);
      });

  /// Caves end below the ground of [land].
  Future<RegionCaves?> caves(RegionLand land, PackTrace pack, ModelSource? models, Future<RegionCaves?> Function(PackTrace pack) make) =>
      _caves.of(land.grid.heights, pack, make,
          holds: models == null ? null : (RegionCaves? caves) async {
            if (caves == null) return true;
            final Map<String, Uint8List> now = await models(caves.files);
            return caves.files.every((String path) => _equal(caves.models[path], now[path]));
          });

  void report(PackTrace pack) {
    _land.report(pack);
    _caves.report(pack);
  }

  static bool _equal(Uint8List? a, Uint8List? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || b.length != a.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
