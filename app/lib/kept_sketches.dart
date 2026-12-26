import 'cave_water.dart';
import 'host.dart';
import 'live_region.dart';
import 'pack.dart';
import 'preview_inputs.dart';
import 'region.dart';
import 'sketches.dart';

typedef KeptRegion = ({int seed, RegionSketch value, PreviewInputs inputs});
typedef _Finished = ({RegionInput input, RegionVolume volume, RegionWorker worker});
typedef _Map = ({int seed, WorldMap value, PreviewInputs inputs, CaveWater? pools});

/// The last estimates of one host. An edit only drops those that read it.
class KeptSketches {
  static const int _regionLimit = 3, _regionBytes = 96 << 20, _mapLimit = 8;
  static final Expando<KeptSketches> _all = Expando<KeptSketches>();
  final List<KeptRegion> _regions = <KeptRegion>[];
  final List<_Map> _maps = <_Map>[];

  /// Regions that Iris has finished. Only the worker that built one knows its cave pools.
  final List<_Finished> _finished = <_Finished>[];
  KeptSketches._();
  factory KeptSketches.of(Sketches sketches) => _all[sketches] ??= KeptSketches._();

  void clear() {
    _regions.clear();
    _maps.clear();
    _finished.clear();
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

  // Files in these folders never change a block.
  static const Set<String> _blockless = <String>{'entities', 'loot', 'markers', 'spawners'};
  static bool _sameBlocks(Pack a, Pack b) =>
      identical(a, b) ||
      a.key == b.key && a.lands == b.lands && a.files.difference(b.files).every((String path) => _blockless.contains(path.split('/').first));

  static bool _samePlace(RegionInput a, RegionInput b) => a.seed == b.seed && a.x == b.x && a.z == b.z;

  RegionVolume? finished(RegionInput input, RegionWorker worker) {
    for (final _Finished kept in _finished) {
      if (kept.worker != worker || !_samePlace(kept.input, input) || !_sameBlocks(kept.input.pack, input.pack)) continue;
      addFinished(input, kept.volume, worker);
      return kept.volume;
    }
    return null;
  }

  void addFinished(RegionInput input, RegionVolume volume, RegionWorker worker) {
    _finished
      ..removeWhere((_Finished kept) =>
          identical(kept.volume, volume) ||
          kept.worker == worker && _samePlace(kept.input, input) && _sameBlocks(kept.input.pack, input.pack))
      ..add((input: input, volume: volume, worker: worker));
    if (_finished.length > _regionLimit) _finished.removeAt(0);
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
