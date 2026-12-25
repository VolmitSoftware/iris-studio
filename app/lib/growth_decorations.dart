part of 'recipes.dart';

/// The sides of a block, each next to the one across.
enum _Side {
  up(0, 1, 0),
  down(0, -1, 0),
  east(1, 0, 0),
  west(-1, 0, 0),
  south(0, 0, 1),
  north(0, 0, -1);

  final int x, y, z;
  const _Side(this.x, this.y, this.z);
  static const List<_Side> around = <_Side>[east, west, south, north];
  _Side get across => values[index ^ 1];
  _BlockPoint of(_BlockPoint at) => (at.$1 + x, at.$2 + y, at.$3 + z);
}

final Set<String> _whole = wholeBlocks.toSet(),
    _fastened = fastenedBlocks.toSet(),
    _clinging = clingingBlocks.toSet(),
    _standing = standingBlocks.toSet(),
    _posts = postBlocks.toSet(),
    _axial = axisBlocks.toSet();
final Map<String, PartlyWhole> _partly = <String, PartlyWhole>{
  for (final PartlyWhole kind in partlyWhole)
    for (final String block in kind.blocks) block: kind,
};
final Map<String, Set<String>> _resting = <String, Set<String>>{
  for (final RestingBlocks kind in restingBlocks)
    for (final String block in kind.blocks) block: kind.states,
};

/// A block by its name and the states that turn it toward what it rests on.
class _Hung {
  final String key, name;
  final Map<String, String> states;
  final Set<String> takes;
  _Hung._(this.key, this.name) : states = inlineStates(key), takes = _resting[name] ?? const <String>{};
  factory _Hung(String key) {
    final String name = key.split('[').first;
    return _Hung._(key, name.contains(':') ? name : 'minecraft:$name');
  }

  _Hung _with(String state, String value) => _Hung(blockWithState(<String, dynamic>{
    'block': key,
    'data': <String, String>{state: value},
  }));

  bool _isOpen(_Side side) => takes.contains(side.name) && states[side.name] != 'true';
  bool get isFastened => takes.any((String state) => state.startsWith('facing='));

  /// Whether it grows flat on the blocks beside it, as vines and lichen do.
  bool get climbs => _isOpen(_Side.up) && _isOpen(_Side.north);

  /// Vines have no down side. The vine above carries them on.
  bool get isCarriedFromAbove => !takes.contains(_Side.down.name);

  bool get _isLeaves => name.endsWith('_leaves');
  bool _isWhole(_Side side) => _whole.contains(name) || (_partly[name]?.of(states).contains(side.name) ?? false);

  /// Whether a strand beside it can go on.
  bool carries(_Side side) => _isLeaves || _isWhole(side);

  /// Whether [block] stays on this [side] of it.
  bool holds(_Hung block, _Side side) =>
      !_fastened.contains(block.name) ||
      _isWhole(side) ||
      (_isLeaves
          ? _clinging.contains(block.name)
          : side.y != 0 && _standing.contains(block.name) && _posts.contains(name) && (states['axis'] ?? 'y') == 'y');

  _Hung on(_Side support) {
    if (_isOpen(support)) return _with(support.name, 'true');
    if (support == _Side.up && takes.contains('hanging')) return _with('hanging', 'true');
    return takes.contains('facing=${support.across.name}') ? _with('facing', support.across.name) : this;
  }

  /// This block when [next] hangs under it. Only the end of a strand is its tip.
  _Hung above(_Hung next) {
    if (name != next.name) return this;
    if (name.endsWith('_vines')) {
      final _Hung stem = _Hung('${name}_plant');
      return states['berries'] == null ? stem : stem._with('berries', states['berries']!);
    }
    return takes.contains('tip') ? _with('tip', 'false') : this;
  }
}

/// Iris packs a position into one number of 21 bits an axis, and goes by that.
int _inOrder(_BlockPoint a, _BlockPoint b) {
  int packed(int n) => n & 0x1FFFFF;
  return a.$3 != b.$3
      ? packed(a.$3) - packed(b.$3)
      : a.$2 != b.$2
      ? packed(a.$2) - packed(b.$2)
      : packed(a.$1) - packed(b.$1);
}

extension _GrownDecorations on Growth {
  /// The open blocks a decoration may go in and the side each rests on, in the order of Iris.
  List<(_BlockPoint, _Side)> _spots(Json decoration, String at) {
    final Object? on = decoration['on'];
    bool wanted(String role) => on is! List || on.isEmpty || on.contains(role);
    final List<_BlockPoint> bases = <_BlockPoint>[
      for (final _BlockPoint at in _blocks.keys)
        if (_cells[at] case final _Cell cell when wanted(cell.role)) at,
    ]..sort(_inOrder);
    final Map<_BlockPoint, _Side> spots = <_BlockPoint, _Side>{};
    void add(_BlockPoint base, _Side side) {
      final _BlockPoint spot = side.of(base);
      if (!_blocks.containsKey(spot)) spots.putIfAbsent(spot, () => side.across);
    }

    void beside(List<_Side> sides) {
      for (final _BlockPoint base in bases) {
        for (final _Side side in sides) {
          add(base, side);
        }
      }
    }

    void ends(_Side side) {
      final Map<(int, int), int> columns = <(int, int), int>{};
      for (final (int x, int y, int z) in bases) {
        final int? end = columns[(x, z)];
        if (end == null || (y - end) * side.y > 0) columns[(x, z)] = y;
      }
      columns.forEach(((int, int) column, int y) => add((column.$1, y, column.$2), side));
    }

    switch (at) {
      case 'ABOVE':
        beside(const <_Side>[_Side.up]);
      case 'BELOW':
        beside(const <_Side>[_Side.down]);
      case 'SIDE':
        beside(_Side.around);
      case 'TOP':
        ends(_Side.up);
      case 'BOTTOM':
        ends(_Side.down);
      case 'TIPS':
        for (final (_BlockPoint tip, _Vector heading, String role) in _tips) {
          final (int x, int y, int z) = heading.key;
          final _BlockPoint spot = (tip.$1 + x, tip.$2 + y, tip.$3 + z);
          if (!wanted(role) || _blocks.containsKey(spot)) continue;
          final _Side out = y != 0
              ? (y > 0 ? _Side.up : _Side.down)
              : x.abs() >= z.abs()
              ? (x > 0 ? _Side.east : _Side.west)
              : (z > 0 ? _Side.south : _Side.north);
          spots.putIfAbsent(spot, () => out.across);
        }
      case 'GROUND':
        final double radius = _v(decoration['radius'], ProceduralDecoration.radius)
            .clamp(0, PackLimits.MAX_PROCEDURAL_GROUND_RADIUS)
            .toDouble();
        final int reach = radius.ceil();
        final Set<(int, int)> feet = <(int, int)>{
          for (final (int x, int y, int z) in _blocks.keys)
            if (y == _ground) (x, z),
        };
        if (feet.isEmpty) feet.add((0, 0));
        for (final (int x, int z) in feet) {
          for (int dx = -reach; dx <= reach; dx++) {
            for (int dz = -reach; dz <= reach; dz++) {
              final _BlockPoint spot = (x + dx, _ground, z + dz);
              if (dx * dx + dz * dz <= radius * radius &&
                  !_blocks.containsKey(spot) &&
                  !_blocks.containsKey(_Side.up.of(spot))) {
                spots[spot] = _Side.down;
              }
            }
          }
        }
    }
    return <(_BlockPoint, _Side)>[for (final MapEntry<_BlockPoint, _Side> spot in spots.entries) (spot.key, spot.value)];
  }

  _Hung? _beside(_BlockPoint at, _Side side) => switch (_blocks[side.of(at)]) {
    final ({String block, String role, String part}) beside => _Hung(beside.block),
    null => null,
  };

  bool _carries(_BlockPoint at, _Side side) => _beside(at, side)?.carries(side.across) ?? false;

  /// The side a climbing strand holds on by here. [above] is the one a block up.
  _Side? _holdOf(_Hung block, _Side? above, _BlockPoint at) =>
      above != null && (block.isCarriedFromAbove || _carries(at, above))
      ? above
      : _Side.around.where((_Side side) => _carries(at, side)).firstOrNull;

  /// Grows [items] where they may go, on a worn object in the share that its [decay] gives.
  void _decorate(Object? items, String key, {double? decay}) {
    if (items is! List) return;
    for (final (int index, Object? decoration) in items.indexed) {
      if (decoration is! Json || !_holds(decoration['when'])) continue;
      final Json material = _themed[decoration['takes']] ?? decoration;
      final String at = '${decoration['at'] ?? ProceduralDecoration.at}';
      final List<(_BlockPoint, _Side)> spots = _spots(decoration, at);
      final bool outdoors = decay == null && (at == 'GROUND' || at == 'SIDE');
      final int most = decoration['max'] as int? ?? ProceduralDecoration.max;
      if (most > 0) spots.shuffle(_random);
      int placed = 0;
      for (final (_BlockPoint spot, _Side support) in spots) {
        if (_full || most > 0 && placed == most) break;
        if (spot.$2 < _ground ||
            outdoors && _rooms.contains(spot) ||
            decay != null && !(_beside(spot, support)?._isWhole(support.across) ?? true) ||
            !_passes(
              decoration['pattern'],
              (decay ?? 1) * _v(decoration['chance'], ProceduralDecoration.chance),
              _v(decoration['scale'], ProceduralDecoration.scale),
              spot,
              _grain + index,
            )) {
          continue;
        }
        if (_hang(decoration, material, at, spot, support, '$key.$index')) placed++;
      }
    }
  }

  /// Places a decoration with the strand under it. Whether the spot got any block.
  bool _hang(Json decoration, Json material, String at, _BlockPoint spot, _Side support, String key) {
    final bool beside = at == 'SIDE';
    final int length = beside || at == 'BELOW' || at == 'BOTTOM'
        ? math.max(1, _v(decoration['length'], ProceduralDecoration.length).round())
        : 1;
    _Side? side;
    for (int step = 0; step < length; step++) {
      final _BlockPoint here = (spot.$1, spot.$2 - step, spot.$3);
      if (here.$2 < _ground || _blocks.containsKey(here)) return step > 0;
      final _Hung block = _Hung(_material(material, ProceduralDecoration.block));
      if (isAir(block.name)) return step > 0;
      // A ladder needs the wall at every height. The rest hangs from the block above.
      final bool fastened = beside && step > 0 && block.isFastened;
      if (fastened && !_carries(here, support)) return true;
      final _Side face = step == 0 || fastened ? support : _Side.up;
      final _Hung? rest = _beside(here, face);
      if (at != 'GROUND' && rest == null) return step > 0;
      if ((step == 0 || fastened) && !(rest?.holds(block, face.across) ?? true)) return step > 0;
      final bool climbs = length > 1 && block.climbs;
      side = !climbs
          ? null
          : beside && step == 0
          ? face
          : _holdOf(block, side, here);
      if (climbs && step > 0 && side == null) return true;
      final _BlockPoint above = _Side.up.of(here);
      if (step > 0) _put(above, _Hung(_blocks[above]!.block).above(block), key);
      final _Hung hung = climbs && step > 0 ? block : block.on(face);
      _put(here, side == null ? hung : hung.on(side), key);
    }
    return true;
  }

  void _put(_BlockPoint at, _Hung block, String key) => _blocks[at] = (block: block.key, role: '', part: key);
}
