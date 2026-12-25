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
    final double centerX, centerY, centerZ, across, high;
    if (area.modelSpan != null) {
      final _Reach reach = scene._reach;
      (centerX, centerY, centerZ) = (reach.x, reach.y, reach.z);
      (across, high) = (reach.across, reach.high(scene.pitch));
    } else {
      final SliceBox? fit = scene.pivot == null ? null : area.local(scene.pivot!);
      final int verticalSpan = fit?.y.length ?? scene.region._origin;
      centerX = (fit?.x.$1 ?? 0) + (fit?.x.length ?? n) * .5;
      centerY = (fit?.y.$1 ?? 0) + verticalSpan * .5;
      centerZ = (fit?.z.$1 ?? 0) + (fit?.z.length ?? n) * .5;
      across = (fit == null ? n : math.max(fit.x.length, fit.z.length)) * math.sqrt2;
      high = verticalSpan * up + across * tilt.abs();
    }
    final double unit = math.min((width - 16) / across, (height - 12) / high);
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

  /// What lies under U and V, in the coordinates of the blocks of the area.
  Sight sight(double u, double v) {
    final double across = (u - width / 2 + shiftU) / unit, down = (v - height / 2 + shiftV) / unit;
    return (
      through: (
        x: centerX + across * sz + down * sx * tilt,
        y: centerY - down * up,
        z: centerZ - across * sx + down * sz * tilt,
      ),
      along: (x: -sx * up, y: -tilt, z: -sz * up),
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

/// How far the blocks of a model reach from the middle that the camera turns around,
/// whichever way it turns.
class _Reach {
  /// The box that it was measured in.
  final SliceBox? pivot;
  late final double x, y, z;
  final double _margin, _verticalMargin;

  /// The reach to the side by the distance from [y], in half blocks.
  late final Float64List _sides;

  _Reach(RegionVolume area, this.pivot, _Overhangs? edges)
    : _margin = (edges?.margin ?? 0) * math.sqrt2,
      _verticalMargin = edges?.verticalMargin ?? 0 {
    final SliceBox box = area.local(pivot ?? area.limits);
    int x0 = box.x.$2, x1 = box.x.$1 - 1, y0 = box.y.$2, y1 = box.y.$1 - 1, z0 = box.z.$2, z1 = box.z.$1 - 1;
    final List<(int, int, int, int)> columns = <(int, int, int, int)>[];
    for (int u = box.x.$1; u <= box.x.$2; u++) {
      for (int v = box.z.$1; v <= box.z.$2; v++) {
        final (int low, int high) = area._occupied(area._column(u, v), box.y.$1, box.y.$2);
        if (high < low) continue;
        columns.add((u, v, low, high));
        (x0, x1) = (math.min(x0, u), math.max(x1, u));
        (y0, y1) = (math.min(y0, low), math.max(y1, high));
        (z0, z1) = (math.min(z0, v), math.max(z1, v));
      }
    }
    if (columns.isEmpty) {
      (x0, x1, y0, y1, z0, z1) = (box.x.$1, box.x.$2, box.y.$1, box.y.$2, box.z.$1, box.z.$2);
      columns.addAll(<(int, int, int, int)>[(x0, z0, y0, y1), (x1, z1, y0, y1)]);
    }
    x = (x0 + x1 + 1) / 2;
    z = (z0 + z1 + 1) / 2;
    double radius(int u, int v) {
      final double a = (u + .5 - x).abs() + .5, b = (v + .5 - z).abs() + .5;
      return math.sqrt(a * a + b * b);
    }

    // The resting camera has as much above the middle as below it.
    final double tilt = math.sin(RegionOrbit.rest.pitch), up = math.cos(RegionOrbit.rest.pitch);
    double above = double.negativeInfinity, below = double.negativeInfinity;
    for (final (int u, int v, int low, int high) in columns) {
      final double side = radius(u, v) * tilt;
      above = math.max(above, side + (high + 1) * up);
      below = math.max(below, side - low * up);
    }
    y = ((above - below) / up).round() / 2;
    _sides = Float64List(2 * (y1 - y0 + 1) + 1);
    for (final (int u, int v, int low, int high) in columns) {
      final int far = (2 * math.max(high + 1 - y, y - low)).round();
      _sides[far] = math.max(_sides[far], radius(u, v));
    }
  }

  late final double across = 2 * (_sides.reduce(math.max) + _margin);

  /// The height of the picture for a camera at [pitch].
  double high(double pitch) {
    if (pitch == _pitch) return _high;
    final double tilt = math.sin(pitch).abs(), up = math.cos(pitch);
    double most = 0;
    for (int i = 0; i < _sides.length; i++) {
      if (_sides[i] > 0) most = math.max(most, (_sides[i] + _margin) * tilt + (i / 2 + _verticalMargin) * up);
    }
    _pitch = pitch;
    return _high = 2 * most;
  }

  double _pitch = double.nan, _high = 0;

  /// The size of a frame that the resting camera fills.
  late final (int, int) frame = () {
    final double shape = math.sqrt((across / high(RegionOrbit.rest.pitch)).clamp(.4, 2.5));
    return ((640 * shape).round(), (640 / shape).round());
  }();
}
