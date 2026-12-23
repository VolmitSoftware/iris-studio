import 'atlas.dart' show Json;
import 'cave_dressing.dart' show CaveRolls;
import 'expression.dart';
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

  /// [zoom] stretches the pattern on top of the style's own zoom.
  CaveField field(Object? style, {num zoom = 1, int seed = 0}) {
    final _Solid? noise = _noise(style, rolls.seed + seed, 0);
    if (noise == null) return rolls.at;
    return (int x, int y, int z, int salt) => noise(x / zoom, y / zoom, z / zoom);
  }

  _Solid? _noise(Object? raw, int seed, int depth) {
    final Json? style = raw is Json ? raw : resolveMaterial(pack, raw);
    final NoiseAtlas? atlas = this.atlas;
    if (style == null || atlas == null || depth > 4) return null;
    try {
      if (style['expression'] case final String name) return _formula(name, style, seed, depth);
      if ('${style['style'] ?? IrisGeneratorStyle.style}' == 'STATIC' && style['fracture'] == null) return null;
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
