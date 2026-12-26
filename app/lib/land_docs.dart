import 'atlas.dart' show Json;
import 'host.dart' show MapSubject;
import 'pack.dart';
import 'pack_noise.dart';
import 'water_config.dart' show objectOrEmpty;

/// The ground of a dimension with the files of its regions and biomes. Subjects are numbered: first the biomes of
/// [land], then its regions, then what else was asked for.
class LandDocs {
  final Pack pack;
  final Land land;
  final Json dimension;
  final List<String> _paths;
  final Map<int, Json> _docs = <int, Json>{};
  final Map<int, Json> _policies = <int, Json>{};
  late final Map<String, int> _ids = <String, int>{for (final (int id, String path) in _paths.indexed) path: id};
  LandDocs._(this.pack, this.land, this.dimension)
      : _paths = <String>[
          for (final String key in land.world.biomes) 'biomes/$key.json',
          for (final String key in land.world.regions) 'regions/$key.json',
        ];

  /// Throws a NoiseProblem for a world that Iris cannot draw.
  factory LandDocs.open(PackNoise noise, Pack pack, int seed, {String? region}) =>
      LandDocs._(pack, noise.land(pack, seed, region: region), pack.read(pack.dimension));

  /// The subject of the first region.
  int get regions => land.world.biomes.length;
  String path(int id) => _paths[id];
  Json doc(int id) => _docs[id] ??= land.read(pack, _paths[id]);

  /// The subject of the biome [key], or null when the pack has none.
  int? biome(String key) {
    final String path = 'biomes/$key.json';
    if (_ids[path] case final int known) return known;
    if (!pack.files.containsKey(path)) return null;
    _paths.add(path);
    return _ids[path] = _paths.length - 1;
  }

  Map<int, MapSubject> get subjects => <int, MapSubject>{
    for (final (int id, String path) in _paths.indexed) id: MapSubject(id, 0, path, ''),
  };

  /// The water settings of land from another dimension, where Iris makes no water.
  static const Json borrowed = <String, dynamic>{'streams': 'BLOCK'};

  /// The water settings of the subject [biome] in the subject [region].
  Json policy(int region, int biome) => _policies[region << 16 | biome] ??= doc(region).containsKey('land')
      ? borrowed
      : <String, dynamic>{
          ...objectOrEmpty(dimension['hydrologyPolicy']),
          ...objectOrEmpty(doc(region)['hydrologyPolicy']),
          ...objectOrEmpty(doc(biome)['hydrologyPolicy']),
        };
}
