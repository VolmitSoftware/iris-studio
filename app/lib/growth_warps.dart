part of 'recipes.dart';

/// Samples are in object coordinates. The editor obtains squares from its
/// sketch worker. The worker itself can read the field directly.
typedef WarpSample = double? Function(int u, int v);
typedef WarpField = WarpSample? Function(Json noise, int seed);

/// A silhouette occupies the entire stencil regardless of the current variant's size.
class _MaskProjection {
  final bool overhead;
  int width, height;
  int? left, top, right, bottom;

  _MaskProjection(Iterable<_BlockPoint> points, this.overhead, this.width, this.height) {
    for (final p in points) {
      final x = p.$1, y = down(p);
      left = math.min(left ?? x, x);
      right = math.max(right ?? x, x);
      top = math.min(top ?? y, y);
      bottom = math.max(bottom ?? y, y);
    }
  }

  int down(_BlockPoint p) => overhead ? p.$3 : -p.$2;
  int column(_BlockPoint p) => ModifierMath.pixel(p.$1, left!, right!, width);
  int row(_BlockPoint p) => ModifierMath.pixel(down(p), top!, bottom!, height);
}

extension _WarpGrowth on Growth {
  void _warp(Json warp, int seed) {
    if (!flagOr(warp['enabled'], ProceduralWarp.enabled) || !_holds(warp['when']) || _full) {
      return;
    }
    final mode = WarpMode.values.byName(warp['mode'] ?? ProceduralWarp.mode);
    final Json mask = warp['mask'] as Json? ?? const {};
    final region = WarpRegion.values.byName(mask['region'] ?? WarpMask.region);
    final threshold = mask['threshold'] as num? ?? WarpMask.threshold;
    final px = warp['pivotX'] as int? ?? ProceduralWarp.pivotX;
    final py = warp['pivotY'] as int? ?? ProceduralWarp.pivotY;
    final pz = warp['pivotZ'] as int? ?? ProceduralWarp.pivotZ;
    double input(String name, double fallback, ({num min, num max}) range) =>
        _v(warp[name], fallback).clamp(range.min, range.max).toDouble();
    final east = input('x', ProceduralWarp.x, ProceduralWarp.xRange);
    final up = input('y', ProceduralWarp.y, ProceduralWarp.yRange);
    final south = input('z', ProceduralWarp.z, ProceduralWarp.zRange);
    final fade = input('fade', ProceduralWarp.fade, ProceduralWarp.fadeRange);
    final amount = input('amount', ProceduralWarp.amount, ProceduralWarp.amountRange);
    final span = input('span', ProceduralWarp.span, ProceduralWarp.spanRange);
    final Object source = warp['noise'] ?? ProceduralWarp.noise;
    final Json noise = source is Json ? source : _aloneStyle(source);
    if (mode == WarpMode.NOISE &&
        (east == 0 && up == 0 && south == 0 ||
            noise['expression'] == null && noise['imageMap'] == null && (noise['style'] ?? IrisGeneratorStyle.style) == 'FLAT')) {
      return;
    }
    final sample = mode == WarpMode.NOISE || mode == WarpMode.ERODE || threshold > 0 ? warpField?.call(noise, seed) : null;
    final double scale = ((noise['zoom'] as num?) ?? IrisGeneratorStyle.zoom).toDouble();
    double read(int u, int v) => sample?.call(u, v) ?? _smooth(u, 0, v, scale * 32, seed);
    final Set<(int, int)> roots = {
      if (recipe.doc['rootRole'] case final String root when up != 0)
        for (final entry in _cells.entries)
          if (entry.key.$2 <= 0 && entry.value.role == root) (entry.key.$1, entry.key.$3),
    };
    final connected = <_BlockPoint>{};
    if (region == WarpRegion.CONNECTED && _cells.containsKey((px, py, pz))) {
      final queue = Queue<_BlockPoint>()..add((px, py, pz));
      connected.add(queue.first);
      while (queue.isNotEmpty) {
        final (x, y, z) = queue.removeFirst();
        for (final p in [(x + 1, y, z), (x - 1, y, z), (x, y + 1, z), (x, y - 1, z), (x, y, z + 1), (x, y, z - 1)]) {
          if (_cells.containsKey(p) && connected.add(p)) queue.add(p);
        }
      }
    }
    bool inRegion(_BlockPoint p, WarpRegion test, bool Function(_BlockPoint) has) {
      final (x, y, z) = p;
      return ModifierMath.region(
        test,
        !has((x - 1, y, z)) || !has((x + 1, y, z)),
        !has((x, y + 1, z)),
        !has((x, y - 1, z)),
        !has((x, y, z - 1)) || !has((x, y, z + 1)),
        x - px,
        y - py,
        z - pz,
        span,
      );
    }

    final List<dynamic> roles = mask['on'] as List<dynamic>? ?? const [];
    final bottom = mask['bottom'] as num? ?? WarpMask.bottom, top = mask['top'] as num? ?? WarpMask.top;
    final rows = mask['stencil'] as List<dynamic>? ?? const [];
    final projection = rows.isEmpty
        ? null
        : _MaskProjection(_cells.keys, flagOr(mask['overhead'], WarpMask.overhead), (rows.first as String).length, rows.length);
    final invert = flagOr(mask['invert'], WarpMask.invert);
    final Set<_BlockPoint>? selected = warp['mask'] == null
        ? null
        : {
            for (final p in _cells.keys)
              if ((p.$2 >= bottom &&
                      p.$2 <= top &&
                      (projection == null || rows[projection.row(p)][projection.column(p)] == '1') &&
                      (roles.isEmpty || roles.contains(_cells[p]!.role)) &&
                      (region != WarpRegion.CONNECTED || connected.contains(p)) &&
                      inRegion(p, region, _cells.containsKey) &&
                      (threshold <= 0 || read(p.$1, p.$3) >= threshold)) !=
                  invert)
                p,
          };
    final reserved = <_BlockPoint>{};
    if (flagOr(mask['protectAccess'], WarpMask.protectAccess)) {
      reserved.addAll(_anchors);
      reserved.addAll(_rooms);
      reserved.addAll(_cleared);
      for (final entry in _cells.entries) {
        final role = entry.value.role;
        if (_buildRoles[role]?.protectsAccess == true) reserved.add(entry.key);
        if (role == 'door') {
          for (final (dx, dz) in _sides) {
            reserved.add(_moved(entry.key, (dx, 0, dz)));
          }
        }
      }
    }
    // A taper can merge blocks into a fixed anchor. Only the access mask
    // reserves the destination as well as keeping its source in place.
    final keepAnchors = ModifierMath.cuts(mode) || ModifierMath.compresses(mode);
    bool accepts(_BlockPoint p) =>
        !reserved.contains(p) && (!keepAnchors || !_anchors.contains(p)) && (selected == null || selected.contains(p));
    if (_showSelection) {
      selection = _cells.keys.where(accepts).toSet();
      return;
    }
    final drops = <_BlockPoint, _BlockPoint>{};
    if (mode == WarpMode.COLLAPSE) {
      final tops = <(int, int), int>{};
      for (final p in _cells.keys.toList()..sort((a, b) => a.$2.compareTo(b.$2))) {
        final (x, y, z) = p;
        var level = accepts(p) ? ModifierMath.fallen(y, py, tops[(x, z)] ?? py - 1, amount) : y;
        if (reserved.contains((x, level, z))) level = y;
        tops[(x, z)] = level;
        if (level != y) drops[p] = (x, level, z);
      }
    }
    _BlockPoint destination(_BlockPoint point, [int copy = 0]) {
      if (mode == WarpMode.COLLAPSE) return drops[point] ?? point;
      if (!accepts(point)) return point;
      final (x, y, z) = point;
      if (mode != WarpMode.NOISE) {
        final step = ModifierMath(x, y, z)..move(mode, amount, span, px, py, pz, east, up, south, copy);
        return (step.x(), step.y(), step.z());
      }
      final step = WarpStep(x, y, z);
      for (int pass = 0; pass < WarpStep.PASSES; pass++) {
        final distance = step.strength(pass, east, up, south, fade, roots.contains((x, z)));
        if (distance == 0) continue;
        final n = read(step.u(pass), step.v(pass));
        if (n.isFinite) step.shift(pass, distance, n);
      }
      return (step.x(), step.y(), step.z());
    }

    _BlockPoint transform(_BlockPoint p, [int copy = 0]) {
      final target = destination(p, copy);
      return reserved.contains(target) ? p : target;
    }

    final count = ModifierMath.count(mode, amount);
    if (ModifierMath.cuts(mode)) {
      if (count == 0) return;
      final rest = _cells.keys.toSet();
      for (int step = 0; step < count; step++) {
        _samples += rest.length;
        if (_full) return;
        final edge = rest
            .where(
              (p) =>
                  (mode == WarpMode.HOLLOW || accepts(p)) &&
                  inRegion(p, ModifierMath.cutRegion(mode), rest.contains) &&
                  (mode != WarpMode.ERODE || read(p.$1, p.$3 + p.$2) >= .5),
            )
            .toList();
        if (edge.isEmpty) break;
        rest.removeAll(edge);
      }
      _cells.removeWhere((p, _) => accepts(p) && rest.contains(p) == (mode == WarpMode.HOLLOW));
      return;
    }
    // Iris encodes coordinates in 21-bit fields ordered by Z, then Y, then X.
    int order(_BlockPoint a, _BlockPoint b) {
      int compare(int a, int b) => (a & 0x1fffff).compareTo(b & 0x1fffff);
      if (a.$3 != b.$3) return compare(a.$3, b.$3);
      return a.$2 != b.$2 ? compare(a.$2, b.$2) : compare(a.$1, b.$1);
    }

    if (ModifierMath.copies(mode)) {
      _samples += _cells.length * count;
      if (_full) return;
      for (final at in _cells.keys.where(accepts).toList()..sort(order)) {
        if (_full) return;
        for (int i = 1; i <= count; i++) {
          final to = transform(at, i);
          _cells.putIfAbsent(to, () => _cells[at]!);
          _cleared.remove(to);
        }
      }
      return;
    }

    final old = Map.of(_cells);
    final incoming = <_BlockPoint, _BlockPoint>{};
    final blocked = Queue<_BlockPoint>();
    final compress = ModifierMath.compresses(mode);
    final removed = <_BlockPoint>{};
    for (final at in old.keys) {
      final to = transform(at);
      if (to == at) {
        blocked.add(at);
      } else if (incoming[to] case final other?) {
        final first = order(at, other) < 0;
        incoming[to] = first ? at : other;
        final loser = first ? other : at;
        if (compress) {
          removed.add(loser);
        } else {
          blocked.add(loser);
        }
      } else {
        incoming[to] = at;
      }
    }
    while (blocked.isNotEmpty) {
      if (incoming.remove(blocked.removeFirst()) case final from?) {
        if (compress) {
          removed.add(from);
        } else {
          blocked.add(from);
        }
      }
    }
    final moves = {for (final e in incoming.entries) e.value: e.key};
    _BlockPoint move(_BlockPoint p) => old.containsKey(p) ? moves[p] ?? p : transform(p);
    _cells.clear();
    old.forEach((_BlockPoint from, _Cell cell) {
      if (removed.contains(from)) return;

      final _BlockPoint to = move(from);
      final _Vector? middle = cell.middle;
      _cells[to] = middle == null
          ? cell
          : (
              part: cell.part,
              role: cell.role,
              block: cell.block,
              fixed: cell.fixed,
              along: cell.along,
              cut: cell.cut,
              middle: _Vector(middle.x + to.$1 - from.$1, middle.y + to.$2 - from.$2, middle.z + to.$3 - from.$3),
            );
    });
    for (final Set<_BlockPoint> points in [_anchors, _rooms, _cleared]) {
      final List<_BlockPoint> mapped = points.map(move).toList();
      points
        ..clear()
        ..addAll(mapped);
    }
    _cleared.removeAll(_cells.keys);
    for (int i = 0; i < _tips.length; i++) {
      final (at, heading, role) = _tips[i];
      _tips[i] = (move(at), heading, role);
    }
  }

  Json _aloneStyle(Object source) {
    if (source is String && pack.files.containsKey('$source.json')) {
      return pack.read('$source.json');
    }
    return const <String, dynamic>{};
  }
}
