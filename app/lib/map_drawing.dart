import 'dart:async';
import 'dart:math' as math;

import 'cave_water.dart';
import 'host.dart';
import 'land_map.dart';
import 'pack.dart';
import 'preview_inputs.dart';
import 'sketches.dart';
import 'terrain_grid.dart' show hasRivers, showsRivers, showsWaterBlocks;

/// The part of a map that one thread draws.
typedef MapShare = ({int lane, int lanes});
const MapShare wholeMap = (lane: 0, lanes: 1);

/// The rows that a thread draws at once.
const int mapBand = 32;

/// The bands of a [share], from the middle of the map outwards.
List<(int from, int to)> bandsOf(int size, MapShare share) {
  final List<int> starts = <int>[for (int from = 0; from < size; from += mapBand) from]
    ..sort((int a, int b) => (2 * a + mapBand - size).abs().compareTo((2 * b + mapBand - size).abs()));
  return <(int, int)>[
    for (int i = share.lane; i < starts.length; i += share.lanes) (starts[i], math.min(size, starts[i] + mapBand)),
  ];
}

/// Puts a map together from the land of Iris and the rivers that Studio estimates.
mixin MapDrawing {
  static const Duration _pause = Duration(milliseconds: 90);

  /// Draws the land of a map without its rivers. The result is where structures may start.
  SketchJob<List<StartChunk>> land(Pack pack, int seed, MapRequest request,
      {required bool rough, required void Function(MapHead head) onHead, required void Function(MapRows rows) onRows});

  /// What the rivers change on the land.
  SketchJob<MapWater> water(Pack pack, int seed, MapRequest request, {CaveWater? pools});

  /// The rivers with the blocks in them.
  SketchJob<WorldMap> rivers(Pack pack, int seed, MapRequest request, {CaveWater? pools});

  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request, {CaveWater? pools, void Function(WorldMap part)? onPart}) {
    MapSheet? sheet;
    Timer? pending;
    bool over = false;
    void show() {
      if (onPart == null || over) return;
      pending ??= Timer(_pause, () {
        pending = null;
        if (sheet case final MapSheet drawn? when !over) onPart(drawn.map());
      });
    }

    final bool wet = showsRivers(request) && pools != null || hasRivers(pack, request), blocks = wet && showsWaterBlocks(request);
    MapWater? early;
    // The river map with blocks replaces the land under it, so without a first look nobody sees that.
    final SketchJob<List<StartChunk>>? ground = blocks && onPart == null
        ? null
        : land(pack, seed, request, rough: onPart != null, onHead: (MapHead head) {
            if (sheet != null) return;
            sheet = MapSheet(request, head);
            if (early case final MapWater water?) sheet!.flow(water);
          }, onRows: (MapRows rows) {
            sheet!.add(rows);
            show();
          });
    final SketchJob<WorldMap>? detailed = blocks ? rivers(pack, seed, request, pools: pools) : null;
    final SketchJob<MapWater>? flowing = wet && !blocks ? water(pack, seed, request, pools: pools) : null;
    final List<SketchJob<Object>> parts = <SketchJob<Object>>[?ground, ?detailed, ?flowing];
    void stop() {
      over = true;
      pending?.cancel();
      for (final SketchJob<Object> part in parts) {
        part.cancel();
      }
    }

    late final SketchJob<WorldMap> whole;
    void report(Iterable<SketchJob<Object>> read) {
      final PackTrace trace = PackTrace(pack);
      for (final SketchJob<Object> job in read) {
        final PreviewInputs? inputs = job.inputs;
        if (inputs == null) return;
        trace.absorb(inputs);
      }
      whole.inputs = trace.inputs;
    }

    Future<WorldMap> draw() async {
      try {
        if (detailed != null) {
          ground?.result.ignore();
          final WorldMap map = await detailed.result;
          report(<SketchJob<Object>>[detailed]);
          return map;
        }
        final Future<void>? flow = flowing?.result.then((MapWater water) {
          early = water;
          sheet?.flow(water);
          show();
        });
        final List<StartChunk> starts = (await Future.wait(<Future<Object?>>[ground!.result, ?flow], eagerError: true)).first! as List<StartChunk>;
        report(parts);
        return sheet!.map(complete: true, starts: starts);
      } finally {
        stop();
      }
    }

    return whole = SketchJob<WorldMap>(draw(), stop);
  }
}
