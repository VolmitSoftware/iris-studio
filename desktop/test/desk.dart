import 'dart:typed_data' show Uint8List;

import 'package:arcane_ui/arcane_ui.dart' as arcane show SlotRegistry, Widget;
import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/mod_build.dart';
import 'package:iris_studio/mod_content.dart' show ModPart;
import 'package:iris_studio/mod_jar.dart' show ModJar;
import 'package:iris_studio/mod_read.dart';
import 'package:iris_studio/mod_work.dart' show ModJob;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart' show PaneContent, paneSlot;
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/view_list.dart' show agentPage;
import 'package:iris_studio_desktop/studio_slots.dart';

import 'repository_assets.dart';

/// Hands a test what an agent would get: the pack, and a way to every file.
class TestAgent implements AgentPort {
  AgentDraft? draft;
  @override
  String get command => 'test';
  @override
  String get status => '';
  @override
  bool get editing => draft?.edit != null;
  @override
  bool get active => draft != null;
  @override
  void start(AgentDraft next) => draft = next;
  @override
  void stop() => draft = null;
}

class DeskHost extends StudioHost {
  @override
  Future<VanillaLand> vanillaLand() async => VanillaLand.none;
  @override
  Future<ModJar> readMod(Uint8List file, {ServerLand? server}) => openMod(file, VanillaLand.none, server: server);
  @override
  Future<ModBuild> buildMod(ModPart part, String key, ModJar jar, Pack pack) async => ModJob(part, key, jar, pack, VanillaLand.none).build();
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  @override
  final TestAgent agent = TestAgent();
  final List<(String, Pack)> asked = <(String, Pack)>[];
  final Map<String, String> saved = <String, String>{};
  @override
  bool hasEngine = true;
  @override
  Future<List<Model>> models(Pack pack, String key, {int? seed, double? decay, Report? report}) async {
    asked.add((key, pack));
    this.decay = decay;
    return <Model>[Model()..voxels.add((x: 0, y: 0, z: 0, block: 'minecraft:gold_block'))];
  }

  /// How decayed the last model or plan was to be.
  double? decay;

  /// What Iris would answer for a structure.
  Json assembly = const <String, dynamic>{
    'replay': <String, dynamic>{'steps': <dynamic>[], 'outcome': 'NO ROOM', 'refusals': <dynamic>[]},
    'transforms': <dynamic>[],
    'models': <dynamic>[],
    'floors': <dynamic>[],
    'ground': <String, dynamic>{'palette': <dynamic>[], 'voxels': <dynamic>[]},
    'land': <String, dynamic>{'palette': <dynamic>[], 'voxels': <dynamic>[]},
  };
  @override
  Future<Json> assemble(Pack pack, int seed, String path, int layoutSeed, {double? decay, Report? report}) async {
    asked.add((path, pack));
    this.decay = decay;
    return assembly;
  }

  @override
  Future<String?> read(String key) async => saved[key];
  @override
  Future<void> write(String key, String value) async => saved[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The letters of flutter_test are as wide as they are high.
final Future<void> _letters = () {
  final FontLoader font = FontLoader('Inter');
  for (final int weight in <int>[400, 500, 600, 700]) {
    font.addFont(rootBundle.load('packages/arcane_ui_flutter/lib/fonts/Inter-$weight.ttf'));
  }
  return font.load();
}();

/// Studio with one file on screen.
class Desk {
  final WidgetTester tester;
  final DeskHost host;
  Desk(this.tester, {bool engine = true, DeskHost? host}) : host = host ?? DeskHost() {
    this.host.hasEngine = engine;
  }

  Pack get pack => host.agent.draft!.current();

  /// What draws the parts of the desktop.
  arcane.SlotRegistry<Widget> get slots => studioSlots();

  /// Studio with [document] as [file], shown by [design].
  Future<void> open(
    String file,
    Object document, {
    String part = '',
    Map<String, Object> others = const <String, Object>{},
    Size size = const Size(1500, 1000),
  }) async {
    Pack pack = (Creation(Foundation.blank)
          ..key = 'test'
          ..name = 'Test')
        .build()
        .write(file, document);
    for (final MapEntry<String, Object> other in others.entries) {
      pack = pack.write(other.key, other.value);
    }
    await start(pack, size: size);
    await design(file, part);
  }

  /// Opens [pack], or what the host has kept, with access to its draft.
  Future<void> start(Pack? pack, {Size size = const Size(1500, 1000)}) async {
    // The tree is closed on a phone.
    await launch(pack, const Size(1500, 1000));
    await access();
    tester.view.physicalSize = size;
    await settle();
  }

  /// Gives the test the open draft and goes back to the page that was on screen.
  Future<void> access() async {
    await place(agentPage);
    await press('Edit draft');
    host.onKey!('MOUSEBACK', false, false);
    await settle();
  }

  /// Presses [name] in the tree. Only the rows in sight are there, so the window gets room for all of them.
  Future<void> place(String name) async {
    final Size size = tester.view.physicalSize;
    tester.view.physicalSize = Size(size.width, 2000);
    await settle();
    await press(name);
    tester.view.physicalSize = size;
    await settle();
  }

  Future<void> launch(Pack? pack, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() => _letters);
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    await tester.pumpWidget(ArcaneApp(
      slots: slots,
      child: Studio(assets, host, initialPack: pack),
    ));
    await settle();
  }

  /// Shows a place of the tree by its name, or a page such as "Map: Regions".
  Future<void> show(String place) async {
    host.agent.draft!.reveal('', place);
    await settle();
  }

  /// Opens [file] on its Design tab, at the editor called [part] if it has several.
  /// The water of the dimension is a place of its own.
  Future<void> design(String file, [String part = '']) async {
    if (part == 'Water' && file == pack.dimension) return show(part);
    host.agent.draft!.reveal(file, 'Design');
    await settle();
    if (part.isNotEmpty) await pressHere(part);
  }

  bool has(String name) => named(name).evaluate().isNotEmpty || text(name).evaluate().isNotEmpty;

  /// Whether [name] is on the page, and not only in the tree beside it.
  bool here(String name) {
    double left(Element element) => (element.renderObject! as RenderBox).localToGlobal(Offset.zero).dx;
    final Iterable<Element> tree = named('Search').evaluate();
    final double edge = tree.isEmpty ? 0 : left(tree.last) + (tree.last.renderObject! as RenderBox).size.width;
    return <Element>[...named(name).evaluate(), ...text(name).evaluate()].any((Element each) => left(each) >= edge);
  }

  /// Presses [name] on the page. The tree, which comes last, has entries of the same name.
  Future<void> pressHere(String name) => tap((named(name).evaluate().isEmpty ? text(name) : named(name)).first);

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder text(String value) => find.text(value, findRichText: true);

  /// A control by the name that is read out.
  Finder named(String name) => find.byWidgetPredicate(
    (Widget widget) => widget is Semantics && widget.properties.label == name,
    description: 'control "$name"',
  );

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder.last);
    await settle();
    await tester.tap(finder.last, warnIfMissed: false);
    await settle();
  }

  /// Types into the field called [name].
  Future<void> fill(String name, String value) async {
    await tester.enterText(find.descendant(of: named(name), matching: find.byType(EditableText)).first, value);
    await settle();
  }

  Future<void> press(String name) => tap(named(name).evaluate().isEmpty ? text(name) : named(name));

  Future<void> turn(String name, bool value) =>
      tap(find.descendant(of: named(name), matching: text(value ? 'True' : 'False')));

  /// Types into the field on the line of [caption]. An empty field can repeat it.
  Future<void> type(String caption, String value) async {
    Rect place(Element element) {
      final RenderBox box = element.renderObject! as RenderBox;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    final List<Rect> titles = text(caption).evaluate().map(place).toList();
    final Finder field = find.byElementPredicate(
      (Element element) =>
          element.widget is EditableText &&
          titles.any((Rect title) =>
              (title.center.dy - place(element).center.dy).abs() < 5 && title.right < place(element).left),
    );
    await tester.enterText(field.last, value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
  }
}

const Key shownWindow = ValueKey<String>('window');

/// Draws the window of a view over the main one.
mixin ShownWindow on Desk {
  @override
  arcane.SlotRegistry<Widget> get slots => studioSlots()
    ..registerLayout(paneSlot, (PaneContent pane, Widget Function(arcane.Widget) render) => OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: 0,
      minHeight: 0,
      maxWidth: 700,
      maxHeight: 600,
      child: SizedBox(key: shownWindow, width: 700, height: 600, child: render(pane.child)),
    ));
}
