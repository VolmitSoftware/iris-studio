import 'dart:async';
import 'dart:convert';

import 'atlas.dart' show Json;
import 'noise_designer.dart';
import 'noise_grid.dart';
import 'sketches.dart';

/// The part of the world that all nodes are sampled over.
typedef DesignArea = ({int x, int z, double span});

/// The samples of one node, or why there are none.
class NodeField {
  final NoiseGrid? grid;
  final String problem;
  const NodeField(this.grid) : problem = '';
  const NodeField.failed(this.problem) : grid = null;

  /// Whether it has at least [size] samples along each side.
  bool covers(int size) => switch (grid) {
    final NoiseGrid grid? => grid.size >= size,
    null => true,
  };
}

typedef _Task = ({Object key, Json document, DesignArea area, int size});

/// Samples every node of a graph as if it were the result. A field is kept until the graph no longer has it, so an
/// edit only samples the nodes behind it again.
class DesignFields {
  static const int _lanes = 3;

  /// Samples a [document] of Iris.
  final SketchJob<NoiseGrid> Function(Json document, DesignArea area, int size) sample;

  /// Called for every field that is there.
  final void Function() ready;
  DesignFields(this.sample, this.ready);

  final Map<Object, NodeField> _fields = <Object, NodeField>{};
  final Map<Object, ({int size, SketchJob<NoiseGrid> job})> _running = <Object, ({int size, SketchJob<NoiseGrid> job})>{};
  List<_Task> _waiting = <_Task>[];
  Map<int, Object> _now = const <int, Object>{};

  bool get busy => _waiting.isNotEmpty || _running.isNotEmpty;

  /// The samples of node [id], or null while they are not there.
  NodeField? operator [](int id) => _fields[_now[id]];

  /// Samples [design] from now on. [inputs] gives what a style depends on besides its own settings. A field with
  /// fewer samples than [size] is shown until the finer one is there.
  void follow(Design design, DesignArea area, Object Function(Object? style) inputs, int size) {
    final Map<int, Object> keys = <int, Object>{};
    final Map<Object, _Task> tasks = <Object, _Task>{};
    for (final int id in design.nodes.keys) {
      final Json document = design.write(of: id);
      final Object key = keys[id] = (
        jsonEncode(document),
        area,
        Object.hashAll(<Object>[
          for (final int node in design.behind(id))
            if (design[node].style case final Object style?) inputs(style),
        ]),
      );
      if (_fields[key]?.covers(size) == true) continue;
      if (needsWorld(design, id)) {
        _fields[key] = const NodeField.failed('Needs a world');
      } else {
        tasks[key] = (key: key, document: document, area: area, size: size);
      }
    }
    _now = keys;
    for (final MapEntry<Object, ({int size, SketchJob<NoiseGrid> job})> known in _running.entries.toList()) {
      if (tasks[known.key]?.size == known.value.size) {
        tasks.remove(known.key);
      } else {
        _running.remove(known.key);
        known.value.job.cancel();
      }
    }
    _waiting = tasks.values.toList();
    if (_fields.length > 3 * keys.length + 60) {
      final Set<Object> wanted = keys.values.toSet();
      _fields.removeWhere((Object key, NodeField field) => !wanted.contains(key));
    }
    _next();
  }

  void stop() {
    _waiting = <_Task>[];
    for (final ({int size, SketchJob<NoiseGrid> job}) known in _running.values) {
      known.job.cancel();
    }
    _running.clear();
  }

  void _next() {
    while (_waiting.isNotEmpty && _running.length < _lanes) {
      unawaited(_run(_waiting.removeAt(0)));
    }
  }

  Future<void> _run(_Task task) async {
    final SketchJob<NoiseGrid> job = sample(task.document, task.area, task.size);
    _running[task.key] = (size: task.size, job: job);
    NodeField? field;
    try {
      field = NodeField(await job.result);
    } on SketchCancelled {
      field = null;
    } on FormatException catch (error) {
      field = NodeField.failed(error.message);
    } on Object catch (error) {
      field = NodeField.failed('$error');
    }
    if (!identical(_running[task.key]?.job, job)) return;
    _running.remove(task.key);
    if (field != null) _fields[task.key] = field;
    _next();
    ready();
  }
}

/// Whether Iris only knows the value of [id] in a world.
bool needsWorld(Design design, int id) => design
    .behind(id)
    .any((int node) => design[node].kind == Sources.engine || design[node].kind == Sources.stream);

/// Whether [style] names other files of the pack.
bool readsFiles(Object? style) =>
    style is String ||
    style is Json &&
        (style['expression'] != null || style['imageMap'] != null || style['fracture'] != null && readsFiles(style['fracture']));
