import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';

VoxelHit? trace(
  VoxelShape shape,
  double x,
  double y,
  double z,
  double dx,
  double dy,
  double dz,
  double near,
  double far,
) {
  final VoxelHit hit = VoxelHit();
  final Float64List ray = Float64List.fromList(<double>[x, y, z, dx, dy, dz, near, far]);
  return shape.intersect(ray, hit) ? hit : null;
}
