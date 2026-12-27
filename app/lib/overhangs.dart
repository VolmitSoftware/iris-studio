part of 'region.dart';

/// A face that extends into another cell still uses its owner's coordinates,
/// texture and highlight. Offsets point from that cell back to the owner.
class _Fragment {
  final int id, dx, dy, dz;
  const _Fragment(this.id, this.dx, this.dy, this.dz);
}

class _ExtensionRun {
  final int lo, hi;
  final _Fragment part;
  const _ExtensionRun(this.lo, this.hi, this.part);
}

class _DrawRun {
  final int lo, hi, id;
  final List<_Fragment> parts;
  const _DrawRun(this.lo, this.hi, this.id, this.parts);

  /// Whether its block or a part from another cell is one of the marked ones.
  bool shows(Uint8List marks) {
    if (_has(marks, id)) return true;
    for (int i = 0; i < parts.length; i++) {
      if (_has(marks, parts[i].id)) return true;
    }
    return false;
  }
}

/// A column that models from other columns reach into.
class _Target {
  final int x, z;
  final List<_ExtensionRun> runs = <_ExtensionRun>[];
  _Target(this.x, this.z);
}

/// The overhangs left by one slice. Most columns are off screen or hidden, so
/// each is split into runs when a ray first reaches it.
class _OverhangView {
  final _Overhangs index;
  final SliceBox box, full;
  int minX, maxX, minZ, maxZ;

  /// The heights anything can draw at, up to but not including [high].
  final int low, high;
  final List<List<_DrawRun>?> _columns;
  final Uint8List _split;

  _OverhangView(this.index, this.box, this.full)
    : minX = box.x.$1,
      maxX = box.x.$2,
      minZ = box.z.$1,
      maxZ = box.z.$2,
      low = box.y.$1 > full.y.$1 ? box.y.$1 : math.min(box.y.$1, index.lowest),
      high = box.y.$2 < full.y.$2 ? math.min(box.y.$2 + 1, index.highest) : index.highest,
      _columns = List<List<_DrawRun>?>.filled(index.targets.length, null),
      _split = Uint8List(index.targets.length) {
    for (final _Target target in index.targets) {
      if (full.x.contains(target.x) && full.z.contains(target.z)) continue;
      if (_clipped(target) || !target.runs.any((_ExtensionRun run) => _clip(target, run) != null)) continue;
      minX = math.min(minX, target.x);
      maxX = math.max(maxX, target.x);
      minZ = math.min(minZ, target.z);
      maxZ = math.max(maxZ, target.z);
    }
  }

  // At natural edges the model may protrude. A slicer cut clips both the
  // destination and the owner, so removing a plant leaves no floating tips.
  bool _clipped(_Target target) {
    bool outside(int v, SliceRange cut, SliceRange all) =>
        v < cut.$1 && cut.$1 > all.$1 || v > cut.$2 && cut.$2 < all.$2;
    return outside(target.x, box.x, full.x) || outside(target.z, box.z, full.z);
  }

  SliceRange? _clip(_Target target, _ExtensionRun run) {
    final _Fragment p = run.part;
    if (!box.x.contains(target.x + p.dx) || !box.z.contains(target.z + p.dz)) return null;
    int lo = math.max(run.lo, box.y.$1 - p.dy);
    int hi = math.min(run.hi, box.y.$2 + 1 - p.dy);
    if (box.y.$1 > full.y.$1) lo = math.max(lo, box.y.$1);
    if (box.y.$2 < full.y.$2) hi = math.min(hi, box.y.$2 + 1);
    return lo < hi ? (lo, hi) : null;
  }

  /// The runs of a column, or null when no model reaches it in this slice.
  List<_DrawRun>? column(int x, int z) {
    final int i = index._slot(x, z);
    if (i < 0) return null;
    if (_split[i] == 0) {
      _split[i] = 1;
      _columns[i] = _runs(index.targets[i]);
    }
    return _columns[i];
  }

  List<_DrawRun>? _runs(_Target target) {
    if (_clipped(target)) return null;
    final RegionVolume area = index.area;
    final List<_ExtensionRun> pieces = <_ExtensionRun>[];
    final Set<int> edges = <int>{};
    for (final _ExtensionRun run in target.runs) {
      if (_clip(target, run) case (final int lo, final int hi)) {
        pieces.add(_ExtensionRun(lo, hi, run.part));
        edges
          ..add(lo)
          ..add(hi);
      }
    }
    if (pieces.isEmpty) return null;
    final int column = box.x.contains(target.x) && box.z.contains(target.z)
        ? area._column(target.x, target.z)
        : -1;
    if (column >= 0) {
      edges
        ..add(box.y.$1)
        ..add(box.y.$2 + 1);
      for (int i = area._offsets[column]; i < area._offsets[column + 1]; i++) {
        final int y = area._runs[i] & 65535;
        if (box.y.contains(y)) edges.add(y);
      }
    }
    final List<int> levels = edges.toList()..sort();
    final List<_DrawRun> runs = <_DrawRun>[];
    for (int i = 1; i < levels.length; i++) {
      final int y = levels[i - 1];
      int id = -1;
      if (column >= 0 && box.y.contains(y)) {
        final int material = area._runs[area._run(column, y)] >>> 16;
        if (area._air[material] == 0) id = material;
      }
      final List<_Fragment> parts = <_Fragment>[
        for (final _ExtensionRun piece in pieces)
          if (piece.lo <= y && y < piece.hi) piece.part,
      ];
      if (id >= 0 || parts.isNotEmpty) runs.add(_DrawRun(y, levels[i], id, parts));
    }
    return runs;
  }
}

/// Index only the neighboring columns touched by overhanging geometry. Keep
/// long vertical runs intact, even if a pack repeats a model for every Y.
class _Overhangs {
  final RegionVolume area;
  final List<_Target> targets = <_Target>[];

  /// Columns a model may reach past the volume.
  int pad = 0;
  int lowest = 65536, highest = 0;
  double margin = 0, verticalMargin = 0;

  // One is added to each position in targets. Zero is a column out of reach.
  late final List<Int32List?> _strips = List<Int32List?>.filled(area.width + 2 * pad, null);
  _OverhangView? _last;
  late final _Peaks _peaks = _Peaks(area, overhangs: this);

  _Overhangs(this.area, List<VoxelShape?> shapes) {
    final List<VoxelBox?> ranges = <VoxelBox?>[for (final VoxelShape? s in shapes) s?.overhang];
    if (ranges.every((VoxelBox? b) => b == null)) return;
    for (final VoxelBox? b in ranges) {
      if (b == null) continue;
      final double reach = math.max(math.max(-b.x0, b.x1 - 1), math.max(-b.z0, b.z1 - 1));
      pad = math.max(pad, reach.ceil());
    }
    final int n = area.width;
    final SliceBox bounds = area.local(area.limits);

    void index(int x, int z, int column) {
      final int stop = area._offsets[column + 1];
      for (int i = area._offsets[column]; i < stop; i++) {
        final int entry = area._runs[i], id = entry >>> 16;
        final VoxelBox? b = ranges[id];
        if (b == null) continue;
        final int lo = entry & 65535;
        final int hi = i + 1 < stop ? area._runs[i + 1] & 65535 : area.height;
        margin = math.max(
          margin,
          math.max(
            math.max(-x - b.x0, x + b.x1 - n),
            math.max(-z - b.z0, z + b.z1 - n),
          ),
        );
        verticalMargin = math.max(
          verticalMargin,
          math.max(-lo - b.y0, hi - 1 + b.y1 - area.height),
        );
        const double e = 1e-7;
        for (int a = (b.x0 + e).floor(); a < b.x1 - e; a++) {
          for (int c = (b.z0 + e).floor(); c < b.z1 - e; c++) {
            for (int d = (b.y0 + e).floor(); d < b.y1 - e; d++) {
              if (a == 0 && c == 0 && d == 0) continue;
              _extend(x + a, z + c, _ExtensionRun(lo + d, hi + d, _Fragment(id, -a, -d, -c)));
            }
          }
        }
      }
    }

    if (area._modelColumns case final Map<int, int> columns?) {
      for (final MapEntry<int, int> entry in columns.entries) {
        index(entry.key ~/ n, entry.key % n, entry.value);
      }
    } else {
      final Uint32List runs = area._runs, offsets = area._offsets;
      final Uint8List reaching = Uint8List(ranges.length);
      for (int id = 0; id < ranges.length; id++) {
        if (ranges[id] != null) reaching[id] = 1;
      }
      // Scan the runs in storage order. Few columns hold a model that reaches out.
      final Uint8List marked = Uint8List(offsets.length - 1);
      for (int column = 0; column < marked.length; column++) {
        int any = 0;
        for (int i = offsets[column]; i < offsets[column + 1]; i++) {
          any |= reaching[runs[i] >>> 16];
        }
        marked[column] = any;
      }
      for (int x = bounds.x.$1; x <= bounds.x.$2; x++) {
        for (int z = bounds.z.$1; z <= bounds.z.$2; z++) {
          final int column = area._column(x, z);
          if (marked[column] != 0) index(x, z, column);
        }
      }
    }
  }

  void _extend(int x, int z, _ExtensionRun run) {
    final Int32List strip = _strips[x + pad] ??= Int32List(area.width + 2 * pad);
    if (strip[z + pad] == 0) {
      targets.add(_Target(x, z));
      strip[z + pad] = targets.length;
    }
    targets[strip[z + pad] - 1].runs.add(run);
    lowest = math.min(lowest, run.lo);
    highest = math.max(highest, run.hi);
  }

  int _slot(int x, int z) => (_strips[x + pad]?[z + pad] ?? 0) - 1;

  _Target? target(int x, int z) {
    final int i = _slot(x, z);
    return i < 0 ? null : targets[i];
  }

  _OverhangView? slice(SliceBox box) {
    if (targets.isEmpty) return null;
    if (_last case final _OverhangView view? when view.box == box) return view;
    return _last = _OverhangView(this, box, area.local(area.limits));
  }
}
