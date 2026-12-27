part of 'region.dart';

/// A block of 16 by 16 texels seen by a ray at distance [t].
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _texel(int face, Float64List ray, double t) {
  final double u = face == 2 || face == 3 ? ray[2] + ray[5] * t : ray[0] + ray[3] * t;
  final double v = face < 2 ? ray[2] + ray[5] * t : -(ray[1] + ray[4] * t);
  return (((v * 16).floor() & 15) << 4) + ((u * 16).floor() & 15);
}

/// Water over a face, [depth] blocks below the surface.
int _submerge(int color, int fluid, double depth) {
  final int alpha = ((fluid >>> 24) * math.min(1.0, depth)).round(), rest = 255 - alpha;
  return 0xff000000 |
      ((color & 255) * rest + (fluid & 255) * alpha) ~/ 255 |
      (((color >> 8) & 255) * rest + ((fluid >> 8) & 255) * alpha) ~/ 255 << 8 |
      (((color >> 16) & 255) * rest + ((fluid >> 16) & 255) * alpha) ~/ 255 << 16;
}

/// The ray is [RegionOrbit._ray], cut to one cell by its near and far value.
/// Every method leaves what it finds in [RegionOrbit._hit].
extension _PartialGeometry on RegionOrbit {
  @pragma('dart2js:index-bounds:trust')
  bool _intersect(VoxelShape? shape, int id, int entrySide) {
    final Float64List ray = _ray;
    final double near = ray[6], far = ray[7];
    if (near >= far) return false;
    final VoxelHit hit = _hit;
    if (shape == null) {
      final int texel = _tile(id, entrySide)[_texel(entrySide, ray, near)];
      if (texel == 0) return false;
      hit.t = near;
      hit.side = entrySide;
      hit.color = texel;
      return true;
    }
    final bool found = shape.hasPlanes ? shape.intersect(ray, hit) : _intersectBoxes(shape, id, entrySide);
    if (!shape.wet || (found ? hit.t : far) <= near + 1e-7) return found;
    final int fluid = _fluid[_texel(entrySide, ray, near)];
    if (!found) {
      if (fluid == 0) return false;
      hit.t = near;
      hit.side = entrySide;
      hit.color = fluid;
      return true;
    }
    // Walk rays vary in length across the view, so the depth is in blocks.
    final double dx = ray[3], dy = ray[4], dz = ray[5];
    hit.color = _submerge(hit.color, fluid, (hit.t - near) * math.sqrt(dx * dx + dy * dy + dz * dz));
    return true;
  }

  /// A shape without a model, from its boxes or two crossed planes.
  bool _intersectBoxes(VoxelShape shape, int id, int entrySide) {
    final Float64List ray = _ray;
    final double x = ray[0], y = ray[1], z = ray[2];
    final double dx = ray[3], dy = ray[4], dz = ray[5];
    final double near = ray[6];
    double closest = ray[7];
    int side = entrySide, color = 0;
    if (shape.crossed) {
      for (int dir = -1; dir <= 1; dir += 2) {
        final double denom = dx - dir * dz;
        if (denom.abs() < 1e-9) continue;
        final double t = (-x + dir * z + (dir < 0 ? 1 : 0)) / denom;
        if (t < near - 1e-8 || t >= closest) continue;
        final int sample = _tile(id, 5)[_texel(5, ray, t)];
        if (sample == 0) continue;
        closest = t;
        color = sample;
        side = 4;
      }
    }
    for (final VoxelBox b in shape.boxes) {
      double from = near, to = closest;
      int face = entrySide;
      if (dx.abs() < 1e-10) {
        if (x < b.x0 || x >= b.x1) continue;
      } else {
        final double enter = ((dx > 0 ? b.x0 : b.x1) - x) / dx;
        if (enter > from) {
          from = enter;
          face = dx > 0 ? 3 : 2;
        }
        to = math.min(to, ((dx > 0 ? b.x1 : b.x0) - x) / dx);
        if (to <= from) continue;
      }
      if (dy.abs() < 1e-10) {
        if (y < b.y0 || y >= b.y1) continue;
      } else {
        final double enter = ((dy > 0 ? b.y0 : b.y1) - y) / dy;
        if (enter > from) {
          from = enter;
          face = dy > 0 ? 1 : 0;
        }
        to = math.min(to, ((dy > 0 ? b.y1 : b.y0) - y) / dy);
        if (to <= from) continue;
      }
      if (dz.abs() < 1e-10) {
        if (z < b.z0 || z >= b.z1) continue;
      } else {
        final double enter = ((dz > 0 ? b.z0 : b.z1) - z) / dz;
        if (enter > from) {
          from = enter;
          face = dz > 0 ? 5 : 4;
        }
        to = math.min(to, ((dz > 0 ? b.z1 : b.z0) - z) / dz);
      }
      if (from + 1e-8 >= to) continue;
      final int sample = _tile(id, face)[_texel(face, ray, from)];
      if (sample == 0) continue;
      closest = from;
      side = face;
      color = sample;
    }
    if (color == 0) return false;
    final VoxelHit hit = _hit;
    hit.t = closest;
    hit.side = side;
    hit.color = color;
    return true;
  }

  // Only the resident material can fill the cell with water. A neighbor
  // contributes its textured faces in its own (unclipped) model coordinates.
  @pragma('dart2js:index-bounds:trust')
  bool _intersectCell(VoxelShape? shape, int id, List<_Fragment> parts, Uint8List? selected, int face) {
    final Float64List ray = _ray;
    final double far = ray[7];
    if (ray[6] >= far) return false;
    final VoxelHit hit = _hit;
    bool found = id >= 0 && _intersect(shape, id, face);
    hit.id = id;
    if (parts.isEmpty) return found;
    final VoxelHit other = _neighbor;
    final double x = ray[0], y = ray[1], z = ray[2];
    for (int i = 0; i < parts.length; i++) {
      final _Fragment part = parts[i];
      final bool chosen = selected != null && _has(selected, part.id), shown = selected != null && _has(selected, hit.id);
      final bool prefer = chosen && !shown;
      if (shown && found && !chosen) continue;
      ray[0] = x - part.dx;
      ray[1] = y - part.dy;
      ray[2] = z - part.dz;
      ray[7] = prefer || !found ? far : hit.t;
      if (_shapes[part.id]!.intersect(ray, other) && (!found || prefer || other.t < hit.t - 1e-7)) {
        found = true;
        hit.t = other.t;
        hit.side = other.side;
        hit.color = other.color;
        hit.id = part.id;
      }
    }
    ray[0] = x;
    ray[1] = y;
    ray[2] = z;
    ray[7] = far;
    return found;
  }

  /// Orbit scans a whole vertical run at once. Only inspect the individual
  /// blocks between this row's entry and exit heights, nearest first.
  /// A [strip] stands for a shape that has faces, no water and no neighbors.
  @pragma('dart2js:index-bounds:trust')
  bool _intersectRun(VoxelShape? shape, ShapeStrip? strip, int id, List<_Fragment> parts, Uint8List? selected, int face,
      int lo, int hi) {
    final Float64List ray = _ray;
    final double y = ray[1], dy = ray[4];
    double t = ray[6], far = ray[7];
    if (dy.abs() > 1e-10) {
      t = math.max(t, ((dy > 0 ? lo : hi) - y) / dy);
      far = math.min(far, ((dy > 0 ? hi : lo) - y) / dy);
    }
    int block = (y + (t + 1e-8) * dy).floor();
    if (block < lo) block = lo;
    if (block > hi - 1) block = hi - 1;
    while (block >= lo && block < hi && t < far) {
      final double next = dy.abs() < 1e-10
          ? far
          : math.min(far, ((dy > 0 ? block + 1 : block) - y) / dy);
      ray[1] = y - block;
      ray[6] = t;
      ray[7] = next;
      if (strip != null) {
        if (strip.cast(ray, _hit)) {
          _hit.id = id;
          return true;
        }
      } else if (_intersectCell(shape, id, parts, selected, face)) {
        return true;
      }
      t = next;
      block += dy > 0 ? 1 : -1;
      face = dy > 0 ? 1 : 0;
    }
    return false;
  }
}
