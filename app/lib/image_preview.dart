import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'image_map.dart';
import 'iris_values.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'pixels.dart';
import 'water_config.dart' show numberOr, objectOr;

/// North-up preview, with a one-pixel overlay per grid crossing regardless of
/// the zoom or the underlying source dimensions.
class ImagePreview {
  final ImageField field;
  final MaskLayers masks;
  final Json? boundary;
  final double zoom, offsetX, offsetZ;
  final bool grid, regions;
  final int size;
  late final PlanePoint center;
  late final double step;
  late final Pixels pixels;
  ImagePreview(
    Pack pack,
    this.field,
    MapBindings bindings,
    Json? selection, {
    this.size = 320,
    this.zoom = 1,
    this.offsetX = 0,
    this.offsetZ = 0,
    this.grid = false,
    this.regions = false,
    this.boundary,
  }) : masks = MaskLayers(pack, bindings, selection) {
    final source = field.source;
    final projection = field.placement;
    final middle = projection.world(source.width / 2, source.height / 2);
    center = (x: middle.x + offsetX, z: middle.z + offsetZ);
    step =
        projection.scale *
        math.max(source.width, source.height) *
        1.12 /
        (size * zoom);
    pixels = Pixels(size, size);
    final Json border = objectOr(boundary?['center'], IrisWorldBoundary.center);
    final x0 = numberOr(border['x'], IrisWorldBoundaryCenter.x).toDouble();
    final z0 = numberOr(border['z'], IrisWorldBoundaryCenter.z).toDouble();
    final half = numberOr(boundary?['size'], IrisWorldBoundary.size) / 2;
    bool crosses(double v, int n) =>
        step <= n / 3 && (v / n).floor() != ((v - step) / n).floor();
    final colourByTarget = <String, int>{};
    for (final entry in field.legend.entries) {
      colourByTarget.putIfAbsent(entry.value, () => entry.key);
    }
    for (int j = 0; j < size; j++) {
      for (int i = 0; i < size; i++) {
        final p = worldAt((i + .5) / size, (j + .5) / size);
        final pos = projection.image(p.x, p.z);
        final outside =
            pos.x < 0 ||
            pos.z < 0 ||
            pos.x >= source.width ||
            pos.z >= source.height;
        int color;
        double level = 1;
        try {
          if (field.categorical) {
            final target = field.target(p.x, p.z);
            color = target == null
                ? (field.unknownColor == 'IGNORE' ? 0x26292c : 0xff2daa)
                : colourByTarget[target] ?? 0x9169df;
          } else if (field.heights) {
            final range = field.max - field.min;
            final value = range <= 0
                ? 0.0
                : (field.height(p.x, p.z) - field.min) / range;
            color = NoiseColours.terrain.color(value);
          } else {
            color = NoiseColours.grayscale.color(field.sample(p.x, p.z));
          }
          level = .12 + .88 * masks.weight(p.x, p.z);
        } on FormatException {
          color = 0xff2daa;
        }
        if (outside) level *= .5;
        if (grid && (crosses(p.x, 16) || crosses(p.z, 16))) level *= .56;
        if (regions && (crosses(p.x, 512) || crosses(p.z, 512))) {
          color = 0x55aaff;
          level = 1;
        }
        if (boundary != null &&
            (math.max((p.x - x0).abs(), (p.z - z0).abs()) - half).abs() <=
                step) {
          color = 0xffbd59;
          level = 1;
        }
        pixels.rgba[j * size + i] = Pixels.channels(
          ((color >> 16) * level).round(),
          (((color >> 8) & 255) * level).round(),
          ((color & 255) * level).round(),
        );
      }
    }
  }
  /// The heights of this place from 0 to 1, with [side] samples along each side.
  NoiseGrid heights(int side) {
    final Float32List values = Float32List(side * side);
    for (int i = 0; i < values.length; i++) {
      final PlanePoint at = worldAt((i % side + .5) / side, (i ~/ side + .5) / side);
      values[i] = (field.height(at.x, at.z) - field.min) / math.max(1, field.max - field.min);
    }
    return NoiseGrid(values, side);
  }

  PlanePoint worldAt(double u, double v) => (
    x: center.x + (u - .5) * size * step,
    z: center.z + (v - .5) * size * step,
  );
}

Uint8List grayscaleMap(NoiseGrid field) {
  final pixels = im.Image(
    width: field.size,
    height: field.size,
    numChannels: 1,
    format: im.Format.uint16,
  );
  for (int i = 0; i < field.data.length; i++) {
    final v = field.data[i];
    if (!v.isFinite) {
      throw const FormatException('Choose a source without invalid samples.');
    }
    pixels.setPixelR(
      i % field.size,
      i ~/ field.size,
      (v.clamp(0, 1) * 65535).round(),
    );
  }
  return im.encodePng(pixels);
}
