import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'cave_dressing.dart' show CaveRolls;
import 'expression.dart';
import 'iris_options.dart' show rolledStyles;
import 'iris_values.dart';
import 'materials.dart' show resolveMaterial;
import 'noise.dart';
import 'pack.dart';
import 'water_config.dart' show numberOr;

/// A number from 0 to 1 for every block. The [salt] tells apart the rolls of
/// styles without a pattern.
typedef CaveField = double Function(int x, int y, int z, int salt);

typedef _Solid = double Function(double x, double y, double z);

/// The noise of generator styles under ground, where height matters too.
class CaveStyles {
  final Pack pack;
  final NoiseAtlas? atlas;
  final CaveRolls rolls;
  CaveStyles(this.pack, this.atlas, this.rolls);
  CaveStyles.seeded(this.pack, this.atlas, int seed) : rolls = CaveRolls(seed);

  /// [zoom] stretches the pattern on top of the style's own zoom.
  CaveField field(Object? style, {num zoom = 1, int seed = 0}) => pattern(style, zoom: zoom, seed: seed) ?? rolls.at;

  /// Null where every block rolls for itself. Iris reads a seeded style flat in blocks.
  CaveField? pattern(Object? style, {num zoom = 1, int seed = 0}) {
    final _Solid? noise = _noise(style, rolls.seed + seed, 0);
    if (noise == null) return null;
    return _seeded(style)
        ? (int x, int y, int z, int salt) => noise(x.toDouble(), 0, z.toDouble())
        : (int x, int y, int z, int salt) => noise(x / zoom, y / zoom, z / zoom);
  }

  /// The rock and the fluid of a dimension. They take no zoom and are the same in a whole column.
  CaveField column(Object? style, {int seed = 0}) {
    final CaveField field = pattern(style, seed: seed) ?? rolls.at;
    return (int x, int y, int z, int salt) => field(x, 0, z, salt);
  }

  /// The blocks of a surface layer. Iris divides by the zoom twice and rolls every depth anew.
  CaveField? layer(Json layer, int index) {
    final Object? style = layer['style'];
    final _Solid? noise = _noise(style, rolls.seed + index, 0);
    if (noise == null) return null;
    if (_seeded(style)) return (int x, int depth, int z, int salt) => noise((x + depth).toDouble(), 0, (z - depth).toDouble());
    final double zoom = _zoomOf(layer), scale = zoom * zoom;
    final double step = _style(style)?['expression'] is String ? 1 / zoom : 1009;
    return (int x, int depth, int z, int salt) => noise((x + depth) / scale, depth * step, (z - depth) / scale);
  }

  /// How far a surface layer reaches from its thinnest to its thickest, from 0 to 1.
  Sample? thickness(Json layer, int index) {
    final double zoom = _zoomOf(layer);
    try {
      final Sample? noise = atlas?.source(NoiseAtlas.signature, rolls.seed + 31 * index + 5);
      return noise == null ? null : (double x, double z) => noise(x / zoom, z / zoom);
    } on FormatException {
      return null;
    }
  }

  static double _zoomOf(Json layer) => math.max(IrisBiomePaletteLayer.zoomRange.min, numberOr(layer['zoom'], IrisBiomePaletteLayer.zoom)).toDouble();
  Json? _style(Object? raw) => raw is Json ? raw : resolveMaterial(pack, raw);
  bool _seeded(Object? raw) => _style(raw)?['seed'] is int;

  _Solid? _noise(Object? raw, int seed, int depth) {
    final Json? style = _style(raw);
    final NoiseAtlas? atlas = this.atlas;
    if (style == null || atlas == null || depth > 4) return null;
    try {
      if (style['expression'] case final String name) return _formula(name, style, seed, depth);
      if (rolledStyles.contains('${style['style'] ?? IrisGeneratorStyle.style}') && style['fracture'] == null) return null;
      final Sample flat = NoiseSketch.choice(pack, atlas, seed, style);
      // The tiles are flat. A slanted cut through them varies on every plane.
      return (double x, double y, double z) => flat(x + y * .73, z + y * .61);
    } on FormatException {
      return null;
    }
  }

  _Solid? _formula(String name, Json style, int seed, int depth) {
    final String path = 'expressions/$name.json';
    if (!pack.files.containsKey(path)) return null;
    final Json doc = pack.read(path);
    double x = 0, y = 0, z = 0;
    final Map<String, Sample> variables = <String, Sample>{};
    if (doc['variables'] case final List<dynamic> items) {
      for (final Json item in items.whereType<Json>()) {
        if (item['name'] is! String || item['engineValue'] != null || item['engineStreamValue'] != null) return null;
        final double fixed = numberOr(item['staticValue'], IrisExpressionLoad.staticValue).toDouble();
        final _Solid? noise = item['styleValue'] == null ? null : _noise(item['styleValue'], seed + variables.length + 1, depth + 1);
        if (item['styleValue'] != null && noise == null) return null;
        variables['${item['name']}'] = noise == null ? (double _, double _) => fixed : (double _, double _) => noise(x, y, z);
      }
    }
    final Sample formula = Formula('${doc['expression'] ?? ''}', variables, (double _, double _) => z).parse();
    final double zoom = numberOr(style['zoom'], IrisGeneratorStyle.zoom).toDouble();
    return (double a, double b, double c) {
      x = a / zoom;
      y = b / zoom;
      z = c / zoom;
      return formula(x, y);
    };
  }
}
