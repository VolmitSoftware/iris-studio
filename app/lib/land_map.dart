import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'host.dart';
import 'iris_noise.dart';
import 'iris_values.dart';
import 'map_colours.dart';
import 'materials.dart' show layersFor, resolveMaterial;
import 'pack.dart';
import 'pack_noise.dart';
import 'pixels.dart';
import 'placement.dart';
import 'terrain_grid.dart' show showsBanks, showsRivers;
import 'water_config.dart';

/// Some rows of a map. The coarse ones come first. [shade] is there for maps that rivers change: 0 on the sea, else the
/// light in steps of [MapSheet.lightStep]. That of a height map leaves out its hills.
typedef MapRows = ({int from, int to, Uint32List rgba, ByteData labels, Int16List? heights, Uint8List? shade});

/// What a map shows and what it leaves out.
typedef MapHead = ({Map<int, MapSubject> subjects, List<String> missing, int bottom, int top, int fluid});

/// What estimated rivers change on a map, pixel by pixel: their features or -1, the ground with their beds and banks or
/// [dryGround], and the biomes on it. [banks] are the biomes that only a river brings.
typedef MapWater = ({Int8List features, Int16List? heights, Uint16List? surface, List<MapSubject> banks});
const int dryGround = -32768;

/// Draws the regions, biomes and heights of Iris for the layer of a [request].
class LandMap {
  final Pack _pack;
  final Land land;
  final MapRequest request;
  final Map<int, MapSubject> subjects = <int, MapSubject>{};
  final Map<String, Json> _docs = <String, Json>{};
  late final List<int> _colours;
  late final int _regions = land.world.biomes.length;
  late final int? _highlight = request.highlight == null
      ? null
      : subjects.values.where((MapSubject subject) => subject.path == request.highlight).firstOrNull?.id ?? -2;

  LandMap(PackNoise noise, this._pack, int seed, this.request) : land = noise.land(_pack, seed, region: request.region) {
    final List<String> paths = <String>[
      for (final String key in land.world.biomes) 'biomes/$key.json',
      for (final String key in land.world.regions) 'regions/$key.json',
    ];
    final bool caves = request.layer == 'CAVE_LAND';
    for (final (int id, String path) in paths.indexed) {
      final Json doc = _read(path);
      final MapSubject subject = subjectOf(id, path, doc);
      subjects[id] = caves && id < _regions && doc['color'] == null ? MapSubject(id, caveColour(id), path, subject.name) : subject;
    }
    final Map<int, double> loads = <int, double>{
      if (request.layer.endsWith('_LOAD'))
        for (int id = 0; id < _regions; id++) id: _load(_read(paths[id])),
    };
    final double heaviest = loads.values.fold(0, math.max);
    _colours = <int>[
      for (int id = 0; id < paths.length; id++)
        loads.isEmpty || id >= _regions ? subjects[id]!.color : loadColour(heaviest == 0 ? 0 : loads[id]! / heaviest),
    ];
  }

  Json _read(String path) => _docs[path] ??= land.read(_pack, path);

  /// The load of [biome] as Iris measures it for a load view.
  double _load(Json biome) {
    double sum(Json owner, String list, double Function(Json row) weight) => layersFor(owner, list)
        .fold(0, (double total, dynamic entry) => switch (resolveMaterial(_pack, entry)) { final Json row => total + weight(row), null => total });
    double placed(Json row) =>
        (numberOr(row['density'], IrisObjectPlacement.density) * numberOr(row['chance'], IrisObjectPlacement.chance)).toDouble();
    return switch (request.layer) {
      'OBJECT_LOAD' => sum(biome, 'objects', placed) +
          sum(resolveMaterial(_pack, biome['proceduralObjects']) ?? const <String, dynamic>{}, 'recipes', placed),
      'DECORATOR_LOAD' => sum(biome, 'decorators', (Json row) =>
          (math.max(1, numberOr(row['stackMax'], IrisDecorator.stackMax)) * numberOr(row['chance'], IrisDecorator.chance)).toDouble()),
      _ => layersFor(biome, biome['layers'] == null ? '' : 'layers').length.toDouble(),
    };
  }

  /// The rivers and the sea have subjects of their own.
  bool get _river => request.layer == 'RIVER';
  MapHead get head => (
    subjects: _river ? waterFeatures : subjects,
    missing: land.world.missingAt(request.scale),
    bottom: land.world.bottom,
    top: land.world.top,
    fluid: land.world.fluid,
  );

  bool get _flooded => showsRivers(request);
  bool get _coastal => request.region != null || request.layer == 'BIOME' || request.layer == 'HEIGHT' || request.layer.endsWith('_LOAD');

  /// The widths of the cells in which the map gets finer. 0 has colours without heights.
  List<int> passes({required bool rough}) {
    if (!request.shading && !_flooded && !_coastal && request.layer != 'CONTINENT') return const <int>[0];
    // Hills show in cells of two. The height map is read block by block, and close up a block costs next to nothing.
    final int finest = request.layer == 'HEIGHT' || request.scale <= 1 || request.size <= 224 ? 1 : 2;
    return <int>[if (rough) ...<int>[0, 8], finest];
  }

  /// The most blocks between two rows whose heights belong together.
  int get rows => land.rows;

  late final double _west = request.x - request.size / 2 * request.scale, _north = request.z - request.size / 2 * request.scale;

  /// Draws the rows [from] to [to] with heights in cells of [cell]. Null once [active] is false.
  Future<MapRows?> draw(int cell, int from, int to, bool Function() active) async {
    final int n = request.size, count = (to - from) * n;
    // The row above shows where a region ends.
    final NoiseArea area = NoiseArea(x: _west, z: _north, step: request.scale, width: n + 1, height: to - from + 1, column: 1, row: 1 - from);
    final Ground? own = switch (request.layer) {
      'BIOME_LAND' => Ground.land,
      'BIOME_SEA' => Ground.sea,
      'CAVE_LAND' => Ground.cave,
      'REGION' when request.region == null => null,
      'CONTINENT' || 'RIVER' => null,
      _ => Ground.biome,
    };
    final Map<Ground, TypedData> flat = _flat[(from, to, own)] ??= await _fill(<Ground>[Ground.region, ?own], area, active);
    if (flat.isEmpty) return null;
    final Uint16List regions = flat[Ground.region]! as Uint16List;
    final Uint16List? biomes = flat[own] as Uint16List?;
    final _Relief? relief = cell == 0 ? null : await _relief(cell, from, to, active);
    if (cell != 0 && relief == null) return null;

    final Uint32List rgba = Uint32List(count);
    final ByteData labels = ByteData(count * 2);
    final bool high = request.layer == 'HEIGHT';
    final Int16List? heights = high ? Int16List(count) : null;
    final int fluid = land.world.fluid;
    final int sea = _river ? deepColour(_lava) : _lava ? lavaColour : seaColour;
    final Uint8List? shade = showsRivers(request) || showsBanks(request) ? Uint8List(count) : null;
    for (int z = 0; z < to - from; z++) {
      for (int x = 0; x < n; x++) {
        final int i = z * n + x, at = (z + 1) * (n + 1) + x + 1, region = regions[at];
        int biome = biomes?[at] ?? Ground.none;
        if (relief != null && own == Ground.biome) biome = relief.coast(x, z + from, biome);
        final int subject = _river ? Ground.none : biomes == null ? region + _regions : biome;
        final double? height = relief?.height(x, z + from);
        int colour = subject >= _colours.length ? emptyColour : _colours[subject];
        if (height != null && high) {
          colour = _heights[(height.round() - land.world.bottom).clamp(0, _heights.length - 1)];
        } else if (height != null && request.layer == 'CONTINENT') {
          colour = height.round() < fluid ? sea : 0x7c9b4a;
        }
        final bool under = height != null && _flooded && height.round() < fluid;
        if (under) colour = sea;
        final double hills = request.shading ? relief?.light(x, z + from) ?? 1 : 1;
        double light = 1;
        if (request.borders && (region != regions[at - 1] && x > 0 || region != regions[at - n - 1] && z + from > 0)) light *= .38;
        final int? wanted = _highlight;
        if (wanted != null && subject != wanted && region + _regions != wanted) light *= _dimmed;
        labels.setInt16(i * 2, subject >= _colours.length ? -1 : subject);
        shade?[i] = under ? 0 : math.max(1, ((high ? light : light * hills) * MapSheet.lightStep).round());
        light *= hills;
        heights?[i] = height == null ? fluid : height.round().clamp(-32768, 32767);
        rgba[i] = Pixels.channels(shaded(colour, 16, light), shaded(colour, 8, light), shaded(colour, 0, light));
      }
    }
    return (from: from, to: to, rgba: rgba, labels: labels, heights: heights, shade: shade);
  }

  // The regions and biomes of a stretch stay while its heights get finer.
  final Map<(int, int, Ground?), Map<Ground, TypedData>> _flat = <(int, int, Ground?), Map<Ground, TypedData>>{};

  late final bool _lava = isLava(_pack, _read(_pack.dimension));
  late final List<int> _heights = <int>[
    for (int y = land.world.bottom; y <= land.world.top; y++) heightColour(y, land.world.bottom, land.world.top, land.world.fluid),
  ];

  /// Empty once [active] is false.
  Future<Map<Ground, TypedData>> _fill(List<Ground> wanted, NoiseArea area, bool Function() active) async {
    final Map<Ground, TypedData> out = <Ground, TypedData>{for (final Ground ground in wanted) ground: ground.rows(area.width * area.height)};
    final bool done = await inPieces(0, area.height, rows, active, (int from, int to) => land.world.fill(<Ground, TypedData>{
      for (final MapEntry<Ground, TypedData>(key: Ground ground, value: TypedData all) in out.entries)
        ground: switch (all) {
          final Uint16List ids => Uint16List.sublistView(ids, from * area.width, to * area.width),
          _ => Float32List.sublistView(all as Float32List, from * area.width, to * area.width),
        },
    }, area, from, to));
    return done ? out : const <Ground, TypedData>{};
  }

  Future<_Relief?> _relief(int cell, int from, int to, bool Function() active) async {
    final double wide = request.scale * cell;
    // Iris blends biomes at the corners of a raster. A height on a corner needs one of them, any other needs four.
    final double step = cell > 1 && wide >= _raster ? (wide / _raster).roundToDouble() * _raster : wide;
    final double x = cell > 1 ? (_west / step).floor() * step : _west, z = cell > 1 ? (_north / step).floor() * step : _north;
    // Light over two blocks shows hills and not their steps.
    final int reach = math.max(1, (2 / step).round());
    double south(int row) => (_north + row * request.scale - z) / step;
    final int top = south(from).floor() - reach, bottom = south(to - 1).floor() + 1 + reach;
    final double east = (_west - x) / step;
    final int width = (east + (request.size - 1) * request.scale / step).floor() + 2 + 2 * reach;
    final NoiseArea area = NoiseArea(x: x, z: z, step: step, width: width, height: bottom - top + 1, column: reach, row: -top);
    final Map<Ground, TypedData> found =
        await _fill(<Ground>[Ground.height, if (_coastal) ...<Ground>[Ground.surface, Ground.biome]], area, active);
    if (found.isEmpty) return null;
    return _Relief(request.scale / step, east + reach, south(0) - top, reach, width, .6 / (reach * step), found[Ground.height]! as Float32List,
        found[Ground.surface] as Uint16List?, found[Ground.biome] as Uint16List?);
  }

  late final int _raster =
      numberOr(_read(_pack.dimension)['biomeBoundsSamplingStep'], IrisDimension.biomeBoundsSamplingStep).toInt();

  /// Where structures of the [request] may start.
  List<StartChunk> starts(int seed) => request.structure == null
      ? const <StartChunk>[]
      : estimateStarts(request, seed, _pack.dimension, <String>[
          _pack.dimension,
          for (final MapSubject subject in subjects.values) subject.path,
        ], _read, (int x, int z) {
          final Map<Ground, TypedData> here = <Ground, TypedData>{
            for (final Ground ground in const <Ground>[Ground.region, Ground.surface, Ground.cave]) ground: Uint16List(1),
          };
          land.world.fill(here, NoiseArea(x: x.toDouble(), z: z.toDouble(), width: 1, height: 1), 0, 1);
          int at(Ground ground) => (here[ground]! as Uint16List)[0];
          return (
            region: subjects[at(Ground.region) + _regions]!.path,
            biome: subjects[at(Ground.surface)]!.path,
            cave: subjects[at(Ground.cave)]?.path,
          );
        });
}

/// Heights at the corners of cells, with a margin of [_reach] corners. A pixel is [_pixel] cells wide, and the first one
/// lies [_east] and [_south] cells after the first corner.
class _Relief {
  final double _pixel, _east, _south;
  final int _reach, _width;
  final double _gain;
  final Float32List _heights;
  final Uint16List? _surface, _biome;
  late final Float32List _light = _lit();
  _Relief(this._pixel, this._east, this._south, this._reach, this._width, this._gain, this._heights, this._surface, this._biome);

  Float32List _lit() {
    final int rows = _heights.length ~/ _width;
    final Float32List light = Float32List(_heights.length);
    for (int z = _reach; z < rows - _reach; z++) {
      for (int x = _reach; x < _width - _reach; x++) {
        final int i = z * _width + x;
        light[i] = lightOf((_heights[i + _reach] - _heights[i - _reach]) * _gain, (_heights[i + _reach * _width] - _heights[i - _reach * _width]) * _gain);
      }
    }
    return light;
  }

  double _between(Float32List values, int x, int z) {
    final double east = _east + x * _pixel, south = _south + z * _pixel;
    final int column = east.floor(), row = south.floor(), i = row * _width + column;
    final double u = east - column, v = south - row;
    if (u == 0 && v == 0) return values[i];
    return (values[i] * (1 - u) + values[i + 1] * u) * (1 - v) + (values[i + _width] * (1 - u) + values[i + _width + 1] * u) * v;
  }

  double height(int x, int z) => _between(_heights, x, z);
  double light(int x, int z) => _between(_light, x, z);

  /// The biome at a pixel after the coast. The coast is only known at the corners.
  int coast(int x, int z, int biome) {
    if (_surface == null) return biome;
    final int i = (_south + z * _pixel).round() * _width + (_east + x * _pixel).round();
    return _surface[i] == _biome![i] ? biome : _surface[i];
  }
}

/// The light on what is not highlighted.
const double _dimmed = .29;

/// A map that is drawn piece by piece, in any order.
class MapSheet {
  static const int lightStep = 200;
  final MapRequest request;
  final MapHead head;
  final Uint32List _rgba;
  final Uint8List _labels;
  final Int16List? _heights;

  /// The light and the heights of every pixel until its river is known.
  final Uint8List _shade;
  final Int16List? _dry;
  MapWater? _water;
  MapSheet(this.request, this.head)
      : _rgba = Uint32List(request.size * request.size)..fillRange(0, request.size * request.size, Pixels.opaque(emptyColour)),
        _labels = Uint8List(request.size * request.size * 2)..fillRange(0, request.size * request.size * 2, 255),
        _heights = request.layer == 'HEIGHT' ? Int16List(request.size * request.size) : null,
        _dry = request.layer == 'HEIGHT' ? Int16List(request.size * request.size) : null,
        _shade = Uint8List(request.size * request.size);

  void add(MapRows rows) {
    final int at = rows.from * request.size;
    _rgba.setAll(at, rows.rgba);
    _labels.setAll(at * 2, Uint8List.sublistView(rows.labels));
    if (rows.heights case final Int16List heights?) _dry!.setAll(at, heights);
    if (rows.shade case final Uint8List shade?) _shade.setAll(at, shade);
    _flow(rows.from, rows.to);
  }

  /// Lays the water of the map over it.
  void flow(MapWater water) {
    _water = water;
    _flow(0, request.size);
  }

  late final Map<int, MapSubject> _subjects = <int, MapSubject>{
    ...head.subjects,
    for (final MapSubject bank in _water?.banks ?? const <MapSubject>[]) bank.id: bank,
  };

  void _flow(int from, int to) {
    final MapWater? water = _water;
    if (water == null) return;
    if (water.surface case final Uint16List surface?) _bank(surface, from, to);
    if (!showsRivers(request)) return;
    final Int8List rivers = water.features;
    final bool own = request.layer == 'RIVER';
    final ByteData labels = ByteData.sublistView(_labels);
    for (int i = from * request.size; i < to * request.size; i++) {
      final int shade = _shade[i];
      if (rivers[i] < 0 || shade == 0) continue;
      final MapSubject feature = waterFeatures[rivers[i]]!;
      final int colour = own ? feature.color : overlayWater(_subjects[labels.getInt16(i * 2)]?.color ?? emptyColour, feature.color);
      if (own) labels.setInt16(i * 2, rivers[i]);
      // The land around a chosen feature is dimmed already.
      final double light = shade / lightStep / (own && request.highlight == feature.path ? _dimmed : 1);
      _paint(i, colour, light);
    }
  }

  /// The biomes on the banks of rivers.
  void _bank(Uint16List surface, int from, int to) {
    final ByteData labels = ByteData.sublistView(_labels);
    for (int i = from * request.size; i < to * request.size; i++) {
      final int before = labels.getInt16(i * 2), biome = surface[i];
      if (biome == before) continue;
      labels.setInt16(i * 2, biome);
      if (_shade[i] == 0 || request.layer != 'BIOME') continue;
      final MapSubject? subject = _subjects[biome];
      double light = _shade[i] / lightStep;
      if (request.highlight case final String wanted?) {
        if (_subjects[before]?.path == wanted) light *= _dimmed;
        if (subject?.path == wanted) light /= _dimmed;
      }
      _paint(i, subject?.color ?? emptyColour, light);
    }
  }

  void _paint(int i, int colour, double light) =>
      _rgba[i] = Pixels.channels(shaded(colour, 16, light), shaded(colour, 8, light), shaded(colour, 0, light));

  /// Lays the beds and banks into the land that has arrived.
  void _cut() {
    final Int16List? heights = _heights, dry = _dry, beds = _water?.heights;
    if (heights == null || dry == null) return;
    heights.setAll(0, dry);
    if (beds == null) return;
    for (int i = 0; i < beds.length; i++) {
      if (beds[i] != dryGround) heights[i] = beds[i];
    }
    final int n = request.size, reach = (2 / request.scale).round().clamp(1, n - 1);
    final double gain = .6 / (reach * request.scale);
    for (int z = 0; z < n; z++) {
      final int north = z >= reach ? reach * n : 0, south = z + reach < n ? reach * n : 0;
      for (int x = 0; x < n; x++) {
        final int i = z * n + x, west = i - (x >= reach ? reach : 0), east = i + (x + reach < n ? reach : 0);
        bool cut(int at) => heights[at] != dry[at];
        if (!cut(i) && !cut(west) && !cut(east) && !cut(i - north) && !cut(i + south)) continue;
        final double hills =
            request.shading ? lightOf((heights[east] - heights[west]) * gain, (heights[i + south] - heights[i - north]) * gain) : 1;
        _paint(i, heightColour(heights[i], head.bottom, head.top, head.fluid), hills * _shade[i] / lightStep);
      }
    }
  }

  /// What has arrived. The next pieces change it, so it gets a new picture each time.
  WorldMap map({bool complete = false, List<StartChunk> starts = const <StartChunk>[]}) {
    _cut();
    return WorldMap(
      request,
      Pixels.view(request.size, request.size, _rgba),
      ByteData.sublistView(_labels),
      _water == null ? head.subjects : _subjects,
      exact: false,
      complete: complete,
      heights: _heights,
      starts: starts,
      missing: head.missing,
    );
  }
}
