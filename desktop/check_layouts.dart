import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';

import 'lib/engine.dart';

/// Plans every layout of a pack with Iris in one session, and draws the ones that are named.
/// Usage: `dart check_layouts.dart pack-folder [structure ...]`
Future<void> main(List<String> args) async {
  final Directory folder = Directory(args.first);
  final Pack pack = Pack(folder.uri.pathSegments.lastWhere((String part) => part.isNotEmpty), <String, Uint8List>{
    for (final File file in folder.listSync(recursive: true).whereType<File>())
      if (file.path.substring(folder.path.length + 1) case final String path when path.contains('/') && !path.startsWith('.'))
        path: file.readAsBytesSync(),
  });
  final Atlas atlas = await repositoryAtlas('..');
  final Engine engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final List<String> layouts = <String>[
    for (final String path in pack.files.keys)
      if (path.startsWith('structures/') && pack.read(path)['layout'] is Json &&
          (args.length < 2 || args.skip(1).any(path.contains)))
        path,
  ]..sort();
  int failed = 0;
  try {
    for (final String path in layouts) {
      for (final double? decay in args.length < 2 ? <double?>[null] : <double?>[null, .9]) {
        final Stopwatch time = Stopwatch()..start();
        final Json data = await engine.assemble(pack, 1337, path, 7, decay: decay);
        final JigReplay replay = JigReplay.read(data);
        final int last = replay.steps.length - 1;
        stdout.writeln('$path  ${decay ?? ''}  ${replay.outcome}  ${time.elapsedMilliseconds} ms  '
            '${data['models'].length} models  ${replay.ground?.voxels.length} ground  ${replay.extent.caption}');
        if (replay.placed.isEmpty) {
          failed++;
          continue;
        }
        for (final int i in replay.placed) {
          final JigStep step = replay.steps[i];
          for (final voxel in step.placement!.model!.voxels) {
            final GridPoint at = (x: voxel.x, y: voxel.y, z: voxel.z).rotate(step.placement!.turn).plus(step.placement!.point);
            final JigBox box = step.bounds!;
            if (!box.contains(at.x, at.z) || at.y < box.min.y || at.y > box.max.y) {
              throw StateError('$path: a block of ${step.key} at ${at.coords} is outside ${box.caption}');
            }
          }
        }
        if (args.length > 1) {
          final String name = '${path.split('/').skip(1).join('-').replaceFirst('.json', '')}${decay == null ? '' : '-worn'}';
          File('../build/layout-$name.json').writeAsStringSync(jsonEncode(data));
          for (final int? level in <int?>[null, for (int i = 0; i < replay.floors.length; i++) i]) {
            final String file = '../build/layout-$name${level == null ? '' : '-level-${level + 1}'}';
            File('$file-plan.png').writeAsBytesSync(replay.draw(last, level: level).png());
            File('$file.png').writeAsBytesSync(
                replay.model(pack, last, roof: level == null ? null : replay.cut(level)).render(atlas, pixels: 900).png());
          }
        }
      }
    }
  } finally {
    await engine.close();
  }
  stdout.writeln('${layouts.length} layouts, $failed without room');
  exitCode = failed == 0 ? 0 : 1;
}
