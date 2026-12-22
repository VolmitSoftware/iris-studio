import 'cave_water.dart';
import 'host.dart';
import 'live_region.dart';
import 'pack.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'sketches.dart';

typedef KeptRegion = ({int seed, RegionSketch value, PreviewInputs inputs});
typedef _Map = ({int seed, WorldMap value, PreviewInputs inputs, CaveWater? pools});

/// The last estimates of one host. An edit only drops those that read it.
class KeptSketches {
  static const int _regionLimit = 3, _regionBytes = 96 << 20, _mapLimit = 8;
  static final Expando<KeptSketches> _all = Expando<KeptSketches>();
  final List<KeptRegion> _regions = <KeptRegion>[];
  final List<_Map> _maps = <_Map>[];
  KeptSketches._();
  factory KeptSketches.of(Sketches sketches) => _all[sketches] ??= KeptSketches._();

  void clear() {
    _regions.clear();
    _maps.clear();
  }

  static int _size(RegionVolume volume) => volume.runs.lengthInBytes + volume.offsets.lengthInBytes;

  /// Cave pools of a finished region show on the river map and as water over biomes.
  static bool _pooled(MapRequest r) =>
      r.layer == 'RIVER' || r.layer == 'BIOME' && r.water && r.display == 'PICKS';

  KeptRegion? region(RegionInput input) {
    for (final KeptRegion kept in _regions.reversed) {
      final RegionVolume volume = kept.value.volume;
      if (kept.seed == input.seed && volume.x == input.x && volume.z == input.z && kept.inputs.matches(input.pack)) {
        _regions
          ..remove(kept)
          ..add(kept);
        return kept;
      }
    }
    return null;
  }

  void addRegion(int seed, RegionSketch value, PreviewInputs inputs) {
    _regions.add((seed: seed, value: value, inputs: inputs));
    int held = _regions.fold<int>(0, (int sum, KeptRegion kept) => sum + _size(kept.value.volume));
    while (_regions.length > 1 && (_regions.length > _regionLimit || held > _regionBytes)) {
      held -= _size(_regions.removeAt(0).value.volume);
    }
  }

  WorldMap? map(Pack pack, int seed, MapRequest request, {CaveWater? pools}) {
    for (final _Map kept in _maps.reversed) {
      if (kept.seed == seed &&
          kept.value.request.matches(request) &&
          (!_pooled(request) || identical(kept.pools, pools)) &&
          kept.inputs.matches(pack)) {
        return kept.value;
      }
    }
    return null;
  }

  Future<WorldMap> keepMap(int seed, SketchJob<WorldMap> job, {CaveWater? pools}) async {
    final WorldMap map = await job.result;
    if (job.inputs case final PreviewInputs inputs?) {
      _maps.add((seed: seed, value: map, inputs: inputs, pools: pools));
      if (_maps.length > _mapLimit) _maps.removeAt(0);
    }
    return map;
  }
}
