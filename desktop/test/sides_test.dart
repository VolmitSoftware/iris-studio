import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/view_list.dart';

import '../../app/test/smooth_iris.dart';
import 'desktop_widgets.dart';
import 'editing.dart';

/// Counts what is drawn, and lets a test keep a map waiting.
class _Counted extends LocalSketches {
  int maps = 0, regions = 0, caves = 0, cancelled = 0;
  Completer<void>? gate;
  _Counted() : super(() async => SmoothIris());

  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request, {CaveWater? pools, void Function(WorldMap part)? onPart}) {
    maps++;
    final SketchJob<WorldMap> job = super.map(pack, seed, request, pools: pools, onPart: onPart);
    return SketchJob<WorldMap>(gate?.future.then((_) => job.result) ?? job.result, () {
      cancelled++;
      job.cancel();
    });
  }

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) {
    regions++;
    return super.region(input, onLand: onLand);
  }

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) {
    caves++;
    return super.cave(pack, seed, at, doc);
  }

  int get all => maps + regions + caves;
}

class _SideHost extends EditingHost {
  late final _Counted sketches;
  @override
  Sketches createSketches() => sketches = _Counted();
}

/// A draft that was open when Studio closed.
class _KeptHost extends _SideHost {
  final Pack pack;
  final Json state;
  _KeptHost(this.pack, this.state);
  @override
  DraftStore createDrafts() => _KeptDraft(pack);
  @override
  String? takeCheckpoint() => jsonEncode(state);
}

class _KeptDraft extends MemoryDrafts {
  final Pack pack;
  _KeptDraft(this.pack);
  @override
  Future<Map<String, String>> list() async => const <String, String>{'kept': 'Kept'};
  @override
  Future<StoredDraft?> load(String id) async => StoredDraft(pack, '', null);
}

class _SideDesk extends EditingDesk {
  final _SideHost sides;
  _SideDesk(WidgetTester tester, {bool engine = false}) : this._(tester, _SideHost(), engine);
  _SideDesk._(super.tester, this.sides, bool engine) : super(engine: engine, host: sides);

  Json get selection => host.agent.draft!.selection();
  (String, String) get at => ('${selection['view']}', '${selection['path']}');

  Future<void> key(String name, {bool command = false}) async {
    host.onKey!(name, command, false);
    await settle();
  }

  Future<void> begin() => openAll(editingPack(), size: const Size(1500, 1000));

  Future<void> wait(bool Function() done) async {
    for (int i = 0; i < 3000 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue);
  }

  /// The tools of the map are there once it has a picture.
  bool get mapped => has('Zoom in');
}

void main() {
  testWidgets('everything in a view opens on its Design tab, and comes back', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    await desk.begin();
    int opened = 0;
    for (final String file in desk.pack.files.keys.where((String it) => !it.startsWith('.')).toList()) {
      final StudioView? view = viewOf(file);
      await desk.design(file);
      expect(desk.has('Show in Views'), view != null, reason: file);
      if (view == null) continue;
      await desk.press('Show in Views');
      expect(desk.at.$1, startsWith(view.name), reason: file);
      expect(desk.at.$2, file);
      expect(desk.named('Edit in Pack'), findsOneWidget, reason: file);
      await desk.press('Edit in Pack');
      expect(desk.at, ('Design', file), reason: file);
      await desk.key('V');
      await desk.key('E');
      expect(desk.at, ('Design', file), reason: file);
      opened++;
    }
    expect(opened, greaterThan(15));
    await desk.close();
  });

  testWidgets('the list of Pack leads to the open file', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    final Map<String, Object> files = <String, Object>{
      ...editingPack(),
      for (int i = 10; i < 60; i++) 'biomes/plain-$i.json': <String, dynamic>{'name': 'Plain $i'},
    };
    await desk.openAll(files, size: const Size(1500, 1000));
    Decoration? box(String name) => tester
        .widgetList<Container>(find.descendant(of: desk.named(name).last, matching: find.byType(Container)))
        .map((Container it) => it.decoration)
        .nonNulls
        .first;
    void leads(String heading, String entry, String other) {
      expect(desk.has('Search ${heading.toLowerCase()}'), isTrue, reason: '$heading for $entry');
      expect(desk.named('Open $entry').hitTestable(), findsOneWidget, reason: entry);
      expect(box('Open $entry'), isNot(box('Open $other')), reason: '$entry is marked');
    }

    await desk.design('caves/hall.json');
    leads('Caves', 'Hall', 'Web');
    await desk.press('Show in Views');
    await desk.press('Edit in Pack');
    leads('Caves', 'Hall', 'Web');
    await desk.design('biomes/plain-55.json');
    leads('Biomes', 'Plain 55', 'Plain 54');
    await desk.pressHere('Switch to Cave Hall');
    leads('Caves', 'Hall', 'Web');
    await desk.pressHere('Switch to Biome Plain 55');
    leads('Biomes', 'Plain 55', 'Plain 54');

    // A list that has the file stays as it is.
    await tester.enterText(desk.named('Search biomes'), 'plain 1');
    await desk.settle();
    await desk.press('Open Plain 17');
    expect(desk.at.$2, 'biomes/plain-17.json');
    expect(desk.named('Open Plain 55'), findsNothing);
    expect(desk.named('Open Plain 12'), findsOneWidget);

    // One thing has no list of its own.
    await desk.design('dimensions/test.json', 'Water');
    expect(desk.has('Search pack'), isTrue);
    expect(box('Water'), isNot(box('Regions')));
    expect(box('Dimension'), box('Regions'));
    await desk.close();
  });

  testWidgets('a click on the map says what Edit in Pack opens', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    await desk.begin();
    await desk.show(mapView);
    await desk.wait(() => desk.mapped);
    await desk.key('E');
    expect(desk.at, ('Design', 'dimensions/test.json'));
    await desk.key('V');
    await desk.wait(() => desk.mapped);
    await tester.tapAt(const Offset(700, 500));
    await desk.wait(() => desk.selection['path'] != 'dimensions/test.json');
    final String picked = desk.at.$2;
    expect(picked, startsWith('biomes/'));
    await desk.press('Edit in Pack');
    expect(desk.at, ('Design', picked));

    await desk.key('M');
    await desk.key('2');
    await desk.wait(() => desk.mapped);
    await tester.tapAt(const Offset(700, 500));
    await desk.settle();
    await desk.key('E');
    expect(desk.at, ('Design', 'regions/hills.json'));
    await desk.close();
  });

  testWidgets('each side comes back as it was left', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    await desk.begin();
    await desk.design('structures/vault.json');
    await desk.show('Objects');
    final (String, String) shown = desk.at;
    await desk.press('Pack');
    expect(desk.at, ('Design', 'structures/vault.json'));
    await desk.press('Views');
    expect(desk.at, shown);
    await desk.key('J');
    await desk.key('O');
    expect(desk.at, shown);
    await desk.press('Iris');
    expect(desk.selection['view'], irisPages.first.name);
    await desk.press('Views');
    expect(desk.at, shown);
    await desk.press('Pack');
    expect(desk.at, ('Design', 'structures/vault.json'));
    await desk.key('ARROWLEFT', command: true);
    await desk.close();
  });

  testWidgets('back and forward go through views and Pack alike', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    await desk.begin();
    await desk.design('loot/none.json').onError((Object _, StackTrace _) {});
    await desk.design('structures/vault.json');
    await desk.show('$mapView: Regions');
    await desk.show('Materials');
    final (String, String) materials = desk.at;
    await desk.show('Pregeneration');
    await desk.key('MOUSEBACK');
    expect(desk.at, materials);
    await desk.key('MOUSEBACK');
    expect(desk.selection['view'], '$mapView: Regions');
    await desk.key('MOUSEBACK');
    expect(desk.at, ('Design', 'structures/vault.json'));
    for (int i = 0; i < 3; i++) {
      await desk.key('MOUSEFORWARD');
    }
    expect(desk.selection['view'], 'Pregeneration');
    await desk.close();
  });

  testWidgets('a hidden view does no work, and returns with its picture', (WidgetTester tester) async {
    final _SideDesk desk = _SideDesk(tester);
    await desk.begin();
    final _Counted sketches = desk.sides.sketches;
    await desk.show('$mapView: Height');
    await desk.wait(() => desk.mapped);
    for (int i = 0; i < 400 && desk.has('Cancel'); i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    await desk.show('$mapView: Regions');
    await desk.wait(() => desk.mapped);
    await tester.pump(const Duration(seconds: 2));
    final int drawn = sketches.all;
    desk.host.onKey!('3', false, false);
    await tester.pump();
    expect(desk.mapped, isTrue);
    desk.host.onKey!('O', false, false);
    await tester.pump();
    desk.host.onKey!('M', false, false);
    await tester.pump();
    expect(desk.mapped, isTrue);
    expect(sketches.all, drawn);

    sketches.gate = Completer<void>();
    desk.host.onKey!('6', false, false);
    await desk.wait(() => sketches.all > drawn);
    final int asked = sketches.all, before = sketches.cancelled;
    await desk.press('Pack');
    expect(sketches.cancelled, greaterThan(before));
    await tester.pump(const Duration(seconds: 5));
    expect(sketches.all, asked);
    await desk.close();
  });

  testWidgets('the place is remembered, and one that is gone opens the map', (WidgetTester tester) async {
    final _SideDesk first = _SideDesk(tester);
    await first.begin();
    final Pack pack = first.pack;
    await first.close();

    Json state = const <String, dynamic>{};
    Future<_SideDesk> reopen(Json change) async {
      final _SideDesk next = _SideDesk._(tester, _KeptHost(pack, <String, dynamic>{...state, ...change, 'id': 'kept'}), false);
      await next.start(null);
      return next;
    }

    _SideDesk next = await reopen(state);
    await next.show('$mapView: Height');
    await next.design('structures/vault.json');
    await next.show('Structures');
    final (String, String) shown = next.at;
    await next.press('Projects');
    state = jsonDecode(next.host.saved['workspace-kept']!);
    await next.close();

    next = await reopen(const <String, dynamic>{});
    expect(next.at, shown);
    await next.press('Pack');
    expect(next.at, ('Design', 'structures/vault.json'));
    await next.key('M');
    expect(next.selection['view'], '$mapView: Height');
    await next.close();

    for (final Json gone in const <Json>[
      <String, dynamic>{'tab': 'Tool', 'view': 'Hydrology', 'layer': 'NONE'},
      <String, dynamic>{'tab': 'Diagnostics', 'view': 'Pack references', 'layer': 'NONE'},
    ]) {
      next = await reopen(gone);
      expect(next.selection['view'], '$mapView: Biomes', reason: '$gone');
      await next.close();
    }
  });
}
