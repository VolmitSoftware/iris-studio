import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisAssemblyLayout, IrisLayoutPiece;
import 'object_doors.dart';
import 'pack.dart';
import 'preview.dart' show Model;
import 'recipes.dart' show recipeValue;
import 'resources.dart' show targetPath;
import 'structure_replay.dart';
import 'water_config.dart' show flagOr;

/// Saved objects joined door to door, until Iris has planned an assembly.
class AssemblySketch {
  static const int _most = 36;
  final Pack pack;
  final math.Random _random;
  final Model? Function(String key) _model;
  final List<_Standing> _standing = <_Standing>[];
  final Map<String, _Shape?> _shapes = <String, _Shape?>{};
  AssemblySketch(this.pack, int seed, this._model) : _random = math.Random(seed);

  List<StructureStep> steps(Json assembly) {
    final List<_Entry> starts = _entries(assembly['start']);
    if (starts.isEmpty) return const <StructureStep>[];
    final _Entry first = _ordered(starts).first;
    final _Shape shape = first.shapes[_random.nextInt(first.shapes.length)];
    final _Standing start = _Standing(shape, (x: 0, y: shape.size.height ~/ 2, z: 0), 0);
    if (!flagOr(assembly['buried'], IrisAssemblyLayout.buried) || first.sink > 0) start.enter(first.sink);
    _standing.add(start);
    final int count = recipeValue(assembly['count'] ?? IrisAssemblyLayout.count, 0, fallback: IrisAssemblyLayout.count.first, random: _random).round().clamp(1, _most);
    _grow(_entries(assembly['pieces']), count);
    _cap(_entries(assembly['caps']));
    return <StructureStep>[for (final _Standing piece in _standing) piece.step];
  }

  List<_Entry> _entries(Object? list) => <_Entry>[
    for (final Object? written in list is List<dynamic> ? list : const <dynamic>[])
      for (final Json entry in snippetEntries(pack, 'snippet/layout-piece', written))
        if (<_Shape>[
          for (final Object? key in entry['place'] as List<dynamic>? ?? const <dynamic>[])
            if (key is String) ?_shapes[key] ??= _shape(key),
        ] case final List<_Shape> shapes when shapes.isNotEmpty)
          _Entry(entry, shapes),
  ];

  _Shape? _shape(String key) {
    final String? file = targetPath('objects', key);
    final ObjectSize? size = sizeOf(pack, file);
    final Model? model = size == null ? null : _model(key);
    if (size == null || model == null) return null;
    return _Shape(key, model, size, <ObjectDoor>[
      for (final ListedDoor listed in listedDoors(pack, _written(partnerOf(file!)!))) listed.door,
    ]);
  }

  Object? _written(String doors) {
    try {
      return pack.files.containsKey(doors) ? pack.read(doors)[doorType] : null;
    } on FormatException {
      return null;
    }
  }

  void _grow(List<_Entry> entries, int count) {
    final Set<_Opening> closed = <_Opening>{};
    int grown = 0;
    while (_standing.length < count) {
      final List<_Opening> open = <_Opening>[
        for (final _Standing piece in _standing) ...piece.open.where((_Opening door) => !closed.contains(door)),
      ];
      if (open.isEmpty) {
        // A door may be of use again once more pieces stand.
        if (grown == _standing.length || closed.isEmpty) return;
        grown = _standing.length;
        closed.clear();
        continue;
      }
      final _Opening at = open[_random.nextInt(open.length)];
      final double zone = _standing.length / math.max(1, count - 1);
      final int left = count - _standing.length, missing = entries.fold(0, (int sum, _Entry entry) => sum + entry.missing);
      final Iterable<_Entry> usable = entries.where(
        (_Entry entry) => entry.mayStand(zone) && (left > missing || entry.missing > 0),
      );
      final List<_Entry> order = <_Entry>[
        ..._ordered(usable.where((_Entry entry) => entry.missing > 0)),
        ..._ordered(usable.where((_Entry entry) => entry.missing == 0)),
      ];
      final bool leadsOn = open.length == 1 && left > 1;
      if (!(leadsOn && _join(at, order, doors: 2)) && !_join(at, order)) closed.add(at);
    }
  }

  void _cap(List<_Entry> entries) {
    for (final _Standing piece in _standing.toList()) {
      for (final _Opening door in piece.open.toList()) {
        _join(door, _ordered(entries.where((_Entry entry) => entry.mayStand(1))));
      }
    }
  }

  List<_Entry> _ordered(Iterable<_Entry> entries) {
    final List<_Entry> rest = entries.toList(), ordered = <_Entry>[];
    while (rest.isNotEmpty) {
      int at = _random.nextInt(rest.fold(0, (int sum, _Entry entry) => sum + entry.weight));
      ordered.add(rest.removeAt(rest.indexWhere((_Entry entry) => (at -= entry.weight) < 0)));
    }
    return ordered;
  }

  /// Puts the first of the [entries] that fits behind the door [at].
  bool _join(_Opening at, List<_Entry> entries, {int doors = 1}) {
    for (final _Entry entry in entries) {
      for (final _Shape shape in entry.shapes.toList()..shuffle(_random)) {
        if (shape.doors.length < doors) continue;
        final int first = _random.nextInt(shape.doors.length);
        for (int i = 0; i < shape.doors.length; i++) {
          final int through = (first + i) % shape.doors.length;
          final _Standing? next = _Standing.behind(at, shape, through);
          if (next == null || _standing.any((_Standing other) => next.step.bounds.meets(other.step.bounds))) continue;
          next.open.removeAt(through);
          at.piece.open.remove(at);
          _standing.add(next);
          entry.placed++;
          return true;
        }
      }
    }
    return false;
  }
}

class _Entry {
  final List<_Shape> shapes;
  final int weight, least, most, sink;
  final double from, to;
  int placed = 0;
  _Entry(Json entry, this.shapes)
    : weight = math.max(1, _whole(entry['weight'], IrisLayoutPiece.weight)),
      least = _whole(entry['min'], IrisLayoutPiece.min),
      most = _whole(entry['max'], IrisLayoutPiece.max),
      sink = _whole(entry['sink'], IrisLayoutPiece.sink),
      from = _end(entry['zone'], 0),
      to = _end(entry['zone'], 1);

  static int _whole(Object? value, int usual) => value is num ? value.round() : usual;
  static double _end(Object? zone, int at) =>
      (zone is List<dynamic> && zone.length > at && zone[at] is num ? zone[at] as num : IrisLayoutPiece.zone[at]).toDouble();

  int get missing => math.max(0, least - placed);
  bool mayStand(double zone) => zone >= from && zone <= to && (most == 0 || placed < most);
}

class _Shape {
  final String key;
  final Model model;
  final ObjectSize size;
  final List<ObjectDoor> doors;
  const _Shape(this.key, this.model, this.size, this.doors);

  /// The blocks from the lowest corner on, as the object counts them.
  StructureBox box(int x, int y, int z, int lastX, int lastY, int lastZ) {
    final GridPoint middle = (x: size.width ~/ 2, y: size.height ~/ 2, z: size.depth ~/ 2);
    return StructureBox((x: x, y: y, z: z).minus(middle), (x: lastX, y: lastY, z: lastZ).minus(middle));
  }

  StructureBox get whole => box(0, 0, 0, size.width - 1, size.height - 1, size.depth - 1);
  StructureBox opening(ObjectDoor door) => box(door.x, door.y, door.z, door.lastX, door.lastY, door.lastZ);
}

/// A door that leads on from a piece, with the way [out].
class _Opening {
  final _Standing piece;
  final ObjectDoor door;
  final StructureBox box;
  final GridPoint out;
  const _Opening(this.piece, this.door, this.box, this.out);
}

class _Standing {
  final _Shape shape;
  final StructureStep step;
  late final List<_Opening> open = <_Opening>[
    for (final ObjectDoor door in shape.doors)
      _Opening(this, door, shape.opening(door).turned(step.turn).moved(step.point), _out(door).rotate(step.turn)),
  ];
  _Standing(this.shape, GridPoint point, int turn)
    : step = StructureStep(shape.key, shape.model, point, turn: turn, bounds: shape.whole.turned(turn).moved(point));

  static GridPoint _out(ObjectDoor door) => (x: door.out.x, y: 0, z: door.out.z);

  /// [shape] wall to wall with the piece of [at], with its door [through] on the other side of that door.
  static _Standing? behind(_Opening at, _Shape shape, int through) {
    final ObjectDoor door = shape.doors[through], to = at.door;
    if (door.width != to.width || door.height != to.height || door.kind != to.kind) return null;
    final GridPoint back = (x: 0, y: 0, z: 0).minus(at.out);
    final int turn = <int>[0, 1, 2, 3].firstWhere((int quarters) => _out(door).rotate(quarters) == back);
    final StructureBox wall = at.piece.step.bounds, body = shape.whole.turned(turn), way = shape.opening(door).turned(turn);
    final GridPoint aside = at.box.min.minus(way.min);
    return _Standing(shape, (
      x: switch (at.out.x) { 1 => wall.max.x + 1 - body.min.x, -1 => wall.min.x - 1 - body.max.x, _ => aside.x },
      y: aside.y,
      z: switch (at.out.z) { 1 => wall.max.z + 1 - body.min.z, -1 => wall.min.z - 1 - body.max.z, _ => aside.z },
    ), turn);
  }

  /// Keeps the door in the front free that lies nearest to the ground, then nearest to the middle.
  void enter(int sink) {
    final List<_Opening> front = <_Opening>[for (final _Opening door in open) if (door.door.side == 'SOUTH') door]
      ..sort((_Opening a, _Opening b) {
        int height(_Opening each) => (each.door.y - sink).abs();
        int aside(_Opening each) => ((each.box.min.x + each.box.max.x) ~/ 2).abs();
        return height(a) != height(b) ? height(a) - height(b) : aside(a) - aside(b);
      });
    if (front.isNotEmpty) open.remove(front.first);
  }
}
