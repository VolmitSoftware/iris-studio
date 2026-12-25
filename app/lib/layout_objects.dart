import 'dart:math' as math;
import 'dart:typed_data';

import 'assembly_sketch.dart';
import 'atlas.dart' show Json;
import 'counted.dart';
import 'iob.dart';
import 'pack.dart';
import 'preview.dart';
import 'recipes.dart' show Growth, Recipe;
import 'resources.dart' show targetPath;
import 'structure_replay.dart';

/// What the layouts of a pack place. Only Iris plans where.
class LayoutObjects {
  static const int _most = 36, _gap = 3;
  final Pack pack;
  LayoutObjects(this.pack);

  /// Every recipe and object that [layout] names, once and in its order.
  List<String> keys(Json layout) => <String>{
    for (final List<String> place in _places(layout, <String>{})) ...place,
  }.toList();

  /// The object [key] as [seed] makes it. [decay] stands in for the decay of a recipe.
  Model model(String key, int seed, {double? decay}) {
    final String? file = targetPath('objects', key);
    final Uint8List? bytes = pack.files[file];
    if (file == null || bytes == null) throw FormatException('Missing $key');
    if (!file.endsWith('.json')) return FixedObject.read(bytes).model;
    final Recipe recipe = Recipe(pack.read(file));
    if (recipe.issues.isNotEmpty) throw FormatException(recipe.issues.first);
    return Growth(pack, recipe, seed, 0, decay: decay).model();
  }

  /// The pieces of an assembly as they join, from its start on.
  List<StructureStep> joined(Json layout, int seed) => switch (layout['assembly']) {
    final Json assembly => AssemblySketch(pack, seed, (String key) => _modelOrNull(key, seed)).steps(assembly),
    _ => const <StructureStep>[],
  };

  /// One object of each entry in rows, or an assembly with its pieces joined, until Iris has
  /// planned the layout.
  StructureReplay sketch(Json layout, int seed) {
    final List<StructureStep> assembled = joined(layout, seed);
    if (assembled.isNotEmpty) return StructureReplay(assembled, _outcome(assembled.length));
    final Set<String> keys = <String>{
      for (final List<String> place in _places(layout, <String>{}))
        ...place.where((String key) => pack.files.containsKey(targetPath('objects', key))).take(1),
    };
    final List<(String, Model, StructureBox)> objects = <(String, Model, StructureBox)>[
      for (final String key in keys.take(_most))
        if (_modelOrNull(key, seed) case final Model model)
          (key, model, StructureBox.of(model.voxels.map((Voxel v) => (x: v.x, y: v.y, z: v.z)))),
    ];
    final int area = objects.fold(0, (int sum, (String, Model, StructureBox) object) {
      final GridPoint size = object.$3.size;
      return sum + (size.x + _gap) * (size.z + _gap);
    });
    final double width = math.sqrt(area * 1.4);
    final List<GridPoint> corners = <GridPoint>[];
    int x = 0, z = 0, depth = 0, across = 0;
    for (final (_, _, StructureBox box) in objects) {
      if (x > 0 && x + box.size.x > width) {
        x = 0;
        z += depth + _gap;
        depth = 0;
      }
      corners.add((x: x, y: 0, z: z));
      x += box.size.x + _gap;
      across = math.max(across, x - _gap);
      depth = math.max(depth, box.size.z);
    }
    final GridPoint middle = (x: across ~/ 2, y: 0, z: (z + depth) ~/ 2);
    return StructureReplay(
      <StructureStep>[
        for (final (int i, (String key, Model model, StructureBox box)) in objects.indexed)
          StructureStep(key, model, corners[i].minus(middle).minus(box.min)),
      ],
      _outcome(objects.length),
    );
  }

  static String _outcome(int objects) => 'Sketch · ${counted(objects, 'object')}';

  Model? _modelOrNull(String key, int seed) {
    try {
      final Model found = model(key, seed);
      return found.voxels.isEmpty ? null : found;
    } on FormatException {
      return null;
    }
  }

  late final Set<String> _snippetTypes = <String>{
    for (final String file in pack.files.keys)
      if (file.startsWith('snippet/')) file.split('/').take(2).join('/'),
  };

  Iterable<List<String>> _places(Object? value, Set<String> seen) sync* {
    if (value is String && value.startsWith('snippet/') && seen.add(value)) {
      // The type of the snippet is left out of a short name.
      final String name = value.substring('snippet/'.length);
      for (final String type in _snippetTypes) {
        if (value.startsWith('$type/') || pack.files.containsKey('$type/$name.json')) {
          yield* _places(snippetEntries(pack, type, value), seen);
        }
      }
    } else if (value is List) {
      for (final Object? item in value) {
        yield* _places(item, seen);
      }
    } else if (value is Json) {
      if (value['place'] case final List<dynamic> place) {
        yield place.whereType<String>().toList();
      }
      for (final Object? item in value.values) {
        yield* _places(item, seen);
      }
    }
  }
}
