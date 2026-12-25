import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'expression.dart';
import 'noise_designer.dart';
import 'noise_grid.dart';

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

/// Samples every node of a graph from the samples of the nodes before it. A
/// field is kept until the graph no longer has it, so an edit only samples the
/// nodes behind it again.
class DesignFields {
  /// The noise of a style of Iris.
  final Sample Function(Object? style) noise;
  DesignFields(this.noise);

  final Map<Object, int> _keys = <Object, int>{};
  final Map<int, NodeField> _fields = <int, NodeField>{};
  final List<_Task> _waiting = <_Task>[];
  Map<int, int> _now = const <int, int>{};

  bool get busy => _waiting.isNotEmpty;

  /// The samples of node [id], or null while they are not there.
  NodeField? operator [](int id) => _fields[_now[id]];

  /// Samples [design] from now on, or only what [only] is made of. [inputs]
  /// gives what a style depends on besides its own settings. A field with fewer
  /// samples than [size] is shown until the finer one is there.
  void follow(Design design, DesignArea area, Object Function(Object? style) inputs, int size, {Iterable<int>? only}) {
    if (_keys.length > 6000) {
      _keys.clear();
      _fields.clear();
    }
    final Map<int, int> keys = <int, int>{};
    final List<_Task> tasks = <_Task>[];
    int visit(int id) {
      if (keys[id] case final int known) return known;
      final DesignNode node = design[id];
      final List<Object> feeds = <Object>[
        for (final Feed feed in node.feeds)
          feed is Wire ? visit(feed.from) : (feed as Level).value.toString(),
      ];
      final Object own = switch (node.kind) {
        Sources.noise => (jsonEncode(node.style), inputs(node.style)),
        Sources.number => node.number,
        Sources.engine || Sources.stream => node.name,
        _ => node.form,
      };
      final int key = _keys[(node.kind.id, feeds.join(' '), own, area)] ??= _keys.length;
      keys[id] = key;
      if (_fields[key]?.covers(size) != true && tasks.every((_Task task) => task.key != key)) {
        tasks.add(_waiting.where((_Task task) => task.key == key && task.size == size).firstOrNull ??
            _Task(this, design, node, key, <int>[
              for (final Feed feed in node.feeds) feed is Wire ? keys[feed.from]! : -1,
            ], area, size));
      }
      return key;
    }

    (only ?? design.nodes.keys).forEach(visit);
    _waiting
      ..clear()
      ..addAll(tasks);
    _now = keys;
    if (_fields.length > 3 * keys.length + 60) {
      final Set<int> wanted = keys.values.toSet();
      _fields.removeWhere((int key, NodeField field) => !wanted.contains(key));
    }
  }

  /// Samples for about [milliseconds]. True when a field got ready.
  bool work(int milliseconds) {
    final Stopwatch clock = Stopwatch()..start();
    bool ready = false;
    while (_waiting.isNotEmpty && clock.elapsedMilliseconds < milliseconds) {
      final _Task task = _waiting.first;
      final NodeField? field = task.run(clock, milliseconds);
      if (field == null) return ready;
      _waiting.removeAt(0);
      _fields[task.key] = field;
      ready = true;
    }
    return ready;
  }
}

class _Task {
  final DesignFields fields;
  final Design design;
  final DesignNode node;
  final int key;
  final List<int> inputs;
  final DesignArea area;
  final int size;
  late final Float32List _data = Float32List(size * size);
  Sample? _source;
  int _row = 0, _column = 0;
  _Task(this.fields, this.design, this.node, this.key, this.inputs, this.area, this.size);

  /// Null while rows are missing.
  NodeField? run(Stopwatch clock, int milliseconds) {
    for (final int input in inputs) {
      if (fields._fields[input] case NodeField(grid: null, :final String problem)) return NodeField.failed(problem);
    }
    try {
      final Sample source = _source ??= _open();
      while (_row < size) {
        final double z = area.z + (_row - size ~/ 2) * area.span / size;
        for (_column = 0; _column < size; _column++) {
          _data[_row * size + _column] = source(area.x + (_column - size ~/ 2) * area.span / size, z);
        }
        if (++_row < size && clock.elapsedMilliseconds >= milliseconds) return null;
      }
      return NodeField(NoiseGrid(_data, size));
    } on FormatException catch (error) {
      return NodeField.failed(error.message);
    }
  }

  Sample _open() {
    switch (node.kind) {
      case Sources.noise:
        return fields.noise(node.style);
      case Sources.number:
        return (double x, double z) => node.number;
      case Sources.engine || Sources.stream:
        throw const FormatException('Needs a world');
    }
    final Map<String, Sample> called = <String, Sample>{};
    if (node.kind.pattern != null) {
      if (node.feeds.first case Wire(:final int from)) {
        called['f'] = fields.noise(design[from].style);
      } else {
        return (double x, double z) => 0;
      }
    }
    return Formula(node.kind.isSource ? node.kind.formulas.first : node.kind.formulas[node.form], <String, Sample>{
      for (final (int i, Port port) in node.kind.ports.indexed)
        if (port is! PatternPort)
          port.key: switch (node.feeds[i]) {
            Level(:final double value) => (double x, double z) => value,
            Wire() => _reader(fields._fields[inputs[i]]!.grid!),
          },
    }, (double x, double z) => -1, called).parse();
  }

  /// [grid] may have been sampled more finely.
  Sample _reader(NoiseGrid grid) {
    final int step = grid.size ~/ size;
    return (double x, double z) => grid.data[(_row * grid.size + _column) * step];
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
