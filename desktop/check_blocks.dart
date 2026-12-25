import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/block_file_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';

import 'lib/engine.dart';

typedef _At = (int, int, int);

/// Saves a procedural object and a cut of a region in both formats, and lets Iris read both objects.
/// The files stay in build/blocks for other programs.
/// Usage: `dart check_blocks.dart pack-folder procedural-key chunk-x chunk-z size low high`
Future<void> main(List<String> args) async {
  final Directory folder = Directory(args.first);
  final Pack pack = Pack(folder.uri.pathSegments.lastWhere((String part) => part.isNotEmpty), <String, Uint8List>{
    for (final File file in folder.listSync(recursive: true).whereType<File>())
      if (file.path.substring(folder.path.length + 1) case final String path when path.contains('/') && !path.startsWith('.'))
        path: file.readAsBytesSync(),
  });
  final [int x, int z, int size, int low, int high] = args.skip(2).map(int.parse).toList();
  final Engine engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final Directory out = Directory('../build/blocks')..createSync(recursive: true);
  try {
    final Model building = (await engine.models(pack, args[1])).first;
    final RegionVolume land = RegionVolume.read(await engine.generateRegion(pack, 1337, x, z, chunks: 8));
    final RegionVolume model = RegionVolume.model(building);
    final SliceBox box = (
      x: (land.startX, land.startX + size - 1),
      y: (low, high),
      z: (land.startZ, land.startZ + size - 1),
    );
    final Map<_At, String> walls = <_At, String>{
      for (final Voxel voxel in building.voxels)
        if (!isAir(voxel.block)) (voxel.x - model.limits.x.$1, voxel.y - model.limits.y.$1, voxel.z - model.limits.z.$1): voxel.block,
    };
    final Map<_At, String> ground = <_At, String>{
      for (int u = 0; u < size; u++)
        for (int v = 0; v < size; v++)
          for (int y = low; y <= high; y++)
            if (land.block(u, v, y) case final String block when !isAir(block)) (u, y - low, v): block,
    };
    for (final (String name, BlockCut cut, Map<_At, String> blocks) in <(String, BlockCut, Map<_At, String>)>[
      ('house', model.cut(model.limits), walls),
      ('land', land.cut(box), ground),
    ]) {
      final Stopwatch time = Stopwatch()..start();
      final Uint8List schematic = packBlocks(cut, BlockFormat.schematic), object = packBlocks(cut, BlockFormat.object);
      final int written = time.elapsedMilliseconds;
      File('${out.path}/$name.schem').writeAsBytesSync(schematic);
      File('${out.path}/$name.iob').writeAsBytesSync(object);
      final Model read = (await engine.models(pack.write('objects/check/$name.iob', object), 'check/$name')).single;
      final _At middle = (cut.width ~/ 2, cut.height ~/ 2, cut.length ~/ 2);
      final Map<_At, String> found = <_At, String>{
        for (final Voxel voxel in read.voxels)
          if (!isAir(voxel.block)) (voxel.x + middle.$1, voxel.y + middle.$2, voxel.z + middle.$3): voxel.block,
      };
      final List<_At> wrong = <_At>{...blocks.keys, ...found.keys}.where((_At at) => found[at] != blocks[at]).toList();
      stdout.writeln('$name ${cut.width} x ${cut.height} x ${cut.length}: ${blocks.length} blocks, '
          '${blocks.values.toSet().length} states, ${schematic.length} bytes as a schematic, ${object.length} as an object, '
          '$written ms, ${wrong.length} differ in Iris');
      for (final _At at in wrong.take(5)) {
        stdout.writeln('  $at ${blocks[at]} -> ${found[at]}');
      }
      if (wrong.isNotEmpty || FixedObject.read(object).model.voxels.length != blocks.length) exitCode = 1;
    }
  } finally {
    await engine.close();
  }
}
