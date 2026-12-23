/// Only cells that reached the final generated volume are projected back
/// onto Rivers. Keep this snapshot with its owning preview and seed.
class CaveWater {
  final int x, z;
  final columns = <int, String>{};
  CaveWater(this.x, this.z);

  /// Project occupied columns into a zoomed-out map. A single lava
  /// column must remain visible even when the pixel also contains water.
  Map<int, String> overview(double left, double top, int size, double step) {
    assert(step > 1);
    final result = <int, String>{};
    final dx = x - left, dz = z - top;
    if (dx >= size * step || dz >= size * step || dx <= -512 || dz <= -512) {
      return result;
    }
    columns.forEach((column, block) {
      final i = ((dx + column % 512) / step).floor();
      final j = ((dz + column ~/ 512) / step).floor();
      if (i < 0 || i >= size || j < 0 || j >= size) return;
      final key = j * size + i;
      if (block == 'minecraft:lava' || !result.containsKey(key)) {
        result[key] = block;
      }
    });
    return result;
  }

  String? at(int worldX, int worldZ) {
    final u = worldX - x, v = worldZ - z;
    if (u < 0 || v < 0 || u >= 512 || v >= 512) return null;
    return columns[v * 512 + u];
  }
}
