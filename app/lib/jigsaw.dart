import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'block_cut.dart';
import 'counted.dart';
import 'iob.dart';
import 'iris_values.dart';
import 'jigsaw_kits.dart';
import 'materials.dart' show turnedBlock;
import 'pack.dart';
import 'pixels.dart';
import 'preview.dart';
import 'recipes.dart' show Growth, Recipe;
import 'resources.dart' show targetPath;
import 'water_config.dart' show flagOr;

typedef GridPoint = ({int x, int y, int z});
const origin = (x: 0, y: 0, z: 0);
const _steps = <GridPoint>[
  (x: 0, y: 0, z: -1),
  (x: 1, y: 0, z: 0),
  (x: 0, y: 0, z: 1),
  (x: -1, y: 0, z: 0),
  (x: 0, y: 1, z: 0),
  (x: 0, y: -1, z: 0),
];

int _int(dynamic value, int fallback) =>
    value is num && value.isFinite ? value.round() : fallback;
String _string(dynamic value, String fallback) =>
    value is String ? value : fallback;
List<Json> jigItems(dynamic list) =>
    list is List ? list.whereType<Json>().toList() : [];
GridPoint readPoint(dynamic value) => value is Json
    ? (
        x: _int(value['x'], IrisPosition.x),
        y: _int(value['y'], IrisPosition.y),
        z: _int(value['z'], IrisPosition.z),
      )
    : origin;

extension GridMath on GridPoint {
  GridPoint rotate(int spin) => switch (spin % 4) {
    1 => (x: -z, y: y, z: x),
    2 => (x: -x, y: y, z: -z),
    3 => (x: z, y: y, z: -x),
    _ => this,
  };
  GridPoint plus(GridPoint b) => (x: x + b.x, y: y + b.y, z: z + b.z);
  GridPoint minus(GridPoint b) => (x: x - b.x, y: y - b.y, z: z - b.z);
  GridPoint get center => (x: x ~/ 2, y: y ~/ 2, z: z ~/ 2);
  GridPoint get last => (x: x - 1, y: y - 1, z: z - 1);
  Json get json => {'x': x, 'y': y, 'z': z};
  String get coords => '$x, $y, $z';
  bool contains(GridPoint v) =>
      v.x >= 0 && v.x < x && v.y >= 0 && v.y < y && v.z >= 0 && v.z < z;
}

int _face(dynamic id) => directions.indexOf('$id');
int _turn(int face, int spin) =>
    face < 0 || face > 3 ? face : (face + spin) % 4;
int _opposite(int face) => face < 4
    ? (face + 2) % 4
    : face == 4
    ? 5
    : 4;

/// A rotation here is a clockwise quarter turn. Iris reports positive Y
/// rotations counterclockwise, including the preview's physical fit labels.
class JigSocket {
  final Json raw;
  final int index, face, top;
  final GridPoint position;
  JigSocket(this.raw, this.index)
    : face = _face(raw['direction']),
      top = _face(raw['top']),
      position = readPoint(raw['position']);
  String get name => _string(raw['name'], IrisJigsawConnector.name);
  String get target => _string(raw['targetName'], IrisJigsawConnector.targetName);
  String get channel => _string(raw['channel'], IrisJigsawConnector.channel);
  String get pool => _string(raw['pool'], IrisJigsawConnector.pool);
  bool get aligned => raw['joint'] == 'ALIGNED';
  int get priority => _int(raw['selectionPriority'], IrisJigsawConnector.selectionPriority);
  String get label =>
      '${index + 1}   ${face < 0 ? "?" : directions[face].split("_").first}   (${position.coords})';
  String? issue(GridPoint size) {
    if (size == origin) return 'Missing object';
    if (raw['position'] is! Json || !size.contains(position)) {
      return 'Position outside the object';
    }
    if (face < 0 || top < 0) return 'Missing direction or top';
    if (pool.isEmpty) return 'Missing pool';
    return null;
  }

  bool fits(JigSocket other, int otherSpin, [int spin = 0]) {
    return channel == other.channel &&
        target == other.name &&
        face >= 0 &&
        other.face >= 0 &&
        _opposite(_turn(face, spin)) == _turn(other.face, otherSpin) &&
        (!aligned || _turn(top, spin) == _turn(other.top, otherSpin));
  }
}

class JigPiece {
  final String key;
  final Json raw;
  final GridPoint size;
  JigPiece(this.key, this.raw, this.size);
  String get object => _string(raw['object'], IrisJigsawPiece.object);
  bool get rotatable => flagOr(raw['rotatable'], IrisJigsawPiece.rotatable);
  bool get collidable => flagOr(raw['collidable'], IrisJigsawPiece.collidable);
  Json get rules => raw['rules'] is Json ? raw['rules'] : {};
  bool get terminal => flagOr(rules['terminal'], IrisJigsawPieceRules.terminal);
  late final sockets = <JigSocket>[
    if (raw['connectors'] is List)
      for (final (i, v) in (raw['connectors'] as List).indexed)
        if (v is Json) JigSocket(v, i),
  ];
  late final ordered = [...sockets]
    ..sort((a, b) {
      final n = b.priority.compareTo(a.priority);
      return n == 0 ? a.index.compareTo(b.index) : n;
    });
  GridPoint offset(JigSocket socket, int spin, bool planar) {
    if (planar && socket.face < 4 && socket.face >= 0) {
      final dims = spin.isEven ? size : (x: size.z, y: size.y, z: size.x);
      return readPoint(
        facePosition(dims.x, dims.y, dims.z, _turn(socket.face, spin)),
      ).minus(dims.center);
    }
    return socket.position.minus(size.center).rotate(spin);
  }
}

class JigFit {
  final String pool;
  final Json entry;
  final JigPiece? piece;
  final int? socket, degrees;
  final String? issue;
  JigFit(
    this.pool,
    this.entry,
    this.piece, {
    this.socket,
    this.degrees,
    this.issue,
  });
  String get description => issue ?? 'Fits #${socket! + 1} at $degrees°';
}

class JigGraph {
  final Pack pack;
  final _docs = <String, Json?>{}, _pieces = <String, JigPiece?>{};
  JigGraph(this.pack);
  Json? doc(String path) => _docs.putIfAbsent(path, () {
    if (!pack.files.containsKey(path)) return null;
    try {
      return pack.read(path);
    } on FormatException {
      return null;
    }
  });
  GridPoint dimensions(String object) {
    final bytes = pack.files['objects/$object.iob'];
    if (bytes == null || bytes.length < 12) return origin;
    final data = ByteData.sublistView(bytes);
    final dims = (
      x: data.getInt32(0),
      y: data.getInt32(4),
      z: data.getInt32(8),
    );
    return dims.contains(origin) ? dims : origin;
  }

  JigPiece? piece(String key) => _pieces.putIfAbsent(key, () {
    final d = doc('jigsaw-pieces/$key.json');
    return d == null
        ? null
        : JigPiece(key, d, dimensions(_string(d['object'], IrisJigsawPiece.object)));
  });
  Json? pool(String key) => doc('jigsaw-pools/$key.json');
  Iterable<JigFit> candidates(JigPiece owner, JigSocket selected) sync* {
    final invalid = selected.issue(owner.size);
    if (invalid != null) {
      yield JigFit(selected.pool, {}, null, issue: invalid);
      return;
    }
    final seen = <String>{};
    String next = selected.pool;
    while (next.isNotEmpty) {
      if (!seen.add(next)) {
        yield JigFit(next, {}, null, issue: 'Fallback loop at $next');
        break;
      }
      final row = pool(next);
      if (row == null) {
        yield JigFit(next, {}, null, issue: 'Missing pool $next');
        break;
      }
      final entries = jigItems(row['pieces']);
      for (final e in entries) {
        if (e['empty'] == true) {
          yield JigFit(next, e, null, issue: 'Ends branch');
          continue;
        }
        final p = piece(_string(e['piece'], ''));
        if (p == null || p.size == origin) {
          yield JigFit(
            next,
            e,
            p,
            issue: p == null ? 'Missing piece' : 'Missing object',
          );
          continue;
        }
        JigFit? best;
        var named = false, channel = false, facing = false;
        for (
          int turn = 0;
          turn < (p.rotatable ? 4 : 1) && best == null;
          turn++
        ) {
          for (final c in p.sockets) {
            if (c.issue(p.size) != null || selected.channel != c.channel) {
              continue;
            }
            channel = true;
            if (selected.target != c.name) continue;
            named = true;
            if (_opposite(selected.face) != _turn(c.face, -turn)) continue;
            facing = true;
            if (selected.fits(c, -turn)) {
              best = JigFit(next, e, p, socket: c.index, degrees: turn * 90);
              break;
            }
          }
        }
        yield best ??
            JigFit(
              next,
              e,
              p,
              issue: p.sockets.isEmpty
                  ? 'No sockets'
                  : !channel
                  ? 'Different channel'
                  : !named
                  ? 'Target name mismatch'
                  : !facing
                  ? 'No opposing face'
                  : 'Top direction mismatch',
            );
      }
      if (entries.isEmpty) {
        yield JigFit(next, {}, null, issue: 'No pool entries');
      }
      next = _string(row['fallback'], IrisJigsawPool.fallback);
    }
  }

  /// Collect just this structure's pool graph. A connector pointing back to
  /// an existing pool is normal, a fallback pointing back to itself is not.
  List<String> closure(String start) {
    final result = <String>{}, pending = ['jigsaw-pools/$start.json'];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      if (!result.add(path)) continue;
      final raw = doc(path);
      if (raw == null) continue;
      if (path.startsWith('jigsaw-pools/')) {
        if (_string(raw['fallback'], IrisJigsawPool.fallback).isNotEmpty) {
          pending.add('jigsaw-pools/${raw["fallback"]}.json');
        }
        for (final e in jigItems(raw['pieces']).reversed) {
          if (e['empty'] != true && e['piece'] is String) {
            pending.add('jigsaw-pieces/${e["piece"]}.json');
          }
        }
      } else {
        for (final c in jigItems(raw['connectors'])) {
          if (c['pool'] is String) {
            pending.add('jigsaw-pools/${c["pool"]}.json');
          }
        }
      }
    }
    return result.toList();
  }
}

class JigBox {
  final GridPoint min, max;
  const JigBox(this.min, this.max);
  factory JigBox.parse(Json d) => JigBox(
    (x: d['minX'] as int, y: d['minY'] as int, z: d['minZ'] as int),
    (x: d['maxX'] as int, y: d['maxY'] as int, z: d['maxZ'] as int),
  );
  factory JigBox.around(GridPoint size, GridPoint center, int spin) {
    final a = origin.minus(size.center).rotate(spin).plus(center),
        b = size.last.minus(size.center).rotate(spin).plus(center);
    return JigBox(
      (x: math.min(a.x, b.x), y: math.min(a.y, b.y), z: math.min(a.z, b.z)),
      (x: math.max(a.x, b.x), y: math.max(a.y, b.y), z: math.max(a.z, b.z)),
    );
  }
  factory JigBox.of(Model model) {
    final Voxel first = model.voxels.first;
    int x0 = first.x, y0 = first.y, z0 = first.z, x1 = x0, y1 = y0, z1 = z0;
    for (final Voxel v in model.voxels) {
      x0 = math.min(x0, v.x);
      y0 = math.min(y0, v.y);
      z0 = math.min(z0, v.z);
      x1 = math.max(x1, v.x);
      y1 = math.max(y1, v.y);
      z1 = math.max(z1, v.z);
    }
    return JigBox((x: x0, y: y0, z: z0), (x: x1, y: y1, z: z1));
  }
  GridPoint get size => max.minus(min).plus((x: 1, y: 1, z: 1));
  bool intersects(JigBox b) =>
      min.x <= b.max.x &&
      max.x >= b.min.x &&
      min.z <= b.max.z &&
      max.z >= b.min.z &&
      min.y <= b.max.y &&
      max.y >= b.min.y;
  bool contains(int x, int z) =>
      x >= min.x && x <= max.x && z >= min.z && z <= max.z;
  String get caption =>
      'X ${min.x}…${max.x}   Y ${min.y}…${max.y}   Z ${min.z}…${max.z}';
}

class JigPlacement {
  final String object;
  final GridPoint point;
  final int turn;
  final bool collide;

  /// The blocks of an object that was made for this spot. A saved object has none.
  final Model? model;

  /// Whether the layout built the object itself, so the pack has no file for it.
  final bool drawn;
  const JigPlacement(this.object, this.point, this.turn, {this.collide = true, this.model, this.drawn = false});
  factory JigPlacement.read(Json d, List<Model> models) => JigPlacement(
    d['object'],
    readPoint(d),
    _face(d['north']),
    model: d['model'] is int ? models[d['model']] : null,
    drawn: d['drawn'] == true,
  );

  /// Where a block of the object ends up.
  GridPoint at(Voxel v) => (x: v.x, y: v.y, z: v.z).rotate(turn).plus(point);

  /// The space its blocks take.
  JigBox get box => JigBox.of(Model()
    ..voxels.addAll(<Voxel>[
      for (final Voxel v in model!.voxels)
        if (at(v) case final GridPoint p) (x: p.x, y: p.y, z: p.z, block: v.block),
    ]));
}

class JigStep {
  final String action, key, reason;
  final JigBox? bounds;
  final Json? socket;
  final JigPlacement? placement;

  /// What a placed key names.
  final String type;
  const JigStep(
    this.action,
    this.key,
    this.reason, {
    this.type = 'jigsaw-pieces',
    this.bounds,
    this.socket,
    this.placement,
  });
  bool get placed => action == 'PLACE';
  String? get path => key.isEmpty || placement?.drawn == true
      ? null
      : switch (action) {
          'PLACE' || 'REJECT' => targetPath(type, key),
          'CONNECT' || 'FALLBACK' => targetPath('jigsaw-pools', key),
          _ => null,
        };
}

class JigReplay {
  final List<JigStep> steps;
  final String outcome;
  final List<String> diagnostics;
  final bool exact;
  final int omitted;

  /// Whether a layout placed the objects, instead of connectors.
  final bool planned;

  /// The paths, walls and shaped ground of a layout, and the land around them.
  final Model? ground, land;

  /// The heights of the floors underground, from the top down.
  final List<int> floors;

  /// How many blocks stay over a floor when its level is cut open.
  static const int waist = 3;
  JigReplay(
    this.steps,
    this.outcome, {
    this.exact = false,
    this.planned = false,
    this.ground,
    this.land,
    this.floors = const <int>[],
    this.omitted = 0,
    this.diagnostics = const [],
  });
  late final placed = [
    for (final (i, v) in steps.indexed)
      if (v.placed) i,
  ];
  factory JigReplay.read(Json data) {
    final replay = data['replay'] as Json;
    final transforms = jigItems(data['transforms']);
    final bool planned = data['models'] is List;
    final List<Model> models = <Model>[for (final Json model in jigItems(data['models'])) _blocks(model)!];
    var p = 0;
    final steps = <JigStep>[];
    for (final v in jigItems(replay['steps'])) {
      final action = _string(v['action'], '');
      final JigPlacement? placement = action == 'PLACE' && p < transforms.length
          ? JigPlacement.read(transforms[p++], models)
          : null;
      steps.add(
        JigStep(
          action,
          _string(v['key'], ''),
          _string(v['reason'], ''),
          type: planned ? 'objects' : 'jigsaw-pieces',
          // What a layout built is an object around the middle of the site, mostly empty.
          bounds: placement?.drawn == true ? placement!.box : v['bounds'] is Json ? JigBox.parse(v['bounds']) : null,
          socket: v['socket'] as Json?,
          placement: placement,
        ),
      );
    }
    return JigReplay(
      steps,
      replay['outcome'],
      exact: true,
      planned: planned,
      ground: _blocks(data['ground']),
      land: _blocks(data['land']),
      floors: List<int>.from(data['floors'] as List<dynamic>? ?? const <int>[]),
      omitted: _int(replay['omitted'], 0),
      diagnostics: [
        for (final d in jigItems(data['diagnostics'])) '${d["message"]}',
      ],
    );
  }

  /// Blocks that Iris sends as a palette and four numbers each.
  static Model? _blocks(Object? data) {
    if (data is! Json) return null;
    final List<String> palette = List<String>.from(data['palette']);
    final List<int> voxels = List<int>.from(data['voxels']);
    return Model()
      ..voxels.addAll(<Voxel>[
        for (int i = 0; i < voxels.length; i += 4)
          (x: voxels[i], y: voxels[i + 1], z: voxels[i + 2], block: palette[voxels[i + 3]]),
      ]);
  }

  /// Where the model is cut to look into a level, the first being 0.
  int cut(int level) => floors[math.min(level, floors.length - 1)] + waist;

  int? seek(int index, String action) {
    for (int k = 1; k <= steps.length; k++) {
      final check = (index + k) % steps.length;
      if (steps[check].action == action) return check;
    }
    return null;
  }

  late final JigBox extent = () {
    int x0 = 0, z0 = 0, x1 = 0, z1 = 0, y0 = 0, y1 = 0;
    for (final s in steps) {
      final b = s.bounds;
      if (b == null) continue;
      x0 = math.min(x0, b.min.x);
      z0 = math.min(z0, b.min.z);
      y0 = math.min(y0, b.min.y);
      x1 = math.max(x1, b.max.x);
      z1 = math.max(z1, b.max.z);
      y1 = math.max(y1, b.max.y);
    }
    for (final Voxel v in ground?.voxels ?? const <Voxel>[]) {
      x0 = math.min(x0, v.x);
      z0 = math.min(z0, v.z);
      y0 = math.min(y0, v.y);
      x1 = math.max(x1, v.x);
      z1 = math.max(z1, v.z);
      y1 = math.max(y1, v.y);
    }
    return JigBox((x: x0, y: y0, z: z0), (x: x1, y: y1, z: z1));
  }();

  /// Same scale from the first attempt to the last so the layout never jumps.
  late final map = JigProjection(extent);
  int? pick(double u, double v, int index) {
    final (x, z) = map.point(u, v);
    for (final i in placed.reversed) {
      if (i <= index && steps[i].bounds?.contains(x, z) == true) return i;
    }
    return null;
  }

  /// The highest block of the ground works in each column.
  late final Map<(int, int), int> _columns = () {
    final Map<(int, int), int> heights = <(int, int), int>{};
    for (final Voxel v in ground?.voxels ?? const <Voxel>[]) {
      final (int, int) column = (v.x, v.z);
      heights[column] = math.max(v.y, heights[column] ?? v.y);
    }
    return heights;
  }();

  /// The highest block of what the layout built itself in each column, from [low] to [high].
  Map<(int, int), int> _built(int low, int high) {
    final Map<(int, int), int> heights = <(int, int), int>{};
    for (final int i in placed) {
      final JigPlacement? placement = steps[i].placement;
      if (placement == null || !placement.drawn) continue;
      for (final Voxel v in placement.model!.voxels) {
        final GridPoint at = placement.at(v);
        if (at.y < low || at.y > high) continue;
        heights[(at.x, at.z)] = math.max(at.y, heights[(at.x, at.z)] ?? at.y);
      }
    }
    return heights;
  }

  /// The plan up to a step, from above or of one [level] underground.
  Pixels draw(int index, {int? level}) {
    final image = map.grid();
    final active = steps[index];
    final int? floor = level == null ? null : cut(level) - waist;
    void paint(Map<(int, int), int> columns, int ground) {
      for (final MapEntry<(int, int), int> column in columns.entries) {
        map.column(image, column.key, column.value > ground ? 0x545d69 : 0x9aa3ad);
      }
    }

    if (floor == null) {
      paint(_built(extent.min.y, extent.max.y), extent.min.y - 1);
      paint(_columns, 0);
    } else {
      paint(_built(floor, floor + waist), floor);
    }
    for (final (n, i) in placed.indexed) {
      if (i > index) break;
      final b = steps[i].bounds;
      if (b == null || steps[i].placement?.drawn == true || floor != null && (b.min.y > floor + waist || b.max.y <= floor)) continue;
      map.rectangle(image, b, i == index ? 0x3574f0 : 0x28877e, number: n + 1);
    }
    if (active.bounds != null && !active.placed) {
      map.rectangle(
        image,
        active.bounds!,
        active.action == 'REJECT' ? 0xd44252 : 0x3574f0,
      );
    }
    if (active.socket != null) map.dot(image, readPoint(active.socket), true);
    return Pixels.of(image);
  }

  Model model(Pack pack, int index, {int? roof}) {
    final Model result = Model();
    // The objects of a layout stand in its ground, so the last block of a spot counts.
    final Map<GridPoint, String>? spots = planned ? <GridPoint, String>{} : null;
    final Map<GridPoint, Uint8List> tiles = <GridPoint, Uint8List>{};
    final Map<(String, int), String> turned = <(String, int), String>{};
    void put(GridPoint pos, String block) {
      if (roof != null && pos.y > roof) return;
      if (tiles.isNotEmpty) tiles.remove(pos);
      if (spots != null) {
        spots[pos] = block;
      } else {
        result.voxels.add((x: pos.x, y: pos.y, z: pos.z, block: block));
      }
    }

    for (final Model? part in <Model?>[land, ground]) {
      for (final Voxel v in part?.voxels ?? const <Voxel>[]) {
        put((x: v.x, y: v.y, z: v.z), v.block);
      }
    }
    final Map<String, Model> cache = <String, Model>{};
    for (final int i in placed) {
      if (i > index) break;
      final JigPlacement? p = steps[i].placement;
      if (p == null) continue;
      Model? object = p.model;
      if (object == null) {
        final Uint8List? data = pack.files['objects/${p.object}.iob'];
        if (data == null) continue;
        object = cache.putIfAbsent(p.object, () => FixedObject.read(data).model);
      }
      for (final Voxel v in object.voxels) {
        put(p.at(v), turned.putIfAbsent((v.block, p.turn), () => turnedBlock(v.block, p.turn)));
      }
      for (final BlockTile tile in object.tiles) {
        final GridPoint pos = p.at((x: tile.x, y: tile.y, z: tile.z, block: ''));
        if (roof == null || pos.y <= roof) tiles[pos] = tile.data;
      }
    }
    if (spots != null) {
      result.voxels.addAll(<Voxel>[
        for (final MapEntry<GridPoint, String> spot in spots.entries)
          (x: spot.key.x, y: spot.key.y, z: spot.key.z, block: spot.value),
      ]);
    }
    result.tiles.addAll(<BlockTile>[
      for (final MapEntry<GridPoint, Uint8List> tile in tiles.entries)
        (x: tile.key.x, y: tile.key.y, z: tile.key.z, data: tile.value),
    ]);
    return result;
  }
}

class JigProjection {
  static const side = 632;
  final JigBox box;
  late final scale =
      (side - 62) /
      math.max(box.max.x - box.min.x + 1, box.max.z - box.min.z + 1);
  late final left = (side - (box.max.x + box.min.x + 1) * scale) / 2;
  late final top = (side - (box.max.z + box.min.z + 1) * scale) / 2;
  JigProjection(this.box);
  factory JigProjection.piece(GridPoint size) =>
      JigProjection(JigBox(origin, size.last));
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

  void column(im.Image canvas, (int, int) at, int rgb) {
    int edge(double start, int i) => (start + i * scale).round();
    _fill(canvas, edge(left, at.$1), edge(top, at.$2), math.max(edge(left, at.$1), edge(left, at.$1 + 1) - 1),
        math.max(edge(top, at.$2), edge(top, at.$2 + 1) - 1), (int px) => _tint(px, rgb, 170));
  }

  void rectangle(im.Image canvas, JigBox b, int rgb, {int? number}) {
    final x = (left + b.min.x * scale).round(),
        z = (top + b.min.z * scale).round();
    final x2 = math.max(x, (left + (b.max.x + 1) * scale).round() - 1),
        z2 = math.max(z, (top + (b.max.z + 1) * scale).round() - 1);
    _fill(canvas, x, z, x2, z2, (px) => _tint(px, rgb, 150));
    im.drawRect(
      canvas,
      x1: x,
      y1: z,
      x2: x2,
      y2: z2,
      color: color(rgb),
      thickness: 2,
    );
    if (number != null && x2 - x > 36 && z2 - z > 23) {
      im.drawString(
        canvas,
        '$number',
        font: im.arial14,
        x: (x + x2) ~/ 2 - 4 * '$number'.length,
        y: (z + z2) ~/ 2 - 8,
        color: color(0xf6f6f6),
      );
    }
  }

  void dot(im.Image canvas, GridPoint p, bool active, {int? face}) {
    final (u, v) = location(p);
    final x = (u * side).round(), z = (v * side).round();
    if (x < 0 || x >= side || z < 0 || z >= side) return;
    final tint = color(active ? 0xffb733 : 0x96eada);
    im.fillCircle(
      canvas,
      x: x,
      y: z,
      radius: active ? 13 : 10,
      color: color(0x19222b),
    );
    im.fillCircle(canvas, x: x, y: z, radius: active ? 10 : 7, color: tint);
    if (face != null && face >= 0 && face < 4) {
      final offset = _steps[face];
      im.drawLine(
        canvas,
        x1: x,
        y1: z,
        x2: (x + offset.x * 23).clamp(0, side - 1),
        y2: (z + offset.z * 23).clamp(0, side - 1),
        color: tint,
        thickness: 4,
      );
    }
  }
}

/// A deterministic local layout illustrates joins before the desktop engine
/// runs. Iris additionally evaluates themes, global minima, neighbors, required
/// caps and its own random order. Never write the sketch into the pack.
extension JigSketch on JigGraph {
  JigReplay sketch(Json structure, int seed) {
    if (structure['layout'] case final Json layout) return _objects(layout, seed);
    final random = math.Random(seed);
    final planar = structure['mode'] == 'PLANAR_JIGSAW';
    final start = _string(structure['startPool'], IrisStructure.startPool);
    final maxDepth = _int(
      structure['maxDepth'],
      IrisStructure.maxDepth,
    ).clamp(IrisStructure.maxDepthRange.min, IrisStructure.maxDepthRange.max);
    final radius =
        _int(
          structure['maxSizeChunks'],
          IrisStructure.maxSizeChunks,
        ).clamp(IrisStructure.maxSizeChunksRange.min, IrisStructure.maxSizeChunksRange.max) *
        16;
    final steps = <JigStep>[], occupied = <JigBox>[], counts = <String, int>{};
    final pending =
        <
          ({
            GridPoint point,
            JigSocket socket,
            int spin,
            int depth,
            int priority,
          })
        >[];
    int omitted = 0, placed = 0;
    JigReplay finish([String? issue]) => JigReplay(
      steps,
      'Sketch · ${counted(placed, 'piece')}',
      omitted: omitted,
      diagnostics: [?issue],
    );
    void record(JigStep step) {
      if (steps.length < 20000 || step.placed) {
        steps.add(step);
      } else {
        omitted++;
      }
    }

    Iterable<Json> weighted(Json? source) sync* {
      final entries = jigItems(source?['pieces']).where((e) {
        final chance = e['chance'];
        return _int(e['weight'], IrisJigsawPieceEntry.weight) > 0 &&
            (chance is! num || chance >= 1 || random.nextDouble() < chance);
      }).toList();
      while (entries.isNotEmpty) {
        final sum = entries.fold<double>(0, (n, e) => n + _int(e['weight'], IrisJigsawPieceEntry.weight));
        var pick = random.nextDouble() * sum;
        var i = 0;
        for (; i < entries.length - 1; i++) {
          pick -= _int(entries[i]['weight'], IrisJigsawPieceEntry.weight);
          if (pick < 0) break;
        }
        yield entries.removeAt(i);
      }
    }

    void place(
      JigPiece p,
      GridPoint at,
      int spin,
      int depth, {
      JigSocket? joined,
      Json? socket,
      int priority = 0,
    }) {
      final box = JigBox.around(p.size, at, spin);
      if (p.collidable) occupied.add(box);
      placed++;
      counts[p.key] = (counts[p.key] ?? 0) + 1;
      final direction = '${(-spin % 4) * 90}°';
      record(
        JigStep(
          'PLACE',
          p.key,
          joined == null
              ? 'Start pool $start · $direction'
              : '$direction · Joined ${joined.name}',
          bounds: box,
          socket: socket,
          placement: JigPlacement(p.object, at, spin, collide: p.collidable),
        ),
      );
      if (p.terminal) return;
      for (final c in p.ordered) {
        if (c == joined || c.issue(p.size) != null) continue;
        final location = at.plus(p.offset(c, spin, planar));
        pending.add((
          point: location,
          socket: c,
          spin: spin,
          depth: depth + 1,
          priority: priority,
        ));
      }
    }

    final root = weighted(pool(start)).firstOrNull;
    if (root == null) return finish('No eligible pieces in start pool $start.');
    if (root['empty'] == true) {
      return finish('Start pool chose an empty entry.');
    }
    final first = piece(_string(root['piece'], ''));
    if (first == null || first.size == origin) {
      return finish('The start piece needs a fixed object.');
    }
    place(first, origin, first.rotatable ? random.nextInt(4) : 0, 0);

    while (pending.isNotEmpty && placed < 512) {
      var best = 0;
      for (int i = 1; i < pending.length; i++) {
        if (pending[i].priority > pending[best].priority) best = i;
      }
      final job = pending.removeAt(best), source = job.socket;
      final face = _turn(source.face, job.spin);
      final socket = <String, dynamic>{
        ...job.point.json,
        'pool': source.pool,
        'direction': directions[face].split('_').first,
        'target': source.target,
      };
      record(
        JigStep(
          'CONNECT',
          source.pool,
          'Looking for ${source.target}',
          socket: socket,
        ),
      );
      final primary = pool(source.pool),
          fallback = _string(primary?['fallback'], IrisJigsawPool.fallback);
      bool accepted = false;
      if (job.depth <= maxDepth) {
        search:
        for (final id in [
          if (job.depth < maxDepth) source.pool,
          if (fallback.isNotEmpty) fallback,
        ]) {
          if (id != source.pool) {
            record(JigStep('FALLBACK', id, 'Trying fallback', socket: socket));
          }
          for (final e in weighted(pool(id))) {
            if (e['empty'] == true) {
              record(JigStep('END', id, 'Empty entry', socket: socket));
              accepted = true;
              break search;
            }
            final key = _string(e['piece'], ''), target = piece(key);
            if (target == null || target.size == origin) {
              record(
                JigStep(
                  'REJECT',
                  key,
                  'Missing piece or object',
                  socket: socket,
                ),
              );
              continue;
            }
            final rules = target.rules;
            final cap = _int(rules['maximumPlacements'], IrisJigsawPieceRules.maximumPlacements);
            if (job.depth < _int(rules['minimumDepth'], IrisJigsawPieceRules.minimumDepth) ||
                job.depth > _int(rules['maximumDepth'], IrisJigsawPieceRules.maximumDepth) ||
                cap > 0 && (counts[key] ?? 0) >= cap) {
              record(
                JigStep(
                  'REJECT',
                  key,
                  'Piece depth or count limit',
                  socket: socket,
                ),
              );
              continue;
            }
            final rotations = [
              0,
              if (target.rotatable) ...[1, 2, 3],
            ]..shuffle(random);
            var tried = false;
            for (final spin in rotations) {
              for (final c in target.ordered) {
                if (!source.fits(c, spin, job.spin) ||
                    c.issue(target.size) != null) {
                  continue;
                }
                tried = true;
                final at = job.point
                    .plus(_steps[face])
                    .minus(target.offset(c, spin, planar));
                final b = JigBox.around(target.size, at, spin);
                final outside = [
                  b.min.x,
                  b.min.z,
                  b.max.x,
                  b.max.z,
                ].any((n) => n.abs() > radius);
                final overlap = target.collidable && occupied.any(b.intersects);
                if (outside || overlap) {
                  record(
                    JigStep(
                      'REJECT',
                      key,
                      outside ? 'Beyond structure range' : 'Collision',
                      bounds: b,
                      socket: socket,
                    ),
                  );
                  continue;
                }
                place(
                  target,
                  at,
                  spin,
                  job.depth,
                  joined: c,
                  socket: socket,
                  priority: _int(
                    source.raw['placementPriority'],
                    IrisJigsawConnector.placementPriority,
                  ),
                );
                accepted = true;
                break search;
              }
            }
            if (!tried) {
              record(
                JigStep('REJECT', key, 'No matching connector', socket: socket),
              );
            }
          }
        }
      }
      if (!accepted) {
        record(
          JigStep(
            'END',
            source.pool,
            job.depth >= maxDepth ? 'Depth limit' : 'No available candidate',
            socket: socket,
          ),
        );
      }
    }
    return finish(
      pending.isNotEmpty ? 'Reached the Iris limit of 512 pieces.' : null,
    );
  }
}

/// What a layout places. Only Iris plans where.
extension LayoutObjects on JigGraph {
  /// Every recipe and object that [layout] names, once and in its order.
  List<String> layoutObjects(Json layout) => <String>{
    for (final List<String> place in _places(layout, <String>{})) ...place,
  }.toList();

  /// The object [key] as [seed] makes it. [decay] stands in for the decay of a recipe.
  Model layoutModel(String key, int seed, {double? decay}) {
    final String? file = targetPath('objects', key);
    final Uint8List? bytes = pack.files[file];
    if (file == null || bytes == null) throw FormatException('Missing $key');
    if (!file.endsWith('.json')) return FixedObject.read(bytes).model;
    final Recipe recipe = Recipe(pack.read(file));
    if (recipe.issues.isNotEmpty) throw FormatException(recipe.issues.first);
    return Growth(pack, recipe, seed, 0, decay: decay).model();
  }

  Set<String> get _snippetTypes => <String>{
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

/// Until Iris has planned a layout, one object of each entry stands in rows.
extension _LayoutSketch on JigGraph {
  static const int _most = 36, _gap = 3;

  Model? _object(String key, int seed) {
    try {
      final Model model = layoutModel(key, seed);
      return model.voxels.isEmpty ? null : model;
    } on FormatException {
      return null;
    }
  }

  JigReplay _objects(Json layout, int seed) {
    final List<String> keys = <String>{
      for (final List<String> place in _places(layout, <String>{}))
        ...place.where((String key) => pack.files.containsKey(targetPath('objects', key))).take(1),
    }.toList();
    final List<(String, Model, JigBox)> objects = <(String, Model, JigBox)>[];
    for (final String key in keys.take(_most)) {
      final Model? model = _object(key, seed);
      if (model != null) objects.add((key, model, JigBox.of(model)));
    }
    final int area = objects.fold(0, (int sum, (String, Model, JigBox) object) {
      final GridPoint size = object.$3.size;
      return sum + (size.x + _gap) * (size.z + _gap);
    });
    final double width = math.sqrt(area * 1.4);
    final List<GridPoint> corners = <GridPoint>[];
    int x = 0, z = 0, depth = 0, across = 0;
    for (final (_, _, JigBox box) in objects) {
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
    return JigReplay(
      <JigStep>[
        for (final (int i, (String key, Model model, JigBox box)) in objects.indexed)
          () {
            final GridPoint corner = corners[i].minus(middle);
            return JigStep(
              'PLACE',
              key,
              '',
              type: 'objects',
              bounds: JigBox(corner, corner.plus(box.size.last)),
              placement: JigPlacement(key, corner.minus(box.min), 0, model: model),
            );
          }(),
      ],
      'Sketch · ${counted(objects.length, 'object')}',
      planned: true,
      omitted: math.max(0, keys.length - _most),
    );
  }
}

/// Unsigned, north-up object view. The topmost occupied Y controls the
/// brightness. Connectors use object-local coordinates, including air cells.
extension SocketDrawing on JigPiece {
  JigProjection get projection => JigProjection.piece(size);
  int? hit(double u, double v) {
    final image = projection;
    double best = math.max(
      15.0 / JigProjection.side,
      image.scale * .55 / JigProjection.side,
    );
    int? result;
    for (final c in sockets) {
      final (x, z) = image.location(c.position);
      final distance = math.sqrt(math.pow(x - u, 2) + math.pow(z - v, 2));
      if (distance < best) {
        result = c.index;
        best = distance;
      }
    }
    return result;
  }

  Pixels outline(Model model, int selected) {
    final view = projection;
    final image = view.grid();
    final heights = <(int, int), int>{};
    for (final v in model.voxels) {
      final local = (x: v.x, y: v.y, z: v.z).plus(size.center);
      if (!size.contains(local)) continue;
      final cell = (local.x, local.z);
      heights[cell] = math.max(heights[cell] ?? 0, local.y);
    }
    for (final e in heights.entries) {
      final (x, z) = e.key;
      final t = (e.value + 1) / size.y;
      final x1 = (view.left + x * view.scale).round(),
          y1 = (view.top + z * view.scale).round();
      final x2 = ((view.left + (x + 1) * view.scale).round() - 1).clamp(
        x1,
        JigProjection.side - 1,
      );
      final y2 = ((view.top + (z + 1) * view.scale).round() - 1).clamp(
        y1,
        JigProjection.side - 1,
      );
      fillOpaque(image, x1, y1, x2, y2,
          (32 + 72 * t).round() << 16 | (63 + 104 * t).round() << 8 | (98 + 139 * t).round());
    }
    for (final active in [false, true]) {
      for (final c in sockets) {
        if (!size.contains(c.position) || active != (selected == c.index)) {
          continue;
        }
        view.dot(image, c.position, active, face: c.face);
        if (c.face >= 4) {
          final (u, v) = view.location(c.position);
          im.drawString(
            image,
            c.face == 4 ? 'Up' : 'Dn',
            font: im.arial14,
            x: (u * JigProjection.side).round() + 14,
            y: (v * JigProjection.side).round() - 9,
            color: view.color(0xffcf8c),
          );
        }
      }
    }
    return Pixels.of(image);
  }
}
