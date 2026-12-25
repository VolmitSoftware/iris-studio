import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_home.dart';
import 'package:iris_studio/mod_rows.dart';
import 'package:iris_studio/mod_use.dart' show ModNeed;
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

import 'mod_sample.dart';

void main() {
  final ModRows rows = ModRows(const <ModContent>[sampleMod]);
  List<String> titles(List<ModRow> rows) => <String>[for (final ModRow row in rows) row.title];

  test('a page has the sections that the mod fills', () {
    expect(rows.sections.keys, <ModSection>[
      ModSection.ores, ModSection.plants, ModSection.features, ModSection.biomes, ModSection.structures, ModSection.blocks, ModSection.items, //
    ]);
    expect(rows.section('Biomes'), ModSection.biomes);
    expect(rows.section('Trees'), ModSection.ores);
    expect(ModRows(const <ModContent>[]).section('Ores'), isNull);
  });

  test('things have their English name or what their id says', () {
    expect(titles(rows.sections[ModSection.blocks]!), <String>['Tin Engine', 'Tin Flower', 'Tin Lamp', 'Tin Leaves', 'Tin Ore']);
    expect(modTitle(sampleMod, 'tinker:cave/gem_ore'), 'Cave Gem Ore');
    const ModContent deep = ModContent(
      id: 'deep', name: 'Deep', version: '1', source: ModSource.datapack, entities: <String>[], titles: <String, String>{},
      blocks: <String, Map<String, List<String>>>{}, items: <String>[], //
      land: ModLand(features: <String, ModFeature>{}, structures: <String, ModStructure>{}, blockTags: <String, List<String>>{}, biomes: <String, ModBiome>{
        'deep:cave/frost_caves': ModBiome(
          key: 'deep:cave/frost_caves', temperature: 0, downfall: 0, precipitation: false,
          tags: <String>{}, features: <List<String>>[], definition: <String, dynamic>{}, //
        ),
      }), //
    );
    expect(ModRows(const <ModContent>[deep]).sections[ModSection.biomes]!.single.title, 'Frost Caves');
  });

  test('a search looks at names and ids', () {
    expect(titles(rows.search(ModSection.blocks, 'lamp')), <String>['Tin Lamp']);
    expect(titles(rows.search(ModSection.blocks, 'ore TIN')), <String>['Tin Ore']);
    expect(titles(rows.search(ModSection.blocks, 'tin_l')), <String>['Tin Lamp', 'Tin Leaves']);
    expect(rows.search(ModSection.blocks, ' '), hasLength(5));
    expect(rows.search(ModSection.blocks, 'x'), isEmpty);
  });

  test('several blocks share evenly', () {
    for (final int count in <int>[1, 2, 5]) {
      double left = 1;
      final List<double> taken = <double>[];
      for (final double share in evenShares(count, .3)) {
        taken.add(left * share);
        left -= left * share;
      }
      expect(left, closeTo(.7, 1e-9));
      for (final double each in taken) {
        expect(each, closeTo(.3 / count, 1e-9));
      }
    }
  });

  test('something of a mod is offered the biomes that are where it can be', () {
    final Pack pack = Pack('demo', <String, Uint8List>{
      for (final MapEntry<String, Object> file in <String, Object>{
        'dimensions/demo.json': <String, Object>{'regions': <String>['plains']},
        'regions/plains.json': <String, Object>{'landBiomes': <String>['meadow'], 'caveBiomes': <String>['deep/hall']},
        'biomes/meadow.json': <String, Object>{},
        'biomes/deep/hall.json': <String, Object>{},
        'biomes/unused.json': <String, Object>{},
      }.entries)
        file.key: utf8.encode(jsonEncode(file.value)),
    });
    List<String> offered(Set<BiomeRole> roles) => biomesFor(pack, ModNeed(const <String>[], roles));
    expect(offered(<BiomeRole>{BiomeRole.cave}), <String>['deep/hall']);
    expect(offered(<BiomeRole>{BiomeRole.land, BiomeRole.shore}), <String>['meadow']);
    expect(offered(<BiomeRole>{BiomeRole.sea}), unorderedEquals(<String>['meadow', 'deep/hall', 'unused']));
    expect(biomesFor(pack, null), unorderedEquals(<String>['meadow', 'deep/hall', 'unused']));
  });

  test('a feature looks like what stands out in it', () {
    expect(faceOf(ModSection.trees, <String>['minecraft:dirt', 'minecraft:oak_log', 'minecraft:oak_leaves']), 'minecraft:oak_leaves');
    expect(faceOf(ModSection.trees, <String>['minecraft:oak_leaves', 'tin:tin_log[axis=y]', 'tin:tin_leaves']), 'tin:tin_leaves');
    expect(faceOf(ModSection.trees, <String>['minecraft:dirt', 'minecraft:oak_log']), 'minecraft:oak_log');
    expect(faceOf(ModSection.plants, <String>['minecraft:dirt', 'tin:fern']), 'tin:fern');
    expect(faceOf(ModSection.features, <String>['minecraft:dirt']), 'minecraft:dirt');
    expect(faceOf(ModSection.ores, const <String>[]), isNull);
  });
}
