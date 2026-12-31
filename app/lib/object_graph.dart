import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'iris_engine.dart' show WarpMode, WarpRegion, ModifierMath, ParamOperation;
import 'pack_kinds.dart' show words;
import 'noise_designer_layout.dart';
import 'pack.dart';
import 'recipes.dart';
import 'schema.dart';

enum ObjectNodeKind { param, part, assembly, noise, warp, material, rule, result }

/// The slider sends each intermediate position, including repeats after rounding.
/// Keep every change visible, but undo one continuous adjustment in a single step.
class WarpSliderEdits {
  (String, int, String)? _slider;
  Pack? _last;
  final _idle = Stopwatch();

  void handle(History history, String file, List<dynamic> trail, num value) {
    final current = history.current;
    final root = current.read(file);
    dynamic owner = root;
    for (final step in trail.take(trail.length - 1)) {
      owner = owner[step];
    }
    if (owner[trail.last] == value) return;
    owner[trail.last] = value;
    _write(history, current, current.write(file, root), (file, -1, trail.join('.')));
  }

  void apply(History history, String file, int index, String field, num value, {bool param = false, bool formula = false}) {
    final Pack current = history.current;
    final recipe = Recipe(current.read(file));
    final Json owner = formula ? recipe.params[index]['formula'] : (param ? recipe.params : recipe.warps)[index];
    if (owner[field] == value) return;
    owner[field] = value;
    final next = current.write(file, recipe.doc);
    final slider = (
      file,
      index,
      formula
          ? 'formula.$field'
          : param
          ? 'param.$field'
          : field,
    );
    _write(history, current, next, slider);
  }

  void _write(History history, Pack current, Pack next, (String, int, String) slider) {
    if (_slider == slider && identical(_last, current) && !history.canRedo && _idle.elapsedMilliseconds < 500) {
      history.undo();
    }
    history.edit(next);
    _last = next;
    _slider = slider;
    _idle
      ..reset()
      ..start();
  }
}

/// Keys are paths into the current recipe. Graph edits always go through the
/// recipe, so there is no second representation to reconcile on save or undo.
class ObjectNode {
  final String key, title, subtitle;
  final ObjectNodeKind kind;
  final int index, ordinal;
  const ObjectNode(this.key, this.title, this.subtitle, this.kind, [this.index = -1, this.ordinal = -1]);

  bool get takesParts => kind == ObjectNodeKind.part || kind == ObjectNodeKind.assembly;
}

class ObjectGraph {
  static const double width = 112, height = 62, across = width + 28, down = height + 26;
  static const String assembly = 'assembly', result = 'result';
  final Recipe recipe;
  final Map<String, ObjectNode> nodes = {};
  final Map<String, Spot> places = {};
  final Map<String, String> links = {};
  final List<Json> warps;
  final List<(String, String)> values = [];
  final Map<String, String> byName = {};
  late final List<Json> params = recipe.params;

  void _uses(String target, Object? data) {
    for (final name in Recipe.paramsIn(data)) {
      if (byName[name] case final source?) values.add((source, target));
    }
  }

  ObjectGraph(this.recipe, {bool materials = true, Map<String, double> drawn = const {}}) : warps = recipe.warps {
    final levels = <String, int>{};
    final rows = <int, int>{};
    final left = recipe.nodes.fold(0, (int d, p) => math.max(d, p.depth)) + 2;
    for (final (index, value) in params.indexed) {
      final key = 'param$index', name = '${value['name']}';
      final operation = value['formula'] as Json? ?? const {};
      final label = (operation['enabled'] ?? ProceduralFormula.enabled) == false
          ? 'Bypassed'
          : words('${operation['operation'] ?? ProceduralFormula.operation}'.toLowerCase());
      final number = drawn[name];
      nodes[key] = ObjectNode(
        key,
        name,
        number == null ? label : '$label · ${plain(double.parse(number.toStringAsFixed(2)))}',
        ObjectNodeKind.param,
        index,
      );
      _uses(key, value);
      final level = Recipe.paramsIn(value).fold(0, (int n, id) => math.max(n, (levels[id] ?? -1) + 1));
      final row = rows[level] ?? 0;
      rows[level] = row + 1;
      levels[name] = level;
      byName[name] = key;
      places[key] = (x: level * across, y: row * down);
    }
    final furthest = levels.values.fold(0, math.max);
    for (final key in places.keys.toList()) {
      final p = places[key]!;
      places[key] = (x: p.x - (furthest + left) * across, y: p.y);
    }
    final children = <RecipePart?, List<RecipePart>>{};
    for (final part in recipe.nodes) {
      (children[part.parent] ??= []).add(part);
    }
    double row = 0;
    double branch(RecipePart? parent) {
      final List<RecipePart> parts = children[parent] ?? const [];
      if (parts.isEmpty) return row++ * down;
      final centers = <double>[];
      for (final part in parts) {
        final double top = branch(part);
        final String? role = part.data['role']?.toString();
        final String position = part.isCopy
            ? 'Copy'
            : part.option != null
            ? 'Option ${part.option! + 1}'
            : part.parent == null
            ? 'Root'
            : 'Child';
        nodes[part.key] = ObjectNode(
          part.key,
          part.name,
          (part.data['enabled'] ?? ProceduralPart.enabled) == false
              ? 'Bypassed'
              : role == null || role.isEmpty
              ? position
              : role,
          ObjectNodeKind.part,
        );
        _uses(part.key, _local(part.data));
        places[part.key] = (x: -(part.depth + 1) * across, y: top);
        links[part.key] = parent?.key ?? assembly;
        centers.add(top);
      }
      return (centers.first + centers.last) / 2;
    }

    final double top = branch(null);
    nodes[assembly] = ObjectNode(assembly, 'Parts', '${recipe.nodes.length} parts', ObjectNodeKind.assembly);
    places[assembly] = (x: 0, y: top);
    String last = assembly;
    for (final (int i, Json warp) in warps.indexed) {
      final String stage = 'warp$i', source = 'noise$i';
      final double left = across * (i + 1);
      final Object noise = warp['noise'] ?? ProceduralWarp.noise;
      final String label = noise is Json ? '${noise['expression'] ?? noise['imageMap'] ?? noise['style'] ?? IrisGeneratorStyle.style}' : '$noise';
      final mode = warp['mode'] ?? ProceduralWarp.mode;
      final field =
          mode == WarpMode.NOISE.name ||
          mode == WarpMode.ERODE.name ||
          (warp['mask'] is Json && (warp['mask']['threshold'] ?? WarpMask.threshold) > 0);
      if (field) {
        nodes[source] = ObjectNode(source, 'Noise', label, ObjectNodeKind.noise, i);
        places[source] = (x: left - across, y: top - down);
        links[source] = stage;
      }
      _uses(stage, warp);
      nodes[stage] = ObjectNode(
        stage,
        mode == WarpMode.NOISE.name ? 'Warp ${i + 1}' : words('$mode'.toLowerCase()),
        (warp['enabled'] ?? ProceduralWarp.enabled) == true
            ? mode == WarpMode.NOISE.name
                  ? 'Displace'
                  : warp['mask'] == null
                  ? 'All blocks'
                  : 'Masked'
            : 'Bypassed',
        ObjectNodeKind.warp,
        i,
      );
      places[stage] = (x: left, y: top);
      links[last] = stage;
      last = stage;
    }
    // Material chains are independent. The order within a chain is significant.
    if (materials) {
      double y = math.max(top, row * down);
      for (final (i, material) in recipe.materials.indexed) {
        if (material is! Json) continue;
        final key = 'material$i';
        final list = material['rules'] as List? ?? const [];
        final role = '${material['role']}';
        nodes[key] = ObjectNode(key, words(role), list.isEmpty ? 'Material' : '${list.length} rules', ObjectNodeKind.material, i);
        places[key] = (x: across * warps.length, y: y);
        links[key] = result;
        String next = key;
        for (final (j, rule) in list.indexed.toList().reversed) {
          if (rule is! Json) continue;
          final id = 'rule$i.$j';
          final test = rule['site'] ?? MaterialRule.site;
          final enabled = rule['enabled'] ?? MaterialRule.enabled;
          nodes[id] = ObjectNode(id, 'Rule ${j + 1}', enabled ? words('$test'.toLowerCase()) : 'Bypassed', ObjectNodeKind.rule, i, j);
          _uses(id, rule);
          places[id] = (x: across * (warps.length - list.length + j), y: y);
          links[id] = next;
          next = id;
        }
        y += down;
      }
    }
    _uses(result, {
      for (final k in ['sink', 'wear', 'decorations']) k: recipe.doc[k],
    });
    nodes[result] = const ObjectNode(result, 'Result', 'Whole model', ObjectNodeKind.result);
    links[last] = result;
    places[result] = (x: across * (warps.length + 1), y: top);
  }

  // A parent owns its own settings. Child references belong to the child node.
  static Object? _local(Object? value) => switch (value) {
    final Json data => {
      for (final e in data.entries)
        if (e.key != 'part' && e.key != 'children') e.key: _local(e.value),
    },
    final List<dynamic> list => list.map(_local).toList(),
    _ => value,
  };

  String addValue(String name, String operation) {
    if (name.trim().isEmpty || byName.containsKey(name)) throw StateError('Use a new name.');
    final List<dynamic> list = recipe.doc.putIfAbsent('params', () => <dynamic>[]);
    list.add(<String, dynamic>{
      'name': name,
      'value': ProceduralParam.value,
      'formula': <String, dynamic>{'operation': operation},
    });
    return 'param${list.length - 1}';
  }

  /// Only offer fields whose Iris schema accepts a procedural value.
  Map<String, List<dynamic>> inputs(Schemas schemas, String key) {
    final node = nodes[key]!;
    final paths = <String, List<dynamic>>{};
    void visit(List<dynamic> trail, Object? data, List<dynamic> path) {
      final form = schemas.resolve(schemas.at('procedural', recipe.doc, trail), data);
      if (form.definition == 'procedural-value') {
        paths[path.join('.')] = trail;
        return;
      }
      if (data is List) {
        for (final (i, item) in data.indexed) {
          visit([...trail, i], item, [...path, i]);
        }
      } else if (data is Json && form['properties'] is Json) {
        for (final name in (form['properties'] as Json).keys) {
          if (name == 'part' || name == 'children') continue;
          final child = schemas.resolve(schemas.property(form, name), data[name]);
          if (child.definition == 'procedural-value' || data[name] is Json || data[name] is List) {
            visit([...trail, name], data[name], [...path, name]);
          }
        }
      }
    }

    switch (node.kind) {
      case ObjectNodeKind.param:
        final p = params[node.index];
        visit(['params', node.index], p, []);
        final op = p['formula']?['operation'] ?? ProceduralFormula.operation;
        if (op == ParamOperation.VALUE.name) paths.remove('formula.b');
        if (!takesC(op)) paths.remove('formula.c');
      case ObjectNodeKind.part:
        final part = recipe.byKey(key);
        if (part.file == null) visit(part.trail, part.data, []);
      case ObjectNodeKind.warp:
        final w = warps[node.index];
        visit(['warps', node.index], w, []);
        final allowed = warpInputs(w);
        paths.removeWhere((k, _) => !allowed.contains(k));
      case ObjectNodeKind.rule:
        visit(['materials', node.index, 'rules', node.ordinal], ruleAt(node), []);
        if (ruleAt(node)['field'] == null) paths.remove('threshold');
      case ObjectNodeKind.result:
        for (final name in ['sink', 'wear', 'decorations']) {
          visit([name], recipe.doc[name], [name]);
        }
      default:
        break;
    }
    return paths;
  }

  Json ruleAt(ObjectNode node) => recipe.materials[node.index]['rules'][node.ordinal];

  String moveRule(ObjectNode node, int position) {
    final List list = recipe.materials[node.index]['rules'];
    if (position < 0 || position >= list.length) throw RangeError.index(position, list);
    list.insert(position, list.removeAt(node.ordinal));
    return 'rule${node.index}.$position';
  }

  static bool takesC(String op) =>
      {ParamOperation.SWITCH, ParamOperation.CLAMP, ParamOperation.PICK, ParamOperation.BLEND, ParamOperation.REMAP}.any((o) => o.name == op);

  static List<String> warpInputs(Json warp) {
    final mode = WarpMode.values.byName(warp['mode'] ?? ProceduralWarp.mode);
    final sphere = warp['mask']?['region'] == WarpRegion.SPHERE.name;
    final hasSpan =
        sphere ||
        !(mode == WarpMode.NOISE || mode == WarpMode.MIRROR || mode == WarpMode.EXTRUDE || mode == WarpMode.COLLAPSE || ModifierMath.cuts(mode));
    return [
      if (mode == WarpMode.NOISE || mode == WarpMode.LATTICE) ...['x', 'y', 'z'],
      if (mode == WarpMode.NOISE) 'fade' else if (mode != WarpMode.LATTICE && mode != WarpMode.MIRROR) 'amount',
      if (hasSpan) 'span',
    ];
  }

  void bind(Schemas schemas, String from, String to, String field) {
    final why = refusal(from, to);
    if (why != null || nodes[from]?.kind != ObjectNodeKind.param) throw StateError(why ?? 'Choose a value.');
    final path = inputs(schemas, to)[field];
    if (path == null) throw StateError('Choose a numeric input.');
    dynamic holder = recipe.doc;
    for (final key in path.take(path.length - 1)) {
      holder = holder[key];
    }
    final old = holder[path.last];
    holder[path.last] = <String, dynamic>{if (old is Json && old.containsKey('param')) ...old, 'param': nodes[from]!.title};
  }

  /// A connection moves a whole branch. An occupied copy or option cannot
  /// silently be overwritten. Dropping on Parts makes a branch a root.
  String? refusal(String from, String to) {
    final ObjectNode? source = nodes[from], target = nodes[to];
    if (source == null || target == null || from == to) {
      return 'Choose a different node.';
    }
    if (source.kind == ObjectNodeKind.param) {
      if (target.kind == ObjectNodeKind.param && source.index >= target.index) return 'Connect to a later value to avoid a cycle.';
      if (target.kind == ObjectNodeKind.noise || target.kind == ObjectNodeKind.material || target.kind == ObjectNodeKind.assembly) {
        return 'Choose a part, value, modifier or result.';
      }
      return null;
    }
    if (source.kind == ObjectNodeKind.part && target.takesParts) {
      final RecipePart part = recipe.byKey(from);
      if (!recipe.removable(part)) return 'Keep the required part connected.';
      if (to != assembly) {
        final RecipePart host = recipe.byKey(to);
        if (host.file != null) return 'A shared setting keeps its own children.';
        if (part.contains(host)) return 'A branch cannot grow from itself.';
      }
      return null;
    }
    if (source.kind == ObjectNodeKind.noise && target.kind == ObjectNodeKind.rule) return null;
    if (source.kind == ObjectNodeKind.rule &&
        source.index == target.index &&
        (target.kind == ObjectNodeKind.rule || target.kind == ObjectNodeKind.material)) {
      return null;
    }
    if (source.kind == ObjectNodeKind.noise && target.kind == ObjectNodeKind.warp) {
      if (!nodes.containsKey('noise${target.index}')) return 'Choose a modifier with a noise input.';
      return null;
    }
    if (source.kind == ObjectNodeKind.warp && (target.kind == ObjectNodeKind.warp || to == result)) {
      return null;
    }
    return 'Connect a part to its parent, a noise to a warp, or a warp to the next stage.';
  }

  String connect(String from, String to) {
    final String? reason = refusal(from, to);
    if (reason != null) throw StateError(reason);
    if (nodes[from]!.kind == ObjectNodeKind.param) throw StateError('Choose a value input.');
    if (links[from] == to) return from;
    final ObjectNode source = nodes[from]!, target = nodes[to]!;
    if (source.kind == ObjectNodeKind.part) {
      return recipe.move(recipe.byKey(from), to == assembly ? null : recipe.byKey(to));
    }
    if (source.kind == ObjectNodeKind.rule) {
      final List list = recipe.materials[source.index]['rules'];
      final before = target.kind == ObjectNodeKind.rule ? target.ordinal : list.length;
      return moveRule(source, before - (source.ordinal < before ? 1 : 0));
    }
    if (source.kind == ObjectNodeKind.noise && target.kind == ObjectNodeKind.rule) {
      ruleAt(target)['field'] = Schemas.copy(warps[source.index]['noise'] ?? ProceduralWarp.noise);
      return target.key;
    }
    if (source.kind == ObjectNodeKind.noise) {
      final Json a = warps[source.index], b = warps[target.index];
      final Object first = a['noise'] ?? Schemas.copy(ProceduralWarp.noise)!;
      a['noise'] = b['noise'] ?? Schemas.copy(ProceduralWarp.noise);
      b['noise'] = first;
      return 'noise${target.index}';
    }
    final int before = to == result ? warps.length : target.index;
    return reorder(source.index, before - (source.index < before ? 1 : 0));
  }

  String reorder(int from, int to) {
    final List<dynamic> list = recipe.doc['warps'];
    list.insert(to, list.removeAt(from));
    return 'warp$to';
  }

  String addWarp([String mode = ProceduralWarp.mode]) {
    if (warps.length >= PackLimits.MAX_PROCEDURAL_WARPS) {
      throw StateError('Too many warps.');
    }
    final List<dynamic> list = recipe.doc.putIfAbsent('warps', () => <dynamic>[]);
    list.add(<String, dynamic>{if (mode == ProceduralWarp.mode) 'noise': Schemas.copy(ProceduralWarp.noise) else 'mode': mode});
    return 'warp${list.length - 1}';
  }

  String removeWarp(int i) {
    final List<dynamic> list = recipe.doc['warps'];
    list.removeAt(i);
    if (list.isNotEmpty) return 'warp${math.min(i, list.length - 1)}';
    recipe.doc.remove('warps');
    return assembly;
  }
}
