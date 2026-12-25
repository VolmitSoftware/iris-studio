/// Says with the doors of Iris which pieces of a structure join.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_structure_growth.dart' show leadsInside;
import 'mod_structure_pools.dart';
import 'mod_structure_template.dart';
import 'structure_replay.dart' show GridMath, GridPoint, StructureBox;

/// The kind of a door that nobody comes in through, and one that no door has.
const String exitKind = 'exit', noKind = 'none';

typedef _Way = ({PoolElement piece, TemplateJigsaw jigsaw});

const Map<GridPoint, String> _sides = <GridPoint, String>{
  (x: 0, y: 0, z: -1): 'NORTH',
  (x: 1, y: 0, z: 0): 'EAST',
  (x: 0, y: 0, z: 1): 'SOUTH',
  (x: -1, y: 0, z: 0): 'WEST',
  (x: 0, y: 1, z: 0): 'UP',
  (x: 0, y: -1, z: 0): 'DOWN',
};

/// How many quarters clockwise from the north a side is.
int _quarters(GridPoint side) => const <String>['NORTH', 'EAST', 'SOUTH', 'WEST'].indexOf(_sides[side]!);

class StructureDoors {
  final JigsawStructure structure;
  final Map<String, String> aliases;

  /// Every piece that does not only stand inside of another one, the first ones first.
  final List<PoolElement> pieces = <PoolElement>[];

  /// The pieces to start with, those that others go on from, and those that only close what is left open.
  final List<PoolElement> starts = <PoolElement>[], goingOn = <PoolElement>[], ends = <PoolElement>[];

  /// Whether some piece would have to be saved in two directions at once.
  bool clash = false;

  final Map<String, List<_Way>> _ways = <String, List<_Way>>{};

  /// What each way leads to, by its place in [_all].
  final List<_Way> _all = <_Way>[];
  final Map<_Way, Set<_Way>> _accepts = <_Way, Set<_Way>>{};
  final Map<_Way, String> _kinds = <_Way, String>{};
  final Map<String, int> _turns = <String, int>{};

  StructureDoors(this.structure, {this.aliases = const <String, String>{}}) {
    _collect();
    _join();
    _name();
    _turn();
  }

  StructurePool? _pool(String key) => structure.files.pool(aliases[key] ?? key);

  static bool _stands(PoolElement element) => !element.empty && !element.leftOut && element.template != null;

  void _collect() {
    final Map<String, PoolElement> found = <String, PoolElement>{};
    final Set<String> usual = <String>{}, last = <String>{};
    final Map<String, int> weights = <String, int>{};
    void add(PoolElement element) {
      if (found.containsKey(element.id)) return;
      found[element.id] = element;
      pieces.add(element);
      _ways[element.id] = <_Way>[
        for (final TemplateJigsaw jigsaw in element.jigsaws)
          if (!leadsInside(element.template!, jigsaw)) (piece: element, jigsaw: jigsaw),
      ];
    }

    final List<PoolElement> first = _pool(structure.startPool)?.elements.where(_stands).toList() ?? const <PoolElement>[];
    first.forEach(add);
    for (int i = 0; i < pieces.length; i++) {
      for (final _Way way in _ways[pieces[i].id]!) {
        final StructurePool? next = _pool(way.jigsaw.pool), then = next == null ? null : _pool(next.fallback);
        if (next == null || then == null) continue;
        for (final (StructurePool pool, Set<String> into) in <(StructurePool, Set<String>)>[(next, usual), (then, last)]) {
          for (final PoolElement element in pool.elements.where(_stands)) {
            add(element);
            into.add(element.id);
            weights[element.id] = math.max(weights[element.id] ?? 0, element.weight);
          }
        }
      }
    }
    final Set<String> seen = <String>{};
    starts.addAll(first.where((PoolElement element) => seen.add(element.id)));
    for (final PoolElement piece in pieces) {
      final PoolElement weighed = piece.weighing(weights[piece.id] ?? piece.weight);
      final bool single = _ways[piece.id]!.length == 1;
      if (last.contains(piece.id) && single) ends.add(weighed);
      if (usual.contains(piece.id) || last.contains(piece.id) && !single) goingOn.add(weighed);
    }
  }

  void _join() {
    for (final PoolElement piece in pieces) {
      _all.addAll(_ways[piece.id]!);
    }
    final Map<String, Set<String>> members = <String, Set<String>>{};
    Set<String> of(String key) => members.putIfAbsent(key, () {
      final StructurePool? next = _pool(key), then = next == null ? null : _pool(next.fallback);
      return next == null || then == null
          ? const <String>{}
          : <String>{for (final PoolElement element in <PoolElement>[...next.elements, ...then.elements]) if (_stands(element)) element.id};
    });
    for (final _Way exit in _all) {
      final Set<String> into = of(exit.jigsaw.pool);
      _accepts[exit] = <_Way>{
        for (final _Way entry in _all)
          if (into.contains(entry.piece.id) && _fits(exit.jigsaw, entry.jigsaw)) entry,
      };
    }
  }

  static bool _fits(TemplateJigsaw exit, TemplateJigsaw entry) =>
      exit.target == entry.name && (exit.front.y == 0 ? entry.front.y == 0 : entry.front.y == -exit.front.y);

  /// Doors that the same ways lead to are of one kind.
  void _name() {
    final Map<String, String> byUse = <String, String>{};
    final Set<String> used = <String>{exitKind, noKind};
    for (final _Way entry in _all) {
      final List<int> users = <int>[
        for (final (int i, _Way exit) in _all.indexed)
          if (_accepts[exit]!.contains(entry)) i,
      ];
      if (users.isEmpty) continue;
      _kinds[entry] = byUse.putIfAbsent('$users', () {
        final String name = entry.jigsaw.name.split(RegExp('[:/]')).last;
        String kind = name;
        for (int i = 2; !used.add(kind); i++) {
          kind = '$name-$i';
        }
        return kind;
      });
    }
  }

  /// Joints that face one way need their pieces saved so that both sides already do.
  void _turn() {
    final Map<String, List<(String, int)>> tied = <String, List<(String, int)>>{};
    for (final _Way exit in _all) {
      if (exit.jigsaw.front.y == 0 || exit.jigsaw.rollable) continue;
      for (final _Way entry in _accepts[exit]!) {
        final int difference = _quarters(exit.jigsaw.top) - _quarters(entry.jigsaw.top);
        (tied[exit.piece.id] ??= <(String, int)>[]).add((entry.piece.id, difference));
        (tied[entry.piece.id] ??= <(String, int)>[]).add((exit.piece.id, -difference));
      }
    }
    for (final PoolElement piece in pieces) {
      if (_turns.containsKey(piece.id)) continue;
      _turns[piece.id] = 0;
      for (final List<String> open = <String>[piece.id]; open.isNotEmpty;) {
        final String at = open.removeLast();
        for (final (String next, int difference) in tied[at] ?? const <(String, int)>[]) {
          final int turn = (_turns[at]! + difference) % 4;
          if (!_turns.containsKey(next)) {
            _turns[next] = turn;
            open.add(next);
          } else if (_turns[next] != turn) {
            clash = true;
          }
        }
      }
    }
  }

  /// How many quarters clockwise the object of [piece] is turned when it is saved.
  int turnOf(PoolElement piece) => _turns[piece.id] ?? 0;

  /// The doors of the object of [piece]. Joints that no other piece uses have none.
  List<Json> of(PoolElement piece) {
    final int turn = turnOf(piece);
    final StructureBox box = piece.template!.box.turned(turn);
    return <Json>[
      for (final _Way way in _ways[piece.id]!)
        if (_accepts[way]!.isNotEmpty || _kinds.containsKey(way)) _door(way, way.jigsaw.at.rotate(turn).minus(box.min), way.jigsaw.front.rotate(turn)),
    ];
  }

  Json _door(_Way way, GridPoint at, GridPoint front) {
    final String kind = _kinds[way] ?? exitKind;
    final List<String> into = <String>{for (final _Way entry in _accepts[way]!) _kinds[entry]!}.toList()..sort();
    return <String, dynamic>{
      'side': _sides[front],
      'position': <String, dynamic>{'x': at.x, 'y': at.y, 'z': at.z},
      'width': 1,
      'height': 1,
      'kind': kind,
      if (into.isEmpty) 'leadsTo': const <String>[noKind] else if (into.length > 1 || into.single != kind) 'leadsTo': into,
      if (front.y != 0 && !way.jigsaw.rollable) 'turns': false,
      'cuts': false,
    };
  }
}
