import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'cave_pools.dart' show CaveWaterworks;
import 'cave_water_style.dart' show CavePoolStyle, CrevasseStyle;
import 'caves.dart';
import 'iris_engine.dart' show CaveCrevasses;
import 'iris_values.dart' show IrisCrevasses;
import 'smooth_noise.dart';
import 'pack.dart';
import 'pack_noise.dart';

const int _size = CaveVolume.n;

/// The deepest crevasse fits under a floor on this layer.
const int _ground = IrisCrevasses.MAX_DEPTH + CaveCrevasses.ROCK_BELOW + 1;

/// The least rock to leave under a floor to have its ceiling in view as well.
const int _shallow = 10;

/// The place to see [biome] in, which is its own cavern if it cuts one.
Future<CaveVolume> caveRoom(Pack pack, PackNoise noise, int seed, String biome, bool Function() active) async =>
    switch (pack.cavernOf('biomes/$biome.json')) {
      (final String path, final Json design) => await _cavern(pack, noise, seed, path, design, active) ?? caveStage(seed),
      null => caveStage(seed),
    };

/// A room that any biome fits in, open on the two sides that face the camera.
/// One half is level, the other has a dip for a pool under a slope for the
/// pools above it.
CaveVolume caveStage(int seed) {
  final CaveVolume cave = CaveVolume(0, 0, 0, '$seed', <String>['']);
  final SmoothNoise noise = SmoothNoise(seed, 13);
  double ease(double t) => t * t * (3 - 2 * t);
  double bend(int at) => math.pow(math.max(0, 1 - (at - 5) / 30), 4).toDouble();
  for (int z = 0; z < _size; z++) {
    for (int x = 0; x < _size; x++) {
      final double wide = x.toDouble(), deep = z.toDouble();
      final double wall = 1 - math.sqrt(math.sqrt(bend(x) + bend(z))) + .05 * noise.at(wide, 90, deep);
      if (wall <= 0) continue;
      final double side = ease(((x - 30) / 8).clamp(0, 1).toDouble());
      final double slope = math.max(0, (_pool.$2 - 8 - z) / 4) * side;
      final double dip = math.max(0, 1 - (math.pow(x - _pool.$1, 2) + math.pow(z - _pool.$2, 2)) / 81) * 2.6;
      final double foot = _ground + slope - dip + 9 * math.pow(math.max(0, 1 - wall * 5), 2);
      final double head = _ground + 11 + 14 * math.sqrt(math.min(1, wall * 2.2)) + noise.at(wide, 0, deep);
      for (int y = foot.round(); y <= head; y++) {
        cave.cells[CaveVolume.index(x, y, z)] = CaveCell.open.index;
      }
    }
  }
  return cave;
}

const (int, int) _pool = (46, 40), _crack = (18, 26);

/// A piece of [cave] with its floor and its pillars in view, or null where it
/// has none.
Future<CaveVolume?> _cavern(Pack pack, PackNoise noise, int seed, String path, Json cave, bool Function() active) async {
  final Json room = cave['cavern'];
  final WorldHeight world = WorldHeight.read(pack.read(pack.dimension), pack);
  // The room is of one biome, also where the cavern paints another.
  final Json design = <String, dynamic>{...cave}..remove('biome');
  final Json bare = <String, dynamic>{
    ...design,
    'allowFluid': false,
    'cavern': <String, dynamic>{...room}..remove('pillars'),
  };
  Future<CaveVolume> cut(Json design, int x, int y, int z, {int step = 1}) async =>
      await CaveVolume.carved(noise.cave(pack, path, design, seed), CavePosition(path, x: x, y: y, z: z), world, active, step: step) ??
      (throw const FormatException('Estimate cancelled'));
  int y = caveMiddle(design, world);
  Future<_Overview> look(int y) async => _Overview(await cut(bare, 0, y, 0, step: _Overview.stride));
  _Overview view = await look(y);
  while (view.sunken) {
    final _Overview below = await look(y -= _size ~/ 2);
    if (below.cave.y == view.cave.y) break;
    view = below;
  }
  CaveVolume? best;
  double most = double.negativeInfinity;
  for (final (int, int) place in view.places) {
    final (int floor, int ceiling) = view.heights(place);
    final int spare = _size - 3 - (ceiling - floor), under = spare < _shallow ? _ground : math.min(_ground, spare);
    const int half = _size ~/ 2;
    final CaveVolume next =
        await cut(design, view.cave.x + place.$1 * _Overview.stride + half, floor - under + half, view.cave.z + place.$2 * _Overview.stride + half);
    final int all = _pillars(next, 0), close = _pillars(next, 2 * _size - 14);
    // A pillar in the front corner stands before all the others.
    final double shown = next.counts[CaveCell.open.index] / 10 + all - close * 6;
    if (shown > most) (best, most) = (next, shown);
    if (close == 0 && all > _size || room['pillars'] == null) break;
  }
  return best;
}

/// The cells of pillars that are at least [near] steps on the way to the camera.
int _pillars(CaveVolume cave, int near) {
  int found = 0;
  for (int i = 0; i < cave.cells.length; i++) {
    if (cave.cells[i] == CaveCell.pillar.index && i % _size + i ~/ _size % _size >= near) found++;
  }
  return found;
}

/// A cavern over a wide stretch of land, to find the best place to look at it.
class _Overview {
  /// The blocks between two columns.
  static const int stride = 4;
  static const int _window = _size ~/ stride, _last = _window - 1, _tries = 3;
  final CaveVolume cave;

  /// The lowest and the highest open layer in every column, or -1.
  final Int8List _floors = Int8List(_size * _size)..fillRange(0, _size * _size, -1);
  final Int8List _ceilings = Int8List(_size * _size)..fillRange(0, _size * _size, -1);

  _Overview(this.cave) {
    for (int i = 0; i < cave.cells.length; i++) {
      if (cave.cells[i] == CaveCell.rock.index) continue;
      final int column = i % _floors.length, layer = i ~/ _floors.length;
      if (_floors[column] < 0) _floors[column] = layer;
      _ceilings[column] = layer;
    }
  }

  /// Pieces with much floor, walls at the back and none in front, best first.
  late final List<(int, int)> places = () {
    final Map<(int, int), double> scores = <(int, int), double>{
      for (int z = 0; z + _window <= _size; z++)
        for (int x = 0; x + _window <= _size; x++)
          if (_score(x, z) case final double score) (x, z): score,
    };
    final List<(int, int)> best = <(int, int)>[];
    while (best.length < _tries && scores.isNotEmpty) {
      final (int x, int z) = scores.keys.reduce(((int, int) a, (int, int) b) => scores[b]! > scores[a]! ? b : a);
      best.add((x, z));
      scores.removeWhere(((int, int) at, double _) => (at.$1 - x).abs() < _window ~/ 2 && (at.$2 - z).abs() < _window ~/ 2);
    }
    return best;
  }();

  late final int _tallest = Iterable<int>.generate(_floors.length, (int column) => _ceilings[column] - _floors[column]).reduce(math.max);

  /// Null without an opening. The camera looks from the front corner, so what
  /// is not open there hides the floor, and an opening at the back shows no wall.
  double? _score(int x, int z) {
    const double hidden = 8.0 * _last * _last, bare = hidden / 4;
    double score = 0;
    bool open = false;
    for (int v = 0; v < _window; v++) {
      for (int u = 0; u < _window; u++) {
        final int column = (z + v) * _size + x + u, near = u + v;
        final bool rock = _floors[column] < 0;
        if (near * 2 > _last * 3) score -= rock ? hidden : hidden * (1 - (_ceilings[column] - _floors[column]) / _tallest);
        if (rock) continue;
        open = true;
        score += near * near;
        if (u == 0 || v == 0) score -= bare;
      }
    }
    return open ? score : null;
  }

  /// The open layers of every column at [place] that has some, in order.
  List<int> _layers(Int8List layers, (int, int) place) => <int>[
        for (int v = 0; v < _window; v++)
          for (int u = 0; u < _window; u++)
            if (layers[(place.$2 + v) * _size + place.$1 + u] case final int layer when layer >= 0) layer,
      ]..sort();

  /// Whether most of the floor lies below the picture.
  bool get sunken {
    if (places.isEmpty) return false;
    final List<int> floors = _layers(_floors, places.first);
    return floors[floors.length ~/ 2] == 0;
  }

  /// The floor and the ceiling at [place] without their extremes.
  (int, int) heights((int, int) place) {
    final List<int> floors = _layers(_floors, place), ceilings = _layers(_ceilings, place);
    return (cave.y + floors[floors.length ~/ 10], cave.y + ceilings[floors.length * 9 ~/ 10]);
  }
}

/// Opens a crevasse and a pool where they are seen best, or as near to it as
/// the floor lets them.
void stageWater(CaveWaterworks works) {
  _first(works, _crack, (int x, int y, int z) {
    final CrevasseStyle? style = works.styleAt(x, y, z)?.crevasses;
    return style != null && style.chance > 0 && works.crevasse(x, y - 1, z, style);
  });
  _first(works, _pool, (int x, int y, int z) {
    final CavePoolStyle? style = works.styleAt(x, y, z)?.pools;
    return style != null && style.density > 0 && works.pool(x, y, z, style);
  });
}

void _first(CaveWaterworks works, (int, int) best, bool Function(int x, int y, int z) open) {
  const int step = 4, tries = 80;
  int floor(int x, int z) {
    int y = 1;
    while (y < _size && !works.space.open(x, y, z)) {
      y++;
    }
    return y;
  }

  int away((int, int, int) at) => (at.$1 - best.$1) * (at.$1 - best.$1) + (at.$3 - best.$2) * (at.$3 - best.$2);
  final List<(int, int, int)> floors = <(int, int, int)>[
    for (int z = best.$2 % step; z < _size; z += step)
      for (int x = best.$1 % step; x < _size; x += step)
        // What the pillars paint has water of its own.
        if (floor(x, z) case final int y when y < _size && works.space.labels[works.space.at(x, y, z)] == 0) (x, y, z),
  ]..sort(((int, int, int) a, (int, int, int) b) => away(a) - away(b));
  for (final (int x, int y, int z) in floors.take(tries)) {
    if (open(x, y, z)) return;
  }
}
