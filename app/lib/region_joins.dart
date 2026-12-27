part of 'region.dart';

/// Whether a block is one of the marked ones.
@pragma('dart2js:prefer-inline')
bool _has(Uint8List marks, int id) => id >= 0 && marks[id] != 0;

extension on RegionVolume {
  /// This land with its blocks as they show next to each other. Only blocks that connect are looked
  /// at together with their neighbors, and land without any stays what it is.
  RegionVolume _join(JoinLists lists) {
    if (diagnosticColors != null) return this;
    final BlockJoins joins = BlockJoins(palette, lists);
    if (!joins.loose.contains(true)) return this;
    final Uint8List loose = Uint8List.fromList(<int>[for (final bool one in joins.loose) one ? 1 : 0]);
    final Uint32List runs = _runs, offsets = _offsets;
    final List<int> found = <int>[];
    for (int k = 0; k < runs.length; k++) {
      if (loose[runs[k] >>> 16] != 0) found.add(k);
    }
    if (found.isEmpty) return this;

    int u = 0, v = 0, at = 0;
    int around(int x, int y, int z) {
      final int a = u + x, b = v + z, c = at + y;
      return a < 0 || b < 0 || c < 0 || a >= width || b >= width || c >= height ? -1 : runs[_run(_column(a, b), c)] >>> 16;
    }

    final Map<int, int>? places = _modelColumns?.map((int place, int column) => MapEntry<int, int>(column, place));
    // What the found runs become, and in how many parts.
    final List<int> parts = <int>[], stack = <int>[];
    final Int32List counts = Int32List(found.length);
    bool changed = false;
    int column = 0;
    for (int first = 0; first < found.length;) {
      while (offsets[column + 1] <= found[first]) {
        column++;
      }
      final int stop = offsets[column + 1];
      int next = first;
      while (next < found.length && found[next] < stop) {
        next++;
      }
      if (places == null) {
        final int chunk = column >> 8;
        u = chunk ~/ chunks * 16 + (column >> 4 & 15);
        v = chunk % chunks * 16 + (column & 15);
      } else {
        u = places[column]! ~/ width;
        v = places[column]! % width;
      }
      // From the top, since walls and vines follow what is above them.
      int above = -1, below = -1;
      for (int i = next - 1; i >= first; i--) {
        final int k = found[i], id = runs[k] >>> 16, low = runs[k] & 65535;
        final int size = stack.length;
        for (at = (k + 1 < stop ? runs[k + 1] & 65535 : height) - 1; at >= low; at--) {
          final int made = joins.join(id, around, at == below ? above : around(0, 1, 0));
          if (made != id) changed = true;
          if (stack.length > size && stack.last >>> 16 == made) {
            stack.last = made << 16 | at;
          } else {
            stack.add(made << 16 | at);
          }
          above = made;
          below = at - 1;
        }
        counts[i] = stack.length - size;
      }
      parts.addAll(stack.reversed);
      stack.clear();
      first = next;
    }
    if (!changed) return this;

    final Uint32List joined = Uint32List(runs.length + parts.length - found.length), starts = Uint32List(offsets.length);
    int from = 0, to = 0, part = 0, passed = 0;
    for (int i = 0; i < found.length; i++) {
      final int k = found[i];
      joined.setRange(to, to += k - from, runs, from);
      for (int n = 0; n < counts[i]; n++) {
        joined[to++] = parts[part++];
      }
      from = k + 1;
    }
    joined.setRange(to, joined.length, runs, from);
    for (int c = 0, shift = 0; c < offsets.length; c++) {
      for (; passed < found.length && found[passed] < offsets[c]; passed++) {
        shift += counts[passed] - 1;
      }
      starts[c] = offsets[c] + shift;
    }
    return RegionVolume._(x, z, floor, height, chunks, joins.palette, joined, starts, _modelColumns, modelSpan, null, _modelX, _modelZ,
        _modelLimits)
      .._stages = _stages
      .._prints = _prints
      ..tiles = tiles
      .._plain = this
      .._roots = Uint16List.fromList(joins.roots);
  }

  /// The entries of the palette that a block stands for, however it connects. Null when there are none.
  Uint8List? _marks(String? block) {
    final int root = block == null ? -1 : palette.indexOf(block);
    if (root < 0) return null;
    final Uint8List out = Uint8List(palette.length);
    final Uint16List? roots = _roots;
    for (int id = root; id < out.length; id++) {
      if ((roots == null ? id : roots[id]) == root) out[id] = 1;
    }
    return out;
  }
}
