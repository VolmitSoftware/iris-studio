import 'dart:typed_data';

import 'assets_unavailable.dart';
import 'atlas.dart' show Json;
import 'block_cut.dart';
import 'block_request.dart';
import 'cave_scene.dart';
import 'cave_water.dart';
import 'caves.dart';
import 'host.dart';
import 'iris_noise.dart' show NoiseProblem;
import 'land_map.dart';
import 'map_drawing.dart';
import 'noise_meter.dart' show CostRequest;
import 'noise_grid.dart';
import 'pixels.dart';
import 'preview.dart';
import 'problem.dart';
import 'region.dart';
import 'sketches.dart';

/// A sketch in transit. Arrays change threads without a copy, so the sender
/// must not use them again. [meta] stays small and is sent as JSON.
class Parcel {
  final Json meta;
  final List<TypedData> arrays;
  const Parcel(this.meta, [this.arrays = const <TypedData>[]]);

  static Parcel failure(Object error) => Parcel(<String, dynamic>{
    'message': problemText(error),
    'format': error is FormatException,
    if (error is NoiseProblem) ...<String, dynamic>{'file': error.file, 'at': error.at, 'limit': error.limit},
    if (error is AssetsUnavailable) ...<String, dynamic>{'asset': error.name, 'message': '${error.cause}'},
  });
  Object toFailure() {
    final String text = meta['message'];
    if (meta['asset'] case final String name) return AssetsUnavailable(name, text);
    if (meta['file'] case final String file) return NoiseProblem(file, meta['at'], text, limit: meta['limit']);
    return meta['format'] == true ? FormatException(text) : StateError(text);
  }

  /// Transfers take whole buffers. Only a view that wastes memory is copied.
  static Uint32List tight(Uint32List data) =>
      data.lengthInBytes * 8 >= data.buffer.lengthInBytes * 7 ? data : Uint32List.fromList(data);

  /// Files travel in one new buffer, so the sender keeps its own.
  static Parcel files(Map<String, Uint8List> files, [Json meta = const <String, dynamic>{}]) {
    final Uint8List bytes =
        Uint8List(files.values.fold<int>(0, (int n, Uint8List file) => n + file.length));
    final Uint32List ends = Uint32List(files.length);
    int end = 0, i = 0;
    for (final Uint8List file in files.values) {
      bytes.setAll(end, file);
      ends[i++] = end += file.length;
    }
    return Parcel(<String, dynamic>{...meta, 'names': <String>[...files.keys]}, <TypedData>[ends, bytes]);
  }

  /// Views into the one buffer that arrived.
  Map<String, Uint8List> toFiles() {
    final List<dynamic> names = meta['names'];
    final Uint32List ends = arrays[0] as Uint32List;
    final Uint8List bytes = arrays[1] as Uint8List;
    return <String, Uint8List>{
      for (int i = 0; i < ends.length; i++)
        names[i]: Uint8List.sublistView(bytes, i == 0 ? 0 : ends[i - 1], ends[i]),
    };
  }

  /// A pack archive to inflate: its documents, everything else or both.
  static Parcel archive(Uint8List bytes, bool? documents) =>
      Parcel(<String, dynamic>{'documents': documents}, <TypedData>[bytes]);
  (Uint8List bytes, bool? documents) toArchive() => (arrays.single as Uint8List, meta['documents']);

  /// The blocks of a view and the file they are meant for. The arrays of [cut] go along.
  static Parcel blocks(BlockCut cut, BlockFormat format) => Parcel(<String, dynamic>{
    'format': format.name,
    'box': <int>[cut.width, cut.height, cut.length, cut.x, cut.y, cut.z],
    'palette': cut.palette,
    'tiles': <int>[for (final BlockTile tile in cut.tiles) ...<int>[tile.x, tile.y, tile.z, tile.data.length]],
  }, <TypedData>[
    cut.runs,
    cut.offsets,
    Uint8List.fromList(<int>[for (final BlockTile tile in cut.tiles) ...tile.data]),
  ]);

  (BlockCut cut, BlockFormat format) toBlocks() {
    final List<int> box = List<int>.from(meta['box']), tiles = List<int>.from(meta['tiles']);
    final Uint8List data = arrays[2] as Uint8List;
    int end = 0;
    return (
      BlockCut(
        width: box[0],
        height: box[1],
        length: box[2],
        x: box[3],
        y: box[4],
        z: box[5],
        palette: List<String>.from(meta['palette']),
        runs: arrays[0] as Uint32List,
        offsets: arrays[1] as Uint32List,
        tiles: <BlockTile>[
          for (int i = 0; i < tiles.length; i += 4)
            (x: tiles[i], y: tiles[i + 1], z: tiles[i + 2], data: Uint8List.sublistView(data, end, end += tiles[i + 3])),
        ],
      ),
      BlockFormat.values.byName(meta['format']),
    );
  }

  /// Lists of texts, with arrays that name a text by its place.
  static Parcel lists(List<List<Object>> texts, List<TypedData> arrays) =>
      Parcel(<String, dynamic>{'lists': texts}, arrays);
  List<T> list<T>(int at) => ((meta['lists'] as List<dynamic>)[at] as List<dynamic>).cast<T>();

  static Parcel region(RegionSketch value) {
    final RegionVolume volume = value.volume, cavities = volume.cavities;
    final (Int32List, List<String>)? water = value.pools == null ? null : _pools(value.pools!);
    return Parcel(<String, dynamic>{
      'x': volume.x,
      'z': volume.z,
      'floor': volume.floor,
      'height': volume.height,
      'palette': volume.palette,
      'sampled': value.sampled,
      'missing': value.missing,
      'openings': cavities.hasOpenings,
      'outline': volume.outline,
      if (water != null) 'pools': water.$2,
    }, <TypedData>[
      tight(volume.runs), tight(volume.offsets), tight(cavities.runs), tight(cavities.offsets), volume.prints,
      ?water?.$1,
    ]);
  }

  RegionSketch toRegion() {
    final int x = meta['x'], z = meta['z'];
    return (
      volume: RegionVolume.arrays(x, z, meta['floor'], meta['height'],
          List<String>.from(meta['palette']), arrays[0] as Uint32List, arrays[1] as Uint32List,
          cavityRuns: arrays[2] as Uint32List, cavityOffsets: arrays[3] as Uint32List, openings: meta['openings'],
          stages: RegionVolume.staged(meta['outline'] ? ChunkStage.outline : ChunkStage.estimate), prints: arrays[4] as Uint32List),
      pools: meta['pools'] == null
          ? null
          : _openPools(x * 16, z * 16, arrays[5] as Int32List, List<String>.from(meta['pools'])),
      sampled: meta['sampled'],
      missing: List<String>.from(meta['missing']),
    );
  }

  /// The request stays with the caller. Only locally drawn maps come through.
  static Parcel map(WorldMap value) => Parcel(<String, dynamic>{
    'subjects': _subjects(value.subjects.values),
    'exact': value.exact,
    'complete': value.complete,
    'starts': <Object>[for (final StartChunk s in value.starts) <int>[s.x, s.z]],
    'missing': value.missing,
    'width': value.image.width,
    'height': value.image.height,
    'heights': value.heights != null,
    if (value.waterMaterials case final WaterMaterials water?) 'water': water.palette,
  }, <TypedData>[
    value.image.pixels().rgba,
    value.labels,
    ?value.heights,
    // The sampled tile keeps the original for the next map.
    if (value.waterMaterials case final WaterMaterials water?)
      ByteData.sublistView(Uint8List.fromList(Uint8List.sublistView(water.indices))),
  ]);

  WorldMap toMap(MapRequest request) {
    final bool heights = meta['heights'];
    return WorldMap(
      request,
      Pixels.view(meta['width'], meta['height'], arrays[0] as Uint32List),
      arrays[1] as ByteData,
      <int, MapSubject>{
        for (final MapSubject subject in _toSubjects()) subject.id: subject,
      },
      exact: meta['exact'],
      complete: meta['complete'],
      starts: toStarts(),
      missing: (meta['missing'] as List<dynamic>?)?.cast<String>(),
      heights: heights ? arrays[2] as Int16List : null,
      waterMaterials: meta['water'] == null
          ? null
          : WaterMaterials(arrays[heights ? 3 : 2] as ByteData, List<String>.from(meta['water'])),
    );
  }

  static Parcel starts(List<StartChunk> value) =>
      Parcel(<String, dynamic>{'starts': <Object>[for (final StartChunk s in value) <int>[s.x, s.z]]});
  List<StartChunk> toStarts() => <StartChunk>[for (final dynamic s in meta['starts']) (x: s[0], z: s[1])];

  static List<Object> _subjects(Iterable<MapSubject> subjects) =>
      <Object>[for (final MapSubject s in subjects) <Object>[s.id, s.color, s.path, s.name]];
  Iterable<MapSubject> _toSubjects() => <MapSubject>[for (final dynamic s in meta['subjects']) MapSubject(s[0], s[1], s[2], s[3])];

  static Parcel mapHead(MapHead head) => Parcel(<String, dynamic>{
    'subjects': _subjects(head.subjects.values),
    'missing': head.missing,
    'levels': <int>[head.bottom, head.top, head.fluid],
  });
  MapHead toMapHead() {
    final List<int> levels = List<int>.from(meta['levels']);
    return (
      subjects: <int, MapSubject>{for (final MapSubject subject in _toSubjects()) subject.id: subject},
      missing: List<String>.from(meta['missing']),
      bottom: levels[0],
      top: levels[1],
      fluid: levels[2],
    );
  }

  static Parcel water(MapWater value) => Parcel(<String, dynamic>{
    'subjects': _subjects(value.banks),
    'heights': value.heights != null,
  }, <TypedData>[value.features, ?value.heights, ?value.surface]);
  MapWater toWater() {
    final bool heights = meta['heights'];
    return (
      features: arrays[0] as Int8List,
      heights: heights ? arrays[1] as Int16List : null,
      surface: arrays.elementAtOrNull(heights ? 2 : 1) as Uint16List?,
      banks: _toSubjects().toList(),
    );
  }

  static Parcel mapRows(MapRows rows) => Parcel(<String, dynamic>{
    'from': rows.from,
    'to': rows.to,
    'heights': rows.heights != null,
  }, <TypedData>[rows.rgba, rows.labels, ?rows.heights, ?rows.shade]);
  MapRows? toMapRows() {
    if (meta['from'] is! int) return null;
    final bool heights = meta['heights'];
    return (
      from: meta['from'],
      to: meta['to'],
      rgba: arrays[0] as Uint32List,
      labels: arrays[1] as ByteData,
      heights: heights ? arrays[2] as Int16List : null,
      shade: arrays.length > (heights ? 3 : 2) ? arrays.last as Uint8List : null,
    );
  }

  static Parcel mapRequest(int seed, MapRequest r, {CaveWater? pools, MapShare share = wholeMap, bool rough = false}) {
    final (Int32List, List<String>)? water = pools == null ? null : _pools(pools);
    return Parcel(<String, dynamic>{
      'seed': seed,
      'layer': r.layer,
      'display': r.display,
      'region': r.region,
      'highlight': r.highlight,
      'structure': r.structure,
      'visibleWidth': r.visibleWidth,
      'visibleHeight': r.visibleHeight,
      'x': r.x,
      'z': r.z,
      'size': r.size,
      'scale': r.scale,
      'shading': r.shading,
      'borders': r.borders,
      'water': r.water,
      'share': <int>[share.lane, share.lanes],
      'rough': rough,
      if (water != null) 'pools': <Object>[pools!.x, pools.z, water.$2],
    }, <TypedData>[?water?.$1]);
  }

  MapRequest toMapRequest() => MapRequest(
    meta['layer'],
    display: meta['display'],
    region: meta['region'],
    highlight: meta['highlight'],
    structure: meta['structure'],
    visibleWidth: (meta['visibleWidth'] as num).toDouble(),
    visibleHeight: (meta['visibleHeight'] as num).toDouble(),
    x: meta['x'],
    z: meta['z'],
    size: meta['size'],
    scale: (meta['scale'] as num).toDouble(),
    shading: meta['shading'],
    borders: meta['borders'],
    water: meta['water'],
  );

  MapShare toShare() => (lane: meta['share'][0], lanes: meta['share'][1]);

  CaveWater? toPools() {
    final Object? pools = meta['pools'];
    return pools is List
        ? _openPools(pools[0], pools[1], arrays[0] as Int32List, List<String>.from(pools[2]))
        : null;
  }

  static Parcel samplesRequest(int seed, NoiseRequest r, int from, int to, List<int>? solo, Json? override) =>
      Parcel(<String, dynamic>{
        'seed': seed,
        'from': from,
        'to': to,
        'path': r.path,
        'span': r.span,
        'x': r.x,
        'z': r.z,
        'size': r.size,
        'solo': solo,
        'override': override,
      });
  NoiseRequest toNoiseRequest() => NoiseRequest(meta['path'],
      span: (meta['span'] as num).toDouble(), x: meta['x'], z: meta['z'], size: meta['size']);

  static Parcel values(TypedData values) => Parcel(<String, dynamic>{}, <TypedData>[values]);
  T toValues<T extends TypedData>() => arrays.single as T;

  NoiseGrid toNoise() => NoiseGrid(arrays[0] as Float32List, meta['size']);

  static Parcel costRequest(CostRequest r) => Parcel(<String, dynamic>{'wanted': r.wanted, 'all': r.all});
  CostRequest toCostRequest() => (wanted: List<String>.from(meta['wanted']), all: List<String>.from(meta['all']));
  static Parcel cost(String source, double? cost, double done) => Parcel(<String, dynamic>{'source': source, 'cost': cost, 'done': done});

  /// The page still shows [grid], so its samples travel as a copy.
  static Parcel shade(NoiseGrid grid, NoiseLook look) => Parcel(<String, dynamic>{
    'size': grid.size,
    'colours': look.colours.name,
    'fit': look.fit,
    'relief': look.relief,
    'turn': look.turn,
    'elevation': look.elevation,
  }, <TypedData>[Float32List.fromList(grid.data)]);
  NoiseLook toLook() => (
    colours: NoiseColours.values.byName(meta['colours']),
    fit: meta['fit'],
    relief: meta['relief'],
    turn: meta['turn'],
    elevation: (meta['elevation'] as num).toDouble(),
  );

  static Parcel pixels(Pixels image) => Parcel(
      <String, dynamic>{'width': image.width, 'height': image.height}, <TypedData>[image.rgba]);
  Pixels toPixels() => Pixels.view(meta['width'], meta['height'], arrays[0] as Uint32List);

  static Parcel blockRequest(int seed, BlockRequest r) => Parcel(<String, dynamic>{
    'seed': seed, 'biome': r.biome, 'layers': r.layers, 'channel': r.channel, 'layer': r.layer,
  });
  BlockRequest toBlockRequest() => switch (meta['biome']) {
    final Json biome => BlockRequest.ground(biome),
    _ => BlockRequest.layers(meta['layers'], channel: meta['channel'], layer: meta['layer']),
  };

  static Parcel blockSketch(BlockSketch sketch) {
    final Map<String, int> palette = <String, int>{};
    final Int32List cells = Int32List(sketch.model.voxels.length * 4);
    int i = 0;
    for (final Voxel voxel in sketch.model.voxels) {
      cells[i++] = voxel.x;
      cells[i++] = voxel.y;
      cells[i++] = voxel.z;
      cells[i++] = palette.putIfAbsent(voxel.block, () => palette.length);
    }
    return Parcel(<String, dynamic>{'palette': <String>[...palette.keys], 'unresolved': sketch.unresolved}, <TypedData>[cells]);
  }

  BlockSketch toBlockSketch() {
    final List<String> palette = List<String>.from(meta['palette']);
    final Int32List cells = arrays.single as Int32List;
    final Model model = Model();
    for (int i = 0; i < cells.length; i += 4) {
      model.voxels.add((x: cells[i], y: cells[i + 1], z: cells[i + 2], block: palette[cells[i + 3]]));
    }
    return (model: model, unresolved: List<String>.from(meta['unresolved']));
  }

  static Parcel caveRequest(int seed, CavePosition at, Json doc) => Parcel(<String, dynamic>{
    'seed': seed, 'path': at.path, 'x': at.x, 'y': at.y, 'z': at.z, 'offset': at.offset, 'open': at.open, 'doc': doc,
  });
  CavePosition toCavePosition() => meta['open']
      ? CavePosition.open(meta['path'], offset: meta['offset'])
      : CavePosition(meta['path'], x: meta['x'], y: meta['y'], z: meta['z'], offset: meta['offset']);

  static Parcel cave(CaveVolume cave) => Parcel(<String, dynamic>{
    'x': cave.x, 'y': cave.y, 'z': cave.z, 'seed': cave.seed, 'biomes': cave.biomes, 'ground': cave.ground,
  }, <TypedData>[cave.cells, cave.labels, ?cave.density]);
  CaveVolume toCave() => CaveVolume(
    meta['x'], meta['y'], meta['z'], '${meta['seed']}', List<String>.from(meta['biomes']),
    ground: meta['ground'],
    density: arrays.length > 2 ? arrays[2] as Float32List : null,
  )
    ..cells.setAll(0, arrays[0] as Uint8List)
    ..labels.setAll(0, arrays[1] as Uint16List);

  /// The page still shows [cave], so its cells travel as a copy.
  static Parcel dressRequest(int seed, CaveVolume? cave, CaveHome? home) => Parcel(<String, dynamic>{
    'seed': seed,
    if (cave != null) ...<String, dynamic>{'x': cave.x, 'y': cave.y, 'z': cave.z, 'biomes': cave.biomes, 'ground': cave.ground},
    if (home != null) 'home': <String>[home.biome, home.region],
  }, <TypedData>[if (cave != null) ...<TypedData>[Uint8List.fromList(cave.cells), Uint16List.fromList(cave.labels)]]);
  CaveHome? toCaveHome() => switch (meta['home']) {
    <dynamic>[final String biome, final String region] => (biome: biome, region: region),
    _ => null,
  };

  static Parcel scene(CaveScene scene) => Parcel(<String, dynamic>{
    'x': scene.x, 'y': scene.y, 'z': scene.z, 'palette': scene.palette,
  }, <TypedData>[scene.blocks]);
  CaveScene toScene() => CaveScene(
      meta['x'], meta['y'], meta['z'], List<String>.from(meta['palette']), arrays[0] as Uint16List);

  static (Int32List, List<String>) _pools(CaveWater pools) {
    final Map<String, int> palette = <String, int>{};
    final Int32List cells = Int32List(pools.columns.length * 2);
    int i = 0;
    pools.columns.forEach((int column, String block) {
      cells[i++] = column;
      cells[i++] = palette.putIfAbsent(block, () => palette.length);
    });
    return (cells, <String>[...palette.keys]);
  }

  static CaveWater _openPools(int x, int z, Int32List cells, List<String> palette) {
    final CaveWater out = CaveWater(x, z);
    for (int i = 0; i < cells.length; i += 2) {
      out.columns[cells[i]] = palette[cells[i + 1]];
    }
    return out;
  }
}
