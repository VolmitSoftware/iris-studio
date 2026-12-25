import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/navigation.dart' show trailLabel;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

typedef Doc = Map<String, dynamic>;

/// What Iris refuses is an error, and what it only reads differently is a warning. The checks know the
/// difference by the names of its classes. A row here fails when Iris renames one.
void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack start = (Creation(Foundation.blank)
        ..key = 'coast'
        ..name = 'Coast')
      .build();

  /// [value] at the end of the steps of [trail], of which a number is an entry of a list.
  Object? nest(List<Object> trail, Object? value) => trail.isEmpty
      ? value
      : trail.first is int
      ? <Object?>[nest(trail.sublist(1), value)]
      : <String, dynamic>{trail.first as String: nest(trail.sublist(1), value)};
  List<Object> steps(String trail) => <Object>[
    for (final String step in trail.split('.')) step == '0' ? 0 : step,
  ];

  Pack write(String file, String trail, Object? value, [Pack? pack]) {
    final Pack from = pack ?? start;
    return from.write(file, <String, dynamic>{
      if (from.files.containsKey(file)) ...from.read(file),
      ...nest(steps(trail), value)! as Doc,
    });
  }

  void expectIssue(Pack pack, String file, String trail, String text, {required bool refused}) {
    final ResourceIndex index = inspector.index(pack);
    final String issue = '$file  /  ${trailLabel(steps(trail))}   $text';
    expect(index.exportErrors.contains(issue), refused, reason: '$issue\n${index.exportErrors}');
    expect(index.warnings.contains(issue), !refused, reason: '$issue\n${index.warnings}');
    expect(index.placeOf(issue)?.trail, steps(trail));
  }

  const String dimension = 'dimensions/coast.json', biome = 'biomes/starter.json', region = 'regions/starter.json';
  const String cave = 'caves/tube.json', recipe = 'procedural/hut.json', structure = 'structures/camp.json';
  const String map = 'image-maps/coast.json', chest = 'loot/chest.json';

  for (final (String file, String trail) in const <(String, String)>[
    (cave, 'author'),
    (cave, 'tunnel.author'),
    (biome, 'terrain3D.author'),
    (biome, 'terrain3D.densityStyle.author'),
    (biome, 'children.0.author'),
    (dimension, 'regions.0.author'),
  ]) {
    test('Iris refuses an unknown key at $trail of $file', () {
      expectIssue(write(file, trail, true), file, trail, 'Unknown key “author”, which Iris refuses', refused: true);
    });
  }

  for (final (String file, String trail, num value, String text) in const <(String, String, num, String)>[
    (cave, 'fluidMinDepthBelowSurface', -1, '-1 is below the minimum of 0'),
    (cave, 'cavern.pillars.forms.0.minHeight', 1, '1 is below the minimum of 2'),
    (biome, 'terrain3D.amplitude', 1000, '1000 is above the maximum of 128'),
    (biome, 'children.0.weight', 0, '0 is below the minimum of 1'),
    (dimension, 'regions.0.weight', 0, '0 is below the minimum of 1'),
    (chest, 'maxTries', 0, '0 is below the minimum of 1'),
    (chest, 'loot.0.enchantments.0.minLevel', 0, '0 is below the minimum of 1'),
    (recipe, 'variants', 0, '0 is below the minimum of 1'),
    (recipe, 'parts.0.building.rooms.0.weight', 0, '0 is below the minimum of 1'),
    (recipe, 'decorations.0.max', -1, '-1 is below the minimum of 0'),
    (structure, 'maxSizeChunks', 0, '0 is below the minimum of 1'),
    (structure, 'layout.apart', -1, '-1 is below the minimum of 0'),
    (biome, 'structures.0.spacing', 0, '0 is below the minimum of 1'),
    (biome, 'structures.0.terrain.flattenRange', -1, '-1 is below the minimum of 0'),
    (biome, 'decorators.0.headroom.min', 0, '0 is below the minimum of 1'),
    (biome, 'decorators.0.wallBand.floorGap', -1, '-1 is below the minimum of 0'),
    (region, 'loot.multiplier', -1, '-1 is below the minimum of 0'),
    (dimension, 'structures.0.nativeStructures.0.weight', 0, '0 is below the minimum of 1'),
    (dimension, 'allObjectScaleFactor', 51, '51 is above the maximum of 50'),
    (dimension, 'objectSurfaceSupportBuffer', 17, '17 is above the maximum of 16'),
    (dimension, 'terrainSamplingStep', 3, 'must be one of 1, 2, 4, 8'),
    (dimension, 'biomeBoundsSamplingStep', 5, 'must be one of 4, 8, 16, 32'),
    (dimension, 'caveDensitySamplingStep', 3, 'must be one of 1, 2, 4, 8'),
    (dimension, 'hydrology.tiers.0.delta.channels', 1, 'must be one of 0, 2, 3, 4'),
    (biome, 'objects.0.separation', 129, '129 is above the maximum of 128'),
    (biome, 'objects.0.surfaceSupportDepth', 0, '0 is below the minimum of 1'),
    (chest, 'loot.0.rarity', 0, '0 is below the minimum of 1'),
    (chest, 'loot.0.minAmount', 0, '0 is below the minimum of 1'),
    (chest, 'loot.0.maxAmount', 65, '65 is above the maximum of 64'),
  ]) {
    test('Iris refuses the number at $trail of $file', () {
      expectIssue(write(file, trail, value), file, trail, text, refused: true);
    });
  }
  for (final (String file, String trail, num value, String text) in const <(String, String, num, String)>[
    (biome, 'rarity', 0, '0 is below the minimum of 1'),
    (biome, 'objects.0.snow', 2, '2 is above the maximum of 1'),
    ('snippet/object-placer/oaks.json', 'separation', 129, '129 is above the maximum of 128'),
    (chest, 'loot.0.maxDurability', 2, '2 is above the maximum of 1'),
    (dimension, 'landChance', 2, '2 is above the maximum of 1'),
    (recipe, 'parts.0.turn', 45, 'must be one of 0, 90, 180, 270'),
  ]) {
    test('Iris corrects the number at $trail of $file', () {
      expectIssue(write(file, trail, value), file, trail, text, refused: false);
    });
  }

  test('a range the wrong way round is an error in loot, and Iris turns the amount of a spawner', () {
    for (final (String file, Doc settings, String trail, String text, bool refused) in const <(String, Doc, String, String, bool)>[
      (chest, <String, dynamic>{'minPicked': 9, 'maxPicked': 3}, 'minPicked', 'Min picked exceeds max picked', true),
      (chest, <String, dynamic>{'loot': <Object>[<String, dynamic>{'minAmount': 4, 'maxAmount': 3}]}, 'loot.0.minAmount', 'Min amount exceeds max amount', true),
      ('spawners/cows.json', <String, dynamic>{'spawns': <Object>[<String, dynamic>{'minSpawns': 4, 'maxSpawns': 3}]}, 'spawns.0.minSpawns', 'Min spawns exceeds max spawns', false),
      ('spawners/cows.json', <String, dynamic>{'allowedLightLevels': <String, dynamic>{'min': 9, 'max': 3}}, 'allowedLightLevels.min', 'Min exceeds max', false),
    ]) {
      expectIssue(start.write(file, settings), file, trail, text, refused: refused);
    }
  });

  const String unknown = 'Unknown value “NOPE”';
  for (final (String file, String trail) in const <(String, String)>[
    (cave, 'fluid'),
    (cave, 'cavern.pillars.forms.0.shape'),
    (biome, 'caveMode'),
    (biome, 'loot.mode'),
    (biome, 'customDerivitives.0.spawns.0.group'),
    (biome, 'structures.0.distribution'),
    (biome, 'structures.0.nativeSuppression'),
    (biome, 'structures.0.terrain.mode'),
    (biome, 'structures.0.nativeStructures.0.jigsaw.liquidSettings'),
    (dimension, 'hydrology.tiers.0.edge'),
    (dimension, 'hydrology.tiers.0.bed.shape'),
    (dimension, 'hydrology.tiers.0.meander.shape'),
    (dimension, 'hydrology.underground.seaInlets.bankStyle'),
    (dimension, 'imageMaps.0.application'),
    (dimension, 'imageMaps.0.masks.0.operation'),
    (dimension, 'landmarks.0.rotations.0'),
    (map, 'type'),
    (map, 'outOfBounds'),
    (structure, 'layout.site.pattern'),
    (structure, 'layout.dungeon.contents.0.furniture.0.at'),
    (structure, 'layout.dungeon.contents.0.furniture.0.blocks.0.form'),
    (structure, 'layout.dungeon.overgrowth.0.at'),
  ]) {
    test('Iris refuses an unknown value at $trail of $file', () {
      expectIssue(write(file, trail, 'NOPE'), file, trail, unknown, refused: true);
    });
  }
  for (final (String file, String trail) in const <(String, String)>[
    (biome, 'decorators.0.partOf'),
    (biome, 'surfaceLayerFallback'),
    (dimension, 'environment'),
    (dimension, 'hydrology.tiers.0.bankStyle'),
    (dimension, 'hydrologyPolicy.ponds'),
    (chest, 'loot.0.slotTypes'),
    (recipe, 'decorations.0.at'),
    (recipe, 'parts.0.building.rooms.0.furniture.0.at'),
  ]) {
    test('Iris reads past an unknown value at $trail of $file', () {
      expectIssue(write(file, trail, 'NOPE'), file, trail, unknown, refused: false);
    });
  }

  test('Iris refuses an unknown value of a snippet only where a layout uses it', () {
    const String desk = 'snippet/procedural-furniture/desk.json';
    final Pack used = write(desk, 'at', 'NOPE', write(recipe, 'parts.0.building.rooms.0.furniture.0', 'snippet/procedural-furniture/desk'));
    expectIssue(used, desk, 'at', unknown, refused: false);
    expectIssue(
      write(structure, 'layout.dungeon.contents.0.furniture.0', 'snippet/procedural-furniture/desk', used),
      desk,
      'at',
      unknown,
      refused: true,
    );
  });

  test('a noise style is also wrong where Iris reads nothing else', () {
    const String text = 'Unknown noise style “OLD_NOISE”';
    for (final (String file, String trail) in const <(String, String)>[
      (biome, 'objects.0.layers.0.style'),
      (biome, 'author.shapes.0.0.fracture.style'),
      ('snippet/procedural-objects/vaults.json', 'formations.0.warp.style'),
      (biome, 'author.styleReplacers.0.find'),
    ]) {
      expectIssue(write(file, trail, 'OLD_NOISE'), file, trail, text, refused: true);
      expect(inspector.index(write(file, trail, 'SIMPLEX')).exportErrors, isEmpty);
    }
    for (final Object other in const <Object>[
      <String, dynamic>{'style': 'OLD_NOISE', 'color': 'red'},
      <String, dynamic>{'style': 'snippet/style/old'},
      <String, dynamic>{'corridors': <Object>[<String, dynamic>{'style': 'NARROW'}]},
      <String, dynamic>{'style': 4},
    ]) {
      expect(inspector.index(write(biome, 'author', other)).exportErrors, isEmpty, reason: '$other');
    }
  });

  test('a structure without a layout is an error, also when nothing places it', () {
    for (final Object? layout in const <Object?>[null, 'ring', <Object>[]]) {
      final ResourceIndex index = inspector.index(write(structure, 'layout', layout));
      expect(index.exportErrors, <String>{'$structure has no layout'}, reason: '$layout');
      expect(index.errorGroups.single.text, 'has no layout');
      expect(index.placeOf(index.exportErrors.single), isNotNull);
    }
  });
}
