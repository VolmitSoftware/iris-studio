import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:arcane_ui_jaspr/arcane_ui_jaspr.dart';
import 'package:iris_studio/block_cut.dart' show BlockFormat;
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_captured.dart' show CapturedLand;
import 'package:iris_studio/mod_climate.dart' show ModClimate;
import 'package:iris_studio/mod_content.dart' show ModPart;
import 'package:iris_studio/mod_jar.dart' show ModJar;
import 'package:iris_studio/mod_read.dart' show ServerLand;
import 'package:iris_studio/mod_store.dart';
import 'package:iris_studio/noise_designer_sheet.dart';
import 'package:iris_studio/object_import.dart' show NamedFile;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/preview_link.dart' show PreviewRequest, previewResponseLimit;
import 'package:iris_studio/region.dart' show RegionVolume, SliceBox;
import 'package:iris_studio/screen_part.dart';
import 'package:iris_studio/server/pair_problem.dart' show browserName;
import 'package:iris_studio/server/pairing.dart' show desktopLink;
import 'package:iris_studio/server/server_hub.dart' show ServerHub;
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/turn.dart';
import 'package:iris_studio/vanilla_land.dart';

import 'app_data.dart';
import 'archives.dart' as archives;
import 'channel_turn.dart';
import 'choice_box.dart';
import 'folders.dart';
import 'gpu_host.dart';
import 'key_focus.dart';
import 'mod_storage.dart';
import 'noise_sheet.dart';
import 'surface.dart';
import 'region_download.dart';
import 'screen_part.dart';
import 'servers.dart';
import 'start.dart';
import 'still.dart';
import 'still_pointer.dart';
import 'storage.dart';
import 'worker_sketches.dart';

import 'package:jaspr/client.dart';
import 'package:web/web.dart' as web;

@JS('irisCheckpoint')
external set irisCheckpoint(JSFunction callback);

Future<void> main() async {
  Jaspr.initializeApp();
  nextTurn = channelTurn;
  holdTooltips();
  RegionHost.current = GpuHost();
  // Loading the program is a long task of its own on a weak computer.
  await nextTurn();
  runApp(
    ArcaneApp(
      slots: webSlots()
        ..registerLayout(paneSlot,(pane,render)=>BrowserPane(pane.window as BrowserPaneWindow,render(pane.child)))
        ..registerLayout(editorTabSlot, (tab, render) =>
            browserEditorTab(tab, render(tab.child)))
        ..registerLayout(choiceSlot, browserChoices())
        ..registerLayout(settingsSlot, browserSettings)
        ..registerLayout(startSlot, (control, render) => StartFocus(render(control)))
        ..register(shadeSlot, browserShade)
        ..registerLayout(partSlot, BrowserPart.new)
        ..registerLayout(noiseSheetSlot, (sheet, render) => browserNoiseSheet(sheet, render(sheet.child)))
        ..register(surfaceSlot, BrowserSurface.new)
        ..register(pictureSlot, BrowserPicture.new)
        ..register(stillSlot, BrowserStill.new)
        ..register(terrainSlot, BrowserTerrain.new),
      child: Start(() => Studio(StudioAssets(const BrowserAssets()), Browser())),
    ),
  );
}

class Browser extends StudioHost {
  @override
  (double, double) get page =>
      (web.window.innerWidth.toDouble(), web.window.innerHeight.toDouble());
  @override
  Sketches createSketches() => WorkerSketches();
  @override
  PaneWindow createPaneWindow() => BrowserPaneWindow();
  @override
  bool get canDetachRegion => true;
  @override
  RegionDownload get regionDownload => downloadRegion;

  @override
  Future<Uint8List> sampleRegion(String name) => appData('regions/$name', seconds: 180);

  @override
  ServerHub createServers() => browserServers();

  @override
  String get editorName => browserName(web.window.navigator.userAgent);

  @override
  bool get hasTabs => true;

  StreamSubscription<web.Event>? _links;

  @override
  void watchPairing(void Function(String link)? open) {
    unawaited(_links?.cancel());
    _links = null;
    if (open == null) return;
    void read() {
      final String link = web.window.location.hash;
      if (link.startsWith('#/pregen/')) return open(link);
      if (!link.startsWith('#/pair/')) return;
      // The code in it is a secret: it leaves the address and the history.
      web.window.history.replaceState(
        web.window.history.state,
        '',
        web.window.location.href.split('#').first,
      );
      open(link);
    }

    _links = const web.EventStreamProvider<web.Event>('hashchange').forTarget(web.window).listen((web.Event _) => read());
    read();
  }

  @override
  void Function(String link)? get openDesktop =>
      web.window.navigator.platform.startsWith('Mac')
          ? (String link) => web.window.location.assign(desktopLink(link))
          : null;

  @override
  Future<void> copy(String text) => web.window.navigator.clipboard.writeText(text).toDart;

  @override
  void Function()? get reload => () => web.window.location.reload();

  final preference = web.window.matchMedia('(prefers-color-scheme: dark)');
  @override
  bool get systemDark => preference.matches;
  bool get localPreview =>
      web.window.location.protocol == 'file:' &&
      web.document.documentElement?.hasAttribute('data-studio-preview') == true;
  @override
  String? takeCheckpoint() {
    if (!localPreview) return null;
    final storage = web.window.sessionStorage;
    final key = storage.getItem('iris.reload');
    storage.removeItem('iris.reload');
    return key;
  }

  @override
  void focusProjectSearch() {
    // HTML autofocus is processed only once per document.
    web.window.requestAnimationFrame(((num _) {
      final field = web.document.querySelector('input[name="Search pack, settings and actions"]');
      if (field is web.HTMLInputElement) field.focus();
    }).toJS);
  }

  Browser() {
    web.window.addEventListener('mouseup', ((web.MouseEvent event) {
      if (event.button != 3 && event.button != 4) return;
      if (onKey?.call(event.button == 3 ? 'MOUSEBACK' : 'MOUSEFORWARD',
          false, false) == true) {
        event.preventDefault();
      }
    }).toJS, true.toJS);
    if (localPreview) irisCheckpoint = (() => onCheckpoint?.call()).toJS;
    preference.addEventListener(
      'change',
      ((web.Event _) {
        onAppearance?.call();
      }).toJS,
    );
    final KeyFocus focus = KeyFocus();
    web.window.onKeyDown.listen((event) {
      if (event.isComposing) return;
      final String key = event.key.toUpperCase();
      final bool command = event.ctrlKey || event.metaKey;
      if (focus.keeps(key, command, steps: fieldSteps?.call() ?? false)) return;
      if (onKey?.call(key, command, event.shiftKey) == true) {
        event.preventDefault();
      }
    });
  }
  @override
  PreviewRequest get askDesktop => _askDesktop;

  static Future<(int, String)> _askDesktop(Uri address, {String? body, String? bearer}) async {
    final web.Headers headers = web.Headers();
    if (body != null) headers.set('Content-Type', 'application/json');
    if (bearer != null) headers.set('Authorization', 'Bearer $bearer');
    final web.Response response = await web.window
        .fetch(
          address.toString().toJS,
          web.RequestInit(
            method: body == null ? 'GET' : 'POST',
            headers: headers,
            body: body?.toJS,
            credentials: 'omit',
            redirect: 'error',
            cache: 'no-store',
            referrerPolicy: 'no-referrer',
            signal: web.AbortSignal.timeout(95000),
          ),
        )
        .toDart;
    return (response.status, utf8.decode(await _limited(response, previewResponseLimit)));
  }

  // A proxy may drop Content-Length, so the limit applies while reading.
  static Future<Uint8List> _limited(web.Response response, int limit) async {
    final reader = response.body?.getReader() as web.ReadableStreamDefaultReader?;
    final bytes = BytesBuilder(copy: false);
    while (reader != null) {
      final part = await reader.read().toDart;
      if (part.done) break;
      bytes.add((part.value as JSUint8Array).toDart);
      if (bytes.length > limit) {
        throw const FormatException('Unexpected Studio response size.');
      }
    }
    return bytes.takeBytes();
  }

  @override
  Future<(int, Uint8List)> fetch(Uri address, {String? accept, required int limit, void Function(int bytes)? report}) async {
    final web.Headers headers = web.Headers();
    if (accept != null) headers.set('Accept', accept);
    final web.Response response = await web.window
        .fetch(
          address.toString().toJS,
          web.RequestInit(
            headers: headers,
            credentials: 'omit',
            cache: 'no-store',
            referrerPolicy: 'no-referrer',
            signal: web.AbortSignal.timeout(20000),
          ),
        )
        .toDart;
    final Uint8List body = await _limited(response, limit);
    report?.call(body.length);
    return (response.status, body);
  }

  Future<List<web.File>> files(String extension, {bool folder = false, bool many = false}) {
    final result = Completer<List<web.File>>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..webkitdirectory = folder
      ..multiple = many
      ..accept = folder ? '' : '.$extension';
    input.addEventListener(
      'cancel',
      ((web.Event _) => result.complete([])).toJS,
    );
    input.onChange.first.then((_) {
      final list = input.files!;
      result.complete([for (var i = 0; i < list.length; i++) list.item(i)!]);
    });
    input.click();
    return result.future;
  }

  Future<Uint8List> bytes(web.File file) async =>
      (await file.arrayBuffer().toDart).toDart.asUint8List();

  @override
  Future<Uint8List?> pick(String extension) async {
    final selected = await files(extension);
    return selected.isEmpty ? null : bytes(selected.single);
  }

  @override
  Future<List<NamedFile>> pickAll(List<String> extensions, {bool many = true}) async =>
      _named(await files(extensions.join(',.'), many: many));

  Future<List<NamedFile>> _named(List<web.File> files) async => <NamedFile>[
    for (final web.File file in files) (name: file.name, bytes: await bytes(file)),
  ];

  final Map<String, JSFunction> _dropListeners = <String, JSFunction>{};

  @override
  void watchDrops({void Function(bool held)? over, void Function(List<NamedFile> files)? drop}) {
    _dropListeners.forEach((String type, JSFunction listener) => web.window.removeEventListener(type, listener));
    _dropListeners.clear();
    if (over == null || drop == null) return;
    // Text that is dragged inside of the page has no files.
    bool files(web.DragEvent event) => event.dataTransfer?.types.toDart.contains('Files'.toJS) ?? false;
    void listen(String type, void Function(web.DragEvent event) act) {
      final JSFunction listener = ((web.DragEvent event) {
        if (files(event)) act(event);
      }).toJS;
      _dropListeners[type] = listener;
      web.window.addEventListener(type, listener);
    }

    // A browser that is not stopped opens the file in place of Studio.
    listen('dragover', (web.DragEvent event) {
      event.preventDefault();
      over(true);
    });
    listen('dragleave', (web.DragEvent event) {
      if (event.relatedTarget == null) over(false);
    });
    listen('drop', (web.DragEvent event) {
      event.preventDefault();
      final web.FileList dropped = event.dataTransfer!.files;
      final List<web.File> held = <web.File>[for (int i = 0; i < dropped.length; i++) dropped.item(i)!];
      over(false);
      _named(held).then(drop, onError: (Object _) => drop(const <NamedFile>[]));
    });
  }

  @override
  Future<Pack?> open({
    bool folder = false,
    void Function(Pack documents)? early,
  }) async {
    final List<web.File> selected = folder
        ? await files('', folder: true)
        : await files('zip,.iris');
    if (selected.isEmpty) return null;
    final String? filename = folder ? null : selected.single.name;
    void found(Map<String, Uint8List> documents) {
      try {
        early?.call(Pack.open(documents, filename: filename));
      } on FormatException {
        // The whole pack reports it.
      }
    }

    if (!folder) {
      final Uint8List archive = await bytes(selected.single);
      return Pack.open(
        await archives.readArchive(archive, found),
        filename: filename,
      );
    }
    final Map<String, web.File> input = <String, web.File>{};
    for (final web.File file in selected) {
      final String path = file.webkitRelativePath;
      if (path.split('/').contains('.git')) continue;
      checkPath(path);
      input[path] = file;
    }
    return Pack.open(await readFolder(input, found));
  }

  @override
  Future<bool> save(String name, Uint8List data) async {
    final url = web.URL.createObjectURL(web.Blob([data.toJS].toJS));
    web.HTMLAnchorElement()
      ..href = url
      ..download = name
      ..click();
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
    return true;
  }

  final BrowserStorage _storage = BrowserStorage();
  @override
  DraftStore createDrafts() => _storage;
  @override
  Future<String?> read(String key) => _storage.read(key);
  @override
  Future<void> write(String key, String value) => _storage.write(key, value);
  @override
  Future<void> erase(String key) => _storage.erase(key);
  @override
  ModStore createMods() => BrowserMods(_storage);
  @override
  Future<VanillaLand> vanillaLand() => minecraftLand();
  @override
  Future<ModJar> readMod(Uint8List file, {ServerLand? server}) async => archives.readMod(file, await vanillaLand(), server);
  @override
  Future<Map<String, ModClimate>> readClimates(CapturedLand land, Map<String, Iterable<String>> tags) async =>
      archives.readClimates(land, tags, await vanillaLand());
  @override
  Future<ModBuild> buildMod(ModPart part, String key, ModJar jar, Pack pack) async =>
      archives.buildMod(part, key, jar, pack, await vanillaLand());
  @override
  Future<Map<String, Uint8List>> readArchive(Uint8List bytes) =>
      archives.readArchive(bytes);
  @override
  Future<Uint8List> writeArchive(Map<String, Uint8List> files) =>
      archives.writeArchive(files);
  @override
  Future<Uint8List> writeBlocks(RegionVolume area, SliceBox box, BlockFormat format) =>
      archives.writeBlocks(area, box, format);
}
