// Draws the desktop app without a window for the clips of the documentation.
// tool/docs/apps.cjs runs it, and tool/docs/scenes/70-server.cjs plays the pictures.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart' show PaintHost;
import 'package:iris_studio/screen_part.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/assets.dart';
import 'package:iris_studio_desktop/choice_box.dart';
import 'package:iris_studio_desktop/main.dart' show Desktop;
import 'package:iris_studio_desktop/mcp_port.dart';
import 'package:iris_studio_desktop/paint_pool.dart';
import 'package:iris_studio_desktop/screen_part.dart';
import 'package:iris_studio_desktop/still.dart';
import 'package:iris_studio_desktop/surface.dart';
import 'package:iris_studio_desktop/textures.dart';

const Size _stage = Size(1280, 728);
final Directory _out = Directory('../build/film-desktop');
final Directory _support = Directory('${_out.path}/support');

File _packFile(String pack) => File('${_out.path}/packs/$pack.zip');

/// Shows the path of an installed app instead of the one on this computer.
class _Agent extends DesktopAgentPort {
  _Agent(super.support, super.shared, super.views);
  @override
  String get command => '/Applications/Iris Studio.app/Contents/MacOS/iris-studio-mcp';
}

class _Host extends Desktop {
  _Host(super.support);
  @override
  double get titleInset => 0;
  @override
  bool get canDetachRegion => false;
  @override
  bool get systemDark => true;
  @override
  DesktopAgentPort get agent => _agent;
  late final DesktopAgentPort _agent = _Agent(support, engine, terrainCaptures);
  @override
  Future<bool> save(String name, Uint8List data) async {
    File('${_out.path}/packs/$name')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(data);
    return true;
  }
}

class _Film {
  final WidgetTester tester;
  final _Host host;
  final GlobalKey view;
  final Directory folder;
  _Film(this.tester, this.host, this.view, String scene) : folder = Directory('${_out.path}/$scene');

  Finder named(String name) => find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == name);
  Finder control(String name) => named(name).evaluate().isNotEmpty ? named(name) : find.text(name, findRichText: true);
  Finder field(String value) => find.byWidgetPredicate((Widget w) => w is EditableText && w.controller.text == value);
  Finder get fields => find.byType(EditableText);

  List<String> words() => <String>[
    for (final Element e in find.byType(RichText).evaluate()) (e.widget as RichText).text.toPlainText(),
  ];
  bool shows(Pattern part) => words().any((String text) => text.contains(part));

  Future<void> wait(double seconds) => tester.pump(Duration(milliseconds: (seconds * 1000).round()));

  Future<void> until(bool Function() done, String what, {int limit = 300}) async {
    final Stopwatch watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed.inSeconds > limit) {
        await shot('stuck');
        throw StateError('Still waiting for $what. See ${folder.path}/stuck.png');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> drawn() async {
    await until(() => !shows('Drawing '), 'the sketch', limit: 60);
    await wait(.6);
  }

  Future<void> tap(Object target) async {
    final Finder found = target is Finder ? target : control(target as String);
    if (found.last.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(found.last);
      await wait(.1);
    }
    final Offset at = tester.getCenter(found.last, warnIfMissed: false);
    final TestGesture hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: at);
    await hand.down(at);
    await hand.up();
    // Out of the way, so that nothing stays highlighted.
    await hand.moveTo(Offset(_stage.width / 2, _stage.height - 1));
    await hand.removePointer();
    await wait(.35);
  }

  Future<void> key(String name) async {
    host.onKey!(name, false, false);
    await wait(.4);
  }

  Future<void> type(Finder field, String value) async {
    await tap(field);
    await tester.enterText(field.last, value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await wait(.4);
  }

  Future<void> scroll(String name, {double alignment = 0}) async {
    await Scrollable.ensureVisible(control(name).evaluate().last, alignment: alignment);
    await wait(.3);
  }

  /// Every control and text with its place, so that a scene can point at it.
  List<Object?> places() {
    final List<Object?> list = <Object?>[];
    void add(String kind, String? name, Element e) {
      final RenderObject? o = e.renderObject;
      if (name == null || name.trim().isEmpty || o is! RenderBox || !o.attached || !o.hasSize || o.size.isEmpty) return;
      final Rect r = o.localToGlobal(Offset.zero, ancestor: view.currentContext!.findRenderObject()) & o.size;
      if (!r.overlaps(Offset.zero & _stage)) return;
      list.add(<Object?>[kind, name, r.left.round(), r.top.round(), r.width.round(), r.height.round()]);
    }

    for (final Element e in find.byType(RichText).evaluate()) {
      add('text', (e.widget as RichText).text.toPlainText(), e);
    }
    for (final Element e in fields.evaluate()) {
      add('field', (e.widget as EditableText).controller.text, e);
    }
    for (final Element e in find.byType(Semantics).evaluate()) {
      add('control', (e.widget as Semantics).properties.label, e);
    }
    return list;
  }

  Future<ui.Image> _image() => (view.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.5);

  Future<void> _write(ui.Image image, String file) async {
    final ByteData png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File('${folder.path}/$file').writeAsBytesSync(png.buffer.asUint8List());
  }

  void _note(String file, Object? data) => File('${folder.path}/$file.json').writeAsStringSync(jsonEncode(data));

  /// Keeps one picture and the places in it.
  Future<void> shot(String name) async {
    final ui.Image image = await _image();
    await _write(image, '$name.png');
    image.dispose();
    _note(name, places());
  }

  /// Keeps a picture of every change until [done].
  Future<void> run(String name, bool Function() done, {int limit = 300}) async {
    const int step = 200;
    final Stopwatch watch = Stopwatch()..start();
    final List<Object?> frames = <Object?>[];
    Uint8List? last;
    for (bool end = false; !end;) {
      end = done();
      final int at = watch.elapsedMilliseconds;
      if (at > limit * 1000) throw StateError('$name took longer than $limit seconds');
      final ui.Image image = await _image();
      final Uint8List raw = (await image.toByteData())!.buffer.asUint8List();
      if (last == null || !listEquals(raw, last)) {
        last = raw;
        final String file = '$name-${'${frames.length}'.padLeft(4, '0')}.png';
        await _write(image, file);
        frames.add(<Object?>[at / 1000, file]);
      }
      image.dispose();
      final int left = step - (watch.elapsedMilliseconds - at);
      if (!end && left > 0) await tester.pump(Duration(milliseconds: left));
    }
    _note('$name.film', <String, Object?>{'frames': frames, 'places': places(), 'seconds': watch.elapsedMilliseconds / 1000});
  }

  /// Turns the land around one place with the right mouse button and keeps a picture of each step.
  Future<void> turn(Offset place) async {
    const int steps = 30;
    final TestGesture hand = await tester.startGesture(
      place,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await wait(.1);
    for (int i = 1; i <= steps; i++) {
      await hand.moveBy(const Offset(240 / steps, 60 / steps));
      await wait(.12);
      await shot('turn-${'$i'.padLeft(2, '0')}');
    }
    await hand.up();
  }
}

typedef _Play = Future<void> Function(_Film f);

void _film(String scene, String? pack, _Play play) => testWidgets(
  scene,
  (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(_stage);
    final Directory drafts = Directory('${_support.path}/drafts');
    if (drafts.existsSync()) drafts.deleteSync(recursive: true);
    final _Host host = _Host(_support);
    final DesktopAssets source = host.assets = DesktopAssets(
      TextureSource(_support, DesktopAssets.vanilla),
      (File archive) => host.engine.textureArchive = archive,
    );
    final StudioAssets assets = StudioAssets(source);
    await Future.wait(<Future<void>>[assets.media(), assets.shapes(), assets.editor()]);
    PaintHost.current = PaintPool();
    final slots = nativeSlots()
      ..registerLayout(editorTabSlot, (tab, render) => nativeEditorTab(tab, render(tab.child)))
      ..registerLayout(previewCanvasSlot, (canvas, render) => NativePreviewCanvas(canvas.label, child: render(canvas.child)))
      ..registerLayout(choiceSlot, nativeChoices)
      ..registerLayout(settingsSlot, (settings, render) => KeyArea(KeyArea.plain, render(settings)))
      ..registerLayout(partSlot, NativePart.new)
      ..register(surfaceSlot, desktopSurface)
      ..register(pictureSlot, nativePicture)
      ..register(stillSlot, NativeStill.new)
      ..register(terrainSlot, NativeTerrain.new);
    final GlobalKey view = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: view,
        child: ArcaneApp(
          slots: slots,
          child: Studio(assets, host, initialPack: pack == null ? null : Pack.unzip(_packFile(pack).readAsBytesSync())),
        ),
      ),
    );
    final _Film film = _Film(tester, host, view, scene);
    if (film.folder.existsSync()) film.folder.deleteSync(recursive: true);
    film.folder.createSync(recursive: true);
    try {
      await film.wait(1.5);
      await play(film);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      host.agent.stop();
      await host.engine.close();
      host.cancelLiveRegion();
      await tester.pump(const Duration(seconds: 1));
    }
  },
  timeout: const Timeout(Duration(minutes: 20)),
  variant: TargetPlatformVariant.only(TargetPlatform.macOS),
);

/// The fonts of the app under the names that its styles use.
Future<void> _fonts() async {
  for (final Object? entry in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<Object?>) {
    final Map<String, Object?> family = entry! as Map<String, Object?>;
    final String name = family['family']! as String;
    for (final String alias in <String>{name, name.split('/').last}) {
      final FontLoader loader = FontLoader(alias);
      for (final Object? font in family['fonts']! as List<Object?>) {
        loader.addFont(rootBundle.load(Uri.decodeFull((font! as Map<String, Object?>)['asset']! as String)));
      }
      await loader.load();
    }
  }
}

/// Creates a project from a template and saves it for the other scenes.
_Play _create(String template, String name) => (_Film f) async {
  await f.tap(template);
  await f.wait(2);
  await f.tap('Use template');
  await f.wait(1);
  await f.type(f.fields.first, name);
  await f.tap('Review');
  await f.wait(.5);
  await f.tap('Create project');
  await f.wait(3);
  await f.tap(f.named('Export dimension'));
  await f.wait(1);
  await f.tap('Save ZIP');
  await f.wait(2);
};

const String _amber = 'amber-hills', _pine = 'pine-coast';
const String _made = 'Generated by Iris';

final Map<String, (String, _Play)> _scenes = <String, (String, _Play)>{
  'map': (_amber, (_Film f) async {
    await f.drawn();
    await f.tap(f.named('Use bundled Iris'));
    await f.until(() => !f.shows(RegExp('Local sketch|Draft sketch|Loading Iris')), 'the map');
    await f.wait(2);
    await f.shot('iris');
  }),
  'land': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.key('5');
    await f.shot('begin');
    await f.run('load', () => f.shows(_made));
    await f.wait(1.5);
    await f.shot('land');
    await f.turn(const Offset(775, 317));
  }),
  'live': (_amber, (_Film f) async {
    await f.key('5');
    await f.until(() => f.shows(_made), 'the land');
    await f.wait(1.5);
    await f.shot('land');
    await f.tap(f.named('Live region'));
    await f.wait(2.5);
    await f.shot('dock');
    await f.tap('Pack');
    await f.wait(1);
    await f.shot('settings');
    await f.type(f.field('0.68'), '0.35');
    await f.shot('typed');
    await f.run('redraw', () => f.shows(_made) && !f.shows('Validating'));
    await f.wait(1.5);
    await f.shot('done');
  }),
  'pregen': (_amber, (_Film f) async {
    await f.drawn();
    await f.scroll('Pregeneration', alignment: .5);
    await f.shot('list');
    await f.tap(f.named('Pregeneration'));
    await f.wait(1);
    await f.drawn();
    await f.shot('empty');
    await f.type(f.fields.last, '2');
    await f.drawn();
    await f.shot('radius');
    await f.tap('Generate 25 chunks');
    await f.shot('begin');
    await f.run('run', () => f.shows('Generated 25 isolated'));
    await f.wait(1);
    await f.shot('done');
    await f.scroll('Slice at Y', alignment: .8);
    await f.shot('low');
    await f.type(f.fields.last, '70');
    await f.wait(1);
    await f.shot('slice');
  }),
  'checks': (_pine, (_Film f) async {
    await f.drawn();
    await f.scroll('Iris checks', alignment: .5);
    await f.shot('list');
    await f.tap(f.named('Iris checks'));
    await f.wait(1);
    await f.drawn();
    await f.shot('empty');
    await f.type(f.field('0').first, '8');
    await f.shot('x');
    await f.type(f.field('0'), '30');
    await f.drawn();
    await f.shot('z');
    await f.tap('Generate chunk');
    await f.shot('begin');
    await f.run('chunk', () => f.shows(' levels '));
    await f.wait(1);
    await f.shot('chunk');
    await f.scroll('Slice at Y', alignment: .5);
    await f.shot('low');
    await f.type(f.fields.last, '20');
    await f.wait(1);
    await f.shot('slice');
    await f.scroll('Generate chunk', alignment: .4);
    await f.shot('again');
    await f.tap('Generate region 32 × 32');
    await f.shot('regionbegin');
    await f.run('region', () => f.shows(_made));
    await f.wait(1.5);
    await f.shot('region');
    await f.turn(const Offset(780, 380));
  }),
  'agent': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.tap(f.named('Agent access (MCP)'));
    await f.shot('off');
    await f.tap('Read only');
    await f.shot('read');
    await f.tap('Edit draft');
    await f.shot('edit');
    await f.tap('Off');
    await f.shot('offagain');
  }),
  'export': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.tap(f.named('Export dimension'));
    await f.wait(3);
    await f.shot('open');
    await f.tap('Validate with Iris');
    await f.shot('validatebegin');
    await f.run('validate', () => f.shows(RegExp('Iris validation passed|Build stopped')));
    await f.shot('validated');
    await f.tap('Close');
    await f.shot('closed');
    await f.tap('Compile .iris');
    await f.shot('compile');
    await f.tap('Build and review');
    await f.shot('compilebegin');
    await f.run('compile', () => f.shows(RegExp('Save amber-hills.iris|Build stopped')));
    await f.shot('compiled');
    await f.tap('Close');
    await f.tap('Minecraft datapack');
    await f.shot('datapack');
    await f.tap('Build and review');
    await f.until(() => f.shows('exporter messages'), 'the datapack');
    await f.shot('datapacked');
  }),
  // Lends its engine to a browser. The files are the way to the scene in that browser.
  'share': (_amber, (_Film f) async {
    await f.scroll('Iris checks', alignment: .5);
    await f.tap(f.named('Iris checks'));
    await f.wait(1);
    await f.tap('Share preview');
    await f.wait(1);
    final RegExp code = RegExp(r'IRP1\.\S+');
    File('${f.folder.path}/code').writeAsStringSync(code.firstMatch(f.words().firstWhere(code.hasMatch))![0]!);
    await f.until(File('${f.folder.path}/end').existsSync, 'the browser');
  }),
};

void main() {
  LiveTestWidgetsFlutterBinding().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // The binding of a test answers every request itself. The textures come from Mojang.
  HttpOverrides.global = null;
  setUpAll(_fonts);
  final List<String> wanted = (Platform.environment['IRIS_FILM_SCENES'] ?? '').split(' ')..remove('');
  for (final (String template, String name, String pack) in <(String, String, String)>[
    ('Rolling hills', 'Amber Hills', _amber),
    ('Frozen', 'Pine Coast', _pine),
  ]) {
    if (wanted.isEmpty || !_packFile(pack).existsSync()) _film('create-$pack', null, _create(template, name));
  }
  for (final MapEntry<String, (String, _Play)> scene in _scenes.entries) {
    if (wanted.isEmpty ? scene.key != 'share' : wanted.contains(scene.key)) _film(scene.key, scene.value.$1, scene.value.$2);
  }
}
