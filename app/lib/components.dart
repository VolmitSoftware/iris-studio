import 'atlas.dart';
import 'caves.dart';
import 'creation.dart';
import 'iris_values.dart';
import 'pack.dart';

enum BiomeRole {
  land('Land', 'landBiomes'),
  sea('Sea', 'seaBiomes'),
  shore('Shore', 'shoreBiomes'),
  cave('Caves', 'caveBiomes');

  final String label, field;
  const BiomeRole(this.label, this.field);
}

/// A placement of the objects [keys] to start with.
Json newPlacement(List<String> keys) => <String, dynamic>{'place': <dynamic>[...keys], 'chance': .1, 'density': 1};

/// A guided insertion writes all dependencies in a single undoable revision.
extension Components on Pack {
  /// What gives the biomes of a region in the End their shape. A new biome beside them lies on the same islands.
  Json? _islandLand(Json region) {
    if (!files.containsKey(dimension) || read(dimension)['environment'] != Foundation.end.environment) return null;
    for (final Object? key in region['landBiomes'] is List<dynamic> ? region['landBiomes'] as List<dynamic> : const <dynamic>[]) {
      if (!files.containsKey('biomes/$key.json')) continue;
      final Json land = read('biomes/$key.json');
      if (land case {'terrain3D': final Json shape, 'generators': final List<dynamic> ground}) {
        return <String, dynamic>{'generators': ground, 'terrain3D': shape};
      }
    }
    return null;
  }

  Pack insertBiome(String region, String id, Foundation preset) {
    if (!identifier.hasMatch(id)) {
      throw const FormatException('Invalid biome key');
    }
    final path = 'biomes/$id.json', generator = 'generators/terrain/$id.json';
    if (files.containsKey(path) || files.containsKey(generator)) {
      throw StateError('Choose a key with no biome or terrain generator.');
    }
    final parent = read(region);
    final Json? islands = _islandLand(parent);
    // Land of the End has no ground of its own, so another world gets it as one more biome of rolling hills.
    final Foundation world = islands != null
        ? Foundation.end
        : preset == Foundation.end
        ? Foundation.overworld
        : preset;
    final Creation sample = Creation(world)
      ..name = preset.title
      ..key = 'sample';
    if (world != preset) sample.biomes[sample.key] = preset;
    final template = sample.build();
    final biome = template.read('biomes/${world == preset ? 'starter' : sample.key}.json');
    // A single biome assistant imports terrain and layers. Vegetation
    // and model placements are optional additions with their own files.
    biome.remove('proceduralObjects');
    if (biome['floatingChildBiomes'] is List) {
      for (final island
          in (biome['floatingChildBiomes'] as List).whereType<Json>()) {
        if (island['biome'] == 'starter') island['biome'] = id;
      }
    }
    final roots = parent.putIfAbsent('landBiomes', () => <dynamic>[]);
    if (roots is! List) {
      throw const FormatException('Region needs a land biome list');
    }
    if (!roots.contains(id)) roots.add(id);
    biome['name'] = id.replaceAll('_', ' ');
    if (islands != null) {
      biome.addAll(islands);
      return write(path, biome).write(region, parent);
    }
    final link = biome['generators'].first as Json;
    final source = template.read('generators/${link["generator"]}.json');
    // Iris groups identical generators by value. Keep each new biome's
    // generator distinct even when the same preset is used repeatedly.
    final used = <int>{};
    for (final file in files.keys.where(
      (file) => file.startsWith('generators/') && file.endsWith('.json'),
    )) {
      try {
        final value = read(file)['seed'];
        if (value is int) used.add(value);
      } on FormatException {
        // An unrelated invalid resource is reported by the pack inspector.
      }
    }
    var seed = source['seed'] as int;
    while (used.contains(seed)) {
      seed++;
    }
    source['seed'] = seed;
    link['generator'] = 'terrain/$id';
    return write(generator, source).write(path, biome).write(region, parent);
  }

  Pack attach(String parent, String asset, {BiomeRole role = BiomeRole.land}) {
    final owner = read(parent);
    final kind = asset.split('/').first;
    if (!files.containsKey(asset)) throw StateError('Missing $asset');
    final key = asset.substring(kind.length + 1, asset.lastIndexOf('.'));
    void add(String field, Object value) {
      final list = owner.putIfAbsent(field, () => <dynamic>[]);
      if (list is! List) throw FormatException('Expected a list for $field');
      if (!list.contains(value)) list.add(value);
    }

    switch (kind) {
      case 'regions':
        if (!parent.startsWith('dimensions/')) {
          throw const FormatException('Choose a dimension for this region.');
        }
        add('regions', key);
      case 'biomes':
        if (!parent.startsWith('regions/')) {
          throw const FormatException('Choose a region for this biome.');
        }
        add(role.field, key);
      case 'caves':
        return placeCave(
          asset,
          parent,
          mode: owner['caveMode'] ?? IrisDimension.caveMode,
        );
      case 'procedural':
      case 'objects':
        add('objects', newPlacement(<String>[kind == 'objects' ? key : 'procedural/$key']));
      case 'structures':
        add('structures', {
          'structures': [key],
          'anchor': 'SURFACE',
          'spacing': IrisStructurePlacement.spacing,
          'separation': IrisStructurePlacement.separation,
        });
      case 'spawners':
        add('entitySpawners', key);
      default:
        throw FormatException('No placement for $kind');
    }
    return write(parent, owner);
  }

  Pack insertTree(String biome, String id, {required bool pine}) {
    final path = 'procedural/trees/$id.json';
    if (!identifier.hasMatch(id) || files.containsKey(path)) {
      throw StateError('Choose an unused tree key.');
    }
    final draft = Creation(Foundation.overworld);
    if (pine) {
      draft.trunk = 'spruce_log';
      draft.foliage = 'spruce_leaves';
      draft.treeHeight = 14;
      draft.branches = 9;
    }
    return write(path, draft.tree()).attach(biome, path);
  }
}
