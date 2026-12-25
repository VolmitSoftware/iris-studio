/// Takes objects out of a pack, as files that Iris or WorldEdit can load.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'block_cut.dart' show BlockFormat;
import 'host.dart' show PreviewCancelled;
import 'object_jobs.dart' show modelObject;
import 'object_pictures.dart';
import 'object_wall.dart';
import 'pack.dart';
import 'preview.dart' show Model;
import 'sketches.dart';

/// The files by their paths, and what kept the others from being written by their names.
typedef ObjectFiles = ({Map<String, Uint8List> files, Map<String, String> failed});

/// Where [objects] go as files of [format]. A variant that Studio has [drawn] says so.
List<String> exportNames(List<WallObject> objects, BlockFormat format, {required bool drawn}) {
  final String ending = format == BlockFormat.object ? '.iob' : '.schem';
  final Set<String> given = <String>{};
  return <String>[
    for (final WallObject object in objects)
      () {
        final String key = object.path.substring(object.path.indexOf('/') + 1, object.path.lastIndexOf('.'));
        final String stem = object.variant == null ? key : '$key-${object.variant}${drawn ? '-sketch' : ''}';
        String name = '$stem$ending';
        for (int n = 2; !given.add(name); n++) {
          name = '$stem-$n$ending';
        }
        return name;
      }(),
  ];
}

/// Writes [objects] away from the page, a few at a time. The variants of a recipe come from
/// Iris with [sample], else Studio draws them.
SketchJob<ObjectFiles> writeObjects(
  Sketches sketches,
  ObjectPictures pictures,
  Pack pack,
  List<WallObject> objects,
  BlockFormat format, {
  Future<List<Model>> Function(String recipe)? sample,
  void Function(int done)? report,
  int lanes = 4,
}) {
  final List<Uint8List?> written = List<Uint8List?>.filled(objects.length, null);
  final Map<int, String> failed = <int, String>{};
  final Map<String, List<int>> sources = <String, List<int>>{};
  for (final (int i, WallObject object) in objects.indexed) {
    (sources[object.path] ??= <int>[]).add(i);
  }
  final List<List<int>> groups = sources.values.toList();
  int next = 0, done = 0;
  // Iris makes one recipe at a time.
  Future<void> free = Future<void>.value();

  Future<List<Model>?> sampled(SketchSteps steps, WallObject object) async {
    if (sample == null || object.variant == null) return null;
    final Future<void> before = free;
    final Completer<void> turn = Completer<void>();
    free = turn.future;
    try {
      await before;
      await steps.turn();
      final List<Model> models = await sample(object.path);
      await steps.turn();
      return models;
    } finally {
      turn.complete();
    }
  }

  Future<void> write(SketchSteps steps, List<int> group) async {
    List<Model>? models;
    Object? problem;
    try {
      models = await sampled(steps, objects[group.first]);
    } on SketchCancelled {
      rethrow;
    } on PreviewCancelled {
      throw const SketchCancelled();
    } catch (error) {
      problem = error;
    }
    for (final int i in group) {
      try {
        if (problem != null) throw problem;
        final int? variant = objects[i].variant;
        final Uint8List object;
        if (models == null) {
          object = await steps(pictures.load(sketches, pack, objects[i]));
        } else {
          if (variant! >= models.length) throw const FormatException('Iris did not make this variant.');
          await steps.turn();
          object = modelObject(models[variant]);
        }
        written[i] = format == BlockFormat.object ? object : await steps(sketches.schematic(object));
      } on SketchCancelled {
        rethrow;
      } catch (error) {
        failed[i] = error is FormatException ? error.message : '$error';
      }
      report?.call(++done);
    }
  }

  return SketchJob.all(<SketchJob<void>>[
    for (int lane = 0; lane < math.max(1, math.min(lanes, groups.length)); lane++)
      SketchSteps.job((SketchSteps steps) async {
        while (next < groups.length) {
          await write(steps, groups[next++]);
        }
      }),
  ], (_) {
    final List<String> names = exportNames(objects, format, drawn: sample == null);
    return (
      files: <String, Uint8List>{for (int i = 0; i < objects.length; i++) names[i]: ?written[i]},
      failed: <String, String>{for (final int i in failed.keys.toList()..sort()) objects[i].name: failed[i]!},
    );
  });
}
