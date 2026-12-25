import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/surface.dart';

import 'surface.dart';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/block_file_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/view_list.dart';
import 'package:iris_studio/zip.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/direct.dart' show StudioCode;
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart' show PaintHost, RegionCut, RegionVolume, SliceBox;
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/noise.dart' show NoiseAtlas;
import 'package:path_provider/path_provider.dart';

import 'assets.dart';
import 'check_tour.dart';
import 'check_walk.dart';
import 'direct_client.dart';
import 'draft_folder.dart';
import 'engine.dart';
import 'mcp_port.dart';
import 'pack_reader.dart';
import 'packed_files.dart';
import 'paint_pool.dart';
import 'pairing_launch.dart';
import 'preview_share.dart';
import 'region_window.dart';
import 'river_jobs.dart';
import 'sketch_isolate.dart';
import 'studio_slots.dart';
import 'textures.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final check = Platform.environment['IRIS_STUDIO_CHECK'];
  final checking = const [
    '1',
    'ui',
    'pack',
    'water',
    'window',
    'pair',
    'gallery',
    'panes',
  ].contains(check);
  final host = checking
      ? _CheckedDesktop(await Directory.systemTemp.createTemp('studio-check-'))
      : Desktop(await getApplicationSupportDirectory(), Directory('${(await getApplicationCacheDirectory()).path}/worlds'));
  if (checking) {
    FlutterError.onError = (details) {
      stderr.writeln(details);
      stderr.writeln(details.stack);
      exit(1);
    };
    if (check == 'panes') {
      try {
        await checkPaneWindows();
      } catch (error, stack) {
        stderr.writeln('$error\n$stack');
        exitCode = 1;
      } finally {
        await host.support.delete(recursive:true);
      }
      exit(exitCode);
    }
  }
  // Checks share the real texture cache so they stay offline after one fetch.
  final Directory cache = checking ? await getApplicationSupportDirectory() : host.support;
  final DesktopAssets source = host.assets = DesktopAssets(
    TextureSource(cache, DesktopAssets.vanilla),
    (File archive) => host.engine.textureArchive = archive,
  );
  final StudioAssets assets = StudioAssets(source);
  if (checking) {
    await Future.wait(<Future<void>>[assets.media(), assets.shapes(), assets.editor()]);
    if (assets.mediaProblem case final String problem?) {
      stderr.writeln(problem);
      exit(1);
    }
  }
  final slots = studioSlots()
    ..registerLayout(paneSlot, (pane, render) => nativePane(pane, render(pane.child)));
  WidgetsBinding.instance.addObserver(host);
  HardwareKeyboard.instance.addHandler((event) {
    if (event is! KeyDownEvent) return false;
    final String key = event.logicalKey.keyLabel.toUpperCase().replaceAll('ARROW ', 'ARROW');
    final BuildContext? context = FocusManager.instance.primaryFocus?.context;
    final keyboard = HardwareKeyboard.instance;
    final bool command = keyboard.isMetaPressed || keyboard.isControlPressed;
    if (KeyArea.kept(context, key, command)) return false;
    final bool steps = (key == 'ARROWUP' || key == 'ARROWDOWN') &&
        (host.fieldSteps?.call() ?? false);
    if (key != 'ESCAPE' &&
        !steps &&
        (context?.widget is EditableText ||
            context?.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    return host.onKey?.call(key, command, keyboard.isShiftPressed) ?? false;
  });
  final capture = GlobalKey();
  final stage = ValueNotifier<Size>(CheckWalk.sizes.first);
  final visual = check == 'ui' || check == 'pack' || check == 'gallery' || check == 'water';
  final sample = checking
      ? (Creation(Foundation.overworld)
              ..key = 'smoke'
              ..name = 'Smoke test'
              ..trees = true)
            .build()
      : null;
  final initial = check == 'pack' || check == 'window' || check == 'water'
      ? Pack.unzip(
          (await stdin.fold(
            BytesBuilder(copy: false),
            (b, data) => b..add(data),
          )).takeBytes(),
        )
      : check == 'ui'
      ? sample
      : null;
  PaintHost.current = PaintPool();
  final app = ArcaneApp(
    slots: slots,
    child: Studio(assets, host, initialPack: visual ? initial : null),
  );
  runApp(nativeMouseNavigation(
    (key) => host.onKey?.call(key, false, false),
    visual ? CheckStage(size: stage, capture: capture, child: app) : app,
  ));
  if (checking) {
    await WidgetsBinding.instance.endOfFrame;
    try {
      if (check == 'pair') {
        final code = StudioCode.parse(
          await stdin.transform(utf8.decoder).join(),
        );
        final client = await code.exchange(host.direct);
        final copy = await client.fetch();
        final chunk = await host.generate(copy.source, 1337, 0, 0);
        stdout.writeln(
          'Paired ${client.key}, ${copy.source.files.length} files, ${chunk.height} levels',
        );
        await host.engine.close();
        await host.support.delete(recursive: true);
        exit(0);
      }
      if (check == 'window') {
        await (host as _CheckedDesktop).window(initial!);
        await host.engine.close();
        exit(0);
      }
      if (visual) {
        final _CheckedDesktop checked = host as _CheckedDesktop;
        final CheckWalk walk = CheckWalk(checked, stage, capture, checked.output);
        CheckTour tour() => CheckTour(walk, assets.schemas, initial!);
        await checked.pictures(walk, check!, tour);
        await checked.output.close();
        await host._live.close();
        await host.engine.close();
        await host.support.delete(recursive: true);
        exit(walk.problems.isEmpty ? 0 : 1);
      }
      final chunk = await host.generate(sample!, 1337, 0, 0);
      final models = await host.models(sample, 'procedural/trees/canopy');
      stdout.writeln(
        'Iris Studio: ${assets.atlas.blocks.length} blocks, ${assets.schemas.types.length} schemas, ${models.length} variants, ${chunk.height} levels',
      );
      await host.engine.close();
      await host.support.delete(recursive: true);
      exit(0);
    } catch (e, stack) {
      stderr.writeln('$e\n$stack');
      await host.engine.close();
      exit(1);
    }
  }
}

class _WaterWorker implements MapWorker {
  final Engine engine;
  late final jobs = RiverJobs(engine);
  _WaterWorker(Engine parent) : engine = Engine.beside(parent);

  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) =>
      request.layer == 'RIVER'
          ? jobs.map(pack, seed, request, report: report)
          : engine.map(pack, seed, request, report: report);

  @override
  void cancel() {
    jobs.cancelPreview();
    engine.cancel();
  }
}

class Desktop extends StudioHost with WidgetsBindingObserver {
  @override
  double get titleInset=>Platform.isMacOS ? 82 : 0;
  @override
  Sketches createSketches(NoiseAtlas atlas) =>
      RemoteSketches(LocalSketches(atlas), () => SketchThread(sketchIsolate, atlas));

  late final DesktopAssets assets;
  @override
  Future<StudioMedia?> Function()? get chooseTextures => () async {
    final XFile? file = await openFile(
      acceptedTypeGroups: <XTypeGroup>[
        const XTypeGroup(label: 'Resource pack', extensions: <String>['zip']),
      ],
    );
    return file == null ? null : assets.choose(File(file.path));
  };
  @override
  String? takeCheckpoint() {
    String? resume;
    assert(() {
      final file=File('${support.path}/development-restart');
      if(file.existsSync()) {
        resume=file.readAsStringSync();
        file.deleteSync();
      }
      return true;
    }());
    return resume;
  }
  @override
  PaneWindow createPaneWindow() => MacPaneWindow();
  @override
  bool get canDetachRegion => Platform.isMacOS;
  @override
  RegionWindow createRegionWindow() => MacRegionWindow();
  @override
  Future<RegionVolume> sampleVolume(String name) => DesktopAssets.read('regions/$name', RegionVolume.read);

  @override
  Future<Uint8List> generateRegion(Pack pack, int seed, int x, int z, {Report? report}) =>
      engine.generateRegion(pack, seed, x, z, report: report);

  final _launch = PairingLaunch();
  @override
  void watchPairing(void Function(String code)? show) =>
      unawaited(_launch.watch(show));

  @override
  bool get systemDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;
  @override
  void didChangePlatformBrightness() => onAppearance?.call();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      agent.stop();
      unawaited(engine.close());
      unawaited(_live.close());
    }
  }

  @override
  Future<(int, String)> direct(Uri uri, {String? body, String? bearer}) =>
      sendDirect(uri, body: body, bearer: bearer);

  final Directory support;
  final Directory? _worlds;
  Desktop(this.support, [this._worlds]);
  @override
  late final DesktopAgentPort agent = DesktopAgentPort(support, engine, terrainCaptures);
  late final Engine engine = Engine(
    Platform.environment['IRIS_STUDIO_ENGINE'] ??
        '${File(Platform.resolvedExecutable).parent.path}/${Platform.isMacOS ? '../Resources/' : ''}engine',
    cache: _worlds,
  );
  @override
  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => engine.prepareExport(source, request, report: report);
  @override
  bool get hasEngine => engine.installed;
  @override
  RegionWorker createBiomeWorker() => GeographyWorker(engine);
  @override
  MapWorker? createMapWorker() => hasEngine ? _WaterWorker(engine) : null;
  @override
  NoiseWorker? createNoiseWorker() =>
      hasEngine ? Engine.beside(engine) : null;
  late final _live = Engine.beside(engine);
  late final _rivers = RiverJobs(engine);
  Timer? _warming;
  @override
  void warm(Pack pack, int seed) {
    _warming?.cancel();
    if (!hasEngine) return;
    // Typing changes the pack with every key.
    _warming = Timer(const Duration(milliseconds: 800), () => engine.warm(pack, seed));
  }
  @override
  void releaseInputs() {
    _warming?.cancel();
    unawaited(engine.release());
  }
  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) =>
      _live.generateRegion(pack, seed, x, z, report: report, chunks: chunks);
  @override
  void cancelLiveRegion() => _live.cancel();
  @override
  Future<LocalPreview> sharePreview(Pack source, void Function() refresh) =>
      LocalPreview.start(engine, source, refresh);
  @override
  bool get hasStudioWindow => hasEngine;
  @override
  Future<void> openStudio(Pack pack, int seed, StudioWindow options) =>
      engine.openStudio(pack, seed, options);
  @override
  void closeStudio() => unawaited(engine.closeStudio());
  @override
  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    double? decay,
    Report? report,
  }) => engine.assemble(pack, seed, path, layoutSeed, decay: decay, report: report);
  @override
  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) => engine.cave(pack, seed, position, report: report);
  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => engine.noise(pack, seed, grid, report: report);
  @override
  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      engine.models(pack, key, report: report);
  @override
  void cancelPreview() => _rivers.cancelPreview();
  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    if (request.layer == 'RIVER' || request.layer == 'BIOME' &&
        request.water && request.display == 'PICKS' && request.structure == null) {
      return _rivers.map(pack, seed, request, report: report);
    }
    return engine.map(pack, seed, request, report: report);
  }
  @override
  DraftStore createDrafts() => DraftFolder(Directory('${support.path}/drafts'));
  @override
  Future<Map<String, Uint8List>> readArchive(Uint8List bytes) =>
      Isolate.run(() => unzip(bytes));
  @override
  Future<Uint8List> writeArchive(Map<String, Uint8List> files) => _deflate(PackedFiles(files));

  static Future<Uint8List> _deflate(PackedFiles files) =>
      Isolate.run(() => writeZip(files.open().cast<String, Uint8List>()));

  @override
  Future<Uint8List> writeBlocks(RegionVolume area, SliceBox box, BlockFormat format) => _pack(area.cut(box), format);

  static Future<Uint8List> _pack(BlockCut cut, BlockFormat format) => Isolate.run(() => packBlocks(cut, format));

  @override
  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      engine.generate(pack, seed, x, z, report: report);
  @override
  Future<Uint8List?> pick(String extension) async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: extension, extensions: [extension]),
      ],
    );
    return file?.readAsBytes();
  }

  @override
  Future<Pack?> open({bool folder = false, void Function(Pack documents)? early}) async {
    if (!folder) {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Iris dimension',
            extensions: ['zip', 'iris'],
          ),
        ],
      );
      return file == null ? null : readPack(file.path, file.name);
    }
    final path = await getDirectoryPath();
    if (path == null) return null;
    final (Pack pack, Map<Uint8List, String> places) = await readPackFolder(path);
    places.forEach(engine.inputs.reference);
    return pack;
  }

  @override
  bool get canExportFolder => true;
  @override
  Future<bool> exportFolder(Pack pack) async {
    final parent = await getDirectoryPath();
    if (parent == null) return false;
    final destination = Directory('$parent/${pack.key}');
    if (await FileSystemEntity.type(destination.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError(
        'Choose a folder without an existing ${pack.key} entry.',
      );
    }
    final stage = await Directory(parent).createTemp('.iris-export-');
    try {
      for (final entry in pack.files.entries) {
        final file = File('${stage.path}/${entry.key}');
        await file.create(recursive: true, exclusive: true);
        await file.writeAsBytes(entry.value);
      }
      await stage.rename(destination.path);
      return true;
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  @override
  Future<bool> save(String name, Uint8List data) async {
    final dest = await getSaveLocation(suggestedName: name);
    if (dest == null) return false;
    await File(dest.path).writeAsBytes(data, flush: true);
    return true;
  }

  @override
  Future<String?> read(String key) async {
    final file = File('${support.path}/$key');
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String key, String value) async {
    final temp = File('${support.path}/$key.tmp');
    await temp.writeAsString(value, flush: true);
    await temp.rename('${support.path}/$key');
  }
}

// A packaged check uses a disposable support directory, including for themes.
// Input arrives over stdin so a sandboxed check needs no file-picker grants.
class _CheckedDesktop extends Desktop {
  _CheckedDesktop(super.support);
  final ready = Completer<WorldMap>();
  final waterReady = Completer<WorldMap>();
  final waterAfterTerrain = Completer<WorldMap>();
  final regionReady = Completer<void>();
  final _tiles = <(int, int)>{};

  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    final bytes = await super.liveRegion(pack, seed, x, z, report, chunks: chunks);
    if (chunks == 8 && x >= 0 && x < 32 && z >= 0 && z < 32) {
      _tiles.add((x, z));
      if (_tiles.length == 16 && !regionReady.isCompleted) regionReady.complete();
    }
    return bytes;
  }

  @override
  void mapReady(WorldMap map) {
    stderr.writeln('Map ready ${map.request.layer} (${map.shares.length} features)');
    if (!ready.isCompleted) ready.complete(map);
    if (map.request.layer != 'RIVER') return;
    final pending = regionReady.isCompleted ? waterAfterTerrain : waterReady;
    if (!pending.isCompleted) pending.complete(map);
  }

  Future<void> window(Pack project) async {
    stdout.writeln('Frames in ${support.path}');
    final selected = <String>{};
    final ready = Completer<void>();
    Uint8List? frame;
    void check() {
      if (!ready.isCompleted && selected.length >= 2 && frame != null) {
        ready.complete();
      }
    }

    final options = StudioWindow(
      x: 256,
      z: -288,
      view: Platform.environment['IRIS_STUDIO_VIEW'] ?? 'Biomes',
      dark: true,
      edit: (name) {
        if (!project.files.containsKey(name)) throw StateError('Missing $name');
        stdout.writeln('Selected $name');
        selected.add(name);
        check();
      },
      review: (_) {},
      closed: () {
        if (!ready.isCompleted) {
          ready.completeError(StateError('Window closed'));
        }
      },
      error: (message) {
        if (!ready.isCompleted) ready.completeError(StateError(message));
      },
      capture: (image) {
        frame = image;
        check();
      },
    );
    await openStudio(project, 1337, options);
    await ready.future.timeout(const Duration(minutes: 2));
    await File('${support.path}/studio.png').writeAsBytes(frame!);
    if (selected.where((s) => s.startsWith('biomes/')).isEmpty ||
        selected.where((s) => s.startsWith('regions/')).isEmpty) {
      throw StateError('Unexpected resource selection');
    }
    stdout.writeln('Iris Studio window and resource selection passed');
  }

  final CheckOutput output = CheckOutput();

  /// Downloads go where the pictures go.
  @override
  Future<bool> save(String name, Uint8List data) async {
    output.add('saved/$name', data);
    stderr.writeln('Saved $name');
    return true;
  }

  Future<void> pictures(CheckWalk walk, String check, CheckTour Function() tour) async {
    await walk.look(check == 'gallery' ? 'gallery' : 'open');
    if (check == 'gallery') return;
    final WorldMap map = await ready.future.timeout(const Duration(minutes: 6));
    if (map.subjects.isEmpty) throw StateError('No biome labels');
    if (check == 'water') return _water(walk);
    for (final String theme in <String>['Light', 'Dark']) {
      await walk.press('Theme');
      await walk.press(theme);
      for (final Size size in CheckWalk.sizes) {
        walk.stage.value = size;
        final String folder = '${theme.toLowerCase()}-${size.width.round()}';
        await walk.everything(folder);
        await tour().run('$folder/tour');
      }
    }
  }

  Future<void> _water(CheckWalk walk) async {
    final String water = layerNamed('RIVER')!.key;
    walk.key(water);
    final WorldMap rivers = await waterReady.future.timeout(const Duration(minutes: 5));
    if (rivers.shares.isEmpty || rivers.regionAt(null) != (0, 0)) {
      throw StateError('Expected a wet starting region');
    }
    await walk.look('rivers');
    walk.key(viewNamed(regionView)!.key);
    await regionReady.future.timeout(const Duration(minutes: 5));
    await walk.look('world');
    walk.key(water);
    final WorldMap refreshed = await waterAfterTerrain.future.timeout(const Duration(minutes: 2));
    if (!refreshed.request.matches(rivers.request)) {
      throw StateError('Lost the starting region on return to Rivers');
    }
    for (int i = 0; i < rivers.labels.lengthInBytes; i += 2) {
      final int id = rivers.labels.getInt16(i);
      if (id >= 0 && refreshed.labels.getInt16(i) != id) {
        throw StateError('Lost a planned feature on return to Rivers');
      }
    }
    await walk.look('rivers-return');
    stderr.writeln('${rivers.shares.length} water features and ${_tiles.length} region tiles');
  }
}
