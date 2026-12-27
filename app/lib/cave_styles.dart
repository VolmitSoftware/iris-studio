import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_dressing.dart' show CaveRolls;
import 'iris_noise.dart';
import 'iris_values.dart';
import 'materials.dart' show resolveMaterial;
import 'pack.dart';
import 'pack_noise.dart';
import 'plant_patches.dart';
import 'water_config.dart' show numberOr;

/// A number from 0 to 1 for every block. The salt tells apart the rolls of
/// styles without a pattern.
abstract class CaveField {
  const CaveField();
  double call(int x, int y, int z, int salt);

  /// Reads what [call] will be asked for in one go: x, y and z of one block after the other.
  void expect(Int32List places) {}

  /// The numbers of many blocks: x, y and z of one after the other.
  Float32List all(Int32List places, int salt) {
    final Float32List values = Float32List(places.length ~/ 3);
    for (int i = 0; i < values.length; i++) {
      values[i] = this(places[i * 3], places[i * 3 + 1], places[i * 3 + 2], salt);
    }
    return values;
  }
}

/// The noise of Iris at every block, or the same in a whole column.
class _Pattern extends CaveField {
  final FieldReader _noise;
  final bool _flat;
  final num _zoom;
  const _Pattern(this._noise, this._flat, this._zoom);

  double _level(int y) => _flat ? 0 : y / _zoom;
  @override
  double call(int x, int y, int z, int salt) => _noise.at(x, z, _level(y));

  @override
  void expect(Int32List places) => _noise.expect(_moved(places));

  @override
  Float32List all(Int32List places, int salt) => _noise.all(_moved(places));

  Float64List _moved(Int32List places) {
    final Float64List at = Float64List(places.length);
    for (int i = 0; i < places.length; i += 3) {
      at[i] = places[i].toDouble();
      at[i + 1] = places[i + 2].toDouble();
      at[i + 2] = _level(places[i + 1]);
    }
    return at;
  }
}

class _Column extends CaveField {
  final CaveField _field;
  const _Column(this._field);
  @override
  double call(int x, int y, int z, int salt) => _field(x, 0, z, salt);
}

/// The noise of a surface layer by the depth below its top.
class _Layer extends CaveField {
  final FieldReader _noise;
  final double _step;
  const _Layer(this._noise, this._step);
  @override
  double call(int x, int depth, int z, int salt) => _noise.at(x + depth, z - depth, depth * _step);
}

/// Where a decorator grows. On walls the height matters too.
class PlantSpots {
  final CaveField _noise;
  final double _chance;
  final CaveRolls _rolls;
  final PlantPatches? _patches;
  final bool _wall;
  const PlantSpots._(this._noise, this._chance, this._rolls, this._wall, [this._patches]);

  bool grows(int x, int y, int z, int salt) {
    if (!_wall) y = 0;
    final double noise = _noise(x, y, z, salt);
    final PlantPatches? patches = _patches;
    return patches == null ? noise <= _chance : _rolls.at(x, y, z, salt) < patches.share(noise);
  }

  /// Reads the noise of many places in one go: x, y and z of one after the other.
  void expect(Int32List places) {
    if (_wall) _noise.expect(places);
  }
}

/// A number from 0 to 1 for every column.
typedef FlatField = double Function(int x, int z);

/// The noise of generator styles under ground, where height matters too.
class CaveStyles {
  /// The noise that Iris gives a layer for its thickness.
  static const String _signature = 'IRIS';
  final Pack pack;
  final PackNoise noise;
  final CaveRolls rolls;
  CaveStyles(this.pack, this.noise, this.rolls);
  CaveStyles.seeded(this.pack, this.noise, int seed) : rolls = CaveRolls(seed);

  /// [zoom] stretches the pattern on top of the style's own zoom.
  CaveField field(Object? style, {num zoom = 1, int seed = 0}) => pattern(style, zoom: zoom, seed: seed) ?? rolls;

  /// Null where every block rolls for itself. Iris reads a seeded style flat in blocks.
  CaveField? pattern(Object? style, {num zoom = 1, int seed = 0}) {
    final bool flat = _seeded(style);
    final FieldReader? noise = _reader(style, rolls.seed + seed, flat ? 1 : 1 / zoom);
    return noise == null ? null : _Pattern(noise, flat, zoom);
  }

  /// Where the decorator in [row] grows.
  PlantSpots plants(Json row, {int seed = 0, bool wall = false}) {
    final Json? style = _style(row['style'] ?? IrisDecorator.style);
    final double zoom = numberOr(style?['zoom'], IrisGeneratorStyle.zoom).toDouble(), chance = numberOr(row['chance'], IrisDecorator.chance).toDouble();
    // Iris divides by the zoom of the style once more here.
    final CaveField? noise = pattern(style, zoom: zoom, seed: seed);
    if (style == null || noise is! _Pattern) return PlantSpots._(rolls, chance, rolls, wall);
    if (!formsPatches(style)) return PlantSpots._(noise, chance, rolls, wall);
    final Float32List samples = (wall ? _walls : _grounds)[noise._noise.field] ??= PlantPatches.read(noise._noise.field, zoom, wall: wall);
    return PlantSpots._(noise, chance, rolls, wall, PlantPatches(samples, chance, numberOr(row['patchFill'], IrisDecorator.patchFill).toDouble()));
  }

  static final Expando<Float32List> _grounds = Expando<Float32List>(), _walls = Expando<Float32List>();

  /// The rock and the fluid of a dimension. They take no zoom and are the same in a whole column.
  CaveField column(Object? style, {int seed = 0}) => _Column(pattern(style, seed: seed) ?? rolls);

  /// The blocks of a surface layer. Iris divides by the zoom twice and rolls every depth anew.
  CaveField? layer(Json layer, int index) {
    final Object? style = layer['style'];
    final bool flat = _seeded(style);
    final double zoom = _zoomOf(layer);
    final FieldReader? noise = _reader(style, rolls.seed + index, flat ? 1 : 1 / (zoom * zoom));
    if (noise == null) return null;
    return _Layer(noise, flat ? 0 : _style(style)?['expression'] is String ? 1 / zoom : 1009);
  }

  /// How far a surface layer reaches from its thinnest to its thickest, from 0 to 1.
  FlatField? thickness(Json layer, int index) {
    try {
      final IrisField field = noise.field(pack, NoiseKind.style, _signature, rolls.seed + 31 * index + 5);
      return FieldReader(field, 1 / _zoomOf(layer)).at;
    } on NoiseProblem {
      return null;
    }
  }

  /// The noise of [style], or of [usual] when Iris cannot draw it here.
  FieldReader flat(Object? style, Object usual, int seed) =>
      _open(style, seed) ?? FieldReader(noise.field(pack, NoiseKind.style, usual, seed));

  static double _zoomOf(Json layer) => math.max(IrisBiomePaletteLayer.zoomRange.min, numberOr(layer['zoom'], IrisBiomePaletteLayer.zoom)).toDouble();
  Json? _style(Object? raw) => raw is Json ? raw : resolveMaterial(pack, raw);
  bool _seeded(Object? raw) => _style(raw)?['seed'] is int;

  FieldReader? _reader(Object? raw, int seed, double step) {
    final Json? style = _style(raw);
    if (style == null) return null;
    final bool plain = style['expression'] == null && style['fracture'] == null && isEven(style);
    return plain ? null : _open(style, seed, step);
  }

  FieldReader? _open(Object? style, int seed, [double step = 1]) {
    if (style == null) return null;
    try {
      return FieldReader(noise.field(pack, NoiseKind.style, style, seed), step);
    } on NoiseProblem {
      return null;
    }
  }
}
