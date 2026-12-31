import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/block_cut.dart' show BlockFormat;
import 'package:iris_studio/host.dart' show PreviewCancelled;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/object_build.dart';
import 'package:iris_studio/object_export.dart';
import 'package:iris_studio/object_jobs.dart' show modelObject;
import 'package:iris_studio/object_pictures.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/preview.dart' show Model, Voxel;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const Voxel _stone = (x: 0, y: 0, z: 0, block: 'minecraft:stone');

void main() {
  final Uint8List stone = encodeFixedObject(1, 1, 1, const <Voxel>[_stone]);
  final WallObject oak = WallObject(PackKind.trees, 'objects/trees/oak.iob', null, 'Oak');
  final WallObject rock = WallObject(PackKind.plants, 'objects/rock.iob', null, 'Rock');
  WallObject tent(int variant) => WallObject(PackKind.objects, 'procedural/tent.json', variant, 'Tent');
  final Pack pack = Pack('trial', <String, Uint8List>{oak.path: stone, rock.path: Uint8List.fromList(<int>[1, 2, 3])})
      .write('procedural/tent.json', recipeTemplate(recipeTemplates.first));
  final Sketches sketches = LocalSketches(() async => SmoothIris() as IrisNoise);

  Future<ObjectFiles> write(List<WallObject> objects, BlockFormat format,
          {Future<List<Model>> Function(String recipe)? sample, void Function(int done)? report}) =>
      writeObjects(sketches, ObjectPictures(), pack, objects, format, sample: sample, report: report).result;

  test('files keep their folders and get names of their own', () {
    expect(
      exportNames(<WallObject>[oak, tent(0), tent(12), WallObject(PackKind.objects, 'objects/tent-0.iob', null, 'Tent 0')], BlockFormat.schematic, drawn: false),
      <String>['trees/oak.schem', 'tent-0.schem', 'tent-12.schem', 'tent-0-2.schem'],
    );
    expect(exportNames(<WallObject>[oak, tent(3)], BlockFormat.object, drawn: true), <String>['trees/oak.iob', 'tent-3-sketch.iob']);
  });

  test('an object file goes out as it is, or as a schematic of the same blocks', () async {
    expect((await write(<WallObject>[oak], BlockFormat.object)).files['trees/oak.iob'], same(stone));
    final Uint8List schematic = (await write(<WallObject>[oak], BlockFormat.schematic)).files.values.single;
    expect(readBuild('oak.schem', schematic, air: true).states, <String, int>{'minecraft:stone': 1});
  });

  test('what cannot be written is named and does not stop the others', () async {
    final List<int> steps = <int>[];
    final ObjectFiles out = await write(<WallObject>[oak, rock, tent(0), tent(1)], BlockFormat.schematic, report: steps.add);
    expect(out.files.keys, <String>['trees/oak.schem', 'tent-0-sketch.schem', 'tent-1-sketch.schem']);
    expect(out.failed.keys, <String>['Rock']);
    expect(steps, <int>[1, 2, 3, 4]);
  });

  test('Iris makes the variants where it can, once for each recipe', () async {
    final List<String> asked = <String>[];
    final Model sampled = Model()..voxels.addAll(<Voxel>[_stone, (x: 0, y: 1, z: 0, block: 'minecraft:dirt')]);
    final ObjectFiles out = await write(<WallObject>[tent(1), tent(0), tent(7)], BlockFormat.object, sample: (String recipe) async {
      asked.add(recipe);
      return <Model>[sampled, sampled];
    });
    expect(asked, <String>['procedural/tent.json']);
    expect(out.files, <String, Uint8List>{'tent-1.iob': modelObject(sampled), 'tent-0.iob': modelObject(sampled)});
    expect(out.failed.keys, <String>['Tent #7']);
  });

  test('a cancelled export ends without files', () async {
    final Completer<List<Model>> never = Completer<List<Model>>();
    final Completer<void> asked = Completer<void>();
    final SketchJob<ObjectFiles> job =
        writeObjects(sketches, ObjectPictures(), pack, <WallObject>[tent(0)], BlockFormat.object, sample: (_) {
      asked.complete();
      return never.future;
    });
    final Future<void> ended = expectLater(job.result, throwsA(isA<SketchCancelled>()));
    await asked.future;
    job.cancel();
    never.completeError(const PreviewCancelled());
    await ended;
  });
}
