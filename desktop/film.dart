// Draws the desktop app without a window for the clips of the documentation.
// tool/docs/apps.cjs runs it, and tool/docs/scenes/70-server.cjs plays the pictures.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/code_editor.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart' show PaintHost;
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio_desktop/assets.dart';
import 'package:iris_studio_desktop/main.dart' show Desktop;
import 'package:iris_studio_desktop/mcp_port.dart';
import 'package:iris_studio_desktop/pack_folder.dart';
import 'package:iris_studio_desktop/paint_pool.dart';
import 'package:iris_studio_desktop/studio_slots.dart';
import 'package:iris_studio_desktop/surface.dart';
import 'package:iris_studio_desktop/textures.dart';

const Size _stage = Size(1280, 728);
final Directory _out = Directory('../build/film-desktop');
final Directory _support = Directory('${_out.path}/support');

/// The folder that a project is linked to. The page shows this path, so it has no user name in it.
final Directory _linked = Directory('/Users/Shared/Packs/$_amber');

File _packFile(String pack) => File('${_out.path}/packs/$pack.zip');

/// Shows the path of an installed app instead of the one on this computer.
class _Agent extends DesktopAgentPort {
  _Agent(super.support, super.shared, super.views);
  @override
  String get command => '/Applications/Iris Studio.app/Contents/MacOS/iris-studio-mcp';
}

class _Editor extends CodeEditor {
  const _Editor(super.name, {required super.workspace});
  @override
  Future<void> open(String path) async {}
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
  void watchPairing(void Function(String link)? open) {}
  @override
  DesktopAgentPort get agent => _agent;
  late final DesktopAgentPort _agent = _Agent(support, engine, terrainCaptures);
  @override
  PackFolders get folders => _folders;
  @override
  Future<List<CodeEditor>> editors() async => const <CodeEditor>[
    _Editor('VSCode', workspace: true),
    _Editor('Zed', workspace: false),
  ];
  late final PackFolders _folders = PackFolders(
    Directory('${support.path}/folders'),
    choose: () async => _linked.path,
    read: engine.inputs.reference,
  );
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

  static bool _named(Widget w, String name) => w is Semantics && w.properties.label == name;
  static bool _says(Widget w, String text) => w is RichText && w.text.toPlainText() == text;

  /// Whether something belongs to the tree. The page beside it can have controls of the same names.
  static bool _inTree(Element e) {
    bool found = false;
    e.visitAncestorElements((Element above) {
      final Widget w = above.widget;
      found = '${w.runtimeType}' == '_PinnedList' || _named(w, 'Search');
      return !found;
    });
    return found;
  }

  Finder _part(bool Function(Widget w) fits, {bool tree = false}) =>
      find.byElementPredicate((Element e) => fits(e.widget) && _inTree(e) == tree);

  Finder named(String name) => _part((Widget w) => _named(w, name));

  /// A row of the tree. Only the rows in sight are there.
  Finder row(String name) => _part((Widget w) => _named(w, name), tree: true);
  Finder control(String name) => <Finder>[named(name), _part((Widget w) => _says(w, name)), row(name)]
      .firstWhere((Finder f) => f.evaluate().isNotEmpty, orElse: () => named(name));
  Finder field(String value) => _part((Widget w) => w is EditableText && w.controller.text == value);
  Finder get fields => _part((Widget w) => w is EditableText);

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
    for (int i = 0; i < 12; i++) {
      await until(() => !shows('Drawing '), 'the sketch');
      await wait(.6);
      if (!shows('Preview failed')) return;
      // The sketch gives up while this computer has too much to do.
      await wait(8);
      await tap(named('Refresh'));
    }
    throw StateError('The sketch failed. This computer has too much to do');
  }

  /// Waits for the finished map of Iris.
  Future<void> mapped() async {
    await wait(1);
    await until(() => !shows(RegExp('^(Cancel|Drawing |Planning water)|Refining')), 'the map');
    await wait(1);
  }

  /// Waits until Iris has planned the open structure and its picture stands still.
  Future<void> planned() async {
    await until(() => shows('COMPLETE'), 'the plan', limit: 60);
    await wait(1.5);
  }

  /// Waits for the result of a speed test.
  Future<void> measured() async {
    await until(() => control('Start').evaluate().isNotEmpty, 'the speed test', limit: 600);
    if (!shows('CPU time per chunk') || shows('Speed test failed')) {
      await shot('stuck');
      throw StateError('The speed test failed. See ${folder.path}/stuck.png');
    }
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

  /// Types into the search of the tree.
  Future<void> seek(String text) async {
    await tester.enterText(_part((Widget w) => w is EditableText, tree: true).first, text);
    if (text.isEmpty) FocusManager.instance.primaryFocus?.unfocus();
    await wait(.4);
  }

  /// Opens a page or a thing of the tree through its search.
  Future<void> go(String name) async {
    await seek(name);
    await tap(row(name).evaluate().isEmpty ? row('Open $name') : row(name));
    await seek('');
  }

  ScrollPosition get tree =>
      ((_part((Widget w) => w is Scrollable, tree: true).evaluate().last as StatefulElement).state as ScrollableState).position;

  /// Scrolls the tree from its top until a row is in sight.
  Future<void> sight(String name) async {
    tree.jumpTo(0);
    await wait(.2);
    bool shown() => row(name).evaluate().isNotEmpty && tester.getCenter(row(name).last).dy < _stage.height - 90;
    while (!shown() && tree.pixels < tree.maxScrollExtent) {
      tree.jumpTo(math.min(tree.maxScrollExtent, tree.pixels + 60));
      await wait(.1);
    }
  }

  /// Scrolls the tree down to a row and keeps the pictures on the way.
  Future<void> reach(String film, String name) async {
    final double from = tree.pixels;
    await sight(name);
    final double to = tree.pixels;
    tree.jumpTo(from);
    await wait(.1);
    await _steps(film, 10, (double part) async => tree.jumpTo(from + (to - from) * Curves.easeInOut.transform(part)));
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

    for (final Element e in _part((Widget w) => w is RichText).evaluate()) {
      add('text', (e.widget as RichText).text.toPlainText(), e);
    }
    for (final Element e in find.byType(EditableText).evaluate()) {
      add('field', (e.widget as EditableText).controller.text, e);
    }
    for (final Element e in find.byType(Semantics).evaluate()) {
      add(_inTree(e) ? 'row' : 'control', (e.widget as Semantics).properties.label, e);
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

  /// Makes a structure from a template with the plus of its list and keeps a picture of every step.
  Future<void> make(String kind, String template, String name) async {
    await drawn();
    await shot('map');
    await tap(row('New $kind'));
    await shot('new');
    await tester.enterText(fields.last, name);
    await wait(.4);
    await shot('name');
    await tap('Choose start');
    await shot('start');
    await tap(template);
    await shot('chosen');
    await tap('Create');
    await planned();
    await tap('Toggle sidebar');
    await wait(1.5);
    await shot('made');
  }

  /// Puts another procedural object into the first entry of a list of the open structure.
  Future<void> pickPlace(String name, String list, String object) async {
    await slide('$name-to', 'Open $list');
    await tap('Open $list');
    await shot('$name-list');
    // The place of a single entry is open already.
    if (control('Open $list 1').evaluate().isNotEmpty) await tap('Open $list 1');
    if (control('Open $list 1 place').evaluate().isNotEmpty) await tap('Open $list 1 place');
    await shot('$name-place');
    await tap('Choose $list 1 place 1');
    await shot('$name-choose');
    await tester.enterText(fields.last, object);
    await wait(.5);
    await shot('$name-found');
    await tap(object);
    await planned();
    await shot('$name-set');
    await tap('Close $list');
    await shot('$name-closed');
  }

  /// Clicks a control of the open structure and waits for the new plan.
  Future<void> press(String name, String target) async {
    await slide('$name-to', target);
    await tap(target);
    await planned();
    await shot(name);
  }

  Future<void> reset(String name, String setting) => press(name, 'Reset $setting');

  /// Types a number of the open structure.
  Future<void> enter(String name, String setting, String value) async {
    await slide('$name-to', setting);
    final double line = tester.getCenter(control(setting).last).dy;
    await type(find.byElementPredicate((Element e) => e.widget is EditableText && (tester.getCenter(find.byElementPredicate((Element o) => o == e)).dy - line).abs() < 12), value);
    await planned();
    await shot(name);
  }

  /// Goes on to other plans from the same rules.
  Future<void> seeds(int count) async {
    for (int i = 1; i <= count; i++) {
      await tap(named('Next seed'));
      await planned();
      await shot('seed-$i');
    }
  }

  /// Scrolls to a control and keeps the pictures on the way.
  Future<void> slide(String name, String target) async {
    final Element goal = control(target).evaluate().last;
    final ScrollPosition position = Scrollable.of(goal).position;
    final double from = position.pixels;
    final double to = RenderAbstractViewport.of(goal.renderObject)
        .getOffsetToReveal(goal.renderObject!, .35)
        .offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    await _steps(name, 10, (double part) async => position.jumpTo(from + (to - from) * Curves.easeInOut.transform(part)));
  }

  /// Goes closer to a town with the wheel and keeps the pictures on the way.
  Future<void> near(double by) async {
    const int steps = 12;
    final TestPointer wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(const Offset(465, 378));
    await _steps('near', steps, (double part) async {
      if (part > 0) await tester.sendEventToBinding(wheel.scroll(Offset(0, -by / steps)));
    });
    await wait(1);
    await shot('close');
  }

  /// Keeps a picture of each step of a short film.
  Future<void> _steps(String name, int count, Future<void> Function(double part) move) async {
    final List<Object?> frames = <Object?>[];
    for (int i = 0; i <= count; i++) {
      await move(i / count);
      await wait(.05);
      final String file = '$name-${'$i'.padLeft(2, '0')}.png';
      final ui.Image image = await _image();
      await _write(image, file);
      image.dispose();
      frames.add(<Object?>[i * .05, file]);
    }
    _note('$name.film', <String, Object?>{'frames': frames, 'places': places(), 'seconds': count * .05});
  }

  /// Turns the land around one place with the right mouse button and keeps a picture of each step.
  Future<void> turn(Offset place, {double down = 60}) async {
    const int steps = 30;
    final TestGesture hand = await tester.startGesture(
      place,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await wait(.1);
    for (int i = 1; i <= steps; i++) {
      await hand.moveBy(Offset(240 / steps, down / steps));
      await wait(.12);
      await shot('turn-${'$i'.padLeft(2, '0')}');
    }
    await hand.up();
    await hand.removePointer();
  }
}

typedef _Play = Future<void> Function(_Film f);

void _film(String scene, String? pack, _Play play) => testWidgets(
  scene,
  (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(_stage);
    final Directory drafts = Directory('${_support.path}/drafts');
    if (drafts.existsSync()) drafts.deleteSync(recursive: true);
    if (_support.existsSync()) {
      for (final File file in _support.listSync().whereType<File>()) {
        if (file.uri.pathSegments.last.startsWith('speed-')) file.deleteSync();
      }
    }
    final _Host host = _Host(_support);
    final DesktopAssets source = host.assets = DesktopAssets(
      TextureSource(_support, DesktopAssets.vanilla),
    );
    final StudioAssets assets = StudioAssets(source);
    await Future.wait(<Future<void>>[assets.media(), assets.shapes(), assets.editor()]);
    PaintHost.current = PaintPool();
    final GlobalKey view = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: view,
        child: ArcaneApp(
          slots: studioSlots(),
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
  await f.go('Export');
  await f.wait(1);
  await f.tap('Save ZIP');
  await f.wait(2);
};

const String _amber = 'amber-hills', _pine = 'pine-coast', _wild = 'wild-parts';
final RegExp _made = RegExp(r'(?<!/ )1,024 chunks');

final Map<String, (String, _Play)> _scenes = <String, (String, _Play)>{
  'map': (_amber, (_Film f) async {
    await f.drawn();
    await f.tap(f.named('Zoom out'));
    await f.tap(f.named('Exact map'));
    await f.mapped();
    // Iris plans the water for the layer Rivers. Biomes shows it from then on.
    await f.tap('Rivers');
    await f.mapped();
    await f.tap(f.named('Biomes'));
    await f.mapped();
    await f.shot('iris');
  }),
  'land': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.tap(f.row('3D world'));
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
    await f.tap(f.row('Dimension'));
    await f.wait(1);
    await f.shot('dimension');
    await f.tap('Settings');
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
    await f.shot('map');
    await f.reach('tree', 'Iris checks');
    await f.tap(f.row('Iris checks'));
    await f.shot('empty');
    await f.type(f.fields.last, '2');
    await f.drawn();
    await f.shot('radius');
    await f.tap('Generate 25 chunks');
    await f.shot('begin');
    await f.run('run', () => f.shows('Generated 25 chunks'));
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
    await f.shot('map');
    await f.reach('tree', 'Iris checks');
    await f.tap(f.row('Iris checks'));
    await f.shot('empty');
    await f.type(f.field('0').at(0), '28');
    await f.shot('x');
    await f.type(f.field('0').at(0), '31');
    await f.shot('z');
    await f.tap('Generate chunk');
    await f.shot('begin');
    await f.run('chunk', () => f.shows(' levels '));
    await f.wait(1);
    await f.shot('chunk');
    await f.scroll(f.words().firstWhere((String text) => text.startsWith('Chunk 28')), alignment: .98);
    await f.shot('all');
    await f.scroll('Slice at Y', alignment: .6);
    await f.shot('low');
    await f.type(f.fields.last, '20');
    await f.wait(1);
    await f.shot('slice');
  }),
  'plan': (_amber, (_Film f) async {
    for (final (String kind, String template, String name) in const <(String, String, String)>[
      ('dungeon', 'Crypt', 'Old crypt'),
      ('town', 'Hamlet', 'Old hamlet'),
      ('structure', 'Sunken vaults', 'Old vaults'),
    ]) {
      await f.key('M');
      await f.sight('New $kind');
      await f.tap(f.row('New $kind'));
      // Enter would create it before the template is chosen.
      await f.tester.enterText(f.fields.last, name);
      await f.wait(.4);
      await f.tap('Choose start');
      await f.tap(template);
      await f.tap('Create');
      await f.planned();
    }
    await f.key('M');
    f.tree.jumpTo(0);
    await f.drawn();
    await f.shot('map');
    await f.seek('old');
    await f.shot('search');
    await f.tap(f.row('Open Old hamlet'));
    await f.planned();
    await f.shot('model');
    await f.tap('Footprint');
    await f.shot('footprint');
    await f.tap('Start');
    await f.shot('start');
    for (int i = 1; i <= 4; i++) {
      await f.tap(f.named('Next'));
      await f.shot('next-$i');
    }
    await f.tap('Final layout');
    await f.shot('final');
    for (int i = 1; i <= 2; i++) {
      await f.tap(f.named('Next seed'));
      await f.planned();
      await f.shot('seed-$i');
    }
    await f.tap('Textured model');
    await f.wait(1.5);
    await f.shot('blocks');
    await f.turn(const Offset(480, 400));
    await f.tap(f.row('Open Old crypt'));
    await f.planned();
    await f.shot('crypt');
    await f.tap('Outside');
    await f.wait(1.5);
    await f.shot('outside');
    await f.reach('down', 'Open Old vaults');
    await f.tap(f.row('Open Old vaults'));
    await f.planned();
    // Only a plan with several heights has a side view.
    for (int i = 0; i < 9 && f.control('Side').evaluate().isEmpty; i++) {
      await f.tap(f.named('Next seed'));
      await f.planned();
    }
    await f.shot('vaults');
    await f.tap('Side');
    await f.shot('side');
  }),
  // Towns out of the objects of tool/docs/wild.cjs. The scene wild/project saves the pack.
  'toadstool-town': (_wild, (_Film f) async {
    await f.make('town', 'Hamlet', 'Toadstool town');
    await f.pickPlace('house', 'Buildings', 'Toadstool house');
    await f.reset('own', 'Themes');
    await f.pickPlace('tree', 'Center', 'Corkscrew tree');
    await f.pickPlace('lamp', 'Furniture', 'Mushroom lamp');
    await f.seeds(1);
    await f.near(150);
    await f.turn(const Offset(560, 330), down: 0);
  }),
  'pagoda-city': (_wild, (_Film f) async {
    await f.make('town', 'Hamlet', 'Pagoda city');
    await f.enter('radius', 'Radius in chunks', '10');
    await f.reset('own', 'Themes');
    await f.pickPlace('house', 'Buildings', 'Pagoda');
    await f.pickPlace('temple', 'Center', 'Great pagoda');
    await f.pickPlace('tree', 'Furniture', 'Cherry');
    await f.slide('count-to', 'Value of Count');
    await f.tap('Value of Count');
    await f.shot('count');
    await f.type(f.field('8').last, '18');
    await f.type(f.field('12').last, '22');
    await f.shot('counted');
    await f.tap('Apply Count');
    await f.planned();
    await f.shot('large');
    await f.press('wall', 'Add Wall');
    await f.press('moat', 'Add Wall moat');
    await f.seeds(1);
    await f.near(150);
    await f.turn(const Offset(560, 330), down: 0);
  }),
  'witch-fort': (_wild, (_Film f) async {
    await f.make('castle', 'Border fort', 'Witch fort');
    await f.enter('radius', 'Radius in chunks', '8');
    await f.reset('own', 'Themes');
    await f.pickPlace('tower', 'Main', 'Witch tower');
    await f.pickPlace('hut', 'Buildings', 'Bird hut');
    await f.pickPlace('kraken', 'Center', 'Kraken');
    await f.press('wall', 'Open Wall');
    await f.press('moat', 'Add Wall moat');
    await f.press('fluid', 'Add Wall moat fluid');
    await f.press('palette', 'Open Wall moat fluid palette');
    await f.press('entry', 'Open Wall moat fluid palette 1');
    await f.slide('block-to', 'Choose Wall moat fluid palette 1 block');
    await f.tap('Choose Wall moat fluid palette 1 block');
    await f.wait(1);
    await f.shot('block');
    await f.type(f.fields.last, 'lava');
    await f.shot('lava');
    await f.tap(f.named('lava'));
    await f.shot('picked');
    await f.tap('Use block');
    await f.planned();
    await f.shot('burning');
    await f.press('towers', 'Open Wall towers');
    await f.press('roofs', 'Open Wall towers roofs');
    await f.press('roof', 'Open Wall towers roofs 1');
    await f.press('shape', 'Choose Wall towers roofs 1 shape');
    await f.tap('WITCH_HAT');
    await f.planned();
    await f.shot('hats');
    await f.enter('pitch', 'Wall towers roofs 1 pitch', '3');
    await f.enter('bend', 'Wall towers roofs 1 bend', '4');
    await f.seeds(1);
    await f.near(190);
    await f.turn(const Offset(560, 330), down: 0);
  }),
  // Tests the pack twice, the second time with more trees in a biome that the test meets often.
  'speed': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.reach('tree', 'Speed test');
    await f.tap(f.row('Speed test'));
    await f.until(() => f.shows('No results yet.'), 'the page');
    await f.wait(.4);
    await f.shot('open');
    await f.tap('Start');
    await f.shot('begin');
    final Stopwatch warm = Stopwatch();
    await f.run('begin', () {
      if (f.shows('Warm-up')) warm.start();
      return warm.elapsed.inSeconds >= 5;
    });
    await f.until(() => f.shows('Round 2 of 3'), 'the second round');
    await f.shot('round');
    await f.measured();
    // Results are named by their minute, so the second one waits for the next.
    final int minute = DateTime.now().minute;
    await f.shot('result');
    await f.tap(f.named('Biomes'));
    await f.wait(2);
    await f.shot('biomes');
    await f.tap(f.named('Tundra Autumn'));
    await f.wait(1);
    await f.shot('biome');
    await f.tap('Settings of procedural object 1');
    await f.type(f.field('1').first, '32');
    await f.shot('more');
    await f.go('Speed test');
    await f.until(() => DateTime.now().minute != minute, 'the next minute');
    await f.tap('Start');
    await f.measured();
    await f.shot('compared');
  }),
  'agent': (_amber, (_Film f) async {
    await f.drawn();
    await f.shot('map');
    await f.reach('tree', 'Agent access (MCP)');
    await f.tap(f.row('Agent access (MCP)'));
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
    await f.reach('tree', 'Export');
    await f.tap(f.row('Export'));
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
    await f.until(() => f.shows('Objects and loot are checked during the build.'), 'the differences');
    await f.shot('datapack');
    await f.tap('Build and review');
    await f.until(() => f.shows('Different from Iris') && f.shows('Save amber-hills'), 'the datapack');
    await f.shot('datapacked');
  }),
  'folder': (_amber, (_Film f) async {
    if (_linked.existsSync()) throw StateError('${_linked.path} exists');
    try {
      _linked.createSync(recursive: true);
      await f.drawn();
      await f.shot('map');
      await f.reach('tree', 'Linked folder');
      await f.tap(f.row('Linked folder'));
      await f.shot('none');
      await f.tap('Choose folder');
      await f.until(() => f.shows('Saved'), 'the folder');
      await f.wait(1);
      await f.shot('linked');
      await f.tap('VSCode and Zed files');
      await f.until(() => f.shows('Wrote '), 'the files of the editors');
      await f.shot('files');
      await f.tap('Unlink');
      await f.until(() => !f.shows('Unlink'), 'the end of the link');
      // Two files that somebody changed while the folder was not linked.
      for (final (String file, String old, String now) in const <(String, String, String)>[
        ('biomes/temperate/meadows.json', '"Meadows"', '"Wide meadows"'),
        ('dimensions/$_amber.json', '"Amber Hills"', '"Amber Hills north"'),
      ]) {
        final File target = File('${_linked.path}/$file');
        final String text = target.readAsStringSync();
        if (!text.contains(old)) throw StateError('$file has no $old');
        target.writeAsStringSync(text.replaceFirst(old, now));
      }
      await f.tap('Choose folder');
      await f.until(() => f.shows('Changed in Studio and in the folder'), 'the conflicts');
      await f.wait(1);
      await f.shot('conflicts');
      await f.tap('Unlink');
      await f.until(() => !f.shows('Unlink'), 'the end of the link');
    } finally {
      _linked.deleteSync(recursive: true);
      if (_linked.parent.listSync().isEmpty) _linked.parent.deleteSync();
    }
  }),
  // Lends its engine to a browser. The files are the way to the scene in that browser.
  'share': (_amber, (_Film f) async {
    await f.go('Connection');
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
