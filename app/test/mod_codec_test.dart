import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_codec.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:test/test.dart';

const ModContent _mod = ModContent(
  id: 'tinker',
  name: 'Tinker',
  version: '1.4.0',
  source: ModSource.server,
  blocks: <String, Map<String, List<String>>>{
    'tinker:lamp': <String, List<String>>{'lit': <String>['false', 'true']},
  },
  items: <String>['tinker:ingot'],
  entities: <String>['tinker:golem'],
  titles: <String, String>{'tinker:lamp': 'Lamp'},
  land: ModLand(
    biomes: <String, ModBiome>{
      'tinker:hills': ModBiome(
        key: 'tinker:hills',
        temperature: 1,
        downfall: .25,
        precipitation: true,
        tags: <String>{'minecraft:is_hill'},
        features: <List<String>>[<String>[], <String>['tinker:ore']],
        definition: <String, dynamic>{'effects': <String, dynamic>{'sky_color': 5}},
        climate: ModClimate(place: GroundPlace.shore, share: .02, usual: .03, beside: <String>['minecraft:plains']),
      ),
      'tinker:void': ModBiome(
        key: 'tinker:void',
        temperature: .5,
        downfall: .5,
        precipitation: false,
        tags: <String>{},
        features: <List<String>>[],
        definition: <String, dynamic>{},
      ),
    },
    features: <String, ModFeature>{
      'tinker:ore': ModFeature(
        key: 'tinker:ore',
        type: 'minecraft:ore',
        config: <String, dynamic>{'size': 4},
        placement: <Json>[<String, dynamic>{'type': 'minecraft:in_square'}],
        kind: ModFeatureKind.ore,
        biomes: <String>['tinker:hills'],
        blocks: <String>['tinker:lamp'],
      ),
    },
    structures: <String, ModStructure>{
      'tinker:mine': ModStructure('tinker:mine', 'minecraft:jigsaw', <String>['tinker:hills'], <String, dynamic>{'start_pool': 'tinker:mine/start'}),
    },
    blockTags: <String, List<String>>{'tinker:lamps': <String>['tinker:lamp']},
  ),
);

/// The fields of each class of mod_content.dart.
Map<String, List<String>> _fields() {
  final Map<String, List<String>> found = <String, List<String>>{};
  String owner = '';
  for (final String line in File('lib/mod_content.dart').readAsLinesSync()) {
    if (RegExp(r'^class (\w+)').firstMatch(line) case final RegExpMatch match) owner = match[1]!;
    if (RegExp(r'^  final .+?>?\s((?:\w+, )*\w+);$').firstMatch(line) case final RegExpMatch match) {
      (found[owner] ??= <String>[]).addAll(match[1]!.split(', '));
    }
  }
  return found;
}

void main() {
  final Json written = modToJson(_mod);
  final ModContent read = modFromJson(jsonDecode(jsonEncode(written)) as Json);

  test('a mod is the same after a trip through JSON', () {
    expect(modToJson(read), written);
    expect(read.source, ModSource.server);
    expect(read.blocks['tinker:lamp']!['lit'], <String>['false', 'true']);
    final ModBiome biome = read.land.biomes['tinker:hills']!;
    expect(biome.temperature, 1);
    expect(biome.tags, <String>{'minecraft:is_hill'});
    expect(biome.definition, <String, dynamic>{'effects': <String, dynamic>{'sky_color': 5}});
    expect(biome.climate!.toJson(), _mod.land.biomes['tinker:hills']!.climate!.toJson());
    expect(read.land.biomes['tinker:void']!.climate, isNull);
    expect(read.land.features['tinker:ore']!.placement.single, <String, dynamic>{'type': 'minecraft:in_square'});
    expect(read.land.structures['tinker:mine']!.type, 'minecraft:jigsaw');
  });

  test('no field of the content is missing', () {
    final Map<String, List<String>> fields = _fields();
    expect(fields.keys, containsAll(<String>['ModContent', 'ModLand', 'ModBiome', 'ModFeature', 'ModStructure']));
    Object? one(String list) => (written[list] as List<dynamic>).first;
    expect(written.keys, containsAll(<String>[...fields['ModContent']!.where((String name) => name != 'land'), ...fields['ModLand']!]));
    expect((one('biomes')! as Json).keys, containsAll(fields['ModBiome']!));
    expect((one('features')! as Json).keys, containsAll(fields['ModFeature']!));
    expect((one('structures')! as Json).keys, containsAll(fields['ModStructure']!));
  });
}
