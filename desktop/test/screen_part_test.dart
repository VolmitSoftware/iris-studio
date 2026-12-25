import 'dart:async';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/screen_part.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/screen_part.dart';
import 'package:iris_studio_desktop/surface.dart';

import 'repository_assets.dart';

class _Host extends StudioHost {
  @override
  Sketches createSketches() => LocalSketches(() async => SmoothIris());
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<void> write(String key, String value) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minecraft textures that never arrive on their own.
class _Untextured implements AssetSource {
  final AssetSource _files;
  _Untextured(this._files);
  @override
  Future<Map<String, Uint8List>> bundle(String name) => _files.bundle(name);
  @override
  Future<StudioMedia> media() => Completer<StudioMedia>().future;
  @override
  Future<void> sketchCode() => _files.sketchCode();
}

class _Shown extends StatelessWidget {
  final Picture picture;
  const _Shown(this.picture);
  @override
  Widget build(BuildContext context) => SizedBox(width: picture.width, height: picture.height);
}

Finder text(String value) => find.text(value, findRichText: true);

Set<Element> below(Element top) {
  final Set<Element> all = <Element>{};
  void visit(Element element) {
    all.add(element);
    element.visitChildren(visit);
  }

  top.visitChildren(visit);
  return all;
}

Set<Element> inside(Finder row) =>
    below(find.ancestor(of: row, matching: find.byType(NativePart)).evaluate().first);

extension on WidgetTester {
  /// A new project with the settings of its dimension open.
  Future<_Host> openSettings() async {
    final _Host host = await openProject((await runAsync(RepositoryAssets.open))!, (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test')
        .build());
    host.onKey!('E', true, false);
    await settle();
    await tap(text('Settings').last);
    await settle();
    return host;
  }

  Future<_Host> openProject(StudioAssets assets, Pack pack) async {
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(1550, 1100);
    addTearDown(view.resetDevicePixelRatio);
    addTearDown(view.resetPhysicalSize);
    final _Host host = _Host();
    await pumpWidget(ArcaneApp(
      slots: nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(terrainSlot, NativeTerrain.new)
        ..register(pictureSlot, _Shown.new)
        ..registerLayout(partSlot, NativePart.new),
      child: Studio(assets, host, initialPack: pack),
    ));
    await settle();
    return host;
  }

  Future<void> settle() async {
    await pump();
    await pump(const Duration(milliseconds: 350));
  }

  Future<void> close() async {
    await pumpWidget(const SizedBox.shrink());
    await settle();
  }

  /// What [action] builds. Focus nodes also answer to the keyboard.
  Future<Set<Element>> built(Future<void> Function() action) async {
    final Set<Element> found = <Element>{};
    debugOnRebuildDirtyWidget = (Element element, bool _) {
      if (element.widget is! Focus && element.widget is! InheritedWidget) found.add(element);
    };
    await action();
    await settle();
    debugOnRebuildDirtyWidget = null;
    return found;
  }
}

void main() {
  testWidgets('an edit builds the parts that show it and no others', (WidgetTester tester) async {
    await tester.openSettings();
    // The name is a part of its row.
    final Finder field = find.descendant(
      of: find.ancestor(of: text('name'), matching: find.byType(NativePart)).at(1),
      matching: find.byType(EditableText),
    );
    await tester.enterText(field, 'Meadow');
    await tester.settle();
    final Set<Element> edit =
        await tester.built(() => tester.testTextInput.receiveAction(TextInputAction.done));
    expect(text('Meadow'), findsWidgets);
    expect(edit.intersection(inside(text('name'))), isNotEmpty);
    expect(edit.intersection(inside(text('regions'))), isEmpty);
    expect(edit.intersection(inside(text('Views'))), isEmpty);

    // A change of the theme reaches every part.
    await tester.tap(find.bySemanticsLabel('Theme'));
    await tester.settle();
    final Set<Element> theme = await tester.built(() => tester.tap(text('Light')));
    expect(theme.intersection(inside(text('regions'))), isNotEmpty);
    expect(theme.intersection(inside(text('Views'))), isNotEmpty);
    await tester.close();
  });

  testWidgets('typing in a panel leaves the screen behind it alone', (WidgetTester tester) async {
    final _Host host = await tester.openSettings();
    final Set<Element> behind = below(tester.binding.rootElement!);
    host.onKey!('K', true, false);
    await tester.settle();
    final Finder search = find.descendant(
      of: find.bySemanticsLabel(RegExp('^Search pack, settings and actions')),
      matching: find.byType(EditableText),
    );
    final Set<Element> typed = await tester.built(() => tester.enterText(search.first, 'regions'));
    expect(find.bySemanticsLabel(RegExp('^Open Regions in ')), findsWidgets);
    expect(typed.intersection(behind), isEmpty);
    await tester.close();
  });

  testWidgets('a compared model takes textures that arrive after it', (WidgetTester tester) async {
    final RepositoryAssets files = (await tester.runAsync(RepositoryAssets.load))!;
    final StudioAssets assets = StudioAssets(_Untextured(files));
    await tester.openProject(
      assets,
      (Creation(Foundation.blank)
            ..key = 'test'
            ..name = 'Test')
          .build()
          .write('objects/block.iob', encodeFixedObject(1, 1, 1, [(x: 0, y: 0, z: 0, block: 'minecraft:oak_planks')])),
    );
    Future<void> press(String name) async {
      final Finder button = find.byWidgetPredicate((Widget w) => w is Semantics && w.properties.label == name);
      await tester.tap(button.evaluate().isEmpty ? text(name).last : button.last);
      await tester.settle();
    }

    await press('Pack');
    await press('Objects');
    await press('Open Block');
    await press('Manage resource');
    await press('Delete');
    await press('Delete object');
    await press('History');
    await press('Review Revision 1');
    final Finder picture = find.byWidgetPredicate((Widget w) => w is _Shown && w.picture.label == 'objects/block.iob');
    final Raster plain = tester.widget<_Shown>(picture).picture.image;
    assets.useMedia(await files.media());
    await tester.settle();
    await tester.settle();
    expect(tester.widget<_Shown>(picture).picture.image, isNot(same(plain)));
    await tester.close();
  });
}
