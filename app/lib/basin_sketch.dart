part of 'recipes.dart';

/// The deepest pit with steps all around instead of a railing.
const int _shallow = 3;

/// The pool or pit in the middle of a room.
class _Basin {
  final String? fluid;

  /// How many blocks each column is under the floor.
  final Map<(int, int), int> depths;
  final Set<(int, int)> deck, rails;
  final (int, int)? ladder;

  /// Whether its shore is natural.
  final bool grown;
  const _Basin._(this.fluid, this.depths, this.deck, this.rails, this.ladder, {required this.grown});

  bool get isHot => fluid?.contains('lava') ?? false;

  /// Whether nothing stands there for a fluid, a bridge or a railing.
  bool isShut(int x, int z) =>
      fluid != null && depths.containsKey((x, z)) || deck.contains((x, z)) || rails.contains((x, z)) || ladder == (x, z);

  /// Whether the floor ends there.
  bool isRim(int x, int z) => !depths.containsKey((x, z)) && _around.any(((int, int) to) => depths.containsKey((x + to.$1, z + to.$2)));

  static const List<(int, int)> _around = <(int, int)>[(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)];

  /// How many steps each column is from the nearest one that is not among them.
  static Map<(int, int), int> _rings(Set<(int, int)> columns) {
    final Map<(int, int), int> rings = <(int, int), int>{};
    Set<(int, int)> left = columns;
    for (int ring = 1; left.isNotEmpty; ring++) {
      final Set<(int, int)> inner = <(int, int)>{
        for (final (int x, int z) in left)
          if (_around.every(((int, int) to) => left.contains((x + to.$1, z + to.$2)))) (x, z),
      };
      for (final (int, int) at in left.difference(inner)) {
        rings[at] = ring;
      }
      left = inner;
    }
    return rings;
  }

  /// [level] is the floor it can take, [core] the middle of a ring and [least] what stays level along the walls. Null where the room is too small.
  static _Basin? of(Json design, Set<(int, int)> level, Set<(int, int)> core, {required int least, required bool grown, required int seed, required math.Random random}) {
    final String? fluid = switch (design['fluid']) {
      final String block when block.isNotEmpty => block,
      _ => null,
    };
    int deep = recipeValue(design['depth'], 0, fallback: IrisDungeonBasin.depth, random: random)
        .round()
        .clamp(IrisDungeonBasin.depthRange.min, IrisDungeonBasin.depthRange.max)
        .toInt();
    final bool stepped = fluid == null && deep <= _shallow, railed = !stepped && (fluid?.contains('lava') ?? true);
    final int edge = math.max(least, design['edge'] as int? ?? IrisDungeonBasin.edge) + (railed ? 1 : 0);
    final Map<(int, int), int> away = _rings(level);
    final Map<(int, int), int> rings = _rings(core.isNotEmpty
        ? core
        : <(int, int)>{
            for (final MapEntry<(int, int), int>(key: (int x, int z), value: int steps) in away.entries)
              if (steps > edge && (!grown || steps > edge + 3 || _patches(x, 0, z, 3, seed) > .36)) (x, z),
          });
    final int widest = rings.values.fold(0, math.max);
    if (stepped) deep = math.min(deep, widest - 1);
    if (widest < 2 || deep < 1) return null;
    final Map<(int, int), int> depths = <(int, int), int>{
      for (final MapEntry<(int, int), int>(key: (int x, int z), value: int ring) in rings.entries)
        (x, z): stepped
            ? math.min(ring, deep)
            : grown && fluid != null
            ? (ring * .8 + 2 * _patches(x, 1, z, 3, seed) - 1).round().clamp(1, deep)
            : deep,
    };
    if (stepped) return _Basin._(fluid, depths, const <(int, int)>{}, const <(int, int)>{}, null, grown: grown);

    final int middle = depths.keys.map(((int, int) at) => at.$1).reduce(math.min) + depths.keys.map(((int, int) at) => at.$1).reduce(math.max);
    final int half = railed ? 2 : 1;
    Set<(int, int)> deck = <(int, int)>{
      if (flagOr(design['bridge'], IrisDungeonBasin.bridge))
        for (final (int x, int z) in depths.keys)
          if ((x - middle ~/ 2).abs() <= half) (x, z),
    };
    if (2 * deck.length > depths.length) deck = const <(int, int)>{};
    final double share = (design['islands'] as num? ?? IrisDungeonBasin.islands).clamp(0, 1).toDouble();
    if (share > 0) {
      final List<(int, int)> spots = <(int, int)>[
        for (final (int x, int z) in depths.keys)
          if (rings[(x, z)]! > 1 && (deck.isEmpty || (x - middle ~/ 2).abs() > half + 1)) (x, z),
      ]..sort(((int, int) a, (int, int) b) => _patches(b.$1, 0, b.$2, 3, seed + 1).compareTo(_patches(a.$1, 0, a.$2, 3, seed + 1)));
      spots.take((share * .55 * spots.length).round()).forEach(depths.remove);
    }
    final (int, int)? ladder = fluid != null
        ? null
        : depths.keys.where(((int, int) at) => !depths.containsKey((at.$1, at.$2 - 1)) && level.contains((at.$1, at.$2 - 1)) && !deck.contains(at)).firstOrNull;
    final _Basin open = _Basin._(fluid, depths, deck, const <(int, int)>{}, ladder, grown: grown);
    return _Basin._(fluid, depths, deck, <(int, int)>{
      if (railed) ...<(int, int)>{
        for (final (int x, int z) in level)
          if (open.isRim(x, z) && !deck.contains((x, z - 1)) && !deck.contains((x, z + 1)) && ladder != (x, z + 1)) (x, z),
        for (final (int x, int z) in deck)
          if ((x - middle ~/ 2).abs() == half) (x, z),
      },
    }, ladder, grown: grown);
  }
}
