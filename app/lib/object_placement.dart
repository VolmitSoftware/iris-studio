import 'atlas.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'resources.dart';
import 'terrain_source.dart';

/// The inspector and the generation trial consume the very same placement.
/// Focusing the terrain is private to the preview, never to the exported pack.
class ObjectPlacement {
  final Pack draft;
  final String owner;
  final int index;
  late final Pack preview = terrainSource(draft, owner);

  ObjectPlacement._(this.draft, this.owner, this.index);

  factory ObjectPlacement(
    Pack source,
    String owner,
    String key, {
    required double chance,
    required int density,
    required String mode,
    int shift = 0,
    int separation = 0,
    bool underwater = false,
    bool onwater = false,
    bool waterloggable = false,
  }) {
    if (!source.files.containsKey(owner) ||
        !const {'biomes', 'regions'}.contains(owner.split('/').first)) {
      throw const FormatException('Choose a biome or region.');
    }
    final object = targetPath('objects', key);
    if (object == null || !source.files.containsKey(object)) {
      throw FormatException('Missing object $key.');
    }
    if (key.contains('#')) {
      final variant = int.tryParse(key.substring(key.indexOf('#') + 1));
      final variants = object.startsWith('procedural/')
          ? source.read(object)['variants'] ?? ProceduralObject.variants
          : 0;
      if (variants is! int ||
          variant == null ||
          variant < 0 ||
          variant >= variants ||
          variant >= ProceduralObject.variantsRange.max) {
        throw FormatException('Unknown variant $key.');
      }
    }
    if (!chance.isFinite ||
        chance < IrisObjectPlacement.chanceRange.min ||
        chance > IrisObjectPlacement.chanceRange.max) {
      throw FormatException(
        'Chance must be between ${IrisObjectPlacement.chanceRange.min} and ${IrisObjectPlacement.chanceRange.max}.',
      );
    }
    if (density < IrisObjectPlacement.densityRange.min ||
        density > 2147483647) {
      throw const FormatException('Density must be a positive whole number.');
    }
    if (separation < IrisObjectPlacement.separationRange.min ||
        separation > IrisObjectPlacement.separationRange.max) {
      throw FormatException(
        'Spacing must be between ${IrisObjectPlacement.separationRange.min} and ${IrisObjectPlacement.separationRange.max} blocks.',
      );
    }
    if (shift < IrisObjectTranslate.yRange.min ||
        shift > IrisObjectTranslate.yRange.max) {
      throw FormatException(
        'Y offset must be between −${-IrisObjectTranslate.yRange.min} and ${IrisObjectTranslate.yRange.max} blocks.',
      );
    }
    if (underwater && onwater) {
      throw const FormatException('Choose either the surface or the bed.');
    }
    final root = source.read(owner);
    final list = root.putIfAbsent('objects', () => <dynamic>[]);
    if (list is! List) {
      throw const FormatException(
        'Open the target’s objects setting to edit its placement format.',
      );
    }
    final Json row = {
      'place': [key],
      'chance': chance,
      if (separation == 0) 'density': density else 'separation': separation,
      'mode': mode,
      if (mode == 'CEILING_HANG') ...{
        'carvingSupport': 'CARVING_ONLY',
        'caveAnchorMode': 'CEILING',
      },
      if (shift != 0) 'translate': {'y': shift},
      if (underwater) 'underwater': true,
      if (onwater) 'onwater': true,
      if (waterloggable) 'waterloggable': true,
    };
    list.add(row);
    return ObjectPlacement._(source.write(owner, root), owner, list.length - 1);
  }
}
