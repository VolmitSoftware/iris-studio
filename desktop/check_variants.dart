import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipe_parents.dart' show componentCount;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/structure_replay.dart';

import 'check_pack.dart';
import 'lib/engine.dart';
import 'variant_inspection.dart';

/// Run the native generator without changing the pack. Emit enough information
/// to reproduce any failure with the recipe or layout seed in Studio.
Future<void> main(List<String> args) async {
  final count = args.length > 1 ? int.tryParse(args[1]) : null;
  if (count == null || count < 1) {
    stderr.writeln('Usage: dart check_variants.dart pack-folder-or-zip seed-count [resource ...]');
    exitCode = 64;
    return;
  }
  final pack = Directory(args.first).existsSync() ? checkPack(Directory(args.first)) : Pack.unzip(File(args.first).readAsBytesSync());
  final wanted = args.skip(2).map((key) => key.endsWith('.json') ? key : '$key.json').toSet();
  final paths = pack.files.keys.where((file) {
    if (!file.endsWith('.json') || wanted.isNotEmpty && !wanted.contains(file)) return false;
    return file.startsWith('procedural/') || file.startsWith('structures/') && pack.read(file)['layout'] is Json;
  }).toList()..sort();
  final absent = wanted.difference(paths.toSet());
  if (absent.isNotEmpty || paths.isEmpty) {
    stderr.writeln('No recipe or generated layout found for ${absent.isEmpty ? args.first : absent.join(', ')}');
    exitCode = 64;
    return;
  }

  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  int models = 0, layouts = 0, failed = 0, split = 0, dungeons = 0, flagged = 0;
  try {
    for (final file in paths) {
      final recipe = file.startsWith('procedural/') ? Recipe(pack.read(file)) : null;
      final key = file.substring(0, file.length - '.json'.length);
      for (int seed = 0; seed < count; seed++) {
        try {
          if (recipe != null) {
            final variants = await engine.models(pack, key, seed: seed);
            if (variants.length != recipe.variants) {
              throw StateError('Got ${variants.length} of ${recipe.variants} variants');
            }
            for (final (i, model) in variants.indexed) {
              final pieces = componentCount(model);
              if (pieces == 0) throw StateError('Empty variant #$i');
              if (pieces > 1) {
                split++;
                stdout.writeln('Inspect $key seed $seed variant #$i · $pieces pieces');
              }
              models++;
            }
          } else {
            final layout = StructureReplay.read(await engine.assemble(pack, 1337, file, seed));
            if (layout.steps.isEmpty || !layout.outcome.startsWith('COMPLETE')) throw StateError(layout.outcome);
            for (final step in layout.steps) {
              final bounds = step.bounds;
              for (final block in step.model.voxels) {
                final point = step.at(block.x, block.y, block.z);
                if (!bounds.contains(point.x, point.z) || point.y < bounds.min.y || point.y > bounds.max.y) {
                  throw StateError('${step.key} has a block outside its bounds at $point');
                }
              }
            }
            if (layout.floors.isNotEmpty) {
              dungeons++;
              final patches = dungeonPatches(layout);
              if (patches.length != 1) {
                flagged++;
                stdout.writeln('Inspect $key seed $seed · ${patches.length} floor regions · ${patches.take(8).join(', ')}');
              }
            }
            layouts++;
          }
        } catch (error) {
          failed++;
          stderr.writeln('Failed $key seed $seed · $error');
        }
      }
    }
  } finally {
    await engine.close();
  }
  if (dungeons > 0) stdout.writeln('$dungeons underground layouts · $flagged with missing or separate floor regions');
  stdout.writeln('$models variants · $layouts layouts · $failed failed seeds · $split variants with separate pieces');
  if (failed > 0) exitCode = 1;
}
