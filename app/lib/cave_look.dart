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

/// How a resource is shown in rock. Without a place it gets a stage.
class CaveLook {
  static const String _sample = 'studio-decorator';
  final Pack pack;
  final CavePosition? at;
  final Json doc;
  final CaveHome? home;
  const CaveLook._(this.pack, this.at, this.doc, this.home);

  /// Null for a resource that shows nothing underground.
  static CaveLook? of(Pack pack, String path, {CaveHome? home}) {
    switch (Schemas.forPath(path)) {
      case 'caves' || 'snippet/cave-profile' || 'snippet/cave-field-module':
        final Json doc = pack.read(path);
        final Json? profile = path.startsWith('snippet/cave-profile/') ? doc : resolveMaterial(pack, doc['noise']);
        final Json design = <String, dynamic>{...doc, 'noise': ?profile};
        final int y = caveMiddle(design, WorldHeight.read(pack.read(pack.dimension), pack));
        return CaveLook._(pack, CavePosition(path, y: y), design, home);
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
    final CavePosition? at = this.at;
    final CaveVolume? cave = at == null ? null : await steps(sketches.cave(pack, seed, at, doc));
    return steps(sketches.dress(pack, seed, cave, home: home));
  });
}
