import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_noise.dart';
import 'iris_values.dart';
import 'water_config.dart' show numberOr;

/// Whether the noise of [style] is another number in every block.
bool isEven(Json style) =>
    '${style['style'] ?? IrisGeneratorStyle.style}' == 'STATIC' && numberOr(style['cellularFrequency'], IrisGeneratorStyle.cellularFrequency) <= 0;

/// Whether plants with this [style] gather in patches. Who writes an expression or paints a map draws every block.
bool formsPatches(Json style) => style['expression'] == null && style['imageMap'] == null && !isEven(style);

/// How thickly plants stand over ground that is ordered by the noise of their style, from rank 0 in the middle of the
/// patches to rank 1 furthest away: [middle] at first, falling evenly to [edge] at [reach]. See PatchShape in Iris.
class PatchShape {
  /// The part of the plants that stands anywhere, in a patch or not.
  static const double _loners = .2;
  final double middle, edge, reach;
  const PatchShape._(this.middle, this.edge, this.reach);

  factory PatchShape.of(double share, double patchFill) {
    final double loners = share * _loners, fill = math.min(patchFill, 1 - loners), reach = 2 * (share - loners) / fill;
    if (reach < 1) return PatchShape._(loners + fill, loners, reach);
    final double half = math.min(fill / 2, 1 - share);
    return PatchShape._(share + half, share - half, 1);
  }

  double at(double rank) => rank >= reach ? edge : middle + (edge - middle) * rank / reach;

  /// The mean share of the ground between two ranks.
  double between(double from, double to) => to > from ? (_upTo(to) - _upTo(from)) / (to - from) : at(from);

  double _upTo(double rank) {
    final double inside = math.min(rank, reach);
    return edge * rank + (reach > 0 ? (middle - edge) * inside * (1 - inside / (2 * reach)) : 0);
  }
}

/// The share of the blocks that a decorator takes at every value of its noise. In all it takes as much ground as has noise
/// at or below its chance. See DecoratorPatches in Iris.
class PlantPatches {
  static const int _grid = 64, _step = 211, _wallHeight = 97, _levels = 256;
  final double _low, _width;
  final Float32List _shares;
  PlantPatches._(this._low, this._width, this._shares);

  /// Reads the sorted [noise] of a style, such as [read] gives.
  factory PlantPatches(Float32List noise, double chance, double patchFill) {
    final PatchShape shape = PatchShape.of(_rank(noise, chance), patchFill);
    final double low = noise.first, high = noise[math.min(noise.length - 1, (shape.reach * noise.length).ceil())];
    final double width = math.max(high - low, 1e-9) / (_levels - 1);
    final Float32List shares = Float32List(_levels + 1);
    double from = 0;
    for (int level = 0; level < _levels; level++) {
      final double to = _rank(noise, low + (level + .5) * width);
      shares[level] = shape.between(from, to);
      from = to;
    }
    shares[_levels] = shape.edge;
    return PlantPatches._(low, width, shares);
  }

  /// The noise of a style with this [zoom] at places so far apart that each one lies in another patch, the lowest first.
  static Float32List read(IrisField field, double zoom, {required bool wall}) {
    final Float32List noise = Float32List(_grid * _grid);
    final double step = _step * zoom;
    if (!wall || !field.volume) {
      field.fill(noise, NoiseArea(step: step, width: _grid, height: _grid), 0, _grid);
      return noise..sort();
    }
    final Float64List places = Float64List(noise.length * 3);
    for (int i = 0; i < noise.length; i++) {
      final double x = i % _grid * step, z = i ~/ _grid * step;
      places.setAll(i * 3, <double>[x, z, _wallHeight * zoom + x + z]);
    }
    field.read(noise, places);
    return noise..sort();
  }

  double share(double noise) {
    final double level = (noise - _low) / _width + .5;
    return _shares[level > 0 ? math.min(level, _levels).toInt() : 0];
  }

  /// The part of all ground whose noise is at or below this value.
  static double _rank(Float32List sorted, double value) {
    int from = 0, to = sorted.length;
    while (from < to) {
      final int middle = (from + to) >> 1;
      if (sorted[middle] <= value) {
        from = middle + 1;
      } else {
        to = middle;
      }
    }
    return from / sorted.length;
  }
}
