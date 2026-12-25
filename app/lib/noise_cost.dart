import 'live_noise.dart';
import 'noise_atlas.dart' show WallPicture;
import 'pack.dart';
import 'resources.dart';

typedef BiomeCost = ({String biome, int shapes, double? cost});

/// The costs that were measured, for as long as their files stay the same.
class NoiseCosts {
  final Map<String, ({NoiseInputs? from, double? cost})> _kept = <String, ({NoiseInputs? from, double? cost})>{};

  bool get isEmpty => _kept.isEmpty;

  /// A style needs no [index].
  void keep(String source, ResourceIndex? index, double? cost) =>
      _kept[source] = (from: index == null ? null : NoiseInputs(index, source), cost: cost);

  bool has(String source, Pack pack) => switch (_kept[source]) {
    null => false,
    (from: final NoiseInputs from?, cost: _) => from.matches(pack, source),
    _ => true,
  };

  double? of(String source, Pack pack) => has(source, pack) ? _kept[source]!.cost : null;

  /// The [pictures] by their cost. Those without one come last, in the order they had.
  List<WallPicture> highestFirst(List<WallPicture> pictures, Pack pack) {
    final List<(WallPicture, double)> known = <(WallPicture, double)>[], rest = <(WallPicture, double)>[];
    for (final WallPicture picture in pictures) {
      final double? cost = of(picture.key, pack);
      (cost == null ? rest : known).add((picture, cost ?? 0));
    }
    known.sort(((WallPicture, double) a, (WallPicture, double) b) => b.$2.compareTo(a.$2));
    return <WallPicture>[for (final (WallPicture picture, double _) in known.followedBy(rest)) picture];
  }

  /// The biomes that have terrain shapes, by what these cost together. One with an unknown cost comes last.
  List<BiomeCost> ofBiomes(ResourceIndex index) {
    final List<BiomeCost> biomes = <BiomeCost>[];
    for (final String biome in index.byType['biomes'] ?? const <String>[]) {
      final List<double?> costs = <double?>[
        for (final Link link in index.uses[biome] ?? const <Link>[])
          if (link.trail.first == 'generators' && link.to.startsWith('generators/')) of(link.to, index.pack),
      ];
      if (costs.isEmpty) continue;
      final double sum = costs.fold(0, (double sum, double? cost) => sum + (cost ?? 0));
      biomes.add((biome: biome, shapes: costs.length, cost: costs.contains(null) ? null : sum));
    }
    return biomes..sort((BiomeCost a, BiomeCost b) => (b.cost ?? -1).compareTo(a.cost ?? -1));
  }
}

/// Two digits, because the next one changes from one measurement to another.
String costText(double cost) {
  if (cost < 9.95) {
    final String text = cost.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}×';
  }
  int unit = 1;
  while (cost / unit >= 99.5) {
    unit *= 10;
  }
  return '${(cost / unit).round() * unit}×';
}
