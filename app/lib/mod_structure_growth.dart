/// Joins the pieces of a structure as the game does it, on flat land.
library;

import 'dart:math' as math;

import 'mod_structure_pools.dart';
import 'mod_structure_template.dart';
import 'structure_replay.dart' show GridMath, GridPoint, StructureBox;

/// A template that stands: its corner, its clockwise quarters and the box that it keeps free.
class GrownPiece {
  final PoolElement element;
  final GridPoint corner;
  final int turn;
  final StructureBox box;

  /// How many joints it is away from the first piece, and what it stands on.
  final int depth;
  final GrownPiece? from;

  /// Whether it stands inside of the box of [from].
  final bool inside;

  /// Whether it comes from the pool for what is left over, because nothing else fitted.
  final bool closes;

  /// Whether it or anything it stands on is inside of another piece.
  late final bool furniture = inside || (from?.furniture ?? false);

  /// The jigsaw of [from] and the own one that joined.
  final TemplateJigsaw? exit, entry;

  GrownPiece(this.element, this.corner, this.turn, this.box, this.depth, {this.from, this.inside = false, this.closes = false, this.exit, this.entry});

  /// Where its blocks end up. One that follows the ground lies in it, whatever height it joined at.
  late final GridPoint stands = element.follows ? (x: corner.x, y: -1, z: corner.z) : corner;
  late final StructureBox body = element.template!.box.turned(turn).moved(stands);
}

/// The room that pieces may take: a box without what stands in it.
class _Room {
  final StructureBox whole;
  final List<StructureBox> taken = <StructureBox>[];
  _Room(this.whole);

  bool take(StructureBox box) {
    if (!holds(whole, box) || taken.any(box.meets)) return false;
    taken.add(box);
    return true;
  }
}

bool holds(StructureBox whole, StructureBox box) =>
    box.min.x >= whole.min.x && box.min.y >= whole.min.y && box.min.z >= whole.min.z &&
    box.max.x <= whole.max.x && box.max.y <= whole.max.y && box.max.z <= whole.max.z;

/// Whether [exit] leads to [entry], when they stand turned by [out] and [into] quarters.
bool attaches(TemplateJigsaw exit, int out, TemplateJigsaw entry, int into) =>
    exit.target == entry.name &&
    exit.front.rotate(out) == (x: 0, y: 0, z: 0).minus(entry.front.rotate(into)) &&
    (exit.rollable || exit.top.rotate(out) == entry.top.rotate(into));

/// Whether a piece that joins at [jigsaw] stands inside the template that has it.
bool leadsInside(StructureTemplate template, TemplateJigsaw jigsaw) => holds(template.box, _one(jigsaw.at.plus(jigsaw.front)));

StructureBox _one(GridPoint at) => StructureBox(at, at);

/// How the pieces of a structure came to stand.
class StructureGrowth {
  final List<GrownPiece> pieces = <GrownPiece>[];

  /// What the game would have placed here and a pack cannot have, by its name.
  final Map<String, int> leftOut = <String, int>{};
}

class _Open {
  final GrownPiece piece;
  final _Room room;
  final int priority;
  const _Open(this.piece, this.room, this.priority);
}

class _Grower {
  final JigsawStructure structure;
  final Map<String, String> aliases;
  final math.Random random;

  /// Whether only what stands inside of the first piece is wanted.
  final bool inner;
  final StructureGrowth growth = StructureGrowth();
  final Map<String, int> _counts = <String, int>{};
  final List<_Open> _open = <_Open>[];
  _Grower(this.structure, this.aliases, this.random, {this.inner = false});

  StructurePool? pool(String key) => structure.files.pool(aliases[key] ?? key);

  void add(GrownPiece piece, _Room room, int priority) {
    growth.pieces.add(piece);
    _counts[piece.element.id] = (_counts[piece.element.id] ?? 0) + 1;
    if (piece.depth <= structure.size) _open.add(_Open(piece, room, priority));
  }

  void run() {
    while (_open.isNotEmpty) {
      int next = 0;
      for (int i = 1; i < _open.length; i++) {
        if (_open[i].priority > _open[next].priority) next = i;
      }
      final _Open open = _open.removeAt(next);
      _extend(open.piece, open.room);
    }
  }

  List<TemplateJigsaw> _shuffled(PoolElement element) {
    final List<(int, TemplateJigsaw)> order = (element.jigsaws.toList()..shuffle(random)).indexed.toList()
      ..sort(((int, TemplateJigsaw) a, (int, TemplateJigsaw) b) => a.$2.selection != b.$2.selection ? b.$2.selection - a.$2.selection : a.$1 - b.$1);
    return <TemplateJigsaw>[for (final (_, TemplateJigsaw jigsaw) in order) jigsaw];
  }

  List<PoolElement> _drawn(StructurePool pool) =>
      <PoolElement>[for (final PoolElement element in pool.elements) for (int i = 0; i < element.weight; i++) element]..shuffle(random);

  void _extend(GrownPiece piece, _Room outer) {
    _Room? within;
    for (final TemplateJigsaw exit in _shuffled(piece.element)) {
      final StructurePool? target = pool(exit.pool), fallback = target == null ? null : pool(target.fallback);
      if (target == null || fallback == null) continue;
      final GridPoint at = exit.at.rotate(piece.turn).plus(piece.corner), next = at.plus(exit.front.rotate(piece.turn));
      final bool inside = holds(piece.box, _one(next));
      if (inner && !inside && piece.depth == 0) continue;
      final _Room room = inside ? within ??= _Room(piece.box) : outer;
      final Set<PoolElement> tried = <PoolElement>{};
      final List<PoolElement> first = piece.depth != structure.size ? _drawn(target) : const <PoolElement>[];
      for (final (int i, PoolElement element) in <PoolElement>[...first, ..._drawn(fallback)].indexed) {
        if (element.empty) break;
        if (!tried.add(element)) continue;
        if (element.most > 0 && (_counts[element.id] ?? 0) >= element.most) continue;
        if (piece.depth + 1 < element.from || piece.depth + 1 > element.to) continue;
        if (element.leftOut) {
          final String name = element.feature ?? element.parts.first.key;
          growth.leftOut[name] = (growth.leftOut[name] ?? 0) + 1;
          break;
        }
        if (_join(piece, exit, next, element, room, inside: inside, closes: i >= first.length)) break;
      }
    }
  }

  bool _join(GrownPiece piece, TemplateJigsaw exit, GridPoint next, PoolElement element, _Room room, {required bool inside, required bool closes}) {
    final StructureTemplate? template = element.template;
    if (template == null) return false;
    for (final int turn in <int>[0, 1, 2, 3]..shuffle(random)) {
      final StructureBox shape = template.box.turned(turn);
      final int stretch = structure.stretched && template.height <= 16 ? _stretch(element, turn) : 0;
      for (final TemplateJigsaw entry in _shuffled(element)) {
        if (!attaches(exit, piece.turn, entry, turn)) continue;
        GridPoint corner = next.minus(entry.at.rotate(turn));
        // Flat land puts the joint of a piece that follows the ground on the first free block.
        if (piece.element.follows || element.follows) corner = (x: corner.x, y: -entry.at.y, z: corner.z);
        StructureBox box = shape.moved(corner);
        if (stretch > 0) {
          final int top = box.min.y + math.max(stretch + 1, box.max.y - box.min.y);
          box = StructureBox(box.min, (x: box.max.x, y: math.max(box.max.y, top), z: box.max.z));
        }
        if (!room.take(box)) continue;
        add(GrownPiece(element, corner, turn, box, piece.depth + 1, from: piece, inside: inside, closes: closes, exit: exit, entry: entry), room, exit.placement);
        return true;
      }
    }
    return false;
  }

  /// The height of the largest piece that joins inside of [element].
  int _stretch(PoolElement element, int turn) {
    int most = 0;
    for (final TemplateJigsaw jigsaw in element.jigsaws) {
      if (!leadsInside(element.template!, jigsaw)) continue;
      final StructurePool? first = pool(jigsaw.pool), then = first == null ? null : pool(first.fallback);
      for (final StructurePool each in <StructurePool>[?first, ?then]) {
        for (final PoolElement element in each.elements) {
          most = math.max(most, element.template?.height ?? 0);
        }
      }
    }
    return most;
  }
}

/// The pieces of [structure] on flat land whose first free block is at the height 0.
/// Underground structures stand there with their lowest layer. It is empty when nothing starts.
/// [turn] is the direction of the first one, which is drawn otherwise.
StructureGrowth growStructure(JigsawStructure structure, math.Random random, {Map<String, String> aliases = const <String, String>{}, int? turn}) {
  final _Grower grower = _Grower(structure, aliases, random);
  final StructurePool? start = grower.pool(structure.startPool);
  if (start == null || start.elements.isEmpty) return grower.growth;
  final int drawn = random.nextInt(4), facing = turn ?? drawn;
  final PoolElement element = grower._drawn(start).first;
  final StructureTemplate? template = element.template;
  if (template == null) {
    if (element.leftOut) grower.growth.leftOut[element.feature ?? element.parts.first.key] = 1;
    return grower.growth;
  }
  final StructureBox flat = template.box.turned(facing);
  GridPoint anchor = (x: 0, y: 0, z: 0);
  if (structure.anchor case final String name) {
    final TemplateJigsaw? jigsaw = grower._shuffled(element).where((TemplateJigsaw each) => each.name == name).firstOrNull;
    if (jigsaw == null) return grower.growth;
    anchor = jigsaw.at.rotate(facing);
  }
  // On the ground, the lowest layer takes its place.
  final GridPoint corner = (x: -anchor.x, y: structure.follows ? structure.lift - 1 : -anchor.y, z: -anchor.z);
  final StructureBox box = flat.moved(corner);
  final int middleX = (box.min.x + box.max.x) ~/ 2, middleZ = (box.min.z + box.max.z) ~/ 2;
  final int middleY = (structure.follows ? structure.lift : corner.y) + anchor.y;
  final _Room room = _Room(StructureBox(
    (x: middleX - structure.reach, y: middleY - structure.reachUp, z: middleZ - structure.reach),
    (x: middleX + structure.reach, y: middleY + structure.reachUp, z: middleZ + structure.reach),
  ))..taken.add(box);
  grower
    ..add(GrownPiece(element, corner, facing, box, 0), room, 0)
    ..run();
  return grower.growth;
}

/// What stands inside of [element] when it is the only piece, itself first. It stands where the first piece of [structure]
/// does, turned by [turn] quarters.
StructureGrowth furnishElement(JigsawStructure structure, PoolElement element, math.Random random, {
  Map<String, String> aliases = const <String, String>{},
  int turn = 0,
}) {
  final _Grower grower = _Grower(structure, aliases, random, inner: true);
  final GridPoint corner = (x: 0, y: structure.follows ? structure.lift - 1 : 0, z: 0);
  final StructureBox box = element.template!.box.turned(turn).moved(corner);
  grower
    ..add(GrownPiece(element, corner, turn, box, 0), _Room(box)..taken.add(box), 0)
    ..run();
  return grower.growth;
}
