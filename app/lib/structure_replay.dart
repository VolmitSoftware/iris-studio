import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'block_cut.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'materials.dart' show turnedBlock;
import 'object_doors.dart' show ObjectDoor, chosenDoorBlock, wrongDoorBlock;
import 'picture_text.dart';
import 'pixels.dart';
import 'preview.dart';
import 'resources.dart' show targetPath;

typedef GridPoint = ({int x, int y, int z});

extension GridMath on GridPoint {
  /// Turned clockwise by [quarters].
  GridPoint rotate(int quarters) => switch (quarters % 4) {
    1 => (x: -z, y: y, z: x),
    2 => (x: -x, y: y, z: -z),
    3 => (x: z, y: y, z: -x),
    _ => this,
  };
  GridPoint plus(GridPoint b) => (x: x + b.x, y: y + b.y, z: z + b.z);
  GridPoint minus(GridPoint b) => (x: x - b.x, y: y - b.y, z: z - b.z);
}

/// The names of the four sides of a block, clockwise from the north.
final List<String> _sides = <String>[
  for (final (int x, int z) in const <(int, int)>[(0, -1), (1, 0), (0, 1), (-1, 0)])
    irisDirections.firstWhere((IrisDirection side) => side.x == x && side.y == 0 && side.z == z).id,
];

class StructureBox {
  final GridPoint min, max;
  const StructureBox(this.min, this.max);

  factory StructureBox.read(Json d) => StructureBox(
    (x: d['minX'] as int, y: d['minY'] as int, z: d['minZ'] as int),
    (x: d['maxX'] as int, y: d['maxY'] as int, z: d['maxZ'] as int),
  );

  factory StructureBox.of(Iterable<GridPoint> points) {
    GridPoint min = points.first, max = min;
    for (final GridPoint p in points) {
      min = (x: math.min(min.x, p.x), y: math.min(min.y, p.y), z: math.min(min.z, p.z));
      max = (x: math.max(max.x, p.x), y: math.max(max.y, p.y), z: math.max(max.z, p.z));
    }
    return StructureBox(min, max);
  }

  GridPoint get size => (x: max.x - min.x + 1, y: max.y - min.y + 1, z: max.z - min.z + 1);
  bool contains(int x, int z) =>
      x >= min.x && x <= max.x && z >= min.z && z <= max.z;

  bool meets(StructureBox b) =>
      min.x <= b.max.x && b.min.x <= max.x && min.y <= b.max.y && b.min.y <= max.y && min.z <= b.max.z && b.min.z <= max.z;
  StructureBox turned(int quarters) => StructureBox.of(<GridPoint>[min.rotate(quarters), max.rotate(quarters)]);

  /// As one looks at it from the south, with what is near on top and what is high in the back.
  StructureBox get fromSouth => StructureBox((x: min.x, y: min.z, z: -max.y), (x: max.x, y: max.z, z: -min.y));
  StructureBox moved(GridPoint by) => StructureBox(min.plus(by), max.plus(by));
  String get caption =>
      'X ${min.x}…${max.x}   Y ${min.y}…${max.y}   Z ${min.z}…${max.z}';

  Iterable<GridPoint> get blocks sync* {
    for (int x = min.x; x <= max.x; x++) {
      for (int y = min.y; y <= max.y; y++) {
        for (int z = min.z; z <= max.z; z++) {
          yield (x: x, y: y, z: z);
        }
      }
    }
  }

  /// The blocks of its twelve edges.
  Iterable<GridPoint> get edges {
    int end(int at, int low, int high) => at == low || at == high ? 1 : 0;
    return blocks.where((GridPoint p) => end(p.x, min.x, max.x) + end(p.y, min.y, max.y) + end(p.z, min.z, max.z) > 1);
  }
}

/// One object of a plan.
class StructureStep {
  final String key;

  /// The blocks of the object around [point], before they turn.
  final Model model;
  final GridPoint point;

  /// The clockwise quarters it turns.
  final int turn;

  /// Whether the layout built the object itself, so the pack has no file for it.
  final bool drawn;
  late final StructureBox bounds;
  StructureStep(this.key, this.model, this.point, {this.turn = 0, this.drawn = false, StructureBox? bounds}) {
    this.bounds = bounds ??
        StructureBox.of(model.voxels.isEmpty ? <GridPoint>[point] : model.voxels.map((Voxel v) => at(v.x, v.y, v.z)));
  }

  factory StructureStep.read(Json step, Json placed, List<Model> models) {
    final bool drawn = placed['drawn'] == true;
    return StructureStep(
      step['key'] as String,
      models[placed['model'] as int],
      (x: placed['x'] as int, y: placed['y'] as int, z: placed['z'] as int),
      turn: _sides.indexOf(placed['north'] as String),
      drawn: drawn,
      // What a layout built is an object around the middle of the site, mostly empty.
      bounds: drawn ? null : StructureBox.read(step['bounds'] as Json),
    );
  }

  String? get path => drawn ? null : targetPath('objects', key);

  /// Where a block of the object ends up.
  GridPoint at(int x, int y, int z) => (x: x, y: y, z: z).rotate(turn).plus(point);
}

/// An object that Iris tried and turned down.
class StructureRefusal {
  /// How many objects stood when it was tried.
  final int placed;
  final String key, reason;

  /// The door it was tried at, and where it would have stood.
  final StructureBox? door, bounds;
  const StructureRefusal(this.placed, this.key, this.reason, {this.door, this.bounds});

  factory StructureRefusal.read(Json refusal) => StructureRefusal(
    refusal['placed'] as int,
    refusal['key'] as String,
    refusal['reason'] as String,
    door: switch (refusal['door']) { final Json door => _opening(door), _ => null },
    bounds: switch (refusal['bounds']) { final Json bounds => StructureBox.read(bounds), _ => null },
  );

  /// Iris names the middle of a door at its lowest block.
  static StructureBox _opening(Json door) {
    final ObjectDoor opening = ObjectDoor(side: door['side'] as String, width: door['width'] as int, height: door['height'] as int);
    final GridPoint size = (x: opening.lastX, y: opening.lastY, z: opening.lastZ);
    final GridPoint middle = (x: door['x'] as int, y: door['y'] as int, z: door['z'] as int);
    final GridPoint low = middle.minus((x: size.x ~/ 2, y: 0, z: size.z ~/ 2));
    return StructureBox(low, low.plus(size));
  }

  /// Whether there is something to draw.
  bool get marked => door != null || bounds != null;
}

/// The objects of a structure in the order they are placed.
class StructureReplay {
  final List<StructureStep> steps;
  final String outcome;
  final List<StructureRefusal> refusals;

  /// The paths, walls and shaped ground of a layout, and the land around them.
  final Model ground, land;

  /// The heights of the floors underground, from the top down.
  final List<int> floors;

  /// How many blocks stay over a floor when its level is cut open.
  static const int waist = 3;
  StructureReplay(this.steps, this.outcome,
      {Model? ground, Model? land, this.floors = const <int>[], this.refusals = const <StructureRefusal>[]})
    : ground = ground ?? Model(),
      land = land ?? Model();

  factory StructureReplay.read(Json data) {
    final Json replay = data['replay'] as Json;
    final List<Json> steps = (replay['steps'] as List<dynamic>).cast<Json>();
    final List<Json> placed = (data['transforms'] as List<dynamic>).cast<Json>();
    final List<Model> models = <Model>[for (final Json model in (data['models'] as List<dynamic>).cast<Json>()) _blocks(model)];
    return StructureReplay(
      <StructureStep>[
        for (final (int i, Json step) in steps.indexed)
          // An assembly that only digs is an object without blocks.
          if (placed[i]['drawn'] != true || models[placed[i]['model'] as int].voxels.isNotEmpty) StructureStep.read(step, placed[i], models),
      ],
      replay['outcome'] as String,
      ground: _blocks(data['ground'] as Json),
      land: _blocks(data['land'] as Json),
      floors: (data['floors'] as List<dynamic>).cast<int>(),
      refusals: <StructureRefusal>[
        for (final Json refusal in (replay['refusals'] as List<dynamic>).cast<Json>()) StructureRefusal.read(refusal),
      ],
    );
  }

  /// Blocks that Iris sends as a palette and four numbers each.
  static Model _blocks(Json data) {
    final List<String> palette = (data['palette'] as List<dynamic>).cast<String>();
    final List<int> voxels = (data['voxels'] as List<dynamic>).cast<int>();
    return Model()
      ..voxels.addAll(<Voxel>[
        for (int i = 0; i < voxels.length; i += 4)
          (x: voxels[i], y: voxels[i + 1], z: voxels[i + 2], block: palette[voxels[i + 3]]),
      ]);
  }

  /// Where the model is cut to look into a level, the first being 0.
  int cut(int level) => floors[math.min(level, floors.length - 1)] + waist;

  late final StructureBox extent = StructureBox.of(<GridPoint>[
    (x: 0, y: 0, z: 0),
    for (final StructureStep step in steps) ...<GridPoint>[step.bounds.min, step.bounds.max],
    for (final Voxel v in ground.voxels) (x: v.x, y: v.y, z: v.z),
  ]);

  /// What was turned down while the step [index] was the last to stand.
  List<StructureRefusal> refusedAt(int index) => _refusedBy[index] ?? const <StructureRefusal>[];
  late final Map<int, List<StructureRefusal>> _refusedBy = () {
    final Map<int, List<StructureRefusal>> steps = <int, List<StructureRefusal>>{};
    for (final StructureRefusal each in this.steps.isEmpty ? const <StructureRefusal>[] : refusals) {
      (steps[(each.placed - 1).clamp(0, this.steps.length - 1)] ??= <StructureRefusal>[]).add(each);
    }
    return steps;
  }();

  /// How many objects were turned down at the step with the most.
  late final int mostRefused = _refusedBy.values.fold(0, (int most, List<StructureRefusal> step) => math.max(most, step.length));

  /// How often each object was turned down for each reason.
  late final Map<(String, String), int> refusedOnce = () {
    final Map<(String, String), int> times = <(String, String), int>{};
    for (final StructureRefusal each in refusals) {
      times.update((each.key, each.reason), (int count) => count + 1, ifAbsent: () => 1);
    }
    return times;
  }();

  late final StructureBox _reach = StructureBox.of(<GridPoint>[
    extent.min,
    extent.max,
    for (final StructureRefusal each in refusals)
      if (each.bounds case final StructureBox box) ...<GridPoint>[box.min, box.max],
  ]);

  /// One scale from the first step to the last, so the plan never jumps. The [front] shows it from the south.
  late final StructureProjection map = StructureProjection(_reach), front = StructureProjection(_reach.fromSouth);

  /// Whether some objects stand higher than others.
  late final bool tiered = steps.where((StructureStep step) => !step.drawn).map((StructureStep step) => step.bounds.min.y).toSet().length > 1;

  /// The object up to the step [index] at a spot of the plan: the nearest, or the next one behind that of the step.
  int? pick(double u, double v, int index, {bool south = false}) {
    final (int x, int z) = (south ? front : map).point(u, v);
    StructureBox seen(int step) => south ? steps[step].bounds.fromSouth : steps[step].bounds;
    final List<int> there = <int>[for (int i = index; i >= 0; i--) if (seen(i).contains(x, z)) i];
    final List<int> nearest = ranked(there, (int step) => -seen(step).max.y);
    return nearest.isEmpty ? null : nearest[(nearest.indexOf(index) + 1) % nearest.length];
  }

  /// The highest block of the ground works in each column.
  late final Map<(int, int), int> _columns = () {
    final Map<(int, int), int> heights = <(int, int), int>{};
    for (final Voxel v in ground.voxels) {
      final (int, int) column = (v.x, v.z);
      heights[column] = math.max(v.y, heights[column] ?? v.y);
    }
    return heights;
  }();

  /// The highest block of what the layout built itself in each column, from [low] to [high].
  Map<(int, int), int> _built(int low, int high) {
    final Map<(int, int), int> heights = <(int, int), int>{};
    for (final StructureStep step in steps) {
      if (!step.drawn) continue;
      for (final Voxel v in step.model.voxels) {
        final GridPoint at = step.at(v.x, v.y, v.z);
        if (at.y < low || at.y > high) continue;
        heights[(at.x, at.z)] = math.max(at.y, heights[(at.x, at.z)] ?? at.y);
      }
    }
    return heights;
  }

  /// The highest block of the land from west to east.
  late final Map<int, int> _skyline = () {
    final Map<int, int> heights = <int, int>{};
    for (final Voxel v in land.voxels) {
      heights[v.x] = math.max(v.y, heights[v.x] ?? v.y);
    }
    return heights;
  }();

  /// The plan up to a step, from the [south], from above or of one [level] underground, with what was [refused].
  Pixels draw(int index, {int? level, bool south = false, StructureRefusal? refused}) {
    final StructureProjection map = south ? front : this.map;
    final im.Image image = map.grid();
    final int? floor = level == null ? null : cut(level) - waist;
    void paint(Map<(int, int), int> columns, int ground) {
      for (final MapEntry<(int, int), int> column in columns.entries) {
        map.column(image, column.key, column.value > ground ? 0x545d69 : 0x9aa3ad);
      }
    }

    if (south) {
      for (final MapEntry<int, int> column in _skyline.entries) {
        map.column(image, (column.key, -column.value), 0x9aa3ad, down: true);
      }
    } else if (floor == null) {
      paint(_built(extent.min.y, extent.max.y), extent.min.y - 1);
      paint(_columns, 0);
    } else {
      paint(_built(floor, floor + waist), floor);
    }
    StructureBox seen(StructureBox box) => south ? box.fromSouth : box;
    // The far ones first, and the one of the step over all.
    final List<(int, StructureBox)> there = <(int, StructureBox)>[
      for (final (int i, StructureStep step) in steps.take(index + 1).indexed)
        if (!step.drawn && (floor == null || step.bounds.min.y <= floor + waist && step.bounds.max.y > floor)) (i, seen(step.bounds)),
    ];
    final List<(int, StructureBox)> boxes = <(int, StructureBox)>[
      ...ranked(<(int, StructureBox)>[for (final (int, StructureBox) box in there) if (box.$1 != index) box], ((int, StructureBox) box) => box.$2.max.y),
      ...there.where(((int, StructureBox) box) => box.$1 == index),
    ];
    for (final (int i, StructureBox box) in boxes) {
      map.rectangle(image, box, i == index ? 0x3574f0 : 0x28877e);
    }
    for (final (int n, (int i, StructureBox box)) in boxes.indexed) {
      final (int x, int z) = ((box.min.x + box.max.x) ~/ 2, (box.min.z + box.max.z) ~/ 2);
      if (!boxes.skip(n + 1).any(((int, StructureBox) nearer) => nearer.$2.contains(x, z))) map.number(image, box, i + 1);
    }
    if (refused?.bounds case final StructureBox box) map.outline(image, seen(box), 0xe5615c);
    if (refused?.door case final StructureBox door) map.rectangle(image, seen(door), 0xf0c83c);
    return Pixels.of(image);
  }

  /// The blocks up to a step, below [roof] if there is one, with what was [refused]. The last
  /// block of a spot counts.
  Model model(int index, {int? roof, StructureRefusal? refused}) {
    final Map<int, Voxel> marks = <int, Voxel>{
      for (final GridPoint at in refused?.bounds?.edges ?? const <GridPoint>[])
        _spot(at.x, at.y, at.z): (x: at.x, y: at.y, z: at.z, block: wrongDoorBlock),
      for (final GridPoint at in refused?.door?.blocks ?? const <GridPoint>[])
        _spot(at.x, at.y, at.z): (x: at.x, y: at.y, z: at.z, block: chosenDoorBlock),
    };
    bool shown(int x, int y, int z) => (roof == null || y <= roof) && (marks.isEmpty || !marks.containsKey(_spot(x, y, z)));
    final (_Timeline<Voxel> voxels, _Timeline<BlockTile> tiles) = _blocksOfSteps;
    return Model()
      ..voxels.addAll(<Voxel>[
        for (final Voxel v in voxels.at(index))
          if (shown(v.x, v.y, v.z)) v,
        for (final Voxel v in marks.values)
          if (roof == null || v.y <= roof) v,
      ])
      ..tiles.addAll(tiles.at(index).where((BlockTile tile) => shown(tile.x, tile.y, tile.z)));
  }

  late final (_Timeline<Voxel>, _Timeline<BlockTile>) _blocksOfSteps = () {
    final _Timeline<Voxel> voxels = _Timeline<Voxel>();
    final _Timeline<BlockTile> tiles = _Timeline<BlockTile>();
    final Map<(String, int), String> turned = <(String, int), String>{};
    for (final Model part in <Model>[land, ground]) {
      for (final Voxel v in part.voxels) {
        voxels.put(0, _spot(v.x, v.y, v.z), v);
      }
    }
    for (final (int i, StructureStep step) in steps.indexed) {
      for (final Voxel v in step.model.voxels) {
        final GridPoint at = step.at(v.x, v.y, v.z);
        final int spot = _spot(at.x, at.y, at.z);
        tiles.end(i, spot);
        voxels.put(i, spot, (x: at.x, y: at.y, z: at.z, block: turned[(v.block, step.turn)] ??= turnedBlock(v.block, step.turn)));
      }
      for (final BlockTile tile in step.model.tiles) {
        final GridPoint at = step.at(tile.x, tile.y, tile.z);
        tiles.put(i, _spot(at.x, at.y, at.z), (x: at.x, y: at.y, z: at.z, data: tile.data));
      }
    }
    return (voxels, tiles);
  }();

  static int _spot(int x, int y, int z) => ((x + 0x8000) * 0x10000 + z + 0x8000) * 0x10000 + y + 0x8000;
}

/// What stands at each spot from step to step. Each entry stays until another takes its spot.
class _Timeline<T> {
  final List<T> _entries = <T>[];
  final List<int> _from = <int>[], _until = <int>[];
  final Map<int, int> _last = <int, int>{};

  void end(int step, int spot) {
    if (_last.remove(spot) case final int entry) _until[entry] = step;
  }

  void put(int step, int spot, T entry) {
    end(step, spot);
    _last[spot] = _entries.length;
    _entries.add(entry);
    _from.add(step);
    _until.add(0x7fffffff);
  }

  Iterable<T> at(int step) sync* {
    for (int i = 0; i < _entries.length && _from[i] <= step; i++) {
      if (_until[i] > step) yield _entries[i];
    }
  }
}

class StructureProjection {
  static const side = 632;
  final StructureBox box;
  late final scale =
      (side - 62) /
      math.max(box.max.x - box.min.x + 1, box.max.z - box.min.z + 1);
  late final left = (side - (box.max.x + box.min.x + 1) * scale) / 2;
  late final top = (side - (box.max.z + box.min.z + 1) * scale) / 2;
  StructureProjection(this.box);
  (int, int) point(double u, double v) =>
      (((u * side - left) / scale).floor(), ((v * side - top) / scale).floor());
  (double, double) location(GridPoint p) =>
      ((left + (p.x + .5) * scale) / side, (top + (p.z + .5) * scale) / side);
  im.ColorRgb8 color(int n) => im.ColorRgb8(n >> 16, n >> 8 & 255, n & 255);
  im.Image grid() {
    final canvas = im.Image(width: side, height: side, numChannels: 4);
    final step = scale < 3
        ? 16
        : scale < 10
        ? 4
        : 1;
    final stride = math.max(8.0, scale * step);
    for (double x = left % stride; x < side; x += stride) {
      _fill(canvas, x.round(), 0, x.round(), side - 1, (px) => _over(px, 0x818fa5, 33));
    }
    for (double z = top % stride; z < side; z += stride) {
      _fill(canvas, 0, z.round(), side - 1, z.round(), (px) => _over(px, 0x818fa5, 33));
    }
    return canvas;
  }

  /// Neighbours are mostly equal, so a run of them is blended once.
  static void _fill(im.Image canvas, int x1, int y1, int x2, int y2, int Function(int) blend) {
    final Uint32List rgba = Uint32List.sublistView(canvas.toUint8List());
    int seen = -1, value = 0;
    for (int y = math.max(0, y1); y <= math.min(side - 1, y2); y++) {
      for (int i = y * side + math.max(0, x1); i <= y * side + math.min(side - 1, x2); i++) {
        final int px = rgba[i];
        if (px != seen) value = blend(seen = px);
        rgba[i] = value;
      }
    }
  }

  /// The image package's arithmetic for a pixel of a line.
  static int _over(int px, int rgb, int alpha) {
    final double top = alpha / 255, rest = 1 - top, base = (px >>> 24) / 255;
    final double a = top + base * rest, s = a > 0 ? 1 / a : 0;
    int channel(int below, int above) =>
        (((above / 255 * top + below / 255 * base * rest) * s) * 255).clamp(0, 255).toInt();
    return Pixels.channels(channel(px & 255, rgb >> 16), channel(px >> 8 & 255, rgb >> 8 & 255),
        channel(px >> 16 & 255, rgb & 255), (a * 255).clamp(0, 255).toInt());
  }

  /// The image package's arithmetic for a filled area.
  static int _tint(int px, int rgb, int alpha) {
    final double t = alpha / 255;
    int channel(int below, int above) => (below * (1 - t) + above * t).clamp(0, 255).toInt();
    final int a = px >>> 24;
    return Pixels.channels(channel(px & 255, rgb >> 16), channel(px >> 8 & 255, rgb >> 8 & 255),
        channel(px >> 16 & 255, rgb & 255), (a + (255 - a) * t).clamp(0, 255).toInt());
  }

  /// One block, or with [down] everything under it too.
  void column(im.Image canvas, (int, int) at, int rgb, {bool down = false}) {
    int edge(double start, int i) => (start + i * scale).round();
    _fill(canvas, edge(left, at.$1), edge(top, at.$2), math.max(edge(left, at.$1), edge(left, at.$1 + 1) - 1),
        down ? side - 1 : math.max(edge(top, at.$2), edge(top, at.$2 + 1) - 1), (int px) => _tint(px, rgb, 170));
  }

  (int, int, int, int) _area(StructureBox b) {
    final int x = (left + b.min.x * scale).round(), z = (top + b.min.z * scale).round();
    return (
      x,
      z,
      math.max(x, (left + (b.max.x + 1) * scale).round() - 1),
      math.max(z, (top + (b.max.z + 1) * scale).round() - 1),
    );
  }

  void outline(im.Image canvas, StructureBox b, int rgb) {
    final (int x, int z, int x2, int z2) = _area(b);
    im.drawRect(canvas, x1: x, y1: z, x2: x2, y2: z2, color: color(rgb), thickness: 2);
  }

  void rectangle(im.Image canvas, StructureBox b, int rgb) {
    final (int x, int z, int x2, int z2) = _area(b);
    _fill(canvas, x, z, x2, z2, (px) => _tint(px, rgb, 150));
    outline(canvas, b, rgb);
  }

  void number(im.Image canvas, StructureBox b, int number) {
    final (int x, int z, int x2, int z2) = _area(b);
    if (x2 - x > 36 && z2 - z > 23) {
      PictureFont.small.write(canvas, '$number', (x + x2) ~/ 2 - 4 * '$number'.length, (z + z2) ~/ 2 - 8, 0xf6f6f6);
    }
  }
}
