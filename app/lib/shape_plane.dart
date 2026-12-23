part of 'atlas.dart';

/// One authored face in cell coordinates, ready for a vertex buffer. The
/// texture position is (s0, t0) + u * (su, tu) + v * (sv, tv).
class ShapePlane {
  final double ox, oy, oz, ux, uy, uz, vx, vy, vz;
  double s0 = 0, t0 = 0, su = 1, tu = 0, sv = 0, tv = 1;

  /// Index into the face lights.
  final int light;

  /// The side of the cell this face lies on, or 6 inside the cell.
  final int flush;

  /// 16 x 16 texels. Zero is a hole.
  final Uint32List pixels;

  ShapePlane(this.ox, this.oy, this.oz, this.ux, this.uy, this.uz,
      this.vx, this.vy, this.vz, this.light, this.flush, this.pixels);

  factory ShapePlane._(_Surface face) {
    final Pixels texture = face.texture;
    final int wide = texture.width;
    // Rays read a texel at uv * width / 16 along both axes.
    final List<double> at = <double>[for (final num v in face.uv) v * wide / 16];
    final int left = wide == 16 ? 0 : math.min(at[0], at[2]).floor();
    final int top = wide == 16 ? 0 : math.min(at[1], at[3]).floor();
    final bool fits = math.max(at[0], at[2]) - left <= 16 && math.max(at[1], at[3]) - top <= 16;
    final Uint32List pixels = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      final double x = (i & 15) + .5, y = (i >> 4) + .5;
      pixels[i] = _texel(face,
          fits ? left + x : at[0] + (at[2] - at[0]) * x / 16,
          fits ? top + y : at[1] + (at[3] - at[1]) * y / 16);
    }
    final double s = fits ? (at[0] - left) / 16 : 0, t = fits ? (at[1] - top) / 16 : 0;
    final double ds = fits ? (at[2] - at[0]) / 16 : 1, dt = fits ? (at[3] - at[1]) / 16 : 1;
    final ShapePlane out = ShapePlane(
      face.origin.x, face.origin.y, face.origin.z,
      (face.b.x - face.a.x) / 16, (face.b.y - face.a.y) / 16, (face.b.z - face.a.z) / 16,
      (face.c.x - face.a.x) / 16, (face.c.y - face.a.y) / 16, (face.c.z - face.a.z) / 16,
      face.shade ? face.side : 0, _flush(face), pixels,
    );
    return switch (face.turns) {
      1 => out..s0 = s ..t0 = t + dt ..su = 0 ..tu = -dt ..sv = ds ..tv = 0,
      2 => out..s0 = s + ds ..t0 = t + dt ..su = -ds ..tu = 0 ..sv = 0 ..tv = -dt,
      3 => out..s0 = s + ds ..t0 = t ..su = 0 ..tu = dt ..sv = -ds ..tv = 0,
      _ => out..s0 = s ..t0 = t ..su = ds ..tu = 0 ..sv = 0 ..tv = dt,
    };
  }

  static int _texel(_Surface face, double x, double y) {
    final Pixels texture = face.texture;
    final int p = texture.rgba[y.floor().clamp(0, texture.height - 1) * texture.width +
        x.floor().clamp(0, texture.width - 1)];
    if (p >>> 24 == 0) return 0;
    int channel(int at, int shift) => (p >> at & 255) * ((face.tint >> shift) & 255) ~/ 255;
    return p & 0xff000000 | channel(16, 0) << 16 | channel(8, 8) << 8 | channel(0, 16);
  }

  static int _flush(_Surface face) {
    final _Point n = face.normal;
    final double long = math.sqrt(n.dot(n));
    final int side = face.side;
    final (double along, double at) = switch (side) {
      0 || 1 => (n.y, face.origin.y),
      2 || 3 => (n.x, face.origin.x),
      _ => (n.z, face.origin.z),
    };
    final double edge = side.isEven ? 1 : 0;
    return along.abs() > long * .9999 && (at - edge).abs() < 1e-5 ? side : 6;
  }

  /// Whether [other] is the same sheet seen from behind.
  bool mirrors(ShapePlane other) {
    bool near(double a, double b) => (a - b).abs() < 1e-4;
    if (!near(other.ox, ox + ux) || !near(other.oy, oy + uy) || !near(other.oz, oz + uz) ||
        !near(other.ux, -ux) || !near(other.uy, -uy) || !near(other.uz, -uz) ||
        !near(other.vx, vx) || !near(other.vy, vy) || !near(other.vz, vz) ||
        !near(other.s0, s0) || !near(other.t0, t0) || !near(other.su, su) ||
        !near(other.tu, tu) || !near(other.sv, sv) || !near(other.tv, tv)) {
      return false;
    }
    for (int i = 0; i < 256; i++) {
      if (pixels[i] != other.pixels[i]) return false;
    }
    return true;
  }
}

extension ShapePlanes on VoxelShape {
  Iterable<ShapePlane> get planes => _planes.map(ShapePlane._);
}
