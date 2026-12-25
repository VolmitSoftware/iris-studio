import 'dart:convert';
import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'caves.dart' show CaveCell, caveNumber;
import 'iris_engine.dart';
import 'iris_values.dart';
import 'java_numbers.dart';
import 'smooth_noise.dart';
import 'pixels.dart';

/// One silhouette of a pack. Every pillar picks its own value from a range.
class PillarForm {
  final CavePillarShape shape;
  final int weight, minHeight, maxHeight;
  final PillarStandChoice choice;

  /// [thickness] is what the pillars use for a form without its own.
  PillarForm(Json form, Object? thickness)
      : shape = CavePillarShape.values.asNameMap()[form['shape']] ??
            CavePillarShape.values.byName(CavePillarForm.shape),
        weight = caveNumber(form['weight'], CavePillarForm.weight).round(),
        minHeight = caveNumber(form['minHeight'], CavePillarForm.minHeight).round(),
        maxHeight = caveNumber(form['maxHeight'], CavePillarForm.maxHeight).round(),
        choice = PillarStandChoice(
          thickness: _span(form['thickness'] ?? thickness, CavePillars.thickness),
          foot: _span(form['foot'], CavePillarForm.foot),
          head: _span(form['head'], CavePillarForm.head),
          lean: _span(form['lean'], CavePillarForm.lean),
          roughness: _span(form['roughness'], CavePillarForm.roughness),
        );

  static PillarStandSpan _span(Object? value, double fallback) => value is Json
      ? PillarStandSpan(least: caveNumber(value['min'], CaveValue.min), most: caveNumber(value['max'], CaveValue.max))
      : PillarStandSpan(least: caveNumber(value, fallback), most: caveNumber(value, fallback));
}

final Map<(String, int), Pixels> _pictures = <(String, int), Pixels>{};
final SmoothNoise _pictureRoughness = SmoothNoise(1, PillarStands.UNEVENNESS_BLOCKS);

/// A pillar of this form from the side, between its floor and its ceiling.
Pixels pillarPicture(Json form, Object? thickness, {required int size}) {
  final (String, int) key = (jsonEncode(<Object?>[form, form['thickness'] ?? thickness]), size);
  final Pixels? known = _pictures[key];
  if (known != null) return known;
  if (_pictures.length > 256) _pictures.clear();
  final PillarForm shape = PillarForm(form, thickness);
  const double usual = 26;
  final double height = usual.clamp(shape.minHeight, math.max(shape.minHeight, shape.maxHeight)).toDouble();
  final PillarStand stand = PillarStand.grown(shape.shape, 0, 0, 0, height, shape.choice, Long.of(5));
  final double reach = stand.reach();
  double outside(double x, double y, double z) => stand.outside(x, y, z, _pictureRoughness.at(x, y, z));
  double west = 0, east = 0;
  for (double x = -reach; x <= reach; x++) {
    bool solid = false;
    for (double y = 1; y < height && !solid; y += 2) {
      for (double z = -reach; z <= reach && !solid; z += 1.5) {
        solid = outside(x, y, z) <= 0;
      }
    }
    if (solid) {
      west = math.min(west, x);
      east = math.max(east, x);
    }
  }
  final int band = math.max(2, size ~/ 14);
  final double block = math.max(height / (size - 2 * band), (east - west + 4) / size);
  final int roof = size - band - (height / block).round();
  final Pixels canvas = Pixels(size, size);
  int tint(int rgb, double light) => Pixels.channels(
      ((rgb >> 16) * light).round().clamp(0, 255), (((rgb >> 8) & 255) * light).round().clamp(0, 255), ((rgb & 255) * light).round().clamp(0, 255));
  // Basalt columns end in steps, which a long stride would jump over.
  final double longest = shape.shape == CavePillarShape.HEXAGONS ? block : double.infinity;
  final int air = Pixels.opaque(0x0b1220), rock = tint(CaveCell.rock.rgb, 1.7);
  for (int v = 0; v < size; v++) {
    final double y = height - (v - roof + .5) * block;
    for (int u = 0; u < size; u++) {
      final int at = v * size + u;
      if (v < roof || v >= size - band) {
        canvas.rgba[at] = rock;
        continue;
      }
      canvas.rgba[at] = air;
      final double x = (west + east) / 2 + (u + .5 - size / 2) * block;
      for (double z = -reach; z < reach;) {
        final double away = outside(x, y, z);
        if (away > 0) {
          z += (away * .6).clamp(block * .5, longest);
          continue;
        }
        const double e = .35;
        final double nx = outside(x + e, y, z) - outside(x - e, y, z), ny = outside(x, y + e, z) - outside(x, y - e, z);
        final double nz = outside(x, y, z + e) - outside(x, y, z - e);
        final double length = math.max(1e-6, math.sqrt(nx * nx + ny * ny + nz * nz));
        canvas.rgba[at] = tint(CaveCell.pillar.rgb, .5 + .5 * math.max(0, (-.55 * nx + .6 * ny - .58 * nz) / length));
        break;
      }
    }
  }
  return _pictures[key] = canvas;
}
