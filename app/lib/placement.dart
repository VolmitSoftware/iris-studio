import 'dart:math' as math;

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'host.dart';
import 'iris_values.dart';
import 'pixels.dart';
import 'water_config.dart' show numberOr;

/// Offline estimate. Sample linked biome and region rules at the center of
/// each proposed chunk, independently of the viewport's pixel resolution.
List<StartChunk> estimateStarts(
  MapRequest r,
  int seed,
  String dimension,
  Iterable<String> files,
  Json Function(String) read,
  ({String region, String biome, String? cave}) Function(int, int) scope,
) {
  final target = r.structure;
  if (target == null) return const [];
  final half = r.scale * r.size / 2;
  if (!(half > 0 && half <= 2048)) {
    throw const FormatException('Invalid placement extent');
  }
  int edge(double block) => ((block - 8) / 16).ceil();
  final left = edge(r.x - half), right = edge(r.x + half);
  final top = edge(r.z - half), bottom = edge(r.z + half);
  final starts = <StartChunk>{};
  for (final file in files) {
    final entries = read(file)['structures'];
    if (entries is! List) continue;
    for (final p in entries.whereType<Json>()) {
      final keys = p['structures'];
      if (keys is! List ||
          keys.isEmpty ||
          target != '*' && !keys.contains(target)) {
        continue;
      }
      int value(String key, int fallback) =>
          p[key] is num ? (p[key] as num).toInt() : fallback;
      final id = p['placementId'];
      final identity = id is String && id.trim().isNotEmpty
          ? id.trim()
          : keys.join('/');
      int salt = value('salt', IrisStructurePlacement.salt);
      for (final c in identity.codeUnits) {
        salt = (salt * 31 + c) & 0xffffffff;
      }
      // Absolute grid coordinates keep candidates fixed when panning or zooming.
      double unit(int x, int z, int axis) {
        final wave =
            math.sin(
              x * 12.9898 +
                  z * 78.233 +
                  seed * .731 +
                  salt * .043 +
                  axis * 3.21,
            ) *
            43758.5453;
        return wave - wave.floor();
      }

      void add(int x, int z) {
        if (x < left || x >= right || z < top || z >= bottom) return;
        if (file != dimension) {
          final local = scope(x * 16 + 8, z * 16 + 8);
          final bool ofCave = file == local.cave && (p['anchor'] ?? IrisStructurePlacement.anchor) == 'HEIGHT_BAND';
          if (file != local.region && file != local.biome && !ofCave) return;
        }
        starts.add((x: x, z: z));
      }

      switch (p['distribution'] ?? IrisStructurePlacement.distribution) {
        case 'DENSITY':
          final density = numberOr(p['density'], IrisStructurePlacement.density);
          for (int z = top; z < bottom; z++) {
            for (int x = left; x < right; x++) {
              if (unit(x, z, 0) < density) add(x, z);
            }
          }
        case 'CONCENTRIC_RINGS':
          final count = math.max(1, value('ringCount', IrisStructurePlacement.ringCount));
          final distance = math.max(1, value('ringDistance', IrisStructurePlacement.ringDistance));
          final spread = math.max(1, value('ringSpread', IrisStructurePlacement.ringSpread));
          // Avoid unbounded work on the browser UI thread for malformed inputs.
          if (count > 100000) {
            throw const FormatException('Use desktop for large ring sets.');
          }
          for (int i = 0; i < count; i += spread) {
            final ring = i ~/ spread + 1, slots = math.min(spread, count - i);
            final radius = distance * ring, offset = unit(ring, count, 0);
            for (int slot = 0; slot < slots; slot++) {
              final angle = (slot + offset) * 2 * math.pi / slots;
              add(
                (radius * math.cos(angle)).round(),
                (radius * math.sin(angle)).round(),
              );
            }
          }
        case 'RANDOM_SPREAD':
          final spacing = math.max(1, value('spacing', IrisStructurePlacement.spacing));
          final range =
              spacing -
              value('separation', IrisStructurePlacement.separation).clamp(0, spacing - 1);
          for (int z = (top / spacing).floor(); z * spacing < bottom; z++) {
            for (int x = (left / spacing).floor(); x * spacing < right; x++) {
              add(
                x * spacing + (unit(x, z, 0) * range).floor(),
                z * spacing + (unit(x, z, 1) * range).floor(),
              );
            }
          }
      }
    }
  }
  return starts.toList();
}

extension PlacementMap on WorldMap {
  double startX(StartChunk c) =>
      (c.x * 16 + 8 - request.x) / request.scale + request.size / 2;
  double startZ(StartChunk c) =>
      (c.z * 16 + 8 - request.z) / request.scale + request.size / 2;

  Iterable<StartChunk> within(MapBounds? box) => box == null
      ? starts
      : starts.where(
          (c) =>
              startX(c) >= box.x0 &&
              startX(c) < box.x1 &&
              startZ(c) >= box.z0 &&
              startZ(c) < box.z1,
        );

  StartChunk? nearest(double x, double z) {
    double best = math.min(10, 8 / request.scale + 3);
    StartChunk? found;
    for (final c in starts) {
      final dx = startX(c) - x, dz = startZ(c) - z;
      if (dx.abs() > best || dz.abs() > best) continue;
      final distance = math.sqrt(dx * dx + dz * dz);
      if (distance <= best) {
        best = distance;
        found = c;
      }
    }
    return found;
  }

  Raster placementImage([StartChunk? selected]) {
    if (starts.isEmpty) return image;
    final base = image.pixels();
    final canvas = im.Image(width: base.width, height: base.height, numChannels: 4)
      ..toUint8List().setAll(0, base.bytes);
    final edge = im.ColorRgb8(21, 23, 29), amber = im.ColorRgb8(255, 192, 78);
    final radius = starts.length > 1000 ? 1 : 4;
    void dot(StartChunk c, int size, im.Color color) => im.fillCircle(
      canvas,
      x: startX(c).floor(),
      y: startZ(c).floor(),
      radius: size,
      color: color,
    );
    for (final c in starts) {
      dot(c, radius + 1, edge);
      dot(c, radius, amber);
    }
    if (selected != null) {
      dot(selected, 8, edge);
      dot(selected, 6, im.ColorRgb8(255, 255, 255));
      dot(selected, 4, im.ColorRgb8(47, 115, 238));
    }
    return Pixels.of(canvas);
  }
}
