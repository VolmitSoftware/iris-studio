import 'dart:typed_data';

import 'assets_unavailable.dart';
import 'atlas.dart';
import 'agent_port.dart';
import 'block_cut.dart';
import 'code_editor.dart';
import 'surface.dart';

import 'mod_build.dart';
import 'mod_captured.dart' show CapturedLand;
import 'mod_climate.dart' show ModClimate;
import 'mod_content.dart' show ModPart;
import 'mod_jar.dart' show ModJar;
import 'mod_read.dart' show ServerLand;
import 'mod_store.dart';
import 'object_import.dart' show NamedFile;
import 'pack.dart';
import 'pixels.dart';
import 'distribution.dart';
import 'drafts.dart';
import 'folder_link.dart';
import 'preview.dart';
import 'preview_link.dart' show PreviewRequest;
import 'sketches.dart';
import 'studio_assets.dart' show StudioMedia;
import 'land_source.dart';
import 'vanilla_land.dart';
import 'caves.dart';
import 'region.dart' show RegionVolume, SliceBox;
import 'region_grid.dart';
import 'server/server_hub.dart';
import 'server/server_profiles.dart';
import 'server/storage_area.dart';
import 'server/transport.dart';
import 'zip.dart';

typedef Report = void Function(String activity, [double? fraction]);

// Large region responses stream separately from the small JSON preview API.
const maxLinkedRegionBytes = 128 << 20;
/// Gets one part of a region. An empty one ends it.
typedef RegionDownload = Future<Uint8List> Function(
  Uri address,
  String token,
  Map<String, int> query,
);
String regionIdentity(Map<String, int> query) =>
    '${query["region"]}/${query["seed"]}/${query["x"]}/${query["z"]}/${query["part"]}';

/// Reads a part of a region. The next one comes once it is done.
typedef RegionTake = Future<void> Function(Uint8List part);

class PreviewCancelled implements Exception {
  const PreviewCancelled();
  @override
  String toString() => 'Preview cancelled';
}

/// Coordinates are in blocks for a map and chunks for an individual volume.
class MapRequest {
  final String layer, display;
  final String? region, highlight, structure;
  final double visibleWidth, visibleHeight;
  final int x, z, size;
  final double scale;
  final bool shading, borders, water;
  const MapRequest(
    this.layer, {
    this.region,
    this.highlight,
    this.structure,
    this.visibleWidth = 1,
    this.visibleHeight = 1,
    this.x = 0,
    this.z = 0,
    this.size = 384,
    this.scale = 4,
    this.shading = true,
    this.borders = true,
    this.water = true,
    this.display = 'PICKS',
  });

  bool matches(MapRequest other) =>
      layer == other.layer &&
      display == other.display &&
      region == other.region &&
      highlight == other.highlight &&
      structure == other.structure &&
      visibleWidth == other.visibleWidth &&
      visibleHeight == other.visibleHeight &&
      x == other.x &&
      z == other.z &&
      size == other.size &&
      scale == other.scale &&
      shading == other.shading &&
      borders == other.borders &&
      water == other.water;
}

class NoiseRequest {
  final String path;
  final double span;
  final int x, z, size;
  const NoiseRequest(
    this.path, {
    this.span = 512,
    this.x = 0,
    this.z = 0,
    this.size = 384,
  });
}

class MapSubject {
  final int id, color;
  final String path, name;
  const MapSubject(this.id, this.color, this.path, this.name);
}

class PickBand {
  final String key, name;
  final int color;
  final double weight, share;
  const PickBand(this.key, this.name, this.color, this.weight, this.share);
  factory PickBand.from(Json json) => PickBand(
    json['key'],
    json['name'] ?? json['key'],
    json['color'],
    json['weight'].toDouble(),
    json['share'].toDouble(),
  );
}

class PickChart {
  final String title;
  final List<int> counts;
  final List<PickBand> bands;
  final int samples;
  const PickChart(this.title, this.counts, this.bands, this.samples);
  factory PickChart.from(Json json) => PickChart(
    json['title'],
    List<int>.from(json['counts']),
    [for (final row in json['rows']) PickBand.from(row)],
    json['samples'],
  );
}

class PickSection {
  final String key, name;
  final int color, samples;
  final List<PickChart> charts;
  const PickSection(this.key, this.name, this.color, this.samples, this.charts);
  factory PickSection.from(Json json) => PickSection(
    json['key'],
    json['name'] ?? json['key'],
    json['color'],
    json['samples'],
    [for (final chart in json['charts']) PickChart.from(chart)],
  );
}

typedef Share = ({MapSubject subject, double fraction});

/// Half-open tile coordinates. Count every pixel, including unlabeled dry
/// cells, so percentages always use the selected area as the denominator.
class MapBounds {
  final int x0,z0,x1,z1;
  const MapBounds(this.x0,this.z0,this.x1,this.z1);
  int get samples => (x1-x0)*(z1-z0);
}

/// One-based palette indices. Zero denotes a pixel with no surface sample.
class WaterMaterials {
  final ByteData indices;
  final List<String> palette;
  WaterMaterials(this.indices, this.palette);
  String? operator [](int i) {
    final id = indices.getUint16(i * 2);
    return id == 0 ? null : palette[id - 1];
  }
}

class MapStats {
  final MapBounds box;
  final List<Share> shares;
  final Map<int,int> levels;
  final double mean;
  final Map<String, int> materials;
  const MapStats(this.box,this.shares,this.levels,this.mean,this.materials);
}

typedef StartChunk = ({int x, int z});

List<StartChunk> readStarts(MapRequest request, Object? data) {
  const invalid = FormatException('Invalid structure candidates');
  final half = request.scale * request.size / 2;
  if (data is! List || half > 2048 || data.length > (half / 8).ceil() * (half / 8).ceil()) {
    throw invalid;
  }
  final starts = <StartChunk>{};
  for (final pair in data) {
    if (pair case [int x, int z]) {
      final dx = x * 16 + 8 - request.x, dz = z * 16 + 8 - request.z;
      if (dx >= -half && dx < half && dz >= -half && dz < half &&
          starts.add((x:x,z:z))) {
        continue;
      }
    }
    throw invalid;
  }
  return starts.toList();
}

/// Counts 16 bit values.
class _Tally {
  final Uint32List _counts = Uint32List(1 << 16);
  // In order of their first appearance.
  final List<int> values = <int>[];

  void add(int value) {
    if (_counts[value & 0xffff]++ == 0) values.add(value);
  }

  int operator [](int value) => _counts[value & 0xffff];
}

/// A part of the land of a pack that Iris leaves out without a world.
String gapName(String gap) => switch (gap) {
  'terrain3D' => 'no 3D terrain',
  'terrainTransform' => 'no terrain transform',
  'bend' => 'no bend at borders',
  _ => 'no $gap',
};

class WorldMap {
  final MapRequest request;
  final Raster image;
  final ByteData labels;
  final Map<int, MapSubject> subjects;
  final bool exact, complete;
  final List<PickSection> picks;
  final List<StartChunk> starts;
  final Int16List? heights;
  final WaterMaterials? waterMaterials;

  /// What a map that is not [exact] leaves out of the ground.
  final List<String>? missing;

  /// What the map leaves out of the layer.
  List<String> get gaps {
    final String layer = request.layer;
    final bool heights = layer == 'HEIGHT', biomes = layer == 'BIOME' || layer == 'SURFACE_BLOCK';
    final bool rivers = layer == 'RIVER' || heights || biomes && request.water && request.display == 'PICKS';
    // The height of the ground decides where a biome gives way to a shore.
    bool shows(String gap) => switch (gap) { 'rivers' => rivers, 'bend' => heights || biomes, _ => heights };
    return <String>[
      for (final String gap in missing ?? const <String>[])
        if (shows(gap)) gap == 'rivers' ? 'sketched rivers' : gapName(gap),
    ];
  }

  String get source => gaps.isEmpty ? 'Exact' : <String>['Estimate', ...gaps].join('  ·  ');

  /// The [source] of a finished map.
  String get progress => complete ? source : 'Partial coverage';

  String describe(int x, int z) {
    final cell = at(x, z);
    if (cell == null) return '';
    final block = waterMaterials?[z * request.size + x]
        ?.split('[').first.replaceFirst('minecraft:', '');
    return block == null ? cell.name : '${cell.name} · $block';
  }

  late final visible = measure();
  List<Share> get shares => visible.shares;

  /// Selection bounds are half-open. Use the middle sample, with floor
  /// division so that block -1 belongs to region -1.
  (int, int) regionAt(MapBounds? bounds, [RegionGrid grid = const RegionGrid()]) {
    int axis(int origin, int sum) => grid.at(origin + (sum ~/ 2 - request.size ~/ 2) * request.scale);
    return (
      axis(request.x, bounds == null ? request.size : bounds.x0 + bounds.x1),
      axis(request.z, bounds == null ? request.size : bounds.z0 + bounds.z1),
    );
  }

  MapStats measure([MapBounds? bounds]) {
    final n=request.size;
    final left=((1-request.visibleWidth)*n/2).floor().clamp(0,(n-1)~/2);
    final top=((1-request.visibleHeight)*n/2).floor().clamp(0,(n-1)~/2);
    final box=bounds ?? MapBounds(left,top,n-left,n-top);
    if(box.x0<0 || box.z0<0 || box.x1>n || box.z1>n || box.samples<=0 ||
        box.x1<=box.x0 || box.z1<=box.z0) {
      throw RangeError('Invalid map selection');
    }
    final _Tally counts = _Tally(), levels = _Tally(), blocks = _Tally();
    final ys=heights;
    final water = waterMaterials;
    int sum=0;
    for(int z=box.z0;z<box.z1;z++) {
      for(int i=z*n+box.x0;i<z*n+box.x1;i++) {
        final id=labels.getInt16(i*2);
        counts.add(id);
        if (water != null && id >= 0) blocks.add(water.indices.getUint16(i * 2));
        if(ys!=null) {
          final y=ys[i];
          sum+=y;
          levels.add(y);
        }
      }
    }
    final byPath=<String,MapSubject>{}, hits=<String,int>{};
    for(final int id in counts.values) {
      final subject=subjects[id];
      if(subject==null) continue;
      byPath[subject.path]=subject;
      hits[subject.path]=(hits[subject.path]??0)+counts[id];
    }
    final materials = <String, int>{};
    for (final int id in blocks.values) {
      if (id == 0) continue;
      final String key = water!.palette[id - 1];
      materials[key] = (materials[key] ?? 0) + blocks[id];
    }
    final rows=<Share>[
      for(final e in hits.entries)
        (subject:byPath[e.key]!,fraction:e.value/box.samples)
    ]..sort((a,b)=>b.fraction.compareTo(a.fraction));
    return MapStats(box, rows, <int, int>{for (final int y in levels.values) y: levels[y]},
        sum/box.samples, materials);
  }
  WorldMap(
    this.request,
    this.image,
    this.labels,
    this.subjects, {
    this.exact = true,
    this.complete = true,
    this.picks = const [],
    this.starts = const [],
    this.heights,
    this.waterMaterials,
    this.missing,
  });

  MapSubject? at(int x, int z) {
    final n = request.size;
    if (x < 0 || z < 0 || x >= n || z >= n) return null;
    return subjects[labels.getInt16((z * n + x) * 2)];
  }
}

/// Desktop owns an isolated, read-only snapshot for a limited time.
abstract interface class PreviewShare {
  String get code;
  bool get connected;
  DateTime get expires;
  void stop();
}

abstract interface class MapWorker {
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report});
  void cancel();
}

abstract interface class NoiseWorker {
  Future<Float32List> noise(Pack pack, int seed, NoiseRequest grid, {Report? report});
  void cancel();
}

abstract interface class SpeedWorker {
  /// What [dimension] costs to generate, as the speed test of Iris reports it.
  Future<Json> speed(Pack pack, String dimension, Report report);
  void cancel();
}

abstract interface class RegionWorker {
  bool get hasEngine;
  /// Hands the chunks of a region over while they finish, the centre and bare land first.
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take);
  void cancelLiveRegion();
}

abstract class StudioHost implements RegionWorker {
  AgentPort? get agent => null;
  // A linked browser only samples on an explicit request.
  NoiseWorker? createNoiseWorker() => null;
  MapWorker? createMapWorker() => null;
  SpeedWorker? createSpeedWorker() => null;
  // A focused biome must never cancel the world explorer or another window.
  RegionWorker createBiomeWorker() => this;
  double get titleInset=>0;
  /// The page's width and height, where the first layout runs before it is measured.
  (double, double)? get page => null;
  /// Called once a completed map is accepted by the active view, including
  /// maps computed within Studio and cached maps restored during navigation.
  void mapReady(WorldMap map) {}
  Sketches createSketches() => LocalSketches(() => throw const AssetsUnavailable('noise', 'This host has no noise code.'));
  PaneWindow? createPaneWindow() => null;
  bool get canDetachRegion => false;
  bool Function(String key, bool command, bool shift)? onKey;

  /// Whether the up and down keys of a text field move through a list.
  bool Function()? fieldSteps;
  void focusProjectSearch() {}
  void Function()? onAppearance;

  /// A local browser preview may resume the last saved workspace after a rebuild.
  String? Function()? onCheckpoint;
  String? takeCheckpoint() => null;

  /// The servers that this editor is paired with.
  late final ServerHub servers = createServers();
  ServerHub createServers() => ServerHub(
    profiles: ServerProfileStore(local: StorageAreaKeyValueStore(null), session: StorageAreaKeyValueStore(null)),
    open: (ConnectionPath path, String _, String _) => throw TransportFailure(path, 'unreachable'),
  );

  /// What a server calls this editor in its list of pairings.
  String get editorName => 'Iris Studio';

  /// Whether a pairing can end with this tab.
  bool get hasTabs => false;

  /// Hands over the pairing links that Studio is opened with.
  void watchPairing(void Function(String link)? open) {}

  /// Opens a pairing link in Studio desktop, where the system can.
  void Function(String link)? get openDesktop => null;

  Future<void> copy(String text) => throw UnimplementedError();

  /// Loads the page of a newer release. Null where app data ships with the app.
  void Function()? get reload => null;

  /// Block images from a resource pack on this computer.
  Future<StudioMedia?> Function()? get chooseTextures => null;
  bool get systemDark => true;
  RegionDownload? get regionDownload => null;

  /// Asks Studio desktop on this computer.
  PreviewRequest get askDesktop => throw UnsupportedError('Direct connections unavailable');

  /// The answer of a public site, asked without credentials and under a general name. Throws
  /// when there is none, or when it has more than [limit] bytes.
  Future<(int, Uint8List)> fetch(Uri address, {String? accept, required int limit, void Function(int bytes)? report});

  /// Whether [fetch] may read the archives of GitHub. A page may not.
  bool get readsArchives => false;

  /// Hosts that read the documents of a pack first pass them to [early].
  Future<Pack?> open({bool folder = false, void Function(Pack documents)? early});
  Future<Uint8List?> pick(String extension);

  /// Files that end in one of [extensions]. Empty when nothing was chosen.
  Future<List<NamedFile>> pickAll(List<String> extensions, {bool many = true}) async => const <NamedFile>[];

  /// Tells [over] while files are held above Studio, and gives [drop] those that were let go.
  void watchDrops({void Function(bool held)? over, void Function(List<NamedFile> files)? drop}) {}
  Future<bool> save(String name, Uint8List data);
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> erase(String key);
  late final DraftStore drafts = createDrafts();
  DraftStore createDrafts() => MemoryDrafts();

  late final ModStore mods = createMods();
  ModStore createMods() => MemoryMods();

  /// The land of Minecraft that mods build on, as far as this computer has it.
  Future<VanillaLand> vanillaLand() => throw UnimplementedError();

  // Code that works here by itself would be in the first download of the browser.
  /// What a jar or a datapack holds, read away from the UI where that is possible.
  Future<ModJar> readMod(Uint8List file, {ServerLand? server}) => throw UnimplementedError();

  /// Where the biomes of a server lie, worked out away from the UI where that is possible. [tags] are theirs.
  Future<Map<String, ModClimate>> readClimates(CapturedLand land, Map<String, Iterable<String>> tags) => throw UnimplementedError();

  /// What Iris needs to make a thing of [jar] itself, worked out away from the UI where that is possible.
  Future<ModBuild> buildMod(ModPart part, String key, ModJar jar, Pack pack) => throw UnimplementedError();

  /// Asks for a datapack that lies unpacked in a folder. Null where a page has no folders.
  Future<NamedFile?> Function()? get chooseDatapackFolder => null;

  /// Reads the checked files of a ZIP away from the UI where that is possible.
  Future<Map<String, Uint8List>> readArchive(Uint8List bytes) async =>
      unzip(bytes);
  Future<Uint8List> writeArchive(Map<String, Uint8List> files) async =>
      writeZip(files);

  /// The file of what [area] holds inside [box], written away from the UI where that is possible.
  Future<Uint8List> writeBlocks(RegionVolume area, SliceBox box, BlockFormat format);

  /// Folders that drafts are linked to. Null where a page cannot write to them.
  FolderLinks? get folders => null;

  /// The text editors on this computer that the project files of a pack are for.
  Future<List<CodeEditor>> editors() async => const <CodeEditor>[];

  bool get canExportFolder => false;
  Future<bool> exportFolder(Pack pack) =>
      throw UnsupportedError('Requires desktop');
  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<Uint8List> sampleRegion(String name) =>
      throw UnsupportedError('No bundled regions');
  Future<RegionVolume> sampleVolume(String name) async => RegionVolume.read(await sampleRegion(name));

  /// As [liveRegion], for a view that does not follow the draft.
  Future<void> generateRegion(Pack pack, int seed, int x, int z, RegionTake take) =>
      throw UnsupportedError('Requires desktop');
  @override
  bool get hasEngine => false;
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) =>
      throw UnsupportedError('Requires desktop');
  @override
  void cancelLiveRegion() {}
  void releaseInputs() {}

  /// Hands over the land that regions take from other dimensions. After a change of it comes [releaseInputs].
  set lands(LandSource? source) {}

  /// The project is on screen, or an edit changed it. Its previews may get ready.
  void warm(Pack pack, int seed) {}
  Future<PreviewShare> sharePreview(Pack source, void Function() refresh) =>
      throw UnsupportedError('Requires desktop');
  void cancelPreview() {}
  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    double? decay,
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');

  /// Every variant of an object. [seed] and [decay] stand in for what the recipe says.
  Future<List<Model>> models(Pack pack, String key, {int? seed, double? decay, Report? report}) =>
      throw UnsupportedError('Requires desktop');
  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      throw UnsupportedError('Requires desktop');
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
}
