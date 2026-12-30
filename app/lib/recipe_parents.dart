import 'dart:collection';

import 'atlas.dart' show Json;
import 'iris_engine.dart' show ParamOperation;
import 'iris_values.dart';
import 'preview.dart';
import 'recipes.dart';
import 'schema.dart';

/// Cross only independent draws. Derived values still follow their dependencies,
/// so a change in height can still move a window or the start of a roof.
class RecipeParents {
  final Map<(int, int), Map<String, double>> saved = {};

  void toggle((int, int) key, Map<String, double> values) {
    if (saved.remove(key) != null) return;
    if (saved.length == 2) saved.remove(saved.keys.first);
    saved[key] = Map.of(values);
  }

  bool eligible(Json param) {
    final op = param['formula']?['operation'] ?? ProceduralFormula.operation;
    return Recipe.paramsIn(param).isEmpty &&
        [ParamOperation.VALUE, ParamOperation.PICK, ParamOperation.TRIANGLE].any((item) => item.name == op);
  }

  Json cross(Recipe recipe) {
    final copy = Recipe(Schemas.copy(recipe.doc));
    final sources = saved.values.toList();
    if (sources.length != 2) throw StateError('Choose two variants.');
    int i = 0;
    for (final param in copy.params.where(eligible)) {
      final name = param['name'];
      if (sources.any((s) => !s.containsKey(name))) continue;
      param['value'] = plain(sources[i++ % 2][name]!);
      param.remove('formula');
      for (final theme in copy.themes) {
        if (theme['params'] case final List<dynamic> sets) {
          sets.removeWhere((p) => p is Json && p['name'] == name);
          if (sets.isEmpty) theme.remove('params');
        }
      }
    }
    if (i < 2) throw StateError('Choose two variants with at least two independent values in common.');
    return copy.doc;
  }
}

/// Geometry checks for the sketch. Disconnected components may be intentional.
int componentCount(Model model) {
  final remaining = {for (final v in model.voxels) (v.x, v.y, v.z)};
  int count = 0;
  final search = Queue<(int, int, int)>();
  final seeds = remaining.toList();
  for (final seed in seeds) {
    if (!remaining.remove(seed)) continue;
    count++;
    search.add(seed);
    while (search.isNotEmpty) {
      final (x, y, z) = search.removeFirst();
      for (final p in [(x + 1, y, z), (x - 1, y, z), (x, y + 1, z), (x, y - 1, z), (x, y, z + 1), (x, y, z - 1)]) {
        if (remaining.remove(p)) search.add(p);
      }
    }
  }
  return count;
}
