part of 'region.dart';

extension RegionCut on RegionVolume {
  /// The blocks inside [box], which lies within [limits].
  BlockCut cut(SliceBox box) {
    final SliceBox at = local(box);
    final (int low, int high) = at.y;
    final int width = box.x.length, length = box.z.length;
    final Uint32List offsets = Uint32List(width * length + 1);
    int count = 0, column = 0;
    for (int v = at.z.$1; v <= at.z.$2; v++) {
      for (int u = at.x.$1; u <= at.x.$2; u++) {
        final int source = _column(u, v);
        offsets[++column] = count += _run(source, high) - _run(source, low) + 1;
      }
    }
    final Uint32List runs = Uint32List(count);
    int next = 0;
    for (int v = at.z.$1; v <= at.z.$2; v++) {
      for (int u = at.x.$1; u <= at.x.$2; u++) {
        final int source = _column(u, v), first = _run(source, low), last = _run(source, high);
        runs[next++] = _runs[first] >>> 16 << 16;
        for (int i = first + 1; i <= last; i++) {
          runs[next++] = _runs[i] - low;
        }
      }
    }
    final bool object = _modelLimits != null;
    return BlockCut(
      width: width,
      height: box.y.length,
      length: length,
      x: object ? -(width ~/ 2) : box.x.$1,
      y: object ? 0 : box.y.$1,
      z: object ? -(length ~/ 2) : box.z.$1,
      palette: palette,
      runs: runs,
      offsets: offsets,
      tiles: <BlockTile>[
        for (final BlockTile tile in tiles)
          if (box.x.contains(tile.x) && box.y.contains(tile.y) && box.z.contains(tile.z))
            (x: tile.x - box.x.$1, y: tile.y - box.y.$1, z: tile.z - box.z.$1, data: tile.data),
      ],
    );
  }
}
