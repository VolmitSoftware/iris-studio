import 'atlas.dart' show Json;
import 'cave_scene.dart';
import 'caves.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';
import 'sketches.dart';
import 'water.dart' show WaterPolicy;

/// The biomes that use [cave].
Iterable<String> biomesUsing(ResourceIndex index, String cave) => <String>{
      for (final Link link in index.usedBy[cave] ?? const <Link>[])
        if (link.from.startsWith('biomes/')) loadKey(link.from),
    };

/// The [biome] in the region it would most likely be in.
CaveHome homeOf(ResourceIndex index, String biome) {
  final String region = WaterPolicy(index, 'biomes/$biome.json', const <String, String>{})
      .path
      .firstWhere((String file) => file.startsWith('regions/'), orElse: () => '');
  return (biome: biome, region: region.isEmpty ? '' : loadKey(region));
}

/// The cave that [path] shows: a cave as it is, a profile or one of its fields in a cave of its own.
Json designOf(Pack pack, String path) {
  final Json doc = pack.read(path);
  return switch (Schemas.forPath(path)) {
    'snippet/cave-profile' => <String, dynamic>{'noise': doc},
    // Without other noise and the usual threshold only the field decides.
    'snippet/cave-field-module' => <String, dynamic>{
      'noise': <String, dynamic>{
        'enabled': true,
        'verticalRange': doc['verticalRange'] ?? IrisCaveFieldModule.verticalRange,
        'baseWeight': 0,
        'detailWeight': 0,
        'densityThreshold': <String, dynamic>{'min': 0, 'max': 0},
        'modules': <Json>[doc],
      },
    },
    _ => <String, dynamic>{...doc, 'noise': ?resolveMaterial(pack, doc['noise'])},
  };
}

/// Whether the cave [doc] has no room, no tunnel and no noise yet. Iris refuses to sample such a cave.
bool isEmptyCave(Json doc) => doc['cavern'] == null && doc['tunnel'] == null && doc['noise'] == null;

/// How a resource is shown in rock. Without a cave it gets a stage.
class CaveLook {
  static const String _sample = 'studio-decorator';
  final Pack pack;

  /// The file of the cave.
  final String? cave;
  final Json doc;
  final CaveHome? home;
  const CaveLook._(this.pack, this.cave, this.doc, this.home);

  /// Null for a resource that shows nothing underground.
  static CaveLook? of(Pack pack, String path, {CaveHome? home}) {
    switch (Schemas.forPath(path)) {
      case 'caves' || 'snippet/cave-profile' || 'snippet/cave-field-module':
        return CaveLook._(pack, path, designOf(pack, path), home);
      case 'snippet/decorator':
        final Json doc = pack.read(path);
        final Object part = doc['partOf'] ?? IrisDecorator.partOf;
        if (part != 'CEILING' && part != 'WALL') return null;
        final Json biome = <String, dynamic>{
          'layers': <dynamic>[],
          'decorators': <dynamic>[doc],
          'hydrologyPolicy': <String, dynamic>{
            'cavePools': <String, dynamic>{'density': 0},
            'crevasses': <String, dynamic>{'chance': 0},
          },
        };
        return CaveLook._(pack.write('biomes/$_sample.json', biome), null, doc, (biome: _sample, region: ''));
      default:
        return null;
    }
  }

  /// The room around the cave, drawn on the thread for sketches.
  SketchJob<CaveScene> job(Sketches sketches, int seed) => SketchSteps.job((SketchSteps steps) async {
    final CaveVolume? shape = cave == null ? null : await steps(sketches.cave(pack, seed, CavePosition.open(cave), doc));
    return steps(sketches.dress(pack, seed, shape, home: home));
  });
}
