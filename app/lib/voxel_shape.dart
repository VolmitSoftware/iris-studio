part of 'atlas.dart';

/// Model bounds in block coordinates, after the block state's quarter turns.
class VoxelBox {
  final double x0, y0, z0, x1, y1, z1;
  const VoxelBox(this.x0, this.y0, this.z0, this.x1, this.y1, this.z1);
}

class VoxelShape {
  final List<VoxelBox> boxes;
  final bool crossed, wet;
  final List<_Surface> _planes;
  late final _Rays _rays = _Rays(_planes);
  VoxelShape._(this.boxes, this.crossed, this.wet, this._planes);

  bool get hasPlanes => _planes.isNotEmpty;

  /// Unclipped bounds of the textured faces, including the fourth corner
  /// of rotated quads. Collision boxes remain local to the owning block.
  VoxelBox? get overhang {
    double x0 = 0, y0 = 0, z0 = 0, x1 = 1, y1 = 1, z1 = 1;
    for (final face in _planes) {
      for (final point in [face.a, face.b, face.c, face.b + face.c - face.a]) {
        final x = (point.x + 8) / 16;
        final y = (point.y + 8) / 16;
        final z = (point.z + 8) / 16;
        x0 = math.min(x0, x);
        y0 = math.min(y0, y);
        z0 = math.min(z0, z);
        x1 = math.max(x1, x);
        y1 = math.max(y1, y);
        z1 = math.max(z1, z);
      }
    }
    // Ignore quarter-turn roundoff at the face of a cube.
    const epsilon = 1e-7;
    if (x0 >= -epsilon && y0 >= -epsilon && z0 >= -epsilon &&
        x1 <= 1 + epsilon && y1 <= 1 + epsilon && z1 <= 1 + epsilon) {
      return null;
    }
    return VoxelBox(x0, y0, z0, x1, y1, z1);
  }

  /// Coplanar faces blend, later over earlier. The ray is a list of origin,
  /// direction, near and far, since doubles as arguments cost an allocation.
  bool intersect(Float64List ray, VoxelHit out) {
    final _Rays rays = _rays;
    final int end = rays.length;
    final double far = ray[7];
    int side = 0, color = 0;
    bool found = false;
    for (int face = rays.next(0, end, ray, out); face >= 0; face = rays.next(face + 1, end, ray, out)) {
      color = found && (ray[7] - out.t).abs() < 1e-7 ? _over(out.color, color) : out.color;
      ray[7] = out.t;
      side = out.side;
      found = true;
    }
    if (!found) return false;
    out.t = ray[7];
    out.side = side;
    out.color = color;
    ray[7] = far;
    return true;
  }
}

/// The faces of one shape that a strip of parallel rays can meet. Upright
/// faces are solved once for the strip, so a row only needs their height.
class ShapeStrip {
  static const int _facts = 7, _stride = 8;
  static final _Rays _none = _Rays(const <_Surface>[]);
  _Rays _rays = _none;
  int count = 0;

  /// Every face is upright and none share a plane, nearest first. Rows can
  /// then be painted one face at a time.
  bool layered = false;

  // Face, fixed part of the texel index or -1 for a face that is not upright,
  // texels per step, last step, whether steps run back, light and width. The
  // values of a face that is not upright are the heights that can meet it.
  Int32List _layout = Int32List(0);
  Float64List _values = Float64List(0);
  double _low = 0, _high = 0;

  /// Takes the ray of any row. False when every row passes the shape.
  bool enter(VoxelShape shape, Float64List ray) {
    final _Rays rays = _rays = shape._rays;
    if (rays.length * _facts > _layout.length) {
      _layout = Int32List(rays.length * _facts);
      _values = Float64List(rays.length * _stride);
    }
    final Float64List f = rays._faces, values = _values;
    final Int32List layout = _layout;
    final double dx = ray[3], dy = ray[4], dz = ray[5];
    int count = 0;
    bool layered = true;
    for (int face = 0; face < rays.length; face++) {
      final int k = face * _Rays._stride;
      final double nx = f[k], ny = f[k + 1], nz = f[k + 2];
      final double d = dx * nx + dy * ny + dz * nz;
      if (d >= -1e-10) continue;
      final int l = count * _facts;
      if (ny != 0 || f[k + 7] != 0) {
        if (!_reach(f, k, d, ray)) continue;
        values[count * _stride] = _low;
        values[count * _stride + 1] = _high;
        layout[l] = face;
        layout[l + 1] = -1;
        count++;
        layered = false;
        continue;
      }
      double x = ray[0] - f[k + 3], z = ray[2] - f[k + 5];
      final double t = -(x * nx + z * nz) / d;
      if (t < ray[6] - 1e-7 || t > ray[7] + 1e-7) continue;
      x += t * dx;
      z += t * dz;
      final double u = x * f[k + 6] + z * f[k + 8];
      if (u < -1e-7 || u > 1.0000001) continue;
      final int turns = rays._turns[face], width = rays._widths[face], height = rays._heights[face];
      final int e = turns & 1, i = count * _stride;
      final double along = (f[k + 12 + e] + f[k + 14 + e] * (turns == 1 || turns == 2 ? 1 - u : u)) * width / 16;
      layout[l] = face;
      layout[l + 1] = e == 0 ? _texel(along, width - 1) : _texel(along, height - 1) * width;
      layout[l + 2] = e == 0 ? width : 1;
      layout[l + 3] = e == 0 ? height - 1 : width - 1;
      layout[l + 4] = turns >= 2 ? 1 : 0;
      layout[l + 5] = rays._sides[face];
      layout[l + 6] = width;
      values[i] = t;
      values[i + 1] = x * f[k + 9];
      values[i + 2] = f[k + 4];
      values[i + 3] = t * dy;
      values[i + 4] = f[k + 10];
      values[i + 5] = z * f[k + 11];
      values[i + 6] = f[k + 13 - e];
      values[i + 7] = f[k + 15 - e];
      for (int j = 0; j < i; j += _stride) {
        if ((values[j] - t).abs() < 1e-6) layered = false;
      }
      count++;
    }
    this.count = count;
    this.layered = layered;
    return count > 0;
  }

  /// Finds the heights from which the ray can meet the face at [k]. The room
  /// for rounding is wider than in [_Rays.next], which has the last word.
  bool _reach(Float64List f, int k, double d, Float64List ray) {
    _low = double.negativeInfinity;
    _high = double.infinity;
    if (d > -1e-4) return true;
    final double dx = ray[3], dy = ray[4], dz = ray[5], ny = f[k + 1];
    final double x = ray[0] - f[k + 3], y = -f[k + 4], z = ray[2] - f[k + 5];
    final double t = -(x * f[k] + y * ny + z * f[k + 2]) / d, slope = -ny / d;
    _between(t, slope, ray[6] - 1e-6, ray[7] + 1e-6);
    for (int i = k + 6; i < k + 12; i += 3) {
      final double a = f[i], b = f[i + 1], c = f[i + 2], along = dx * a + dy * b + dz * c;
      _between(x * a + y * b + z * c + t * along, b + slope * along, -1e-6, 1.000001);
    }
    return _low <= _high;
  }

  /// Keeps the heights at which [at] plus [slope] for each block is in range.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  void _between(double at, double slope, double from, double to) {
    if (slope.abs() < 1e-9) return;
    final double a = (from - at) / slope, b = (to - at) / slope;
    final double low = slope > 0 ? a : b, high = slope > 0 ? b : a;
    if (low > _low) _low = low;
    if (high < _high) _high = high;
  }

  /// The upright face that is [rank] places behind the nearest.
  int layer(int rank) {
    final Float64List values = _values;
    final int count = this.count;
    for (int i = 0; i < count; i++) {
      final double t = values[i * _stride];
      int ahead = 0;
      for (int j = 0; j < count; j++) {
        if (values[j * _stride] < t) ahead++;
      }
      if (ahead == rank) return i;
    }
    return 0;
  }

  double distance(int i) => _values[i * _stride];
  int light(int i) => _layout[i * _facts + 5];

  /// What one upright face shows at the height of the ray, or 0.
  @pragma('dart2js:index-bounds:trust')
  int look(int i, Float64List ray) {
    final int k = i * _stride;
    final double t = _values[k];
    return t < ray[6] - 1e-7 || t > ray[7] + 1e-7 ? 0 : _look(i, ray[1]);
  }

  @pragma('dart2js:prefer-inline')
  @pragma('dart2js:index-bounds:trust')
  int _look(int i, double y) {
    final Float64List values = _values;
    final int k = i * _stride, l = i * _facts;
    final double v = values[k + 1] + (y - values[k + 2] + values[k + 3]) * values[k + 4] + values[k + 5];
    if (v < -1e-7 || v > 1.0000001) return 0;
    final Int32List layout = _layout;
    final double at = (values[k + 6] + values[k + 7] * (layout[l + 4] != 0 ? 1 - v : v)) * layout[l + 6] / 16;
    final int color = _rays._texels[layout[l]][_texel(at, layout[l + 3]) * layout[l + 2] + layout[l + 1]];
    return color < 0x1000000 ? 0 : color;
  }

  /// What [VoxelShape.intersect] finds for one row of the strip.
  @pragma('dart2js:index-bounds:trust')
  bool cast(Float64List ray, VoxelHit out) {
    final _Rays rays = _rays;
    final Int32List layout = _layout;
    final int count = this.count;
    final double near = ray[6] - 1e-7, far = ray[7];
    double best = far;
    int side = 0, color = 0;
    bool found = false;
    for (int i = 0; i < count; i++) {
      final int face = layout[i * _facts];
      double t;
      int texel;
      if (layout[i * _facts + 1] < 0) {
        final int k = i * _stride;
        if (ray[1] < _values[k] || ray[1] > _values[k + 1]) continue;
        ray[7] = best;
        if (rays.next(face, face + 1, ray, out) < 0) continue;
        t = out.t;
        texel = out.color;
      } else {
        t = _values[i * _stride];
        if (t < near || t > best + 1e-7) continue;
        texel = _look(i, ray[1]);
        if (texel == 0) continue;
      }
      color = found && (best - t).abs() < 1e-7 ? _over(texel, color) : texel;
      best = t;
      side = rays._sides[face];
      found = true;
    }
    ray[7] = far;
    if (!found) return false;
    out.t = best;
    out.side = side;
    out.color = color;
    return true;
  }
}

extension ModelGeometry on Atlas {
  /// Fluids have their own front surface in the orbit and walking cameras.
  Uint32List solidFace(String name, Map<String, String> state, String side) =>
      _face(name, state, side, false);

  /// Full cubes stay on the fast path. Read partial shapes from the same
  /// block state and multipart models as the sprite browser.
  VoxelShape? shape(String name, Map<String, String> state) =>
      knows(name) ? _geometry(name, state).shape : null;
}
