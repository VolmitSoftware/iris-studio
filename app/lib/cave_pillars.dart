import 'dart:convert';
import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'caves.dart' show CaveCell, caveNumber;
import 'iris_engine.dart';
import 'iris_values.dart';
import 'java_numbers.dart';
import 'noise.dart' show SmoothNoise;
import 'pixels.dart';

/// The lowest and the highest open block edge of a room at one place.
typedef CaveRoom = (double floor, double ceiling);

/// One silhouette of a pack. Every pillar picks its own value from a range.
class PillarForm {
  final CavePillarShape shape;
  final int weight, minHeight, maxHeight;
  final (double, double) thickness, foot, head, lean, roughness;

  /// [thickness] is what the pillars use for a form without its own.
  PillarForm(Json form, Object? thickness)
      : shape = CavePillarShape.values.asNameMap()[form['shape']] ??
            CavePillarShape.values.byName(CavePillarForm.shape),
        weight = caveNumber(form['weight'], CavePillarForm.weight).round(),
        minHeight = caveNumber(form['minHeight'], CavePillarForm.minHeight).round(),
        maxHeight = caveNumber(form['maxHeight'], CavePillarForm.maxHeight).round(),
        thickness = _range(form['thickness'] ?? thickness, CavePillars.thickness),
        foot = _range(form['foot'], CavePillarForm.foot),
        head = _range(form['head'], CavePillarForm.head),
        lean = _range(form['lean'], CavePillarForm.lean),
        roughness = _range(form['roughness'], CavePillarForm.roughness);

  static (double, double) _range(Object? value, double fallback) => value is Json
      ? (caveNumber(value['min'], CaveValue.min), caveNumber(value['max'], CaveValue.max))
      : (caveNumber(value, fallback), caveNumber(value, fallback));

  bool fits(double height) => height >= minHeight && height <= maxHeight;

  PillarStand stand(double x, double z, CaveRoom room, Long seed, PillarStandDice dice) {
    double pick((double, double) range, int roll) => range.$1 + (range.$2 - range.$1) * dice.roll(roll);
    final double height = room.$2 - room.$1;
    return PillarStand(
      shape,
      PillarStandSize(
        x: x,
        z: z,
        floor: room.$1,
        height: height,
        radius: math.min(pick(thickness, 8) / 2, height * PillarStands.THICKEST_RADIUS_PER_HEIGHT),
        foot: pick(foot, 9),
        head: pick(head, 10),
        lean: pick(lean, 11),
        roughness: pick(roughness, 12),
      ),
      seed,
    );
  }

  double get reach => PillarStand.reach5(
      shape, math.max(1, math.max(thickness.$1, thickness.$2) / 2), math.max(foot.$1, foot.$2), math.max(head.$1, head.$2), math.max(lean.$1, lean.$2));
}

/// The pillars of a cavern that has forms. They stand as in Iris: at most one
/// place in each square of the spacing, measuring the room it stands in.
class PillarField {
  static final Long _acrossX = Long.of(341873128712), _acrossZ = Long.of(132897987541);

  final List<PillarForm> forms;
  final double spacing, square, chance;
  final String biome;
  final int ring;
  final Long _seed;

  PillarField._(Json pillars, List<dynamic> forms, int seed)
      : forms = <PillarForm>[for (final Json form in forms.whereType<Json>()) PillarForm(form, pillars['thickness'])],
        spacing = math.max(1, caveNumber(pillars['spacing'], CavePillars.spacing)),
        square = math.max(PillarStands.SMALLEST_SQUARE,
            pillars['spacing'] is Json ? caveNumber(pillars['spacing']['min'], CaveValue.min) : caveNumber(pillars['spacing'], CavePillars.spacing)),
        chance = caveNumber(pillars['chance'], CavePillars.chance),
        biome = '${pillars['biome'] ?? CavePillars.biome}',
        ring = caveNumber(pillars['ring'], CavePillars.ring).round(),
        _seed = Long.of(seed);

  /// Null without forms, where the pillar noise places round columns.
  static PillarField? of(Object? pillars, int seed) => pillars is Json && pillars['forms'] is List && pillars['forms'].isNotEmpty
      ? PillarField._(pillars, pillars['forms'] as List<dynamic>, seed)
      : null;

  bool get painted => biome.isNotEmpty;
  double get margin => painted ? math.max(ChunkPillars.TOUCHING_BLOCKS, ring.toDouble()) : 0;

  /// The pillars that reach into an area. [rooms] lists the open stretches at a place.
  List<PillarStand> near(double x, double z, double width, double depth, List<CaveRoom> Function(double x, double z) rooms) {
    final double reach = forms.fold(0.0, (double most, PillarForm form) => math.max(most, form.reach)) + margin;
    final List<PillarStand> found = <PillarStand>[];
    for (int across = ((x - reach) / square).floor(); across <= ((x + width + reach) / square).floor(); across++) {
      for (int along = ((z - reach) / square).floor(); along <= ((z + depth + reach) / square).floor(); along++) {
        final Long place = PillarStandDice.mix(_seed ^ PillarStandDice.mix(Long.of(across) * _acrossX + Long.of(along) * _acrossZ));
        final PillarStandDice dice = PillarStandDice(place);
        final double share = square / spacing;
        if (dice.roll(2) >= share * share * chance) continue;
        final double atX = (across + .5 + (dice.roll(0) - .5) * PillarStands.JITTER) * square;
        final double atZ = (along + .5 + (dice.roll(1) - .5) * PillarStands.JITTER) * square;
        for (final CaveRoom room in rooms(atX, atZ)) {
          final PillarStand? stand = _stand(atX, atZ, room, place + Long.of(room.$2.round() * 31));
          if (stand != null) found.add(stand);
        }
      }
    }
    return found;
  }

  PillarStand? _stand(double x, double z, CaveRoom room, Long seed) {
    final double height = room.$2 - room.$1;
    if (height < PillarStands.SMALLEST_ROOM_BLOCKS) return null;
    final PillarStandDice dice = PillarStandDice(PillarStandDice.mix(seed));
    final List<PillarForm> fitting = <PillarForm>[for (final PillarForm form in forms) if (form.fits(height)) form];
    double left = dice.roll(PillarStands.FORM_ROLL) * fitting.fold<int>(0, (int sum, PillarForm form) => sum + form.weight);
    for (final PillarForm form in fitting) {
      left -= form.weight;
      if (left < 0) return form.stand(x, z, room, seed, dice);
    }
    return null;
  }

  /// Whether the open block at [outside] blocks from a pillar takes its biome.
  bool paints(PillarStand stand, double outside, double y) =>
      painted &&
      (outside < ChunkPillars.TOUCHING_BLOCKS ||
          outside < ring && math.min(stand.above(y), stand.below(y)) <= ChunkPillars.GROUND_SLOPE_BLOCKS);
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
  final Long seed = Long.of(5);
  final PillarStand stand = shape.stand(0, 0, (0, height), seed, PillarStandDice(PillarStandDice.mix(seed)));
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
