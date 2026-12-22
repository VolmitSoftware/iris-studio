import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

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
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/zip.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/direct.dart' show StudioCode;
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/cave_water.dart' show CaveWater;
import 'package:iris_studio/noise.dart' show NoiseAtlas;
import 'package:iris_studio/terrain_grid.dart' show usesTerrainGrid;
import 'package:path_provider/path_provider.dart';

import 'assets.dart';
import 'choice_box.dart';
import 'direct_client.dart';
import 'draft_folder.dart';
import 'engine.dart';
import 'mcp_port.dart';
import 'pairing_launch.dart';
import 'preview_share.dart';
import 'region_window.dart';
import 'river_jobs.dart';
import 'still.dart';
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
      : Desktop(await getApplicationSupportDirectory());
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
  final slots = nativeSlots()
    ..registerLayout(paneSlot,(pane,render)=>nativePane(pane,render(pane.child)))
    ..registerLayout(editorTabSlot, (tab, render) =>
        nativeEditorTab(tab, render(tab.child)))
    ..registerLayout(previewCanvasSlot, (canvas, render) =>
        NativePreviewCanvas(canvas.label, child: render(canvas.child)))
    ..registerLayout(choiceSlot, nativeChoices)
    ..register(switchSlot, NativeSwitch.new)
    ..register(surfaceSlot, desktopSurface)
    ..register(pictureSlot, nativePicture)
    ..register(stillSlot, NativeStill.new)
    ..register(terrainSlot, NativeTerrain.new);
  WidgetsBinding.instance.addObserver(host);
  HardwareKeyboard.instance.addHandler((event) {
    if (event is! KeyDownEvent) return false;
    if (FocusManager.instance.primaryFocus?.debugLabel=='Iris walk') return false;
    final key = event.logicalKey.keyLabel.toUpperCase();
    final context = FocusManager.instance.primaryFocus?.context;
    if (key != 'ESCAPE' &&
        key != 'ARROW UP' &&
        key != 'ARROW DOWN' &&
        (context?.widget is EditableText ||
            context?.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    return host.onKey?.call(
          key,
          keyboard.isMetaPressed || keyboard.isControlPressed,
          keyboard.isShiftPressed,
        ) ??
        false;
  });
  final capture = GlobalKey();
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
  final app = ArcaneApp(
    slots: slots,
    child: Studio(assets, host, initialPack: visual ? initial : null),
  );
  runApp(nativeMouseNavigation(
    (key) => host.onKey?.call(key, false, false),
    visual ? RepaintBoundary(key: capture, child: app) : app,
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
        await (host as _CheckedDesktop).frames(
          capture,
          gallery: check == 'gallery',
          water: check == 'water',
        );
        await host._live.close();
        await host.engine.close();
        exit(0);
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
  final Engine parent;
  late final engine = Engine(parent.home, sharedInputs: parent.inputs);
  late final jobs = RiverJobs(engine);
  _WaterWorker(this.parent);

  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) async {
    engine.reuseIdleFrom(parent, pack, seed);
    final frame = request.layer == 'RIVER'
        ? await jobs.map(pack, seed, request, report: report)
        : await engine.map(pack, seed, request, report: report);
    // Review and the world explorer can continue from the water plan.
    if (frame.complete) parent.reuseIdleFrom(engine, pack, seed);
    return frame;
  }

  @override
  void cancel() {
    jobs.cancelPreview();
    engine.cancel();
  }
}

class _DesktopSketches extends LocalSketches {
  const _DesktopSketches(super.atlas);
  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
      {CaveWater? pools, Map<String, Json>? overrides}) {
    if (overrides == null && usesTerrainGrid(pack, request)) {
      return super.map(pack, seed, request, pools: pools);
    }
    // Exclude objects and texture bytes from the isolate message.
    final Pack fields = Pack(pack.key, <String, Uint8List>{
      for (final MapEntry<String, Uint8List> e in pack.files.entries)
        if (e.key.startsWith('dimensions/') || e.key.startsWith('regions/') ||
            e.key.startsWith('biomes/') || e.key.startsWith('snippet/range/')) e.key: e.value,
    });
    return SketchJob<WorldMap>(
      Isolate.run(() => sketch(fields, request, seed, overrides: overrides ?? const <String, Json>{})),
      () {},
    );
  }
}

class Desktop extends StudioHost with WidgetsBindingObserver {
  @override
  double get titleInset=>Platform.isMacOS ? 82 : 0;
  @override
  Sketches createSketches(NoiseAtlas atlas) => _DesktopSketches(atlas);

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
  Future<Uint8List> sampleRegion(String name) => DesktopAssets.read('regions/$name');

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
  Desktop(this.support);
  @override
  late final DesktopAgentPort agent = DesktopAgentPort(support, engine, terrainCaptures);
  final engine = Engine(
    Platform.environment['IRIS_STUDIO_ENGINE'] ??
        '${File(Platform.resolvedExecutable).parent.path}/${Platform.isMacOS ? '../Resources/' : ''}engine',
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
      hasEngine ? Engine(engine.home, sharedInputs: engine.inputs) : null;
  late final _live = Engine(engine.home, sharedInputs: engine.inputs);
  late final _rivers = RiverJobs(engine);
  int _liveRevision = 0;
  @override
  void releaseInputs() => unawaited(engine.inputs.clear());
  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    final revision = ++_liveRevision;
    await _rivers.transferTo(_live, pack, seed, () => revision == _liveRevision);
    if (revision != _liveRevision) throw const PreviewCancelled();
    return _live.generateRegion(pack, seed, x, z, report: report, chunks: chunks);
  }
  @override
  void cancelLiveRegion() {
    _liveRevision++;
    _live.cancel();
  }
  @override
  Future<LocalPreview> sharePreview(Pack source, void Function() refresh) =>
      LocalPreview.start(engine.home, source, refresh);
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
    Report? report,
  }) => engine.assemble(pack, seed, path, layoutSeed, report: report);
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
      return _rivers.map(pack, seed, request, report: report, terrain: _live);
    }
    return engine.map(pack, seed, request, report: report);
  }
  @override
  DraftStore createDrafts() => DraftFolder(Directory('${support.path}/drafts'));
  @override
  Future<Map<String, Uint8List>> readArchive(Uint8List bytes) =>
      Isolate.run(() => unzip(bytes));
  @override
  Future<Uint8List> writeArchive(Map<String, Uint8List> files) =>
      Isolate.run(() => writeZip(files));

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
  Future<Pack?> open({bool folder = false}) async {
    if (!folder) {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Iris dimension',
            extensions: ['zip', 'iris'],
          ),
        ],
      );
      if (file == null) return null;
      return Pack.open(
        await readArchive(await file.readAsBytes()),
        filename: file.name,
      );
    }
    final path = await getDirectoryPath();
    if (path == null) return null;
    final input = <String, Uint8List>{};
    Future<void> visit(Directory dir) async {
      await for (final item in dir.list(followLinks: false)) {
        final name = item.path
            .substring(path.length + 1)
            .replaceAll(Platform.pathSeparator, '/');
        if (name.split('/').last == '.git') continue;
        checkPath(name);
        if (item is Directory) await visit(item);
        if (item is File) {
          final data = input[name] = await item.readAsBytes();
          engine.inputs.reference(data, item.absolute.path);
        }
        if (item is Link) {
          throw FormatException('Linked files are not supported: $name');
        }
      }
    }

    await visit(Directory(path));
    return Pack.open(input);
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
    stdout.writeln('Map ready ${map.request.layer} (${map.shares.length} features)');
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

  Future<void> frames(GlobalKey capture, {required bool gallery, required bool water}) async {
    Future<void> saveFrame(String name) async {
      await Future<void>.delayed(const Duration(milliseconds: 420));
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      image.dispose();
      await File('${support.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      stdout.writeln('Captured $name');
    }

    stdout.writeln('Frames in ${support.path}');
    if (gallery) return saveFrame('gallery');
    final map = await ready.future.timeout(const Duration(minutes: 6));
    if (map.subjects.isEmpty) throw StateError('No biome labels');
    if (water) {
      onKey!('4', false, false);
      final rivers = await waterReady.future.timeout(const Duration(minutes: 5));
      if (rivers.shares.isEmpty || rivers.regionAt(null) != (0, 0)) {
        throw StateError('Expected a wet starting region');
      }
      await saveFrame('rivers');
      onKey!('5', false, false);
      await regionReady.future.timeout(const Duration(minutes: 5));
      await saveFrame('world');
      onKey!('4', false, false);
      final refreshed = await waterAfterTerrain.future.timeout(const Duration(minutes: 2));
      if (!refreshed.request.matches(rivers.request)) {
        throw StateError('Lost the starting region on return to Rivers');
      }
      for (int i = 0; i < rivers.labels.lengthInBytes; i += 2) {
        final id = rivers.labels.getInt16(i);
        if (id >= 0 && refreshed.labels.getInt16(i) != id) {
          throw StateError('Lost a planned feature on return to Rivers');
        }
      }
      await saveFrame('rivers-return');
      stdout.writeln('Captured ${rivers.shares.length} water features and ${_tiles.length} region tiles');
      return;
    }
    await saveFrame('biomes');
    onKey!('E', true, false);
    await saveFrame('settings');
    onKey!('S', true, false);
    await saveFrame('export');
    onKey!('/', false, false);
    await saveFrame('shortcuts');
    onKey!('ESCAPE', false, false);
    onKey!('F5', false, false);
    await saveFrame('references');
    for (final view in const {
      '9': 'geography',
      'U': 'blocks-and-mods',
      'E': 'entities-and-loot',
      'P': 'palette',
      'O': 'object',
      'D': 'designer',
      'F2': 'comparison',
      'N': 'noise',
      'I': 'images',
      'F1': 'cave',
      'H': 'hydrology',
      'J': 'jigsaw',
      'F4': 'connections',
    }.entries) {
      onKey!(view.key, false, false);
      await saveFrame(view.value);
    }
  }
}
