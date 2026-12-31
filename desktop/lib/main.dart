import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' show AppExitResponse;

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HardwareKeyboard, KeyDownEvent;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/surface.dart';

import 'surface.dart';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/block_file_io.dart';
import 'package:iris_studio/code_editor.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/land_source.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_captured.dart' show CapturedLand;
import 'package:iris_studio/mod_climate.dart' show ModClimate;
import 'package:iris_studio/mod_content.dart' show ModPart;
import 'package:iris_studio/mod_jar.dart' show ModJar;
import 'package:iris_studio/mod_read.dart';
import 'package:iris_studio/mod_store.dart';
import 'package:iris_studio/mod_work.dart' show ModJob;
import 'package:iris_studio/sketch_codec.dart' show Parcel;
import 'package:iris_studio/object_import.dart' show NamedFile;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/view_list.dart';
import 'package:iris_studio/zip.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_link.dart' show PreviewRequest;
import 'package:iris_studio/region.dart' show PaintHost, RegionCut, RegionIntake, RegionVolume, SliceBox;
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/server/page_activity.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/storage_area.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/sketches.dart';
import 'package:path_provider/path_provider.dart';

import 'assets.dart';
import 'check_tour.dart';
import 'check_walk.dart';
import 'code_editors.dart';
import 'datapack_folder.dart';
import 'draft_folder.dart';
import 'engine.dart';
import 'folder_access.dart';
import 'mac_folder_access.dart';
import 'mcp_port.dart';
import 'mod_folder.dart';
import 'pack_folder.dart';
import 'pack_reader.dart';
import 'packed_files.dart';
import 'paint_pool.dart';
import 'pairing_launch.dart';
import 'pane_window.dart';
import 'preview_share.dart';
import 'public_client.dart';
import 'region_isolate.dart';
import 'region_stage.dart';
import 'river_jobs.dart';
import 'server_file.dart';
import 'sketch_isolate.dart';
import 'speed_process.dart';
import 'studio_slots.dart';
import 'textures.dart';
import 'transports.dart' as transports;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final check = Platform.environment['IRIS_STUDIO_CHECK'];
  final checking = const [
    '1',
    'ui',
    'pack',
    'water',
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
  final DesktopAssets source = host.assets = DesktopAssets(TextureSource(cache, DesktopAssets.vanilla));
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
    // The search opens from every field. On a Mac, Control + K deletes text there.
    final bool finds = key == 'K' && (Platform.isMacOS ? keyboard.isMetaPressed : command);
    if (key != 'ESCAPE' &&
        !steps &&
        !finds &&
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
  final initial = check == 'pack' || check == 'water'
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
  RegionIntake.open = RegionIsolate.new;
  final RegionCard? card = Platform.isMacOS ? RegionCard() : null;
  RegionHost.current = card;
  final app = ArcaneApp(
    slots: slots,
    child: Studio(assets, host, initialPack: visual ? initial : null),
  );
  runApp(nativeMouseNavigation(
    (key) => host.onKey?.call(key, false, false),
    visual ? CheckStage(size: stage, capture: capture, child: app) : _Drops(host, app),
  ));
  if (checking) {
    await WidgetsBinding.instance.endOfFrame;
    try {
      if (visual) {
        final _CheckedDesktop checked = host as _CheckedDesktop;
        final CheckWalk walk = CheckWalk(checked, stage, capture, checked.output);
        CheckTour tour() => CheckTour(walk, assets.schemas, initial!);
        await checked.pictures(walk, check!, tour);
        if (card?.session.over ?? false) walk.problem('The 3D views gave up the graphics card');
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
      settles(request)
          ? jobs.map(pack, seed, request, report: report)
          : engine.map(pack, seed, request, report: report);

  @override
  void cancel() {
    jobs.cancelPreview();
    engine.cancel();
  }
}

/// Passes files that are held above the window on to [host].
class _Drops extends StatelessWidget {
  final Desktop host;
  final Widget child;
  const _Drops(this.host, this.child);

  @override
  Widget build(BuildContext context) => DropTarget(
    onDragEntered: (_) => host._held?.call(true),
    onDragExited: (_) => host._held?.call(false),
    onDragDone: (DropDoneDetails details) => unawaited(host._drop(details.files)),
    child: child,
  );
}

class Desktop extends StudioHost with WidgetsBindingObserver {
  @override
  double get titleInset=>Platform.isMacOS ? 82 : 0;
  @override
  Sketches createSketches() => irisSketches(engine.worlds);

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
  Future<RegionVolume> sampleVolume(String name) => DesktopAssets.read('regions/$name', RegionVolume.read);

  final _launch = PairingLaunch();
  @override
  void watchPairing(void Function(String link)? open) =>
      unawaited(_launch.watch(open));

  @override
  ServerHub createServers() => ServerHub(
    profiles: ServerProfileStore(
      local: StorageAreaKeyValueStore(ServerFile(File('${support.path}/iris-servers.json'))),
      session: StorageAreaKeyValueStore(null),
    ),
    open: transports.openTransport,
  );

  @override
  String get editorName => 'Iris Studio on ${Platform.isMacOS ? 'macOS' : Platform.isWindows ? 'Windows' : 'Linux'}';

  @override
  Future<void> copy(String text) => Clipboard.setData(ClipboardData(text: text));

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
    PageActivity.hidden = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    if (state == AppLifecycleState.resumed) {
      folders.look();
      servers.wake();
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await folders.beforeExit?.call().timeout(const Duration(seconds: 5), onTimeout: () {});
    return AppExitResponse.exit;
  }

  @override
  PreviewRequest get askDesktop => transports.askDesktop;

  @override
  Future<(int, Uint8List)> fetch(Uri address, {String? accept, required int limit, void Function(int bytes)? report}) =>
      askSite(address, accept: accept, limit: limit, report: report);
  @override
  bool get readsArchives => true;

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
  SpeedWorker? createSpeedWorker() => hasEngine ? SpeedProcess(engine.worlds.java, lands: engine.worlds.lands) : null;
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
  set lands(LandSource? source) => engine.worlds.lands = source;
  @override
  void releaseInputs() {
    _warming?.cancel();
    unawaited(engine.release());
  }
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) =>
      _live.liveRegion(pack, seed, x, z, take);
  @override
  void cancelLiveRegion() => _live.cancel();
  @override
  Future<LocalPreview> sharePreview(Pack source, void Function() refresh) =>
      LocalPreview.start(engine, source, refresh);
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
  Future<List<Model>> models(Pack pack, String key, {int? seed, double? decay, Report? report}) =>
      engine.models(pack, key, seed: seed, decay: decay, report: report);
  @override
  void cancelPreview() => _rivers.cancelPreview();
  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    if (settles(request)) {
      return _rivers.map(pack, seed, request, report: report);
    }
    return engine.map(pack, seed, request, report: report);
  }
  @override
  DraftStore createDrafts() => DraftFolder(Directory('${support.path}/drafts'));
  @override
  ModStore createMods() => ModFolder(Directory('${support.path}/mods'));
  Future<VanillaLand>? _land;
  @override
  Future<ModJar> readMod(Uint8List file, {ServerLand? server}) async => _openMod(file, (await vanillaLand()).files, server);

  @override
  Future<VanillaLand> vanillaLand() async {
    final VanillaLand land = await (_land ??= DesktopAssets.land(assets.textures.cache));
    // Without Mojang it is asked for again with the next mod.
    if (!DesktopAssets.hasLand(land)) _land = null;
    return land;
  }

  @override
  Future<Map<String, ModClimate>> readClimates(CapturedLand land, Map<String, Iterable<String>> tags) async =>
      _climates(climateRequest(land, tags, await vanillaLand()));

  static Future<Map<String, ModClimate>> _climates(Parcel request) => Isolate.run(() => climateAnswer(runClimates(request)));

  @override
  Future<ModBuild> buildMod(ModPart part, String key, ModJar jar, Pack pack) async => _build(ModJob(part, key, jar, pack, await vanillaLand()));

  static Future<ModBuild> _build(ModJob job) => Isolate.run(job.build);

  static Future<ModJar> _openMod(Uint8List file, Map<String, Uint8List> land, ServerLand? server) =>
      Isolate.run(() => openMod(file, VanillaLand(land), server: server));

  @override
  Future<NamedFile?> Function()? get chooseDatapackFolder => () async {
    final String? path = await getDirectoryPath();
    if (path == null) return null;
    final Uint8List? pack = await packDatapack(path);
    if (pack == null) throw const FormatException('This folder has no pack.mcmeta.');
    return (name: '${path.split(Platform.pathSeparator).last}.zip', bytes: pack);
  };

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
  Future<List<NamedFile>> pickAll(List<String> extensions, {bool many = true}) async {
    final List<XTypeGroup> types = <XTypeGroup>[XTypeGroup(label: extensions.join(', '), extensions: extensions)];
    return _named(many
        ? await openFiles(acceptedTypeGroups: types)
        : <XFile>[?await openFile(acceptedTypeGroups: types)]);
  }

  static Future<List<NamedFile>> _named(List<XFile> files) async => <NamedFile>[
    for (final XFile file in files) (name: file.name, bytes: await file.readAsBytes()),
  ];

  void Function(bool held)? _held;
  void Function(List<NamedFile> files)? _dropped;

  @override
  void watchDrops({void Function(bool held)? over, void Function(List<NamedFile> files)? drop}) {
    _held = over;
    _dropped = drop;
  }

  Future<void> _drop(List<DropItem> items) async {
    _held?.call(false);
    final List<NamedFile> files = <NamedFile>[];
    for (final DropItem item in items) {
      // The sandbox opens a dropped file for as long as it is asked to.
      final Uint8List? mark = Platform.isMacOS ? item.extraAppleBookmark : null;
      if (mark != null) await DesktopDrop.instance.startAccessingSecurityScopedResource(bookmark: mark);
      try {
        final bool folder = item is DropItemDirectory;
        final Uint8List? bytes = folder ? await packDatapack(item.path) : await item.readAsBytes();
        if (bytes != null) files.add((name: folder ? '${item.name}.zip' : item.name, bytes: bytes));
      } on Exception {
        continue;
      } finally {
        if (mark != null) await DesktopDrop.instance.stopAccessingSecurityScopedResource(bookmark: mark);
      }
    }
    _dropped?.call(files);
  }

  @override
  Future<Pack?> open({bool folder = false, void Function(Pack documents)? early}) async {
    // Folders are linked instead of copied.
    final XFile? file = await openFile(
      acceptedTypeGroups: <XTypeGroup>[
        const XTypeGroup(
          label: 'Iris dimension',
          extensions: <String>['zip', 'iris'],
        ),
      ],
    );
    return file == null ? null : readPack(file.path, file.name);
  }

  @override
  late final PackFolders folders = PackFolders(
    Directory('${support.path}/folders'),
    choose: getDirectoryPath,
    access: Platform.isMacOS ? const MacFolderAccess() : const FreeAccess(),
    read: engine.inputs.reference,
  );

  @override
  Future<List<CodeEditor>> editors() => findCodeEditors();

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

  @override
  Future<void> erase(String key) async {
    final File file = File('${support.path}/$key');
    if (await file.exists()) await file.delete();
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

  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) async {
    await super.liveRegion(pack, seed, x, z, take);
    if (x == 0 && z == 0 && !regionReady.isCompleted) regionReady.complete();
  }

  @override
  void mapReady(WorldMap map) {
    stderr.writeln('Map ready ${map.request.layer} (${map.shares.length} features)');
    if (!ready.isCompleted) ready.complete(map);
    if (map.request.layer != 'RIVER') return;
    final pending = regionReady.isCompleted ? waterAfterTerrain : waterReady;
    if (!pending.isCompleted) pending.complete(map);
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
    walk.key(placeNamed(regionView)!.key);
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
    stderr.writeln('${rivers.shares.length} water features');
  }
}
