import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_styles.dart';
import 'expression.dart' show Sample;
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'water_config.dart' show flagOr, numberOr, objectOrEmpty;

/// Picks a block for a place in the world.
typedef BlockPick = int Function(int x, int y, int z);

/// A class, because JavaScript checks every field of a record that is passed on.
class _Layer {
  final int min, max;
  final Sample? thickness;
  final num gentlest, steepest;
  final BlockPick blocks;
  const _Layer(this.min, this.max, this.thickness, this.gentlest, this.steepest, this.blocks);
}

/// The layers of a biome from the ground down, as IrisBiomeLayerGenerator lays them.
class SurfaceLayers {
  /// More layers than this never show in a sketch.
  static const int most = 12;
  final List<_Layer> _layers;
  final bool _locked, _covered;
  final int _depth;

  /// Whether a layer needs to know how steep the ground is.
  final bool sloped;

  /// The lowest block and the material of every run that [lay] found, from the ground down.
  final Int32List starts = Int32List(math.max(most + 1, 64)), blocks = Int32List(math.max(most + 1, 64));

  SurfaceLayers._(this._layers, this._locked, this._covered, this._depth)
      : sloped = _layers.any((_Layer layer) => layer.gentlest > 0 || layer.steepest < IrisSlopeClip.maximumSlope);

  factory SurfaceLayers(
    Pack pack,
    Json biome,
    Json dimension,
    CaveStyles styles,
    int top,
    BlockPick Function(Object? layer, CaveField? pattern) material,
  ) {
    final List<_Layer> layers = <_Layer>[];
    if (biome['layers'] case final List<dynamic> list) {
      for (final (int i, Object? raw) in list.take(most).indexed) {
        final Json layer = resolveMaterial(pack, raw) ?? const <String, dynamic>{};
        final Json slope = objectOrEmpty(resolveMaterial(pack, layer['slopeCondition']));
        final int min = numberOr(layer['minHeight'], IrisBiomePaletteLayer.minHeight).round().clamp(0, top);
        final int max = numberOr(layer['maxHeight'], IrisBiomePaletteLayer.maxHeight).round().clamp(min, top);
        layers.add(_Layer(
          min,
          max,
          min == max ? null : styles.thickness(layer, i),
          numberOr(slope['minimumSlope'], IrisSlopeClip.minimumSlope),
          numberOr(slope['maximumSlope'], IrisSlopeClip.maximumSlope),
          material(layer, styles.layer(layer, i)),
        ));
      }
    }
    return SurfaceLayers._(
      layers,
      flagOr(biome['lockLayers'], IrisBiome.lockLayers),
      '${biome['surfaceLayerFallback'] ?? dimension['surfaceLayerFallback'] ?? IrisDimension.surfaceLayerFallback}' == 'TOP_LAYER',
      math.min(63, numberOr(biome['lockLayersMax'], IrisBiome.lockLayersMax).round()),
    );
  }

  int _thickness(_Layer layer, int x, int z, double slope) {
    if ((layer.gentlest > 0 || layer.steepest < IrisSlopeClip.maximumSlope) && (slope < layer.gentlest || slope > layer.steepest)) return 0;
    if (layer.min == layer.max) return layer.min;
    return (layer.min + (layer.max - layer.min) * (layer.thickness?.call(x.toDouble(), z.toDouble()) ?? .5)).round();
  }

  /// Fills [starts] and [blocks] for a column whose highest block is [height], and returns their number.
  int lay(int x, int z, int height, double slope) {
    int count = 0, y = height + 1;
    if (_locked) {
      count = _bands(x, z, height, slope);
    } else {
      for (int i = 0; i < _layers.length && y > 0; i++) {
        final int thickness = _thickness(_layers[i], x, z, slope);
        if (thickness == 0) continue;
        y = math.max(0, y - thickness);
        starts[count] = y;
        blocks[count++] = _layers[i].blocks(x, 0, z);
      }
    }
    if (count == 0 && _covered && _layers.isNotEmpty && height >= 0) {
      starts[0] = height;
      blocks[0] = _layers.first.blocks(x, 0, z);
      return 1;
    }
    return count;
  }

  /// Layers that stay at their height in the world, so slopes cut through them.
  int _bands(int x, int z, int height, double slope) {
    final List<int> ends = <int>[];
    int cycle = 0;
    for (final _Layer layer in _layers) {
      ends.add(cycle += _thickness(layer, x, z, slope));
    }
    if (cycle == 0) return 0;
    int count = 0, depth = 0;
    while (depth < _depth && depth <= height) {
      final int at = (512 - height + depth) % cycle;
      final int i = ends.indexWhere((int end) => at < end);
      final int start = i == 0 ? 0 : ends[i - 1], run = math.min(ends[i] - at, _depth - depth);
      depth += run;
      starts[count] = math.max(0, height + 1 - depth);
      blocks[count++] = _layers[i].blocks(x, at - start, z);
    }
    return count;
  }
}
