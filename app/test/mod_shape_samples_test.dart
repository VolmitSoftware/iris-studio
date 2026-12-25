import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_shape_blocks.dart';
import 'package:iris_studio/mod_shape_features.dart';
import 'package:iris_studio/mod_shape_random.dart';
import 'package:iris_studio/mod_shape_rules.dart';
import 'package:iris_studio/mod_shape_run.dart';
import 'package:iris_studio/mod_shape_scene.dart';
import 'package:iris_studio/mod_values.dart';
import 'package:test/test.dart';

/// Features with what the code of Minecraft 26.4.1 makes of them for the seeds 0 to 23: how many
/// blocks, the lowest and the highest corner, and a number for all blocks with their states.
final Json samples = jsonDecode(File('test/mod_shape_samples.json').readAsStringSync()) as Json;
final Json defaults = samples['defaults'] as Json;

ShapeScene sceneOf(Json sample) {
  final String block = '${sample['block'] ?? 'minecraft:stone'}';
  final int y = sample['y'] as int? ?? 70, high = sample['high'] as int? ?? 24;
  return switch ('${sample['scene']}') {
    'ground' => groundScene(block, y: y),
    'water' => waterScene(block, deep: high, y: y),
    'sea' => seaScene(y: y),
    'cave' => caveScene(block, high, y: y),
    'rock' => rockScene(block, y: y),
    'ice' => ShapeScene((int x, int at, int _) => x == 1 && at < 3 ? 'minecraft:packed_ice' : at >= 3 ? 'minecraft:air' : 'minecraft:water', 3, y: y),
    'room' => ShapeScene((int x, int at, int z) => at >= 0 && at < 4 && x >= 3 && z.abs() < 2 ? 'minecraft:air' : 'minecraft:stone', 512, y: y),
    _ => skyScene,
  };
}

/// A state with all its values in the order of their names, as the samples have it.
String whole(String state) {
  if (isAir(state)) return 'minecraft:air';
  final Map<String, String> values = <String, String>{...valuesOf('${defaults[idOf(state)] ?? idOf(state)}'), ...valuesOf(state)};
  if (values.isEmpty) return idOf(state);
  return '${idOf(state)}[${(values.keys.toList()..sort()).map((String name) => '$name=${values[name]}').join(',')}]';
}

List<String> built(Json sample, int seed) {
  final ShapeWorld world = ShapeWorld(sceneOf(sample));
  final ShapeRun run = ShapeRun(
    world, ShapeBlocks(ModLand.none, null), ShapeRandom.of(seed), const HeightLimits(-64, 384, 63), <String>{}, Map<Json, ShapeNoise>.identity(), shapeFeatures,
  );
  run.feature(sample['feature'] as Json, 0, sample['at'] as int? ?? 0, 0);
  final List<Object?> without = sample['without'] as List<Object?>? ?? const <Object?>[];
  return <String>[
    for (final (int x, int y, int z, String placed) in world.cells)
      if (whole(without.contains(idOf(placed)) ? 'minecraft:air' : placed) case final String state when state != whole(world.scene.land(x, y, z))) '$x,$y,$z $state',
  ]..sort();
}

String told(List<String> lines) {
  if (lines.isEmpty) return '0';
  final List<List<int>> spots = <List<int>>[for (final String line in lines) line.split(' ').first.split(',').map(int.parse).toList()];
  String corner(int Function(int, int) pick) => <int>[for (int i = 0; i < 3; i++) spots.map((List<int> at) => at[i]).reduce(pick)].join(',');
  int hash = 0x811c9dc5;
  for (final int unit in lines.map((String line) => '$line\n').join().codeUnits) {
    hash ^= unit;
    hash = (hash * 0x193 + (hash % 0x100) * 0x1000000) % 0x100000000;
  }
  return '${lines.length} ${corner((int a, int b) => a < b ? a : b)} ${corner((int a, int b) => a > b ? a : b)} ${hash.toRadixString(16)}';
}

void main() {
  samples.forEach((String name, Object? value) {
    if (name == 'defaults') return;
    test('$name is built as in Minecraft', () {
      final Json sample = value! as Json;
      final List<Object?> bodies = sample['bodies'] as List<Object?>;
      expect(bodies.where((Object? each) => each != '0'), isNotEmpty);
      final List<int> wrong = <int>[for (int seed = 0; seed < bodies.length; seed++) if (told(built(sample, seed)) != bodies[seed]) seed];
      expect(wrong, isEmpty, reason: 'of ${bodies.length} seeds; seed ${wrong.firstOrNull}: ${wrong.isEmpty ? '' : '${told(built(sample, wrong.first))} instead of ${bodies[wrong.first]}'}');
    });
  });
}
