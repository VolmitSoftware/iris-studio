import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'caves.dart' show flatGround;
import 'iris_noise.dart';
import 'iris_options.dart' show caveReads;
import 'land_ground.dart';
import 'land_source.dart';
import 'map_colours.dart' show borrowedBiome, readOrEmpty;
import 'pack.dart';
import 'preview_inputs.dart';
import 'shaped_ground.dart';

/// The noise of Iris for the packs of Studio. It hands Iris each file once and keeps what is still true after an edit.
class PackNoise {
  static const int _mostFields = 256, _mostCaves = 64;
  final IrisNoise iris;
  late final IrisPack _files = iris.pack();
  Pack? _pack;
  Map<String, Uint8List> _given = <String, Uint8List>{};
  final LinkedHashMap<String, IrisField> _fields = LinkedHashMap<String, IrisField>();
  final LinkedHashMap<String, IrisCarving> _caves = LinkedHashMap<String, IrisCarving>();
  final Map<String, Land> _lands = <String, Land>{};

  /// The loot tables that Iris has. It draws no land from them, so [_follow] leaves them out.
  final Map<String, Uint8List> _tables = <String, Uint8List>{};

  /// The land from other dimensions that Iris has, with its number in [Pack.lands].
  final Map<String, int> _borrowed = <String, int>{};
  PackNoise(this.iris);

  /// Brings the land that regions of [pack] take from elsewhere, which [land] needs.
  Future<void> borrow(Pack pack, LandSource? source) async {
    if (source == null) return;
    for (final String file in landsOf(pack)) {
      if (_borrowed[file] == pack.lands) continue;
      final Uint8List? land = await source(file);
      if (land != null) {
        _files.put(file, land);
        _borrowed[file] = pack.lands;
      } else if (_borrowed.remove(file) != null) {
        _files.remove(file);
      }
    }
  }

  /// Brings the files of Iris to those of [pack].
  void _follow(Pack pack) {
    final Pack source = pack is PackTrace ? pack.source : pack;
    if (identical(_pack, source)) return;
    final Map<String, Uint8List> wanted = <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in source.files.entries)
        if (IrisNoise.reads(file.key)) file.key: file.value,
    };
    bool noisy = false;
    void changed(String path) => noisy |= !path.startsWith('dimensions/') && !path.startsWith('regions/') && !path.startsWith('biomes/');
    for (final String path in _given.keys) {
      if (wanted.containsKey(path)) continue;
      _files.remove(path);
      changed(path);
    }
    wanted.forEach((String path, Uint8List text) {
      if (identical(_given[path], text)) return;
      _files.put(path, text);
      changed(path);
    });
    _given = wanted;
    _pack = source;
    if (!noisy) return;
    _fields.clear();
    _caves.clear();
  }

  /// Throws a [NoiseProblem]. [source] is a key in [pack] or the document itself.
  IrisField field(Pack pack, NoiseKind kind, Object source, int seed) {
    if (pack is PackTrace) pack.use(noiseFiles(pack.source, kind, source));
    _follow(pack);
    final String key = '${kind.name} $seed ${source is String ? source : jsonEncode(source)}';
    final IrisField field = _fields.remove(key) ?? _files.open(kind, source, seed);
    if (_fields.length >= _mostFields) _fields.remove(_fields.keys.first);
    return _fields[key] = field;
  }

  /// The same as [field], for a source that nobody asks for again.
  IrisField once(Pack pack, NoiseKind kind, Object source, int seed) {
    _follow(pack);
    return _files.open(kind, source, seed);
  }

  /// The cave in [design] under flat ground. Without a seed it rolls from the name of [file], and [offset] moves it to
  /// another seed. Throws a [NoiseProblem].
  IrisCarving cave(Pack pack, String file, Json design, int seed, {int offset = 0}) {
    if (pack is PackTrace) pack.use(noiseFiles(pack.source, NoiseKind.style, design));
    _follow(pack);
    final Json dimension = pack.read(pack.dimension);
    final int ground = flatGround(WorldHeight.read(dimension, pack));
    final String name = file.startsWith('caves/') ? file.substring('caves/'.length, file.length - '.json'.length) : '';
    final String key = jsonEncode(<Object?>[
      name, design, seed, offset, ground, pack.dimension,
      for (final String part in caveReads) dimension[part],
    ]);
    final IrisCarving cave = _caves.remove(key) ??
        _files.cave(design, key: name, dimension: _dimensionOf(pack), seed: seed, offset: offset, ground: ground);
    if (_caves.length >= _mostCaves) _caves.remove(_caves.keys.first);
    return _caves[key] = cave;
  }

  /// The ores in [rows], a list as a biome, a region or a dimension has it. Throws a [NoiseProblem].
  IrisOres ores(Pack pack, List<Json> rows, int seed) {
    if (pack is PackTrace) {
      for (final Json row in rows) {
        pack.use(noiseFiles(pack.source, NoiseKind.style, row));
      }
    }
    _follow(pack);
    return _files.ores(rows, seed);
  }

  static String _dimensionOf(Pack pack) => pack.dimension.substring('dimensions/'.length, pack.dimension.length - '.json'.length);

  /// The dimension of [pack], or only its [region]. Throws a [NoiseProblem].
  Land land(Pack pack, int seed, {String? region}) {
    if (pack is PackTrace) pack.useLand();
    _follow(pack);
    final String key;
    if (region == null) {
      key = _dimensionOf(pack);
    } else {
      // Its own name keeps the world of the whole dimension open.
      key = 'studio-region';
      final Json dimension = (pack is PackTrace ? pack.source : pack).read(pack.dimension);
      _files.put('dimensions/$key.json', encodeDocument(_within(dimension, region)));
    }
    final IrisWorld world;
    try {
      world = _files.world(key, seed);
    } on NoiseProblem catch (problem) {
      if (region == null) rethrow;
      throw NoiseProblem(problem.file, problem.at, problem.message.replaceAll(key, _dimensionOf(pack)), limit: problem.limit);
    }
    final Land? known = _lands[key];
    if (known != null && known.seed == seed && known.world.revision == world.revision) return known;
    return _lands[key] = Land(world, seed, iris.rows);
  }

  /// What [IrisPack.chests] says about the loot table [file]. Null once [active] is false.
  Future<Int32List?> chests(Pack pack, String file, int from, int to, List<int> sizes, bool Function() active) async {
    Int32List? all;
    final bool done = await inPieces(from, to, 100, active, (int low, int high) {
      final Int32List some = _chests(pack, file, low, high, sizes);
      final Int32List sum = all ??= some;
      if (identical(sum, some)) return;
      for (int i = IrisPack.chestSlots * 2; i < sum.length; i++) {
        sum[i] += some[i];
      }
    });
    return done ? all : null;
  }

  // Another job may have brought its own files since the last piece.
  Int32List _chests(Pack pack, String file, int from, int to, List<int> sizes) {
    _follow(pack);
    final Uint8List? table = pack.files[file];
    if (table == null) {
      if (_tables.remove(file) != null) _files.remove(file);
    } else if (!identical(_tables[file], table)) {
      _files.put(file, _tables[file] = table);
    }
    return _files.chests(file.substring('loot/'.length, file.length - '.json'.length), from, to, sizes);
  }

  static Json _within(Json dimension, String region) => <String, dynamic>{
    for (final MapEntry<String, dynamic> entry in dimension.entries)
      if (entry.key != 'focus' && entry.key != 'focusRegion') entry.key: entry.value,
    'regions': <String>[region],
  };
}

/// The files that [source] leads to, with those that are missing.
Set<String> noiseFiles(Pack pack, NoiseKind kind, Object source) {
  final Set<String> files = <String>{};
  late final void Function(Object? value) walk;
  void open(String path) {
    if (!files.add(path) || !pack.files.containsKey(path)) return;
    try {
      walk(pack.read(path));
    } on FormatException {
      return;
    }
  }

  walk = (Object? value) {
    switch (value) {
      case final List<dynamic> list:
        list.forEach(walk);
      case final Map<String, dynamic> doc:
        for (final MapEntry<String, dynamic>(:String key, :dynamic value) in doc.entries) {
          // An expression file keeps its formula under the same name.
          if (key == 'expression' && value is String && pack.files.containsKey('expressions/$value.json')) open('expressions/$value.json');
          walk(value);
        }
      case final String text when text.startsWith('snippet/'):
        // A reference may leave out the kind of the snippet.
        final String name = '${text.substring('snippet'.length)}${text.endsWith('.json') ? '' : '.json'}';
        pack.files.keys.where((String path) => path.startsWith('snippet/') && path.endsWith(name)).forEach(open);
        files.add('snippet$name');
    }
  };
  source is String && kind != NoiseKind.style ? open('${kind.name}s/$source.json') : walk(source);
  return files;
}

/// A world of Iris with the ground that was read from it.
class Land {
  static const int _side = 16, _most = 1600;
  final IrisWorld world;
  final int seed, _rows;
  final LinkedHashMap<(int, int, int), LandTile> _tiles = LinkedHashMap<(int, int, int), LandTile>();
  Land(this.world, this.seed, this._rows);

  /// What maps show of the biomes that come from another dimension, by the file that the pack does not have.
  late final Map<String, Json> _borrowed = <String, Json>{
    for (final (int id, String key) in world.biomes.indexed)
      if (key.contains(':')) 'biomes/$key.json': borrowedBiome(key, world.colors[id]),
  };

  /// The document at [path], empty for one that the [pack] does not have.
  Json read(Pack pack, String path) => _borrowed[path] ?? readOrEmpty(pack, path);

  final Map<(String, bool), LandGround> _grounds = <(String, bool), LandGround>{};

  /// What the borrowed biome at [path] is made of above the sea or, if [wet], below it. The first column that asks
  /// decides for all.
  LandGround ground(String path, int x, int z, {required bool wet}) => _grounds[(path, wet)] ??= LandGround(world.ground(x, z));

  /// The rows worth asking for at once.
  int get rows => _rows;

  static const int _mostSolid = 2;
  final LinkedHashMap<(int, int), SolidRows> _solid = LinkedHashMap<(int, int), SolidRows>();

  /// The ground with its 3D terrain in the square of 512 blocks from the block [x], [z].
  SolidRows solid(int x, int z) {
    final SolidRows rows = _solid.remove((x, z)) ?? SolidRows(world, x, z, _rows);
    if (_solid.length >= _mostSolid) _solid.remove(_solid.keys.first);
    return _solid[(x, z)] = rows;
  }

  /// Blocks [step] apart, from ([left], [top]) counted in steps, with their regions, biomes and heights. The next
  /// stretch of land often shows most of them again.
  Future<LandCells?> cells(int step, int left, int top, int size, bool Function() active) async {
    final LandCells out = LandCells(size);
    final int west = (left / _side).floor(), east = ((left + size - 1) / _side).floor();
    final int north = (top / _side).floor(), south = ((top + size - 1) / _side).floor();
    for (int v = north; v <= south; v++) {
      final bool on = await inPieces(west, east + 1, 1, active, (int u, int _) {
        final LandTile tile = _tile(step, u, v);
        final int x0 = math.max(left, u * _side), x1 = math.min(left + size, (u + 1) * _side);
        for (int z = math.max(top, v * _side); z < math.min(top + size, (v + 1) * _side); z++) {
          final int from = (z - v * _side) * _side + x0 - u * _side, to = (z - top) * size + x0 - left, count = x1 - x0;
          out.regions.setRange(to, to + count, tile.regions, from);
          out.biomes.setRange(to, to + count, tile.biomes, from);
          out.heights.setRange(to, to + count, tile.heights, from);
        }
      });
      if (!on) return null;
    }
    return out;
  }

  LandTile _tile(int step, int u, int v) {
    final (int, int, int) key = (step, u, v);
    final LandTile? known = _tiles.remove(key);
    if (known != null) return _tiles[key] = known;
    final LandTile tile = LandTile();
    world.fill(<Ground, TypedData>{Ground.region: tile.regions, Ground.biome: tile.biomes, Ground.height: tile.heights},
        NoiseArea(step: step.toDouble(), width: _side, height: _side, column: -u * _side, row: -v * _side), 0, _side);
    if (_tiles.length >= _most) _tiles.remove(_tiles.keys.first);
    return _tiles[key] = tile;
  }

  final Map<(int, int), double> _single = <(int, int), double>{};
  final Float32List _height = Float32List(1);

  /// The height of one block.
  double height(int x, int z) => _single[(x, z)] ??= _read(x, z);
  double _read(int x, int z) {
    if (_single.length > 40000) _single.clear();
    world.fill(<Ground, TypedData>{Ground.height: _height}, NoiseArea(x: x.toDouble(), z: z.toDouble(), width: 1, height: 1), 0, 1);
    return _height[0];
  }
}

class LandTile extends LandCells {
  LandTile() : super(Land._side);
}

/// Square cells of land, row by row.
class LandCells {
  final Uint16List regions, biomes;
  final Float32List heights;
  LandCells(int size)
      : regions = Uint16List(size * size),
        biomes = Uint16List(size * size),
        heights = Float32List(size * size);
}

/// Reads single places of a field that lie [step] apart. It takes them in squares, because neighbours follow.
class FieldReader {
  // Under ground only the walls are read, and each layer has squares of its own.
  static const int _wide = 16, _small = 4;

  /// The most that it remembers.
  static const int squares = 4096;
  final IrisField field;
  final double step;
  final LinkedHashMap<(int, int, double), Float32List> _squares = LinkedHashMap<(int, int, double), Float32List>();
  int _u = 0, _v = 0;
  double _y = 0;
  Float32List? _last;
  FieldReader(this.field, [this.step = 1]);

  double at(int i, int j, [double y = 0]) {
    if (!field.volume) y = 0;
    final int side = y == 0 ? _wide : _small;
    final int u = (i / side).floor(), v = (j / side).floor();
    Float32List? square = _last;
    if (square == null || u != _u || v != _v || y != _y) {
      _u = u;
      _v = v;
      _y = y;
      square = _last = _square(side, u, v, y);
    }
    return square[(j - v * side) * side + i - u * side];
  }

  /// Reads what [at] will be asked for in one go: i, j and y of one place after the other.
  void expect(Float64List places) {
    if (!field.volume) return;
    final Set<(int, int, double)> wanted = <(int, int, double)>{
      for (int at = 0; at < places.length; at += 3)
        if (places[at + 2] != 0) ((places[at] / _small).floor(), (places[at + 1] / _small).floor(), places[at + 2]),
    }..removeWhere(_squares.containsKey);
    const int size = _small * _small;
    final Float64List cells = Float64List(wanted.length * size * 3);
    int at = 0;
    for (final (int u, int v, double y) in wanted) {
      for (int i = 0; i < size; i++) {
        cells[at++] = (u * _small + i % _small) * step;
        cells[at++] = (v * _small + i ~/ _small) * step;
        cells[at++] = y;
      }
    }
    final Float32List values = Float32List(wanted.length * size);
    if (wanted.isNotEmpty) field.read(values, cells);
    for (final (int i, (int, int, double) key) in wanted.indexed) {
      _keep(key, Float32List.sublistView(values, i * size, (i + 1) * size));
    }
  }

  /// The values at scattered places: i, j and y of one after the other.
  Float32List all(Float64List places) {
    for (int at = 0; at < places.length; at += 3) {
      places[at] *= step;
      places[at + 1] *= step;
    }
    final Float32List values = Float32List(places.length ~/ 3);
    field.read(values, places);
    return values;
  }

  /// The value at a place between the others.
  double near(double x, double z) {
    field.fill(_one, NoiseArea(x: x * step, z: z * step, width: 1, height: 1), 0, 1);
    return _one[0];
  }

  final Float32List _one = Float32List(1);

  Float32List _square(int side, int u, int v, double y) {
    final (int, int, double) key = (u, v, y);
    final Float32List? known = _squares.remove(key);
    if (known != null) return _squares[key] = known;
    final Float32List square = Float32List(side * side);
    field.fill(square, NoiseArea(step: step, width: side, height: side, column: -u * side, row: -v * side), 0, side, y == 0 ? null : y);
    return _keep(key, square);
  }

  Float32List _keep((int, int, double) key, Float32List square) {
    if (_squares.length >= squares) _squares.remove(_squares.keys.first);
    return _squares[key] = square;
  }
}
