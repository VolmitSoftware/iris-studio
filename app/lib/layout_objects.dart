import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'assembly_sketch.dart';
import 'atlas.dart' show Json;
import 'counted.dart';
import 'iob.dart';
import 'iris_values.dart' show ProceduralWear;
import 'pack.dart';
import 'preview.dart';
import 'recipes.dart' show Growth, Recipe, drawnByWeight, recipeValue;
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

  /// The object of each entry that stands for it in a [sketch].
  List<String> shown(Json layout) => <String>{
    for (final List<String> place in _places(layout, <String>{}))
      ...place.where((String key) => pack.files.containsKey(targetPath('objects', key))).take(1),
  }.take(_most).toList();

  /// The theme that [seed] draws for every recipe of [layout], or null when each has its own.
  Json? themeOf(Json layout, int seed) => drawnByWeight(<Json>[
    if (layout['themes'] case final List<dynamic> themes)
      for (final Object? entry in themes) ...snippetEntries(pack, 'snippet/procedural-theme', entry),
  ], math.Random(seed));

  /// How worn [layout] makes its recipes in the middle, or null when each has its own wear.
  double? decayOf(Json layout) =>
      layout['decay'] == null ? null : recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay);

  /// The object [key] as [seed] makes it. [theme] and [decay] stand in for those of a recipe.
  Model model(String key, int seed, {Json? theme, double? decay}) {
    final String? file = targetPath('objects', key);
    final Uint8List? bytes = pack.files[file];
    if (file == null || bytes == null) throw FormatException('Missing $key');
    if (!file.endsWith('.json')) return FixedObject.read(bytes).model;
    final Recipe recipe = Recipe(pack.read(file));
    if (recipe.issues.isNotEmpty) throw FormatException(recipe.issues.first);
    return Growth(pack, recipe, seed, 0, theme: theme, decay: decay).model();
  }

  /// The pieces of an assembly as they join, from its start on.
  List<StructureStep> joined(Json layout, int seed, {double? decay}) => switch (layout['assembly']) {
    final Json assembly => AssemblySketch(pack, seed, drawer(layout, seed, decay: decay)).steps(assembly),
    _ => const <StructureStep>[],
  };

  /// One object of each entry in rows, or an assembly with its pieces joined, until Iris has
  /// planned the layout. [decay] stands in for the wear of the layout.
  StructureReplay sketch(Json layout, int seed, {double? decay}) {
    final List<StructureStep> assembled = joined(layout, seed, decay: decay);
    if (assembled.isNotEmpty) return StructureReplay(assembled, _outcome(assembled.length));
    final Model? Function(String key) draw = drawer(layout, seed, decay: decay);
    final List<(String, Model, StructureBox)> objects = <(String, Model, StructureBox)>[
      for (final String key in shown(layout))
        if (draw(key) case final Model model)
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

  /// The objects drawn last, and the seed, wear and theme they were drawn with.
  Map<String, Model?> _drawn = <String, Model?>{};
  (int, double?, String)? _drawnWith;

  /// Draws the objects of [layout] by their keys, with its theme and wear, each of them once.
  /// One without blocks is null.
  Model? Function(String key) drawer(Json layout, int seed, {double? decay}) {
    final Json? theme = themeOf(layout, seed);
    final double? worn = decay ?? decayOf(layout);
    final (int, double?, String) wanted = (seed, worn, jsonEncode(theme));
    if (_drawnWith != wanted) {
      _drawnWith = wanted;
      _drawn = <String, Model?>{};
    }
    final Map<String, Model?> drawn = _drawn;
    return (String key) => drawn.putIfAbsent(key, () {
      try {
        final Model found = model(key, seed, theme: theme, decay: worn);
        return found.voxels.isEmpty ? null : found;
      } on FormatException {
        return null;
      }
    });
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
