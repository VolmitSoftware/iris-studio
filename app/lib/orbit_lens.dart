part of 'region.dart';

/// What a GPU needs of a camera. The matrix is column major and takes local
/// blocks to clip space, with the depth of WebGL from -1 to 1. Parallel rays
/// have no eye.
typedef OrbitView = ({Float32List matrix, Point? eye});

/// The orbit camera as one projection, shared by the software paint and hosts
/// that draw on the GPU. Positions are local blocks. U and V are the units of
/// [RegionOrbit.width] and [RegionOrbit.height].
class OrbitLens {
  /// Units per block at the pivot, the pivot, and how far it is off the middle.
  final double unit, centerX, centerY, centerZ, shiftU, shiftV;

  /// One over the distance from the eye to the pivot, or zero for parallel rays.
  final double nearness;
  final double sx, sz, tilt, up;
  final SliceBox box;
  final int width, height;

  /// The height where the last block ends.
  final int _summit;

  /// Whether the frame was made to hold everything that shows.
  final bool _fitted;
  OrbitLens._(this.unit, this.centerX, this.centerY, this.centerZ, this.shiftU, this.shiftV, this.nearness,
      this.sx, this.sz, this.tilt, this.up, this.box, this.width, this.height, this._summit, this._fitted);

  factory OrbitLens._of(RegionOrbit scene, int? cut) {
    final RegionVolume area = scene.area;
    final int width = scene.width, height = scene.height, n = area.width;
    final double sx = math.sin(scene.yaw), sz = math.cos(scene.yaw);
    final double tilt = math.sin(scene.pitch), up = math.cos(scene.pitch);
    final double centerX, centerY, centerZ, across, high;
    final _Stand Function(double w, double h) stand;
    if (area.modelSpan != null) {
      final _Reach reach = scene._reach;
      (centerX, centerY, centerZ) = (reach.x, reach.y, reach.z);
      (across, high) = (reach.across, reach.high(scene.pitch));
      stand = (double w, double h) => reach.stand(scene.pitch, w, h);
    } else {
      final SliceBox? fit = scene.pivot == null ? null : area.local(scene.pivot!);
      final int verticalSpan = fit?.y.length ?? scene.region._origin;
      centerX = (fit?.x.$1 ?? 0) + (fit?.x.length ?? n) * .5;
      centerY = (fit?.y.$1 ?? 0) + verticalSpan * .5;
      centerZ = (fit?.z.$1 ?? 0) + (fit?.z.length ?? n) * .5;
      across = (fit == null ? n : math.max(fit.x.length, fit.z.length)) * math.sqrt2;
      high = verticalSpan * up + across * tilt.abs();
      stand = (double w, double h) => _Stand(
          <(double, double)>[(across / 2, verticalSpan / 2), (across / 2, -verticalSpan / 2)], tilt, up, w, h);
    }
    final SliceBox box = area.local((scene.bounds ?? area.limits).withCut(scene.axis, cut));
    double unit = math.min((width - 16) / across, (height - 12) / high);
    double shiftU = 0, shiftV = 0, nearness = 0, front = double.infinity;
    if (scene.perspective) {
      final double w = (width - 16) / 2, h = (height - 12) / 2, focus = _focus * math.max(w, h);
      final _Stand place = stand(w / focus, h / focus);
      unit = focus / place.distance;
      shiftV = -place.drop * focus;
      // What a cut opens around the pivot can come half of the way to the eye, which then steps back.
      front = math.max((box.x.$1 - centerX) * sx, (box.x.$2 + 1 - centerX) * sx) * up +
          math.max((box.z.$1 - centerZ) * sz, (box.z.$2 + 1 - centerZ) * sz) * up +
          math.max((box.y.$1 - centerY) * tilt, (math.min(box.y.$2 + 1, scene.region._summit) - centerY) * tilt);
      if (scene.pivot == null) front = math.min(front, place.front);
      nearness = 1 / math.max(place.distance, front + math.max(1.5, (place.distance - place.front) / 2));
    }
    if (scene.anchor case final OrbitAnchor hit?) {
      final double x = hit.x - centerX, z = hit.z - centerZ, y = centerY - hit.y;
      // A block that a cut took away can lie behind the eye. It counts as one on the cut.
      final double seen = unit / (1 - math.min(front + 1, (x * sx + z * sz) * up - y * tilt) * nearness);
      shiftU = width / 2 + (x * sz - z * sx) * seen - hit.u;
      shiftV = height / 2 + (y * up + (x * sx + z * sz) * tilt) * seen - hit.v;
    }
    return OrbitLens._(unit, centerX, centerY, centerZ, shiftU, shiftV, nearness, sx, sz, tilt, up,
        box, width, height, scene.region._summit,
        area.modelSpan != null && scene.anchor == null && (scene.pivot == null || box.inside(area.local(scene.pivot!))));
  }

  /// The distance of the eye in half pictures, 35 degrees across the longer side.
  static const double _focus = 3.17;

  /// Where the rays start, or null when they are parallel.
  Point? get eye => nearness == 0
      ? null
      : (x: centerX + sx * up / nearness, y: centerY + tilt / nearness, z: centerZ + sz * up / nearness);

  /// The middle of what the camera is fitted to, and where it shows.
  OrbitAnchor get middle => (x: centerX, y: centerY, z: centerZ, u: width / 2 - shiftU, v: height / 2 - shiftV);

  /// Whether some ray may go up, so that it can show what lies in the dark.
  bool get rising => nearness == 0 ? tilt <= 0 : centerY + tilt / nearness < box.y.$2 + 5;

  /// Whether faces of a direction can turn to the camera somewhere between two places on their axis.
  bool faces(int side, int low, int high) {
    final Point? at = eye;
    final double away = side < 2 ? at?.y ?? tilt : side < 4 ? at?.x ?? sx * up : at?.z ?? sz * up;
    if (at == null) return side.isEven ? away > 1e-9 : away < -1e-9;
    return side.isEven ? away > low : away < high;
  }

  /// U and V of a block position.
  (double, double) project(double x, double y, double z) {
    final double a = x - centerX, c = z - centerZ;
    final double seen = unit / (1 - ((a * sx + c * sz) * up + (y - centerY) * tilt) * nearness);
    return (
      width / 2 - shiftU + (a * sz - c * sx) * seen,
      height / 2 - shiftV + ((centerY - y) * up + (a * sx + c * sz) * tilt) * seen,
    );
  }

  /// The part of the picture where blocks can show, with all of the frame. They can be
  /// anywhere for an eye that stands between them.
  late final ({int left, int top, int right, int bottom}) reach = () {
    if (_fitted) return (left: 0, top: 0, right: width, bottom: height);
    double left = 0, top = 0, right = width.toDouble(), bottom = height.toDouble();
    // A model can reach one block out of its own.
    final int high = math.min(box.y.$2 + 1, _summit) + 1;
    for (int i = 0; i < 8; i++) {
      final double x = (i & 1 == 0 ? box.x.$1 - 1 : box.x.$2 + 2) - centerX;
      final double y = (i & 2 == 0 ? box.y.$1 - 1 : high) - centerY;
      final double z = (i & 4 == 0 ? box.z.$1 - 1 : box.z.$2 + 2) - centerZ;
      if (((x * sx + z * sz) * up + y * tilt) * nearness > .99) {
        return (left: -_anywhere, top: -_anywhere, right: _anywhere, bottom: _anywhere);
      }
      final (double u, double v) = project(x + centerX, y + centerY, z + centerZ);
      left = math.min(left, u);
      right = math.max(right, u);
      top = math.min(top, v);
      bottom = math.max(bottom, v);
    }
    return (left: left.floor(), top: top.floor(), right: right.ceil(), bottom: bottom.ceil());
  }();
  static const int _anywhere = 1 << 30;

  /// What lies under U and V, in the coordinates of the blocks of the area.
  Sight sight(double u, double v) {
    final double across = (u - width / 2 + shiftU) / unit, down = (v - height / 2 + shiftV) / unit;
    // Away from the middle a ray leans outwards.
    final double a = across * nearness, d = down * nearness, long = math.sqrt(1 + a * a + d * d);
    return (
      through: (
        x: centerX + across * sz + down * sx * tilt,
        y: centerY - down * up,
        z: centerZ - across * sx + down * sz * tilt,
      ),
      along: (
        x: (-sx * up + a * sz + d * sx * tilt) / long,
        y: (-tilt - d * up) / long,
        z: (-sz * up - a * sx + d * sz * tilt) / long,
      ),
    );
  }

  /// The camera for a canvas of [w] x [h] pixels that shows U, V at
  /// (dx + U * scale, dy + V * scale).
  OrbitView view(double scale, double dx, double dy, int w, int h) =>
      (matrix: matrix(scale, dx, dy, w, h), eye: eye);

  /// The matrix of [view]. Depth covers the cut box.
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
    if (nearness > 0) return _seen(a, b, low, high, scale, dx, dy, w, h);
    final (double u, double v) = project(0, 0, 0);
    return Float32List.fromList(<double>[
      sz * a, sx * tilt * b, -sx * up * c, 0,
      0, -up * b, -tilt * c, 0,
      -sx * a, sz * tilt * b, -sz * up * c, 0,
      2 * (dx + u * scale) / w - 1, 1 - 2 * (dy + v * scale) / h,
      ((centerX * sx + centerZ * sz) * up - low) * c - 1, 1,
    ]);
  }

  /// The [matrix] of an eye. W is one at the pivot and zero at the eye, and
  /// [low] and [high] are the depths of parallel rays.
  Float32List _seen(double a, double b, double low, double high, double scale, double dx, double dy, int w, int h) {
    final double middle = (centerX * sx + centerZ * sz) * up + centerY * tilt;
    final double level = centerY * tilt;
    final double near = math.max(nearness, 1 + (level + low) * nearness), far = math.max(2 * near, 1 + (level + high) * nearness);
    final double c = (far + near) / (far - near), d = -2 * far * near / (far - near);
    final double x = 2 * (dx + (width / 2 - shiftU) * scale) / w - 1, y = 1 - 2 * (dy + (height / 2 - shiftV) * scale) / h;
    final double wx = -sx * up * nearness, wy = -tilt * nearness, wz = -sz * up * nearness, one = 1 + middle * nearness;
    return Float32List.fromList(<double>[
      sz * a + x * wx, sx * tilt * b + y * wx, c * wx, wx,
      x * wy, -up * b + y * wy, c * wy, wy,
      -sx * a + x * wz, sz * tilt * b + y * wz, c * wz, wz,
      (centerZ * sx - centerX * sz) * a + x * one,
      (centerY * up - (centerX * sx + centerZ * sz) * tilt) * b + y * one, c * one + d, one,
    ]);
  }
}

/// Where the eye has to stand so that everything around the pivot is in the
/// picture, whichever way the camera turns.
class _Stand {
  /// In blocks from the pivot.
  late final double distance;

  /// How far the pivot shows below the middle, by the distance of the eye in the picture.
  late final double drop;

  /// How far the rims reach towards the eye.
  late final double front;

  /// The rims are circles around the axis of the pivot, by radius and height. A picture
  /// reaches [w] and [h] from its middle, by the same distance as [drop].
  _Stand(List<(double, double)> rims, double tilt, double up, double w, double h) {
    // Every rim has its nearest and its farthest point on the line to the eye.
    (double, double) edges(double distance) {
      double above = double.negativeInfinity, below = double.negativeInfinity;
      for (final (double radius, double height) in rims) {
        for (final double out in <double>[radius, -radius]) {
          final double v = (height * up - out * tilt) / (distance - out * up - height * tilt);
          above = math.max(above, v);
          below = math.max(below, -v);
        }
      }
      return (above, below);
    }

    double near = 0, far = 0, most = 0;
    for (final (double radius, double height) in rims) {
      most = math.max(most, height * tilt + radius * up);
      near = math.max(near, height * tilt + radius * math.sqrt(up * up + 1 / (w * w)));
      far = math.max(far, height * tilt + radius * (up + tilt.abs() / h) + height.abs() * up / h);
    }
    double at = near;
    (double, double) seen = edges(near);
    if (seen.$1 + seen.$2 > 2 * h) {
      for (int i = 0; i < 24; i++) {
        at = (near + far) / 2;
        seen = edges(at);
        seen.$1 + seen.$2 > 2 * h ? near = at : far = at;
      }
      seen = edges(at = far);
    }
    distance = at;
    front = most;
    drop = (seen.$1 - seen.$2) / 2;
  }
}

/// How far the blocks of a model reach from the middle that the camera turns around,
/// whichever way it turns.
class _Reach {
  /// The box that it was measured in.
  final SliceBox? pivot;
  late final double x, y, z;
  final double _margin, _verticalMargin;

  /// The reach to the side at each height, in half blocks from as far below [y] as above it.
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
    final int middle = 2 * (y1 - y0 + 1);
    _sides = Float64List(2 * middle + 1);
    for (final (int u, int v, int low, int high) in columns) {
      final double side = radius(u, v);
      for (final int edge in <int>[low, high + 1]) {
        final int at = middle + (2 * (edge - y)).round();
        _sides[at] = math.max(_sides[at], side);
      }
    }
  }

  /// The heights of [_sides] with their distance from [y].
  Iterable<(double, double)> get _rims sync* {
    final int middle = _sides.length ~/ 2;
    for (int i = 0; i < _sides.length; i++) {
      if (_sides[i] > 0) yield (_sides[i], (i - middle) / 2);
    }
  }

  late final double across = 2 * (_sides.reduce(math.max) + _margin);

  /// The height of the picture for a camera at [pitch].
  double high(double pitch) {
    if (pitch == _pitch) return _high;
    final double tilt = math.sin(pitch).abs(), up = math.cos(pitch);
    double most = 0;
    for (final (double side, double height) in _rims) {
      most = math.max(most, (side + _margin) * tilt + (height.abs() + _verticalMargin) * up);
    }
    _pitch = pitch;
    return _high = 2 * most;
  }

  double _pitch = double.nan, _high = 0;

  /// The place of an eye at [pitch], for the picture of [_Stand].
  _Stand stand(double pitch, double w, double h) {
    if (_stand case final _Stand known? when pitch == _stood) return known;
    _stood = pitch;
    return _stand = _Stand(<(double, double)>[
      for (final (double side, double height) in _rims)
        (side + _margin, height < 0 ? height - _verticalMargin : height + _verticalMargin),
    ], math.sin(pitch), math.cos(pitch), w, h);
  }

  double _stood = double.nan;
  _Stand? _stand;

  /// The size of a frame that the resting camera fills.
  late final (int, int) frame = () {
    final double shape = math.sqrt((across / high(RegionOrbit.rest.pitch)).clamp(.4, 2.5));
    return ((640 * shape).round(), (640 / shape).round());
  }();
}
