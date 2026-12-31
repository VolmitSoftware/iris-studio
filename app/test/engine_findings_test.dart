import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/issue_text.dart';
import 'package:iris_studio/navigation.dart' show trailLabel;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Map<String, Map<String, dynamic>> files = <String, Map<String, dynamic>>{
    'dimensions/overworld.json': <String, dynamic>{
      'regions': <String>['frozen'],
      'structures': <Object>[<String, dynamic>{'structures': <String>['camp'], 'spacing': 9}],
      'hydrology': <String, dynamic>{
        'density': 1,
        'tiers': <Object>[<String, dynamic>{'name': 'river', 'bed': <String, dynamic>{'shape': 'ROUND'}}],
      },
    },
    'regions/frozen.json': <String, dynamic>{
      'landBiomes': <String>['estranged/baobab-grove', 'gone'],
      'caveBiomes': <Object>[<String, dynamic>{'biome': 'estranged/baobab-grove', 'weight': 1}],
    },
    'biomes/estranged/baobab-grove.json': <String, dynamic>{
      'name': 'Baobab grove',
      'terrain3D': <String, dynamic>{'amplitude': 9, 'densityStyle': <String, dynamic>{'style': 'IRIS_DOUBLE'}},
    },
    'biomes/mountain/cute_cliffs+.json': <String, dynamic>{
      'name': 'Cute cliffs',
      'terrain3D': <String, dynamic>{'amplitude': 9},
    },
    "biomes/mountain/shepherd's hut (2).json": <String, dynamic>{'name': 'Hut', 'rarity': 2},
    'loot/camp/chest.json': <String, dynamic>{
      'loot': <Object>[<String, dynamic>{'type': 'minecraft:stone', 'minAmount': 3}],
    },
    'structures/camp.json': <String, dynamic>{
      'layout': <String, dynamic>{
        'site': <String, dynamic>{'objects': <String>['snippet/layout-piece/tent']},
      },
    },
    'snippet/layout-piece/tent.json': <String, dynamic>{'object': 'procedural/tent', 'weight': 4},
    'snippet/terrain-3d/hills.json': <String, dynamic>{'amplitude': 3},
    'procedural/tent.json': <String, dynamic>{
      'parts': <Object>[<String, dynamic>{'chance': 1, 'box': <String, dynamic>{'width': 3}}],
    },
    'caves/tube.json': <String, dynamic>{'fade': 200, 'tunnel': <String, dynamic>{'width': 0}},
  };
  final Pack pack = Pack('overworld', <String, Uint8List>{
    for (final MapEntry<String, Map<String, dynamic>> file in files.entries) file.key: utf8.encode(jsonEncode(file.value)),
  });

  void expectIssue(String message, String file, List<Object> trail, String text) {
    final ResourceIndex index = inspector.index(pack);
    final String issue = index.engineIssue(message);
    final SettingLocation? at = index.placeOf(issue);
    expect((at?.file, trailLabel(at?.trail ?? <Object>[])), (file, trailLabel(trail)), reason: message);
    expect(issueParts(issue, at!.file, at.trail).text, text);
  }

  test('a message of Iris leads to the file and the setting it names', () {
    expectIssue(
      "Biome 'estranged/baobab-grove' terrain3D.densityStyle.style is not a known noise style.",
      'biomes/estranged/baobab-grove.json', <Object>['terrain3D', 'densityStyle', 'style'], 'is not a known noise style');
    expectIssue(
      "Biome 'estranged/baobab-grove' terrain3D: terrain3D.amplitude must be finite and between 0.0 and 128.0",
      'biomes/estranged/baobab-grove.json', <Object>['terrain3D', 'amplitude'], 'must be finite and between 0.0 and 128.0');
    expectIssue(
      "Terrain3D snippet 'hills': terrain3D.amplitude must be finite and between 0.0 and 128.0",
      'snippet/terrain-3d/hills.json', <Object>['amplitude'], 'must be finite and between 0.0 and 128.0');
    expectIssue(
      "Loot table 'camp/chest'.loot[0].minAmount must be at most 64.",
      'loot/camp/chest.json', <Object>['loot', 0, 'minAmount'], 'must be at most 64');
    expectIssue('caves/tube.json tunnel.width is 0; it must be at least 1', 'caves/tube.json', <Object>['tunnel', 'width'], 'is 0; it must be at least 1');
    expectIssue('procedural/tent.json \u2014 parts[0].chance must be between 0 and 1', 'procedural/tent.json', <Object>['parts', 0, 'chance'], 'must be between 0 and 1');
    expectIssue(
      'regions/frozen.caveBiomes[0] Weight must be from 1 to 1000: 1001 at \$',
      'regions/frozen.json', <Object>['caveBiomes', 0], 'Weight must be from 1 to 1000: 1001 at \$');
  });
  test('a file keeps its place whatever its name is made of', () {
    const String cliffs = 'biomes/mountain/cute_cliffs+.json', hut = "biomes/mountain/shepherd's hut (2).json";
    expectIssue("Biome 'mountain/cute_cliffs+' terrain3D.amplitude must be set.", cliffs, <Object>['terrain3D', 'amplitude'], 'must be set');
    expectIssue('biomes/mountain/cute_cliffs+.terrain3D.amplitude must be set.', cliffs, <Object>['terrain3D', 'amplitude'], 'must be set');
    expectIssue('$cliffs terrain3D.amplitude must be set', cliffs, <Object>['terrain3D', 'amplitude'], 'must be set');
    expectIssue('Cannot read $cliffs', cliffs, <Object>[], 'Cannot read $cliffs');
    expectIssue('$hut rarity must be set', hut, <Object>['rarity'], 'must be set');
    expectIssue('Cannot read $hut', hut, <Object>[], 'Cannot read $hut');
  });
  test('settings of the water are named without the word before them', () {
    expectIssue(
      "Dimension 'overworld'.hydrology does not compile: Hydrology density must be within 0..1, got -1.0",
      'dimensions/overworld.json', <Object>['hydrology', 'density'], 'must be within 0..1, got -1.0');
    expectIssue(
      "Dimension 'overworld'.hydrology does not compile: Hydrology tiers[0].bed.shape must be set",
      'dimensions/overworld.json', <Object>['hydrology', 'tiers', 0, 'bed', 'shape'], 'must be set');
    expectIssue(
      "Dimension 'overworld'.hydrology does not compile: Hydrology underground.seaInlets.bankStyle is missing",
      'dimensions/overworld.json', <Object>['hydrology'], 'underground.seaInlets.bankStyle is missing');
  });
  test('a setting of a shared file opens in that file', () {
    expectIssue(
      "Structure 'camp' layout.site.objects[0].weight must be between 1 and 1000.",
      'snippet/layout-piece/tent.json', <Object>['weight'], 'must be between 1 and 1000');
    expectIssue(
      'snippet/layout-piece/tent.json \u2014 invalid object procedural/tent (unknown or malformed recipe)',
      'procedural/tent.json', <Object>[], 'is not a procedural object that Iris can read');
  });
  test('a message without a setting keeps its words', () {
    expectIssue(
      'Noise style IRIS_DOUBLE does not exist. Update the pack or choose another style in: biomes/estranged/baobab-grove.json and 3 more files.',
      'biomes/estranged/baobab-grove.json', <Object>[],
      'Noise style IRIS_DOUBLE does not exist. Update the pack or choose another style in: biomes/estranged/baobab-grove.json and 3 more files');
    expectIssue("Region 'frozen' has no landBiomes Minecraft 26.3 can place.", 'regions/frozen.json', <Object>[], 'has no landBiomes Minecraft 26.3 can place');
    final ResourceIndex index = inspector.index(pack);
    expect(index.engineIssue('Iris stopped with exit code 1'), 'Iris stopped with exit code 1');
    expect(index.engineIssue("Biome 'gone' has no layers."), "Biome 'gone' has no layers.");
    expect(index.placeOf(index.engineIssue("Biome 'gone' has no layers.")), isNull);
  });
  test('a problem that the checks know is theirs', () {
    final ResourceIndex index = inspector.index(pack);
    List<String> known(String message) => <String>[for (final IssueGroup group in index.knownAs(index.engineIssue(message))) group.text];
    expect(known("Biome 'estranged/baobab-grove' terrain3D.densityStyle.style is not a known noise style."), <String>['Unknown noise style “IRIS_DOUBLE”']);
    expect(known('caves/tube.json tunnel.width is 0; it must be at least 1'), <String>['0 is below the minimum of 1']);
    expect(known("Biome 'estranged/baobab-grove' terrain3D.amplitude must be set."), isEmpty);
    expect(known('Iris stopped with exit code 1'), isEmpty);
    expect(known("Biome 'estranged/baobab-grove' has a cycle in its weighted children."), isEmpty, reason: 'the noise style is something else');
    expect(known('Noise style IRIS_DOUBLE does not exist. Update the pack or choose another style in: biomes/estranged/baobab-grove.json.'), <String>['Unknown noise style “IRIS_DOUBLE”']);
    expect(known('Noise style IRIS does not exist. Update the pack or choose another style in: biomes/estranged/baobab-grove.json.'), isEmpty);
    expect(known("Region 'frozen' references missing biome 'gone' in landBiomes."), <String>['needs biomes/gone.json']);
    expect(known("Region 'frozen' has no landBiomes Minecraft 26.3 can place."), isEmpty);
    final ResourceIndex empty = inspector.index(pack.write('structures/camp.json', <String, dynamic>{'maxSizeChunks': 4}));
    expect(<String>[for (final IssueGroup group in empty.knownAs(empty.engineIssue("Structure 'camp' has no layout."))) group.text], <String>['has no layout']);
    expect(empty.knownAs(empty.engineIssue("Structure 'camp'.maxSizeChunks must be at most 3.")), isEmpty);
  });
  test('a recipe that Iris cannot read is one with a wrong number', () {
    const String message = 'snippet/layout-piece/tent.json \u2014 invalid object procedural/tent (unknown or malformed recipe)';
    List<String> known(Object part) {
      final ResourceIndex index = inspector.index(pack.write('procedural/tent.json', <String, dynamic>{'parts': <Object>[part]}));
      return <String>[for (final IssueGroup group in index.knownAs(index.engineIssue(message))) group.text];
    }

    expect(known(<String, dynamic>{'chance': 2}), <String>['2 is above the maximum of 1']);
    expect(known(<String, dynamic>{'author': <String, dynamic>{'style': 'OLD_NOISE'}}), isEmpty, reason: 'a name does not stop Iris there');
  });
  test('the ends of a range and the height of the world are known by their setting', () {
    final ResourceIndex index = inspector.index(pack
        .write('dimensions/overworld.json', <String, dynamic>{...pack.read('dimensions/overworld.json'), 'logicalHeight': 4000})
        .write('loot/camp/chest.json', <String, dynamic>{
      'loot': <Object>[<String, dynamic>{'minAmount': 9, 'maxAmount': 3}],
    }));
    List<String> known(String message) => <String>[for (final IssueGroup group in index.knownAs(index.engineIssue(message))) group.text];
    expect(known("Loot table 'camp/chest'.loot[0].minAmount must not exceed Loot table 'camp/chest'.loot[0].maxAmount."), <String>['Min amount exceeds max amount']);
    expect(known("Dimension 'overworld' logicalHeight is 4000; it cannot be greater than the dimension height of 384."), <String>['must be between 0 and 384 blocks.']);
  });
}
