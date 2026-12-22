part of 'region.dart';

/// The orbit camera as one affine map, shared by the software paint and hosts
/// that draw on the GPU. Positions are local blocks. U and V are the units of
/// [RegionOrbit.width] and [RegionOrbit.height].
class OrbitLens {
  /// Units per block, the pivot, and how far an anchor moves the picture.
  final double unit, centerX, centerY, centerZ, shiftU, shiftV;
  final double sx, sz, tilt, up;
  final SliceBox box;
  final int width, height;
  OrbitLens._(this.unit, this.centerX, this.centerY, this.centerZ, this.shiftU, this.shiftV,
      this.sx, this.sz, this.tilt, this.up, this.box, this.width, this.height);

  factory OrbitLens._of(RegionOrbit scene, int? cut) {
    final RegionVolume area = scene.area;
    final int width = scene.width, height = scene.height, n = area.width;
    final double sx = math.sin(scene.yaw), sz = math.cos(scene.yaw);
    final double tilt = math.sin(scene.pitch), up = math.cos(scene.pitch);
    final SliceBox? fit = scene.pivot == null ? null : area.local(scene.pivot!);
    final int verticalSpan =
        fit?.y.length ?? (area.modelSpan == null ? scene.region._origin : area.height);
    final _Overhangs? edges =
        area.modelSpan == null || area.diagnosticColors != null ? null : scene._overhangs;
    final double span = ((fit == null ? n : math.max(fit.x.length, fit.z.length)) +
        2 * (edges?.margin ?? 0)) * math.sqrt2;
    final double paddedHeight = verticalSpan + 2 * (edges?.verticalMargin ?? 0);
    final double centerX = (fit?.x.$1 ?? 0) + (fit?.x.length ?? n) * .5;
    final double centerY = (fit?.y.$1 ?? 0) + verticalSpan * .5;
    final double centerZ = (fit?.z.$1 ?? 0) + (fit?.z.length ?? n) * .5;
    final double unit = math.min(
      (width - 16) / span,
      (height - 12) / (paddedHeight * up + span * tilt.abs()),
    );
    double shiftU = 0, shiftV = 0;
    if (scene.anchor case final OrbitAnchor hit?) {
      final double x = hit.x - centerX, z = hit.z - centerZ, y = centerY - hit.y;
      shiftU = width / 2 + (x * sz - z * sx) * unit - hit.u;
      shiftV = height / 2 + (y * up + (x * sx + z * sz) * tilt) * unit - hit.v;
    }
    return OrbitLens._(unit, centerX, centerY, centerZ, shiftU, shiftV, sx, sz, tilt, up,
        area.local((scene.bounds ?? area.limits).withCut(scene.axis, cut)), width, height);
  }

  /// U and V of a block position.
  (double, double) project(double x, double y, double z) {
    final double a = x - centerX, c = z - centerZ;
    return (
      width / 2 - shiftU + (a * sz - c * sx) * unit,
      height / 2 - shiftV + ((centerY - y) * up + (a * sx + c * sz) * tilt) * unit,
    );
  }

  /// Column-major view matrix for a canvas of [w] x [h] pixels that shows
  /// U, V at (dx + U * scale, dy + V * scale). Depth covers the cut box.
  Float32List matrix(double scale, double dx, double dy, int w, int h) {
    double low = double.infinity, high = double.negativeInfinity;
    for (int i = 0; i < 8; i++) {
      final int x = i & 1 == 0 ? box.x.$1 : box.x.$2 + 1;
      final int y = i & 2 == 0 ? box.y.$1 : box.y.$2 + 1;
      final int z = i & 4 == 0 ? box.z.$1 : box.z.$2 + 1;
      final double depth = -((x - centerX) * sx + (z - centerZ) * sz) * up - y * tilt;
      low = math.min(low, depth);
      high = math.max(high, depth);
    }
    // Models reach past the box.
    low -= 4;
    high += 4;
    final double a = 2 * unit * scale / w, b = -2 * unit * scale / h, c = 2 / (high - low);
    final (double u, double v) = project(0, 0, 0);
    return Float32List.fromList(<double>[
      sz * a, sx * tilt * b, -sx * up * c, 0,
      0, -up * b, -tilt * c, 0,
      -sx * a, sz * tilt * b, -sz * up * c, 0,
      2 * (dx + u * scale) / w - 1, 1 - 2 * (dy + v * scale) / h,
      ((centerX * sx + centerZ * sz) * up - low) * c - 1, 1,
    ]);
  }
}
