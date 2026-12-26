import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'host.dart' show MapSubject;
import 'iris_data.dart';
import 'iris_options.dart';
import 'materials.dart' show resolveMaterial;
import 'pack.dart';
import 'pack_kinds.dart' show capital;
import 'resources.dart' show loadKey;

/// The water on an estimated map, by its code. Dams follow from the flow that only Iris computes.
final Map<int, MapSubject> waterFeatures = <int, MapSubject>{
  for (final HydrologyFeature feature in HydrologyFeatures.values)
    if (const <HydrologyFeature>{
      HydrologyFeatures.stream,
      HydrologyFeatures.river,
      HydrologyFeatures.majorRiver,
      HydrologyFeatures.cascade,
      HydrologyFeatures.waterfall,
      HydrologyFeatures.mouth,
      HydrologyFeatures.pond,
      HydrologyFeatures.lake,
      HydrologyFeatures.seaInlet,
      HydrologyFeatures.cavePool,
      HydrologyFeatures.grotto,
      HydrologyFeatures.sinkingRiver,
    }.contains(feature))
      feature.code: MapSubject(
        feature.code,
        feature.color,
        'water/${feature.id}',
        capital(feature.id.replaceAll('_', ' ')),
      ),
};

Json readOrEmpty(Pack pack, String path) {
  if (!pack.files.containsKey(path)) return <String, dynamic>{};
  try {
    return pack.read(path);
  } on FormatException {
    return <String, dynamic>{};
  }
}

/// What maps show of a biome that only another dimension has.
Json borrowedBiome(String key, String color) => <String, dynamic>{'name': borrowedName(key), 'color': color};
String borrowedName(String key) => capital(key.substring(key.indexOf(':') + 1).replaceAll(RegExp('[_/]'), ' '));

MapSubject subjectOf(int id, String path, Json doc) {
  const List<int> fallback = <int>[
    0x7c9b4a, 0x53985b, 0xc5ac61, 0x375c9b, 0xb29050, 0x9886b6, 0x51a6a7, 0xd58766, 0xb4ce8a, //
  ];
  int hash = 0;
  for (final int unit in path.codeUnits) {
    hash = (hash * 31 + unit) & 0xffffff;
  }
  final int color = int.tryParse('${doc['color']}'.replaceAll('#', ''), radix: 16) ?? fallback[hash % fallback.length];
  return MapSubject(id, color, path, doc['name']?.toString() ?? loadKey(path));
}

/// Steps around the color wheel by the golden angle, so neighbours in a list
/// of caves never look alike.
int caveColour(int order) {
  final double hue = order * 137.508 % 360 / 60, light = const <double>[.56, .68, .44][order % 3];
  final double chroma = (1 - (2 * light - 1).abs()) * .42;
  int channel(int offset) {
    final double at = (hue + offset) % 6;
    final double ramp = math.min(1, math.max(0, (at - 3).abs() - 1));
    return ((light + chroma * (ramp - .5)) * 255).round();
  }

  return channel(0) << 16 | channel(4) << 8 | channel(2);
}

/// Where a map has nothing to show.
const int emptyColour = 0x1c1f26;
const int seaColour = 0x346899, lavaColour = 0xb95326;

/// The sea on a map of the rivers.
int deepColour(bool lava) => lava ? 0x4a3025 : 0x1e344b;

int _mix(int low, int high, double share) {
  final double t = share.clamp(0, 1);
  int channel(int shift) => ((low >> shift & 255) + ((high >> shift & 255) - (low >> shift & 255)) * t).round();
  return channel(16) << 16 | channel(8) << 8 | channel(0);
}

/// The colour of a [share] of the heaviest biome.
int loadColour(double share) {
  const List<int> stops = <int>[0x344151, 0x388a74, 0xc2954b, 0xc64b50];
  final double at = share.clamp(0, 1) * (stops.length - 1);
  final int from = math.min(at.floor(), stops.length - 2);
  return _mix(stops[from], stops[from + 1], at - from);
}

/// Match MapTileRenderer's default water, lowland, upland, rock and snow bands.
int heightColour(int y, int floor, int ceiling, int sea) {
  if (y < sea) return _mix(0x14305c, 0x32709a, 1 + (y - sea) / (sea - floor).clamp(1, 48));
  final double t = (y - sea) / (ceiling - sea).clamp(1, 160);
  if (t < .45) return _mix(0x4e804c, 0x978b5c, t / .45);
  if (t < .78) return _mix(0x978b5c, 0x7e7770, (t - .45) / .33);
  return _mix(0x7e7770, 0xe2e6e8, (t - .78) / .22);
}

/// Iris keeps 28% of the biome color beneath the hydrology overlay.
int overlayWater(int base, int feature) => _mix(base, feature, .72);

/// The northwest light of a map in Iris. Level ground keeps its colour.
double lightOf(double dx, double dz) =>
    ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz))).clamp(.55, 1.25);

/// One channel of [colour] in a [light].
int shaded(int colour, int shift, double light) => ((colour >> shift & 255) * light).round().clamp(0, 255);

/// Whether the sea of [dimension] is lava.
bool isLava(Pack pack, Json dimension) => switch (resolveMaterial(pack, dimension['fluidPalette'])?['palette']) {
  final List<dynamic> palette when palette.isNotEmpty =>
    '${resolveMaterial(pack, palette.first)?['block']}'.split('[').first.split(':').last == 'lava',
  _ => false,
};
