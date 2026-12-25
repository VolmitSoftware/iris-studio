import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/region.dart';
import 'package:iris_studio/sight.dart' show Point;

/// All that the graphics card has to know about a camera. A view that looks
/// another way only needs another one of these.
class RegionEye {
  /// Column-major, from local blocks to clip space with a depth of 0 to 1.
  final Float32List clip;

  /// The place of the eye with a [w] of 1, or the direction towards a camera without perspective with 0.
  final double x, y, z, w;

  final int width, height;

  /// How many pixels a block takes where the clip position has a w of 1.
  final double pixels;
  RegionEye(Float32List view, this.x, this.y, this.z, this.w, this.width, this.height, this.pixels) : clip = _deep(view);

  /// Shows U, V of the lens at (dx + U * scale, dy + V * scale).
  factory RegionEye.orbit(OrbitLens lens, int width, int height, double scale, double dx, double dy) {
    final (matrix: Float32List view, eye: Point? eye) = lens.view(scale, dx, dy, width, height);
    final double pixels = lens.unit * scale;
    return eye == null
        ? RegionEye(view, lens.sx * lens.up, lens.tilt, lens.sz * lens.up, 0, width, height, pixels)
        : RegionEye(view, eye.x, eye.y, eye.z, 1, width, height, pixels);
  }

  factory RegionEye.walk(RegionWalk player, int width, int height) {
    final double wide = math.tan(player.fov * math.pi / 360), tall = wide * height / width;
    final double sy = math.sin(player.yaw), cy = math.cos(player.yaw);
    final double sp = math.sin(player.pitch), cp = math.cos(player.pitch);
    final double ex = player.x, ey = player.y + 1.62, ez = player.z;
    final (double fx, double fy, double fz) = (sy * cp, sp, -cy * cp);
    const double near = .04, far = 60;
    const double a = (far + near) / (far - near), b = -2 * far * near / (far - near);
    final double rx = cy / wide, rz = sy / wide;
    final double ux = -sy * sp / tall, uy = cp / tall, uz = cy * sp / tall;
    return RegionEye(Float32List.fromList(<double>[
      rx, ux, fx * a, fx,
      0, uy, fy * a, fy,
      rz, uz, fz * a, fz,
      -(rx * ex + rz * ez), -(ux * ex + uy * ey + uz * ez),
      -(fx * ex + fy * ey + fz * ez) * a + b, -(fx * ex + fy * ey + fz * ez),
    ]), ex, ey, ez, 1, width, height, width / (2 * wide));
  }

  /// The lens gives the depth of WebGL, from -1 to 1.
  static Float32List _deep(Float32List view) => Float32List.fromList(<double>[
    for (int i = 0; i < 16; i++) i & 3 == 2 ? (view[i] + view[i + 1]) / 2 : view[i],
  ]);

  /// Whether faces of a direction can show their front between two places on their axis.
  bool faces(int side, double low, double high) {
    final double at = side < 2 ? y : side < 4 ? x : z;
    return side.isEven ? at - w * low > 1e-9 : w * high - at > 1e-9;
  }

  /// How many times smaller than with a w of 1 the farthest corner of a box is.
  double farthest(SliceBox box) {
    double most(int row, (int, int) span) => math.max(clip[row] * span.$1, clip[row] * (span.$2 + 1));
    return most(3, box.x) + most(7, box.y) + most(11, box.z) + clip[15];
  }

  /// Whether any part of a box can be in the picture.
  bool sees(double x0, double y0, double z0, double x1, double y1, double z1) {
    int outside = 63;
    for (int i = 0; i < 8; i++) {
      final double px = i & 1 == 0 ? x0 : x1, py = i & 2 == 0 ? y0 : y1, pz = i & 4 == 0 ? z0 : z1;
      double row(int r) => clip[r] * px + clip[r + 4] * py + clip[r + 8] * pz + clip[r + 12];
      final double cx = row(0), cy = row(1), cz = row(2), cw = row(3);
      outside &= (cx < -cw ? 1 : 0) | (cx > cw ? 2 : 0) | (cy < -cw ? 4 : 0) | (cy > cw ? 8 : 0) | (cz < 0 ? 16 : 0) | (cz > cw ? 32 : 0);
      if (outside == 0) return true;
    }
    return false;
  }

  /// Larger for places farther away.
  double distance(double px, double py, double pz) => w == 0
      ? -(px * x + py * y + pz * z)
      : (px - x) * (px - x) + (py - y) * (py - y) + (pz - z) * (pz - z);
}
