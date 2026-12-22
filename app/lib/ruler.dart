import 'dart:math' as math;

import 'pixels.dart';

/// The line and ticks behind a slice slider. One picture replaces a node for
/// each tick, and only a new size, range or color draws it again.
class Ruler {
  static const int thickness = 13, density = 2;
  final bool horizontal;
  final double extent, margin;
  final int min, max, color;
  const Ruler({
    required this.horizontal,
    required this.extent,
    required this.margin,
    required this.min,
    required this.max,
    required this.color,
  });

  int get length => extent.ceil();
  double get spacing => (extent - 2 * margin) / math.max(1, max - min);

  /// Layers between ticks. Every fifth tick is long.
  int get stride => spacing > 0 ? math.max(1, (5 / spacing).ceil()) : math.max(1, max - min);

  @override
  bool operator ==(Object other) =>
      other is Ruler &&
      other.horizontal == horizontal &&
      other.extent == extent &&
      other.margin == margin &&
      other.min == min &&
      other.max == max &&
      other.color == color;
  @override
  int get hashCode => Object.hash(horizontal, extent, margin, min, max, color);

  /// [length] by [thickness], turned upright for a vertical slider. The top
  /// layer sits at the upper end, or at the right end of a horizontal one.
  Pixels paint() {
    final int width = horizontal ? length : thickness;
    final int height = horizontal ? thickness : length;
    final Pixels image = Pixels(width * density, height * density);
    final int ink = Pixels.opaque(color);
    void line(int along, int extent, int across, int span) {
      final int x = horizontal ? length - along - extent : across;
      final int y = horizontal ? across : along;
      final int w = horizontal ? extent : span, h = horizontal ? span : extent;
      for (int row = y * density; row < (y + h) * density; row++) {
        image.rgba.fillRange(
          row * image.width + x * density,
          row * image.width + (x + w) * density,
          ink,
        );
      }
    }

    final int edge = margin.round();
    line(edge, math.max(0, length - 2 * edge), 6, 1);
    for (int layer = min; layer <= max; layer += stride) {
      final int at = (margin + (max - layer) * spacing).round().clamp(0, length - 1);
      final bool long = layer % (stride * 5) == 0;
      line(at, 1, long ? 0 : 3, long ? 13 : 7);
    }
    return image;
  }
}
