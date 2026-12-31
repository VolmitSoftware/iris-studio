import 'host.dart';

/// Whether Iris finishes this map soon. Rivers shape land and biomes, and a wide
/// map crosses more catchments than Iris plans while someone waits.
bool settles(MapRequest request) =>
    request.layer == 'RIVER' || request.scale <= 4 && request.structure == null;

/// How long Iris plans on behind a preview link before the browser asks for the whole map again.
const Duration linkPause = Duration(seconds: 2);

/// Asks for a map until Iris has planned the rivers in it. A [progressive] request advances a
/// retained Iris tile by a short batch. Any other one takes longer and can retry once.
Future<WorldMap> followWater({
  required Future<WorldMap> Function() sample,
  required bool Function() active,
  required void Function(WorldMap) partial,
  required bool progressive,
  Duration pause = Duration.zero,
}) async {
  final elapsed = Stopwatch()..start();
  var attempts = 0;
  WorldMap? previous;
  while (true) {
    final map = await sample();
    if (!active()) throw const PreviewCancelled();
    attempts++;
    if (map.complete ||
        !settles(map.request) ||
        !progressive && (attempts >= 2 || map.request.layer != 'RIVER') ||
        elapsed.elapsed >= const Duration(minutes: 5)) {
      return map;
    }
    // A pending catchment can be completely empty. Keep the loader or
    // previous visible frame instead of reporting a dry landscape.
    // The bundled engine reuses a frame while its catchment is unchanged.
    // Leave selection, hover and the displayed image alone during that wait.
    if (!identical(previous, map) && map.shares.isNotEmpty) partial(map);
    previous = map;
    if (pause > Duration.zero) {
      await Future<void>.delayed(pause);
      if (!active()) throw const PreviewCancelled();
    }
  }
}
