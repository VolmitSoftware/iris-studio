import 'atlas.dart';
import 'expression.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'water_config.dart';

/// The noise of a generator, the lowest height it gives and the range above it.
typedef HeightField = (Sample, num, num);

/// The generators of the biomes in a pack, each read once.
class HeightFields {
  final Pack pack;
  final NoiseSketch _sketch;
  final Map<String, Sample> _samplers = <String, Sample>{};
  HeightFields(this.pack, NoiseAtlas noise, int seed) : _sketch = NoiseSketch(pack, noise, seed);

  List<HeightField> of(Json biome) {
    final List<HeightField> fields = <HeightField>[];
    for (final Object? raw in layersFor(biome, 'generators')) {
      final Json? link = resolveMaterial(pack, raw);
      if (link == null) continue;
      final String file = 'generators/${link["generator"]}.json';
      if (!pack.files.containsKey(file)) continue;
      try {
        final Sample sample = _samplers.putIfAbsent(file, () => _sketch.sampler(file));
        final num low = numberOr(link['min'], IrisBiomeGeneratorLink.min);
        fields.add((sample, low, numberOr(link['max'], IrisBiomeGeneratorLink.max) - low));
      } on FormatException {
        // Engine-only styles retain the biome's range estimate.
      }
    }
    return fields;
  }

  static double at(List<HeightField> fields, double x, double z) {
    double height = 0;
    for (final (Sample sample, num low, num range) in fields) {
      height += low + range * sample(x, z);
    }
    return height;
  }
}
