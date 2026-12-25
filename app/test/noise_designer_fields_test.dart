import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_designer.dart';
import 'package:iris_studio/noise_designer_fields.dart';
import 'package:iris_studio/noise_designer_layout.dart';
import 'package:iris_studio/noise_designer_mixes.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'noise_designer_test.dart' show randomDesign;

const String path = 'expressions/mix.json';
const DesignArea area = (x: 40, z: -90, span: 700);
Object constant(Object? style) => 0;

/// Answers the samples of a designer by hand.
class _Lab {
  final List<(Json, int, Completer<NoiseGrid>)> asked = <(Json, int, Completer<NoiseGrid>)>[];
  final List<Json> stopped = <Json>[];
  int ready = 0;
  late final DesignFields fields = DesignFields((Json document, DesignArea area, int size) {
    final Completer<NoiseGrid> answer = Completer<NoiseGrid>();
    asked.add((document, size, answer));
    return SketchJob<NoiseGrid>(answer.future, () => stopped.add(document));
  }, () => ready++);

  Future<void> finish() async {
    for (int turns = 0; fields.busy; turns++) {
      expect(turns, lessThan(500));
      for (final (Json _, int size, Completer<NoiseGrid> answer) in asked.where(((Json, int, Completer<NoiseGrid>) job) => !job.$3.isCompleted).toList()) {
        answer.complete(NoiseGrid(Float32List(size * size), size));
      }
      await pumpEventQueue();
    }
  }
}

void main() {
  test('a node that needs a world says so and does not hold up the others', () async {
    final Design design = Design.read(<String, dynamic>{
      'expression': 'sea / hills',
      'variables': <dynamic>[
        <String, dynamic>{'name': 'sea', 'engineValue': 'FLUID_HEIGHT'},
        <String, dynamic>{'name': 'hills', 'styleValue': <String, dynamic>{'style': 'SIMPLEX'}},
      ],
    });
    final int result = (design.result as Wire).from;
    expect(needsWorld(design, result), isTrue);
    final _Lab lab = _Lab()..fields.follow(design, area, constant, 8);
    expect(lab.fields[result]!.problem, isNotEmpty);
    await lab.finish();
    expect(lab.asked, hasLength(1));
    expect(<int>[for (final int id in design.nodes.keys) if (lab.fields[id]!.grid != null) id], hasLength(1));
  });

  test('a problem shows at its own node', () async {
    final Design design = Design.read(startingMixes['Islands']!);
    final _Lab lab = _Lab()..fields.follow(design, area, constant, 8);
    lab.asked.first.$3.completeError(const NoiseProblem('', r'$.variables[0]', 'Style is unknown'));
    await lab.finish();
    expect(<String>[for (final int id in design.nodes.keys) lab.fields[id]!.problem].where((String text) => text.isNotEmpty), <String>['Style is unknown']);
    expect(lab.ready, design.nodes.length);
  });

  test('the last node has the formula of the result', () {
    final math.Random random = math.Random(11);
    for (int i = 0; i < 60; i++) {
      final Design design = randomDesign(random, 1 + random.nextInt(6));
      final Json whole = design.write(), last = design.write(of: (design.result as Wire).from);
      expect(last['expression'], whole['expression']);
    }
  });

  test('the starting mixes open as they are', () {
    final Set<String> styles = Schemas(repositoryBundle('..', 'iris/editor')).values.noiseNames.toSet();
    for (final MapEntry<String, Json> mix in startingMixes.entries) {
      final Design design = Design.read(mix.value);
      expect(design.write(), mix.value, reason: mix.key);
      expect(design.used, hasLength(design.nodes.length), reason: mix.key);
      final List<int> seeds = <int>[];
      for (final DesignNode node in design.nodes.values.where((DesignNode node) => node.kind == Sources.noise)) {
        expect(styles, contains((node.style as Json)['style']));
        seeds.add((node.style as Json)['seed'] as int);
      }
      expect(seeds.toSet(), hasLength(seeds.length), reason: 'one seed would align their patterns');
    }
  });

  test('an edit samples only the nodes behind it again', () async {
    Design design = Design.read(startingMixes['Islands']!);
    final _Lab lab = _Lab()..fields.follow(design, area, constant, 32);
    await lab.finish();
    expect(lab.asked, hasLength(design.nodes.length));
    final int shore = design.nodes.values.firstWhere((DesignNode node) => node.kind.id == 'smooth').id;
    final Set<int> behind = <int>{
      for (final int id in design.nodes.keys)
        if (design.behind(id).contains(shore)) id,
    };
    final Map<int, NodeField> before = <int, NodeField>{for (final int id in design.nodes.keys) id: lab.fields[id]!};
    design = design.set(shore, 1, const Level(.4));
    lab.fields.follow(design, area, constant, 32);
    for (final int id in design.nodes.keys) {
      expect(lab.fields[id], behind.contains(id) ? isNull : same(before[id]));
    }
    await lab.finish();
    expect(lab.asked, hasLength(design.nodes.length + behind.length));
    lab.fields.follow(design.set(shore, 1, const Level(.45)), area, constant, 32);
    expect(lab.fields.busy, isFalse, reason: 'undo shows the pictures from before');
    lab.fields.follow(design, (x: 0, z: 0, span: 700), constant, 32);
    expect(lab.fields[shore], isNull);
  });

  test('a coarse field is shown until the finer one is there', () async {
    final Design design = Design.read(startingMixes['Islands']!);
    final int root = (design.result as Wire).from;
    final _Lab lab = _Lab()..fields.follow(design, area, constant, 32);
    await lab.finish();
    final NoiseGrid coarse = lab.fields[root]!.grid!;
    lab.fields.follow(design, area, constant, 64);
    expect(lab.fields[root]!.grid, same(coarse));
    await lab.finish();
    final NoiseGrid fine = lab.fields[root]!.grid!;
    expect(fine.size, 64);
    lab.fields.follow(design, area, constant, 32);
    expect(lab.fields.busy, isFalse);
    expect(lab.fields[root]!.grid, same(fine));
  });

  test('a job stops when no node has its formula any more', () async {
    final Design ranges = Design.read(startingMixes['Mountain ranges']!);
    final _Lab lab = _Lab()..fields.follow(ranges, area, constant, 32);
    final int running = lab.asked.length;
    expect(running, lessThan(ranges.nodes.length), reason: 'a few at a time');
    lab.fields.follow(ranges, area, constant, 32);
    expect(lab.stopped, isEmpty);
    lab.fields.follow(Design.read(startingMixes['Mesas']!), area, constant, 32);
    expect(lab.stopped, hasLength(running));
    lab.fields.stop();
    expect(lab.fields.busy, isFalse);
  });

  group('the layout', () {
    List<Box> boxes(Design design, Map<int, Spot> places) => <Box>[
      for (final MapEntry<int, Spot> place in places.entries)
        (
          left: place.value.x,
          top: place.value.y,
          right: place.value.x + NodeBox.width,
          bottom: place.value.y + NodeBox.heightOf(design, place.key),
        ),
    ];

    test('puts nodes left of what uses them and never on top of each other', () {
      final math.Random random = math.Random(3);
      for (int i = 0; i < 200; i++) {
        final Design design = randomDesign(random, random.nextInt(14));
        final Map<int, Spot> places = arrange(design);
        expect(places.keys.toSet(), <int>{Design.output, ...design.nodes.keys});
        for (final int id in places.keys) {
          for (final Feed feed in design.feedsOf(id)) {
            if (feed is Wire) expect(places[feed.from]!.x + NodeBox.width, lessThan(places[id]!.x));
          }
        }
        final List<Box> all = boxes(design, places);
        for (int a = 0; a < all.length; a++) {
          for (int b = a + 1; b < all.length; b++) {
            expect(
              all[a].right <= all[b].left || all[b].right <= all[a].left || all[a].bottom <= all[b].top || all[b].bottom <= all[a].top,
              isTrue,
              reason: '${all[a]} ${all[b]}',
            );
          }
        }
        expect(arrange(design), places);
      }
    });

    test('the pointer finds sockets first, then nodes, then wires', () {
      final Design design = Design.read(startingMixes['Hills with detail']!);
      final int blend = (design.result as Wire).from;
      final Map<int, Spot> places = <int, Spot>{1: (x: 0, y: 0), 2: (x: 0, y: 200), blend: (x: 300, y: 0), Design.output: (x: 600, y: 0)};
      final Map<(int, int), List<Spot>> wires = <(int, int), List<Spot>>{
        (blend, 1): route((x: NodeBox.width, y: 200 + NodeBox.output.y), (x: 300, y: NodeBox.input(1).y), const <Box>[]),
      };
      NodeHit? at(double x, double y) => nodeAt(design, places, wires, (x: x, y: y), 8);
      expect(at(NodeBox.width + 5, NodeBox.output.y), (node: 1, port: null, socket: true));
      expect(at(296, NodeBox.input(2).y), (node: blend, port: 2, socket: true));
      expect(at(40, 40), (node: 1, port: null, socket: false));
      expect(at(605, NodeBox.output.y), (node: Design.output, port: null, socket: false));
      final Spot bend = wires.values.single[1];
      expect(at(bend.x, bend.y - 20), (node: blend, port: 1, socket: false));
      expect(at(500, 500), isNull);
    });

    test('wires run straight across and around the nodes in their way', () {
      const Spot from = (x: 0, y: 10), to = (x: 300, y: 90);
      for (final List<Box> boxes in <List<Box>>[
        const <Box>[],
        const <Box>[(left: 100, top: 0, right: 200, bottom: 50)],
        const <Box>[(left: 100, top: 0, right: 200, bottom: 120)],
      ]) {
        final List<Spot> points = route(from, to, boxes);
        expect(points.first, from);
        expect(points.last, to);
        for (int i = 1; i < points.length; i++) {
          final Spot a = points[i - 1], b = points[i];
          expect(a.x == b.x || a.y == b.y, isTrue);
          for (final Box box in boxes) {
            final bool apart = math.max(a.x, b.x) <= box.left ||
                math.min(a.x, b.x) >= box.right ||
                math.max(a.y, b.y) <= box.top ||
                math.min(a.y, b.y) >= box.bottom;
            expect(apart, isTrue, reason: '$points through $box');
          }
        }
      }
      expect(route(from, (x: -200, y: 60), const <Box>[]).last, (x: -200.0, y: 60.0));
      expect(route(from, (x: 300, y: 10), const <Box>[]), <Spot>[from, (x: 300, y: 10)]);
    });
  });
}
