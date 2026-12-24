import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter/widgets.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/choice_box.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

class DeskHost extends StudioHost {
  final List<(String, Pack)> asked = <(String, Pack)>[];
  final Map<String, String> saved = <String, String>{};
  @override
  bool hasEngine = true;
  @override
  Future<List<Model>> models(Pack pack, String key, {Report? report}) async {
    asked.add((key, pack));
    return <Model>[Model()..voxels.add((x: 0, y: 0, z: 0, block: 'minecraft:gold_block'))];
  }

  /// How decayed the last plan was to be.
  double? decay;

  /// What Iris would answer for a structure.
  Json assembly = const <String, dynamic>{
    'replay': <String, dynamic>{'steps': <dynamic>[], 'outcome': 'NO ROOM', 'omitted': 0},
    'transforms': <dynamic>[],
    'diagnostics': <dynamic>[],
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
  final DeskHost host = DeskHost();
  Desk(this.tester, {bool engine = true}) {
    host.hasEngine = engine;
  }

  /// Opens [file] in the tool that the key [tool] starts.
  Future<void> open(
    String file,
    Object document, {
    required String tool,
    Map<String, Object> others = const <String, Object>{},
    Size size = const Size(1500, 1000),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.runAsync(() => _letters);
    final StudioAssets assets = (await tester.runAsync(RepositoryAssets.open))!;
    Pack pack = (Creation(Foundation.blank)
          ..key = 'test'
          ..name = 'Test')
        .build()
        .write(file, document);
    for (final MapEntry<String, Object> other in others.entries) {
      pack = pack.write(other.key, other.value);
    }
    await tester.pumpWidget(ArcaneApp(
      slots: nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..registerLayout(choiceSlot, nativeChoices)
        ..register(terrainSlot, NativeTerrain.new),
      child: Studio(assets, host, initialPack: pack),
    ));
    host.onKey!(tool, false, false);
    await settle();
  }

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
