import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_tree_growth.dart';
import 'package:iris_studio/mod_tree_world.dart';
import 'package:test/test.dart';

/// Features with what the code of Minecraft 26.4.1 makes of them for the seeds 0 to 23: how many
/// blocks, the lowest and the highest corner, and a number for all blocks with their states.
final Json samples = jsonDecode(File('test/mod_tree_samples.json').readAsStringSync()) as Json;

List<String> blocksOf(TreeWorld world) => <String>[
  for (final MapEntry<Spot, String> each in world.blocks.entries)
    if (each.value != world.before(each.key)) '${each.key.x},${each.key.y},${each.key.z} ${each.value}',
]..sort();

String told(List<String> lines) {
  if (lines.isEmpty) return '0';
  final List<List<int>> spots = <List<int>>[for (final String line in lines) line.split(' ').first.split(',').map(int.parse).toList()];
  String corner(int Function(int, int) pick) => <int>[for (int i = 0; i < 3; i++) spots.map((List<int> at) => at[i]).reduce(pick)].join(',');
  return '${lines.length} ${corner((int a, int b) => a < b ? a : b)} ${corner((int a, int b) => a > b ? a : b)} '
      '${treeSeed(lines.map((String line) => '$line\n').join()).toRadixString(16)}';
}

const List<String> _soils = <String>[
  'minecraft:dirt', 'minecraft:coarse_dirt', 'minecraft:rooted_dirt', 'minecraft:mud', 'minecraft:muddy_mangrove_roots', 'minecraft:moss_block',
  'minecraft:pale_moss_block', 'minecraft:podzol',
];
const Map<String, List<String>> tags = <String, List<String>>{
  'minecraft:cannot_replace_below_tree_trunk': _soils,
  'minecraft:beneath_tree_podzol_replaceable': <String>[..._soils, 'minecraft:grass_block', 'minecraft:mycelium'],
  'minecraft:mangrove_roots_can_grow_through': <String>['minecraft:mud', 'minecraft:mangrove_roots', 'minecraft:moss_carpet', 'minecraft:vine'],
  'minecraft:mangrove_logs_can_grow_through': <String>['minecraft:mud', 'minecraft:mangrove_roots', 'minecraft:mangrove_leaves', 'minecraft:mangrove_log', 'minecraft:moss_carpet'],
};

TreeWorld grown(Json sample, int seed) {
  final TreeWorld world = TreeWorld(Dice(seed), ground: '${sample['ground'] ?? 'minecraft:grass_block'}', odd: seed & 1, tags: tags);
  growTree(sample['feature'] as Json, world);
  return world;
}

void main() {
  test('the dice fall as those of Minecraft', () {
    final Dice dice = Dice(42);
    expect(<int>[for (int i = 0; i < 6; i++) dice.nextInt(10)], <int>[0, 3, 8, 4, 0, 5]);
  });

  samples.forEach((String name, Object? value) {
    final Json sample = value! as Json;
    test('$name grows as in Minecraft', () {
      final List<Object?> trees = sample['trees'] as List<Object?>;
      for (int seed = 0; seed < trees.length; seed++) {
        expect(told(blocksOf(grown(sample, seed))), trees[seed], reason: 'seed $seed');
      }
    });
  });
}
