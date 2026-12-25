/// Keeps the leaves of an object from falling off in Minecraft. A leaf stays while a log is
/// within six leaves of it, so branches grow to those that have none.
library;

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'block_file.dart' show fullBlock;
import 'java_numbers.dart';
import 'materials.dart' show inlineStates;
import 'object_file.dart';

/// How far a branch goes unless somebody says otherwise.
const int leafReach = 12;

/// How many leaves away a log still holds one.
const int _held = 6;

/// A block that holds leaves: what Minecraft has in the tag prevents_nearby_leaf_decay, and the
/// logs of mods by the same names.
bool isLog(String state) {
  final String block = fullBlock(state).split('[').first;
  return block.endsWith('_log') ||
      block.endsWith('_wood') ||
      block.endsWith('_hyphae') ||
      const <String>{
        'minecraft:crimson_stem',
        'minecraft:stripped_crimson_stem',
        'minecraft:warped_stem',
        'minecraft:stripped_warped_stem',
      }.contains(block);
}

/// A block that falls off without a log. Leaves of Minecraft go by their name, because a file can
/// leave out states with their usual value.
bool isLeaf(String state) {
  final String block = fullBlock(state);
  if (block.startsWith('minecraft:') && block.split('[').first.endsWith('_leaves')) return true;
  final Map<String, String> states = inlineStates(block);
  return states.containsKey('distance') && states.containsKey('persistent');
}

/// The seed of the branches for the object with this [key].
Long leafSeed(String key) {
  Long hash = const Long(0xcbf29ce4, 0x84222325);
  for (final int unit in key.codeUnits) {
    hash = (hash ^ Long(0, unit)) * const Long(0x100, 0x1b3);
  }
  return hash;
}

/// What became of the leaves of an object.
class LeafFix {
  /// All leaves, those that no log reaches, and how many of those are left.
  final int leaves, unreached, left;

  /// Leaves that Minecraft drops as they are saved. Those near a log are among them when their
  /// state says that there is none.
  final int falling;
  final int branches;

  /// The blocks of the branches: in empty places, and in the place of a leaf.
  final int added, turned;

  /// Leaves with another distance or another persistent than before.
  final int marked;

  /// The object file with all of this in it, or the one before when no fix is [needed].
  final Uint8List object;
  const LeafFix(
    this.object, {
    this.leaves = 0,
    this.unreached = 0,
    this.left = 0,
    this.falling = 0,
    this.branches = 0,
    this.added = 0,
    this.turned = 0,
    this.marked = 0,
  });

  /// For the way back from a worker.
  LeafFix.of(this.object, List<int> counts)
    : leaves = counts[0],
      unreached = counts[1],
      left = counts[2],
      falling = counts[3],
      branches = counts[4],
      added = counts[5],
      turned = counts[6],
      marked = counts[7];
  List<int> get counts => <int>[leaves, unreached, left, falling, branches, added, turned, marked];

  int get wood => added + turned;

  /// Whether the object has a problem that can be solved. Another distance alone changes nothing
  /// in the game.
  bool get needed => wood + falling > 0;
}

/// Grows branches to the leaves of [bytes] that no log reaches, up to [reach] blocks from the
/// next log, or any distance with 0. Then each leaf says how far its log is. Those that are
/// still without one never fall off. All other blocks stay.
LeafFix fixLeaves(Uint8List bytes, Long seed, {int reach = leafReach}) {
  final _Tree tree = _Tree(ObjectFile.read(bytes));
  if (tree.leaves.isEmpty) return LeafFix(bytes);
  final int unreached = tree.unreached, falling = tree.falling;
  if (tree.wood.isNotEmpty) {
    for (final (int number, List<int> group) in tree.groups().indexed) {
      tree.grow(group, seed ^ (Long.of(number) * const Long(0x9e3779b9, 0x7f4a7c15)), reach);
    }
  }
  final bool needed = falling + tree.branches > 0;
  final int left = tree.unreached, marked = needed ? tree.mark() : 0;
  return LeafFix(
    needed ? tree.object().write() : bytes,
    leaves: tree.leaves.length,
    unreached: unreached,
    left: left,
    falling: falling,
    branches: tree.branches,
    added: tree.added,
    turned: tree.turned,
    marked: marked,
  );
}

/// The place of a block as one number, which sorts by x, then y, then z.
int _place(int x, int y, int z) => ((x + _middle) * _span + y + _middle) * _span + z + _middle;
const int _span = 0x20000, _middle = 0x10000;
int _xOf(int place) => place ~/ (_span * _span) - _middle;
int _yOf(int place) => place ~/ _span % _span - _middle;
int _zOf(int place) => place % _span - _middle;

/// From a place to the six beside it.
const List<int> _sides = <int>[_span * _span, -_span * _span, _span, -_span, 1, -1];

/// Java rounds a half up, also below zero.
int _round(double value) {
  final int low = value.floor();
  return value - low >= .5 ? low + 1 : low;
}

/// [state] with [values] in the place of its own.
String _with(String state, Map<String, String> values) {
  final Map<String, String> all = SplayTreeMap<String, String>.of(<String, String>{...inlineStates(state), ...values});
  return '${state.split('[').first}[${<String>[for (final MapEntry<String, String> each in all.entries) '${each.key}=${each.value}'].join(',')}]';
}

class _Tree {
  /// What stands at a place where no leaf is. A leaf has its number there.
  static const int _log = -1, _other = -2;

  /// A group gets at least this many tendrils. Two in a row without a block end them.
  static const int _tendrils = 24, _stalls = 2;

  final ObjectFile file;
  final List<String> palette;
  final Int16List _cells;
  final Map<int, int> _at = HashMap<int, int>();

  /// The places of the leaves in their order, and where [_cells] has them.
  final List<int> leaves = <int>[];
  late final Int32List _cellOf;

  /// Six numbers for each leaf: the leaves beside it, or -1.
  late final Int32List _beside;

  /// The steps to the next log. 0 for none within reach, [_gone] for a leaf that is wood now.
  late final Uint8List _steps;
  static const int _gone = 255;
  final List<int> wood = <int>[];

  /// The wood in places that were empty, as in [_cells].
  final List<int> _grown = <int>[];
  int branches = 0, added = 0, turned = 0;
  int _lowX = _middle, _lowY = _middle, _lowZ = _middle, _highX = -_middle, _highY = -_middle, _highZ = -_middle;

  _Tree(this.file) : palette = file.palette.toList(), _cells = Int16List.fromList(file.cells) {
    final List<int> kinds = <int>[for (final String state in palette) isLog(state) ? _log : isLeaf(state) ? 0 : _other];
    if (!kinds.contains(0)) return;
    final Map<int, int> cellAt = HashMap<int, int>();
    for (int i = 0; i < _cells.length; i += 4) {
      final int x = _cells[i], y = _cells[i + 1], z = _cells[i + 2];
      cellAt[_place(x, y, z)] = i;
      _lowX = math.min(_lowX, x);
      _lowY = math.min(_lowY, y);
      _lowZ = math.min(_lowZ, z);
      _highX = math.max(_highX, x);
      _highY = math.max(_highY, y);
      _highZ = math.max(_highZ, z);
    }
    cellAt.forEach((int place, int cell) {
      final int kind = kinds[_cells[cell + 3]];
      _at[place] = kind;
      if (kind == 0) leaves.add(place);
      if (kind == _log) wood.add(place);
    });
    leaves.sort();
    _cellOf = Int32List(leaves.length);
    for (int leaf = 0; leaf < leaves.length; leaf++) {
      _at[leaves[leaf]] = leaf;
      _cellOf[leaf] = cellAt[leaves[leaf]]!;
    }
    _beside = Int32List(leaves.length * 6);
    _steps = Uint8List(leaves.length);
    final Queue<int> next = Queue<int>();
    for (int leaf = 0; leaf < leaves.length; leaf++) {
      for (int side = 0; side < 6; side++) {
        final int beside = _at[leaves[leaf] + _sides[side]] ?? _other;
        _beside[leaf * 6 + side] = math.max(beside, -1);
        if (beside == _log && _steps[leaf] == 0) {
          _steps[leaf] = 1;
          next.add(leaf);
        }
      }
    }
    _spread(next);
  }

  int get unreached => _steps.where((int steps) => steps == 0).length;

  int get falling {
    final List<Map<String, String>> states = file.palette.map(inlineStates).toList();
    int count = 0;
    for (int leaf = 0; leaf < leaves.length; leaf++) {
      final Map<String, String> its = states[file.cells[_cellOf[leaf] + 3]];
      if (its['persistent'] != 'true' && (_steps[leaf] == 0 || (its['distance'] ?? '7') == '7')) count++;
    }
    return count;
  }

  /// Hands the steps of the leaves in [next] on to those around them.
  void _spread(Queue<int> next) {
    while (next.isNotEmpty) {
      final int leaf = next.removeFirst(), steps = _steps[leaf] + 1;
      if (steps > _held) continue;
      for (int i = leaf * 6; i < leaf * 6 + 6; i++) {
        final int beside = _beside[i];
        if (beside < 0 || _steps[beside] == _gone || _steps[beside] > 0 && _steps[beside] <= steps) continue;
        _steps[beside] = steps;
        next.add(beside);
      }
    }
  }

  /// The leaves without a log, those that touch each other together.
  List<List<int>> groups() {
    final Uint8List known = Uint8List(leaves.length);
    final List<List<int>> groups = <List<int>>[];
    for (int first = 0; first < leaves.length; first++) {
      if (_steps[first] > 0 || known[first] > 0) continue;
      known[first] = 1;
      final List<int> group = <int>[first];
      for (int i = 0; i < group.length; i++) {
        for (int side = group[i] * 6; side < group[i] * 6 + 6; side++) {
          final int beside = _beside[side];
          if (beside < 0 || _steps[beside] > 0 || known[beside] > 0) continue;
          known[beside] = 1;
          group.add(beside);
        }
      }
      groups.add(group..sort());
    }
    return groups;
  }

  /// The most common state of the most common wood of the object.
  late final String _bark = () {
    final Map<String, int> blocks = <String, int>{}, states = <String, int>{};
    final Int32List counts = Int32List(file.palette.length);
    for (int i = 0; i < file.cells.length; i += 4) {
      if (_at[_place(file.cells[i], file.cells[i + 1], file.cells[i + 2])] == _log) counts[file.cells[i + 3]]++;
    }
    for (final (int id, String state) in file.palette.indexed) {
      if (counts[id] == 0 || !isLog(state)) continue;
      final String block = state.split('[').first;
      blocks[block] = (blocks[block] ?? 0) + counts[id];
      states[state] = (states[state] ?? 0) + counts[id];
    }
    String most(Map<String, int> counts) => counts.keys.reduce(
      (String a, String b) => counts[b]! > counts[a]! || counts[b] == counts[a] && b.compareTo(a) < 0 ? b : a,
    );
    final String block = most(blocks);
    return most(states..removeWhere((String state, _) => state.split('[').first != block));
  }();

  late final Map<String, int> _ids = <String, int>{for (final (int id, String state) in palette.indexed.toList().reversed) state: id};
  int _id(String state) => _ids.putIfAbsent(state, () {
    palette.add(state);
    return palette.length - 1;
  });

  /// The bark along x, y and z. Steps that also go up or down count as such.
  late final List<int> _barks = <int>[
    for (final String axis in const <String>['x', 'y', 'z'])
      _id(_bark.contains('axis=') || fullBlock(_bark).startsWith('minecraft:') ? _with(_bark, <String, String>{'axis': axis}) : _bark),
  ];

  late _Gaps _gaps;

  /// Grows branches to one of the [groups].
  void grow(List<int> group, Long seed, int reach) {
    _gaps = _Gaps(this, group);
    if (reach > 0 && _gaps.least > reach) return;
    final int most = math.max(_tendrils, group.length ~/ 8);
    for (int tendril = 0, stalls = 0; tendril < most && stalls < _stalls; tendril++) {
      final int target = _gaps.farthest;
      if (target < 0) return;
      final int before = added + turned;
      _tendril(_gaps.woodOf(target), leaves[group[target]], JavaRandom(seed + Long.of(tendril)));
      if (added + turned > before) {
        branches++;
        stalls = 0;
      } else {
        stalls++;
      }
    }
    for (final int target in _gaps.nearestFirst()) {
      if (_steps[group[target]] > 0) continue;
      final int before = added + turned;
      _connect(_gaps.woodOf(target), group[target]);
      if (added + turned > before) branches++;
    }
  }

  /// Winds from the wood at [from] to a spot shortly before the leaf at [to].
  void _tendril(int from, int to, JavaRandom random) {
    final int x = _xOf(from), y = _yOf(from), z = _zOf(from);
    final double dx = (_xOf(to) - x).toDouble(), dy = (_yOf(to) - y).toDouble(), dz = (_zOf(to) - z).toDouble();
    final double length = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (length < 1) return;
    final _Way along = (x: dx / length, y: dy / length, z: dz / length);
    _Way side = _cross(along, (x: 0, y: 1, z: 0));
    if (_length(side) < .05) side = _cross(along, (x: 1, y: 0, z: 0));
    final double width = _length(side);
    side = (x: side.x / width, y: side.y / width, z: side.z / width);
    final _Way up = _cross(along, side);

    final double swing = math.min(1.6, length / 5);
    final double twist = (1.25 + random.nextDouble()) * math.pi;
    final double phase = random.nextDouble() * 2 * math.pi;
    final double hand = random.nextBool() ? 1 : -1;
    final double reach = math.max(1, length - 3);
    final int steps = (reach * 2).ceil();
    int atX = x, atY = y, atZ = z;
    for (int i = 1; i <= steps; i++) {
      final double arc = reach * i / steps;
      final double wide = swing * math.sin(math.pi * (arc / reach)), turn = phase + hand * twist * (arc / length);
      final double aside = wide * math.cos(turn), above = wide * math.sin(turn);
      final int nextX = _round(x + along.x * arc + side.x * aside + up.x * above).clamp(_lowX, _highX);
      final int nextY = _round(y + along.y * arc + side.y * aside + up.y * above).clamp(_lowY, _highY);
      final int nextZ = _round(z + along.z * arc + side.z * aside + up.z * above).clamp(_lowZ, _highZ);
      while (atX != nextX || atY != nextY || atZ != nextZ) {
        final int stepX = (nextX - atX).sign, stepY = (nextY - atY).sign, stepZ = (nextZ - atZ).sign;
        _put(atX += stepX, atY += stepY, atZ += stepZ, stepX, stepY, stepZ);
      }
    }
  }

  /// Goes from the wood at [from] to the [leaf], through other leaves where it can, until a log
  /// reaches it.
  void _connect(int from, int leaf) {
    final int toX = _xOf(leaves[leaf]), toY = _yOf(leaves[leaf]), toZ = _zOf(leaves[leaf]);
    int x = _xOf(from), y = _yOf(from), z = _zOf(from);
    while (_steps[leaf] == 0) {
      int stepX = (toX - x).sign, stepY = (toY - y).sign, stepZ = (toZ - z).sign;
      if (stepX == 0 && stepY == 0 && stepZ == 0) return;
      // The last step does not go around a corner.
      if (x + stepX == toX && y + stepY == toY && z + stepZ == toZ) {
        if (stepX != 0) stepY = 0;
        if (stepX != 0 || stepY != 0) stepZ = 0;
      }
      for (final (int wayX, int wayY, int wayZ) in <(int, int, int)>[(stepX, stepY, stepZ), (stepX, 0, 0), (0, stepY, 0), (0, 0, stepZ)]) {
        final int through = _at[_place(x + wayX, y + wayY, z + wayZ)] ?? _other;
        if (through < 0 || through == leaf) continue;
        (stepX, stepY, stepZ) = (wayX, wayY, wayZ);
        break;
      }
      _put(x += stepX, y += stepY, z += stepZ, stepX, stepY, stepZ);
    }
  }

  /// Puts wood in an empty place or in the place of a leaf.
  void _put(int x, int y, int z, int stepX, int stepY, int stepZ) {
    final int place = _place(x, y, z), here = _at[place] ?? leaves.length;
    if (here < 0) return;
    final int bark = _barks[stepY != 0 ? 1 : stepX != 0 ? 0 : 2];
    if (here < leaves.length) {
      _cells[_cellOf[here] + 3] = bark;
      _steps[here] = _gone;
      turned++;
    } else {
      _grown.addAll(<int>[x, y, z, bark]);
      added++;
    }
    _at[place] = _log;
    wood.add(place);
    _gaps.add(place);
    final Queue<int> next = Queue<int>();
    for (final int side in _sides) {
      final int beside = _at[place + side] ?? _other;
      if (beside < 0 || _steps[beside] == 1) continue;
      _steps[beside] = 1;
      next.add(beside);
    }
    _spread(next);
  }

  /// Writes into each leaf how far its log is. Returns how many leaves that changes.
  int mark() {
    final Map<(int, int), int> known = <(int, int), int>{};
    int marked = 0;
    for (int leaf = 0; leaf < leaves.length; leaf++) {
      final int steps = _steps[leaf], cell = _cellOf[leaf] + 3, before = _cells[cell];
      if (steps == _gone) continue;
      final int after = known[(before, steps)] ??= () {
        final Map<String, String> wanted = <String, String>{'distance': '${steps == 0 ? 7 : steps}', 'persistent': '${steps == 0}'};
        final Map<String, String> states = inlineStates(palette[before]);
        return wanted.entries.every((MapEntry<String, String> each) => states[each.key] == each.value) ? before : _id(_with(palette[before], wanted));
      }();
      if (after == before) continue;
      _cells[cell] = after;
      marked++;
    }
    return marked;
  }

  ObjectFile object() => ObjectFile(
    file.width,
    file.height,
    file.depth,
    palette,
    Int16List(_cells.length + _grown.length)
      ..setAll(0, _cells)
      ..setAll(_cells.length, _grown),
    file.tiles,
  );
}

typedef _Way = ({double x, double y, double z});
_Way _cross(_Way a, _Way b) => (x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x);
double _length(_Way way) => math.sqrt(way.x * way.x + way.y * way.y + way.z * way.z);

/// How far the wood is from each leaf of a group, and which wood is the nearest.
class _Gaps {
  final _Tree tree;
  final List<int> group;
  final Int32List _x, _y, _z, _gaps;
  final Float64List _squares, _woods;
  _Gaps(this.tree, this.group)
    : _x = Int32List(group.length),
      _y = Int32List(group.length),
      _z = Int32List(group.length),
      _gaps = Int32List(group.length)..fillRange(0, group.length, 0x7fffffff),
      _squares = Float64List(group.length)..fillRange(0, group.length, double.infinity),
      _woods = Float64List(group.length) {
    for (final (int i, int leaf) in group.indexed) {
      final int place = tree.leaves[leaf];
      _x[i] = _xOf(place);
      _y[i] = _yOf(place);
      _z[i] = _zOf(place);
    }
    tree.wood.forEach(add);
  }

  void add(int place) {
    final int woodX = _xOf(place), woodY = _yOf(place), woodZ = _zOf(place);
    for (int i = 0; i < group.length; i++) {
      final int x = (_x[i] - woodX).abs(), y = (_y[i] - woodY).abs(), z = (_z[i] - woodZ).abs();
      final int gap = x > y ? (x > z ? x : z) : (y > z ? y : z);
      if (gap < _gaps[i]) _gaps[i] = gap;
      final double square = (x * x + y * y + z * z).toDouble();
      if (square < _squares[i] || square == _squares[i] && place < _woods[i]) {
        _squares[i] = square;
        _woods[i] = place.toDouble();
      }
    }
  }

  int get least => _gaps.reduce(math.min);

  /// The leaf without a log that is the farthest from wood, or -1 when all have one.
  int get farthest {
    int found = -1;
    for (int i = 0; i < group.length; i++) {
      if (tree._steps[group[i]] == 0 && (found < 0 || _gaps[i] > _gaps[found])) found = i;
    }
    return found;
  }

  int woodOf(int leaf) => _woods[leaf].toInt();

  /// As they are now. The order does not follow later wood.
  List<int> nearestFirst() {
    final Int32List now = Int32List.fromList(_gaps);
    return <int>[
      for (int i = 0; i < group.length; i++)
        if (tree._steps[group[i]] == 0) i,
    ]..sort((int a, int b) => now[a] != now[b] ? now[a].compareTo(now[b]) : a.compareTo(b));
  }
}
