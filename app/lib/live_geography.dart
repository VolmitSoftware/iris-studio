import 'dart:async';

import 'block_request.dart';
import 'cave_water.dart';
import 'counted.dart';
import 'host.dart';
import 'kept_sketches.dart';
import 'live_region.dart';
import 'live_water.dart';
import 'materials.dart';
import 'iris_noise.dart' show NoiseProblem;
import 'problem.dart';
import 'sketches.dart';
import 'pack.dart';
import 'preview.dart';
import 'region_grid.dart';

enum GeographyLayer {
  room('', 'Cave room', 'caves'),
  layers('', 'Layers', 'palettes'),
  regions('REGION', 'Region map', 'regions'),
  biomes('BIOME', 'Biome map', 'biomes'),
  land('BIOME_LAND', 'Land biome map', 'land-biomes'),
  sea('BIOME_SEA', 'Sea biome map', 'sea-biomes'),
  caves('CAVE_LAND', 'Cave biome map', 'caves'),
  height('HEIGHT', 'Height map', 'height'),
  rivers('RIVER', 'Rivers map', 'rivers'),
  terrain('', '3D terrain', 'world-3d');

  final String key, title, icon;
  const GeographyLayer(this.key, this.title, this.icon);

  /// Whether it shows which region or biome lies where.
  bool get assigns => switch (this) {
    regions || biomes || land || sea || caves => true,
    _ => false,
  };
}

typedef GeographyArea = ({int x, int z, double span});

/// A window owns one focused pack and one worker. The same worker samples
/// its maps and builds its region, even when other resources are open.
class LiveGeography {
  final RegionWorker worker;
  final Sketches sketches;
  SketchJob<Object>? _job;
  final String path;
  final Duration delay;
  final listeners = <void Function()>{};
  late LiveRegion terrain = LiveRegion(worker, _onTerrain, sketches);
  GeographyLayer layer;
  Model? materialLayers;
  GeographyArea area;
  RegionGrid grid;
  int variation = 0;
  int seed = 0;
  int? roofCut;
  Pack? _draft, _source;
  String? _region;
  bool _underground = false;

  /// Whether nobody chose [area], so that it goes to the nearest land.
  bool _adrift = true;
  int _version = 0;
  Timer? _timer;
  WorldMap? frame;
  String? error;

  /// What Iris found, where [error] is about a file of the pack.
  NoiseProblem? problem;
  String status = '';
  bool pending = false;

  LiveGeography(
    this.worker,
    this.path,
    int cx,
    int cz, {
    this.grid = const RegionGrid(),
    required this.sketches,
    this.delay = const Duration(milliseconds: 220),
  }) : layer = switch (path.split('/').first) {
         'biomes' => GeographyLayer.terrain,
         'dimensions' => GeographyLayer.regions,
         _ => GeographyLayer.biomes,
       },
       area = _homeOf(path, grid, cx, cz);

  /// The map to start with around chunk ([cx], [cz]): one square for a biome. For a region or a
  /// dimension it is the widest map that Iris still finishes with its rivers.
  static GeographyArea _homeOf(String path, RegionGrid grid, int cx, int cz) {
    final GeographyArea square = grid.area(grid.at(cx * 16), grid.at(cz * 16));
    return path.startsWith('biomes/') ? square : (x: square.x, z: square.z, span: 2048);
  }

  GeographyArea home(int cx, int cz) => _homeOf(path, grid, cx, cz);

  int get rx => grid.at(area.x);
  int get rz => grid.at(area.z);
  bool get biome => path.startsWith('biomes/');
  Iterable<GeographyLayer> get availableLayers {
    final bool alone = biome && _region == null;
    return GeographyLayer.values.where(
      (GeographyLayer layer) => switch (layer) {
        GeographyLayer.room => alone && _underground,
        GeographyLayer.layers => alone,
        GeographyLayer.regions => path.startsWith('dimensions/'),
        GeographyLayer.land || GeographyLayer.sea => path.startsWith('regions/'),
        GeographyLayer.biomes || GeographyLayer.caves => !alone,
        _ => true,
      },
    );
  }

  bool get in3D => layer == GeographyLayer.terrain;
  bool get retryable => error != null || (!pending && frame?.complete == false && settles(frame!.request));
  (int, int) target(MapBounds? selection) =>
      selection == null ? (rx, rz) : frame?.regionAt(selection, grid) ?? (rx, rz);

  void _refresh() {
    for (final listener in listeners.toList()) {
      listener();
    }
  }

  void _onTerrain() {
    if (!in3D || _source == null) return;
    status = terrain.status;
    error = terrain.error;
    problem = terrain.problem;
    pending = !terrain.ready && error == null;
    _refresh();
  }

  /// An [underground] biome is shown as a room of its own.
  void follow(Pack draft, int worldSeed, {String? region, bool underground = false}) {
    if (draft == _draft && worldSeed == seed && region == _region && underground == _underground) return;
    final first = _draft == null;
    if (region != _region || underground != _underground) {
      _region = region;
      _underground = underground;
      if (first && availableLayers.contains(GeographyLayer.room)) layer = GeographyLayer.room;
      if (!availableLayers.contains(layer)) {
        layer = region == null ? GeographyLayer.terrain : GeographyLayer.biomes;
        frame = null;
        materialLayers = null;
      }
    }
    if (worldSeed != seed) _adrift = true;
    seed = worldSeed;
    _draft = draft;
    try {
      final source = terrainSource(draft, region ?? path);
      _source = source;
      grid = RegionGrid.of(source);
      roofCut = worker.hasEngine ? terrainRoofCut(source) : null;
    } on FormatException catch (e) {
      _source = null;
      _version++;
      _timer?.cancel();
      terrain.dispose();
      terrain = LiveRegion(worker, _onTerrain, sketches);
      error = e.message;
      frame = null;
      materialLayers = null;
      pending = false;
      return;
    }
    _queue(first: first);
  }

  void select(GeographyLayer next, {MapBounds? selection}) {
    if (!availableLayers.contains(next) || next == layer && !retryable) return;
    if (in3D && !terrain.ready) {
      terrain.dispose();
      terrain = LiveRegion(worker, _onTerrain, sketches);
    }
    if (next == GeographyLayer.terrain) {
      final (x, z) = target(selection);
      if (selection != null) _adrift = false;
      area = grid.area(x, z);
    } else if (in3D) {
      area = grid.area(rx, rz);
    } else if (next == GeographyLayer.rivers && area.span > 8192) {
      area = (x: area.x, z: area.z, span: 8192.0);
    }
    layer = next;
    materialLayers = null;
    frame = null;
    _queue(first: true);
    _refresh();
  }

  void move(GeographyArea next) {
    if (next == area) return;
    area = next;
    _adrift = false;
    _queue();
    _refresh();
  }

  void nextSeed() {
    variation++;
    _adrift = true;
    _queue();
    _refresh();
  }

  void _queue({bool first = false}) {
    final source = _source;
    if (source == null) return;
    final version = ++_version;
    _timer?.cancel();
    _job?.cancel();
    final currentSeed = seed + variation;
    error = null;
    problem = null;
    if (layer == GeographyLayer.room) {
      pending = false;
      status = 'Sketch';
      return;
    }
    if (layer == GeographyLayer.layers) {
      unawaited(_drawLayers(source, currentSeed, version));
      return;
    }
    if (in3D) {
      if (_adrift && biome && _region == null && source.read(path)['terrain3D'] != null) {
        unawaited(_land(source, currentSeed, version));
      } else {
        _show(source, currentSeed);
      }
      return;
    }
    final request = MapRequest(
      layer.key,
      size: 512,
      x: area.x,
      z: area.z,
      scale: area.span / 512,
      water: layer == GeographyLayer.rivers,
      borders: false,
      shading: layer != GeographyLayer.rivers,
    );
    bool active() => version == _version;
    if (!worker.hasEngine) {
      final CaveWater? pools = terrain.poolsFor(source, currentSeed);
      final WorldMap? kept = KeptSketches.of(sketches)
          .map(source, currentSeed, request, pools: pools);
      if (kept != null) {
        frame = kept;
        pending = false;
        status = kept.source;
        return;
      }
    }
    pending = true;
    status = 'Sampling ${layer.title.toLowerCase()}…';
    _timer = Timer(first ? Duration.zero : delay, () async {
      void display(WorldMap value, {bool sampling = false}) {
        if (!active()) return;
        frame = value;
        pending = sampling;
        status = value.complete || !settles(request)
            ? value.source
            : sampling
            ? 'Partial coverage'
            : 'Incomplete · Click the layer to retry';
        _refresh();
      }

      try {
        final local = worker;
        if (local is MapWorker && worker.hasEngine) {
          final sampler = local as MapWorker;
          final result = await followWater(
            sample: () => sampler.map(source, currentSeed, request),
            active: active,
            progressive: true,
            partial: (frame) => display(frame, sampling: true),
          );
          if (!active()) return;
          display(result);
        } else {
          final CaveWater? pools = terrain.poolsFor(source, currentSeed);
          final SketchJob<WorldMap> job = _job =
              sketches.map(source, currentSeed, request, pools: pools, onPart: (WorldMap part) => display(part, sampling: true));
          display(await KeptSketches.of(sketches).keepMap(currentSeed, job, pools: pools));
        }
      } catch (e) {
        if (!active()) return;
        error = problemText(e);
        problem = e is NoiseProblem ? e : null;
        pending = false;
        _refresh();
      }
    });
  }

  void _show(Pack source, int worldSeed) {
    terrain.follow(
      source,
      worldSeed,
      grid.chunk(rx),
      grid.chunk(rz),
      force: terrain.error != null,
    );
    status = terrain.status;
    pending = !terrain.ready;
  }

  Future<void> _land(Pack source, int worldSeed, int version) async {
    pending = true;
    status = 'Finding land';
    final SketchJob<(int, int)> job = sketches.nearestLand(source, worldSeed, rx, rz);
    _job = job;
    try {
      final (int x, int z) = await job.result;
      if (version != _version) return;
      area = grid.area(x, z);
    } catch (_) {
      // The terrain fails at the same fault and names it.
      if (version != _version) return;
    }
    _adrift = false;
    _show(source, worldSeed);
    _refresh();
  }

  Future<void> _drawLayers(Pack source, int worldSeed, int version) async {
    pending = true;
    status = 'Sampling layers…';
    try {
      final List<dynamic> layers = layersFor(source.read(path), 'layers');
      final SketchJob<BlockSketch> job = sketches.blocks(source, worldSeed, BlockRequest.layers(layers));
      _job = job;
      final Model model = (await job.result).model;
      if (version != _version) return;
      if (model.voxels.isEmpty) throw const FormatException('Add a surface layer to preview materials.');
      materialLayers = model;
      status = '${counted(layers.length, 'layer')} · ${counted(model.materials.length, 'material')}';
    } on SketchCancelled {
      return;
    } catch (e) {
      if (version != _version) return;
      materialLayers = null;
      error = problemText(e);
      problem = e is NoiseProblem ? e : null;
    }
    pending = false;
    _refresh();
  }

  void dispose() {
    _version++;
    _timer?.cancel();
    _job?.cancel();
    listeners.clear();
    terrain.dispose();
  }
}
