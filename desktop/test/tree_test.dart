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
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resources.dart' show PackNames;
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
    final Completer<void>? gate = this.gate;
    // A map that is stopped while it waits has nobody who listens to it.
    if (gate != null) job.result.ignore();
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

class _TreeHost extends EditingHost {
  late final _Counted sketches;
  @override
  Sketches createSketches() => sketches = _Counted();
}

/// A draft that was open when Studio closed.
class _KeptHost extends _TreeHost {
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

class _TreeDesk extends EditingDesk {
  final _TreeHost drawing;
  _TreeDesk(WidgetTester tester, {bool engine = false}) : this._(tester, _TreeHost(), engine);
  _TreeDesk._(super.tester, this.drawing, bool engine) : super(engine: engine, host: drawing);

  Json get selection => host.agent.draft!.selection();
  (String, String) get at => ('${selection['view']}', '${selection['path']}');

  Future<void> key(String name, {bool command = false}) async {
    host.onKey!(name, command, false);
    await settle();
  }

  /// Whether [entry] is in sight in the tree, and marked there as what is open.
  void leads(String entry, String other) {
    expect(named('Open $entry').hitTestable(), findsOneWidget, reason: '$entry is in sight');
    expect(_mark('Open $entry'), isNot(_mark('Open $other')), reason: '$entry is marked');
  }

  /// What the row [name] of the tree has behind it.
  Decoration? _mark(String name) => tester
      .widgetList<Container>(find.descendant(of: named(name).last, matching: find.byType(Container)))
      .map((Container it) => it.decoration)
      .nonNulls
      .firstOrNull;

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
  testWidgets('every file opens from its list, which comes back', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1500, 2000));
    final PackNames names = desk.host.agent.draft!.index().names;
    int opened = 0;
    for (final TreePlace place in treePlaces) {
      final PackKind? kind = place.kind;
      final List<String> files = kind == null ? const <String>[] : names.sorted(kind);
      if (files.isEmpty || kind == PackKind.dimension) continue;
      await desk.show(place.name);
      final (String, String) list = desk.at;
      expect(list.$1, place.name);
      for (final String file in files) {
        await desk.press('Open ${names.of(file).full}');
        expect(desk.at, ('Design', file));
        expect(tester.takeException(), isNull, reason: file);
        await desk.key('MOUSEBACK');
        expect(desk.at.$1, place.name, reason: 'back from $file');
        opened++;
      }
    }
    expect(opened, greaterThan(15));
    await desk.close();
  });

  testWidgets('the tree leads to the open file', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    final Map<String, Object> files = <String, Object>{
      ...editingPack(),
      for (int i = 10; i < 60; i++) 'biomes/plain-$i.json': <String, dynamic>{'name': 'Plain $i'},
    };
    await desk.openAll(files, size: const Size(1500, 1000));

    await desk.design('caves/hall.json');
    desk.leads('Hall', 'Web');
    await desk.design('biomes/plain-55.json');
    desk.leads('Plain 55', 'Plain 54');
    expect(desk.named('Open Hall'), findsNothing, reason: 'only one list is open');
    await desk.pressHere('Switch to Cave Hall');
    desk.leads('Hall', 'Web');
    await desk.pressHere('Switch to Biome Plain 55');
    desk.leads('Plain 55', 'Plain 54');

    // What was found stays, and the list of the open file opens once the search ends.
    await desk.fill('Search', 'plain 1');
    await desk.press('Open Plain 17');
    expect(desk.at.$2, 'biomes/plain-17.json');
    expect(desk.named('Open Plain 55'), findsNothing);
    desk.leads('Plain 17', 'Plain 12');
    await desk.fill('Search', '');
    desk.leads('Plain 17', 'Plain 18');
    await desk.close();
  });

  testWidgets('the water and the dimension are one thing each and have no list', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1500, 2000));
    for (final String one in <String>['Water', 'Dimension']) {
      expect(desk.named('Open $one'), findsNothing);
    }
    await desk.design('dimensions/test.json', 'Water');
    expect(desk._mark('Water'), isNot(desk._mark('Regions')));
    expect(desk._mark('Dimension'), desk._mark('Regions'));
    await desk.design('dimensions/test.json', 'Materials');
    expect(desk._mark('Water'), desk._mark('Regions'));
    expect(desk._mark('Dimension'), isNot(desk._mark('Regions')));
    await desk.close();
  });

  testWidgets('a list opens and closes at its arrow while the page stays', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.openAll(editingPack(), size: const Size(1500, 2000));
    await desk.design('structures/vault.json');
    await desk.press('Open Caves');
    expect((desk.at, desk.has('Open Hall')), (('Design', 'structures/vault.json'), true));
    await desk.press('Close Caves');
    expect((desk.at, desk.has('Open Hall')), (('Design', 'structures/vault.json'), false));
    await desk.press('Fold Land');
    expect((desk.has('Caves'), desk.has('Trees')), (false, true));
    await desk.press('Unfold Land');
    expect(desk.has('Caves'), isTrue);
    await desk.close();
  });

  testWidgets('the search opens what it finds with the keyboard', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.begin();
    await desk.show(mapView);
    await desk.key('K', command: true);
    await desk.fill('Search', 'vault');
    // The list that the file is in comes first.
    await desk.key('ARROWDOWN');
    await desk.key('ARROWDOWN');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await desk.settle();
    expect(desk.at, ('Design', 'structures/vault.json'));
    await desk.close();
  });

  testWidgets('a click on the map names what is there, and its button opens it', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.begin();
    await desk.show(mapView);
    await desk.wait(() => desk.mapped);
    expect(desk.at.$2, 'dimensions/test.json');
    await tester.tapAt(const Offset(700, 500));
    await desk.wait(() => desk.selection['path'] != 'dimensions/test.json');
    final String picked = desk.at.$2;
    expect(picked, startsWith('biomes/'));
    await desk.settle();
    await desk.pressHere('Open ${desk.host.agent.draft!.index().names.of(picked).full}');
    expect(desk.at, ('Design', picked));

    await desk.key('M');
    await desk.key('2');
    await desk.wait(() => desk.mapped);
    await tester.tapAt(const Offset(700, 500));
    await desk.settle();
    await desk.pressHere('Open Hills');
    expect(desk.at, ('Design', 'regions/hills.json'));
    await desk.close();
  });

  testWidgets('back and forward go through places and files alike', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.begin();
    await desk.design('structures/vault.json');
    await desk.show('$mapView: Regions');
    await desk.design('dimensions/test.json', 'Water');
    await desk.show('Image maps');
    await desk.show(checksPage);
    await desk.key('MOUSEBACK');
    expect(desk.at.$1, 'Image maps');
    await desk.key('MOUSEBACK');
    expect(desk.at, ('Water', 'dimensions/test.json'));
    expect(desk.has('Climate'), isTrue, reason: 'the water, not the geography');
    await desk.key('MOUSEBACK');
    expect(desk.at.$1, '$mapView: Regions');
    await desk.key('MOUSEBACK');
    expect(desk.at, ('Design', 'structures/vault.json'));
    for (int i = 0; i < 4; i++) {
      await desk.key('MOUSEFORWARD');
    }
    expect(desk.at.$1, checksPage);
    await desk.close();
  });

  testWidgets('a hidden page does no work, and returns with its picture', (WidgetTester tester) async {
    final _TreeDesk desk = _TreeDesk(tester);
    await desk.begin();
    final _Counted sketches = desk.drawing.sketches;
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
    await desk.show('Objects');
    expect(sketches.cancelled, greaterThan(before));
    await tester.pump(const Duration(seconds: 5));
    expect(sketches.all, asked);
    await desk.close();
  });

  testWidgets('the place is remembered, and one that is gone opens the map', (WidgetTester tester) async {
    final _TreeDesk first = _TreeDesk(tester);
    await first.begin();
    final Pack pack = first.pack;
    await first.close();

    Json state = const <String, dynamic>{};
    Future<_TreeDesk> reopen(Json change) async {
      final _TreeDesk next = _TreeDesk._(tester, _KeptHost(pack, <String, dynamic>{...state, ...change, 'id': 'kept'}), false);
      await next.start(null);
      return next;
    }

    /// Leaves the project at what [go] opens, and opens it again.
    Future<_TreeDesk> again(Future<void> Function(_TreeDesk desk) go) async {
      final _TreeDesk left = await reopen(const <String, dynamic>{});
      await go(left);
      final (String, String) shown = left.at;
      await left.press('Projects');
      state = jsonDecode(left.host.saved['workspace-kept']!);
      await left.close();
      final _TreeDesk next = await reopen(const <String, dynamic>{});
      expect(next.at, shown);
      return next;
    }

    _TreeDesk next = await again((_TreeDesk desk) async {
      await desk.show('$mapView: Height');
      await desk.design('structures/vault.json');
      await desk.show('Structures');
    });
    expect(next.has('Open Vault'), isTrue);
    await next.key('M');
    expect(next.selection['view'], '$mapView: Height');
    await next.close();

    next = await again((_TreeDesk desk) => desk.design('caves/hall.json'));
    next.leads('Hall', 'Web');
    await next.close();

    for (final Json gone in const <Json>[
      <String, dynamic>{'tab': 'Tool', 'place': 'Hydrology', 'layer': 'NONE'},
      <String, dynamic>{'tab': 'Diagnostics', 'place': 'Pack references', 'layer': 'NONE'},
    ]) {
      next = await reopen(gone);
      expect(next.selection['view'], '$mapView: Biomes', reason: '$gone');
      await next.close();
    }
  });

  testWidgets('the water of the dimension is remembered as the page it was', (WidgetTester tester) async {
    final _TreeDesk left = _TreeDesk._(tester, _TreeHost(), false);
    await left.begin();
    final Pack pack = left.pack;
    await left.close();
    _TreeDesk desk = _TreeDesk._(tester, _KeptHost(pack, const <String, dynamic>{'id': 'kept'}), false);
    await desk.start(null);
    await desk.design('dimensions/test.json', 'Water');
    expect(desk.has('Climate'), isTrue);
    await desk.press('Projects');
    final Json state = jsonDecode(desk.host.saved['workspace-kept']!);
    await desk.close();
    desk = _TreeDesk._(tester, _KeptHost(pack, <String, dynamic>{...state, 'id': 'kept'}), false);
    await desk.start(null);
    expect(desk.has('Climate'), isTrue);
    await desk.close();
  });
}
